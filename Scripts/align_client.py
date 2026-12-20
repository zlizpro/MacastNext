#!/usr/bin/env python3
"""Macast-alignment checks for 幕投 / Macast Next (2026-12-20):
  A  DLNA extras: SCPD Next/Previous/SetPlayMode + GetVolumeDB/GetVolumeDBRange,
     SOAP SetPlayMode/GetVolumeDB/GetVolumeDBRange, GENA ConnectionManager A_ARG_TYPE_Direction,
     SetAVTransportURI auto-plays without a Play command
  B  Web admin (Macast "Advanced Setting"): GET / page, /api?query=log|launch-param|plugin-info,
     POST / save-launch-param (valid + invalid JSON) → settings saved + service restarted

Run: python3 Scripts/align_client.py [--skip-b]
"""
import argparse
import http.client
import json
import os
import re
import socket
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sim_client as sc  # noqa: E402

LOG_PATH = os.path.expanduser("~/Library/Logs/MacastSwift.log")
SETTINGS_PATH = os.path.expanduser("~/Library/Application Support/MacastSwift/settings.json")
MEDIA = "http://127.0.0.1:18080/test.mp4"
PASS, FAIL = [], []


def check(name, cond, detail=""):
    if cond:
        PASS.append(name)
        print(f"  PASS  {name}" + (f"  [{detail}]" if detail else ""))
    else:
        FAIL.append((name, detail))
        print(f"  FAIL  {name}  [{detail}]")
    return cond


def find_port():
    try:
        txt = open(LOG_PATH, "r", encoding="utf-8", errors="replace").read()
        m = re.findall(r"started http=(\d+)", txt)
        return int(m[-1]) if m else None
    except OSError:
        return None


def wait_port(tries=30):
    """After a restart the port may change (auto port) — re-read from log until the server answers."""
    for _ in range(tries):
        p = find_port()
        if p:
            try:
                s = socket.create_connection(("127.0.0.1", p), timeout=0.4)
                s.close()
                return p
            except OSError:
                pass
        time.sleep(0.3)
    return None


def raw(port, method, path, headers=None, body=None, timeout=10):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    hdrs = dict(headers or {})
    if body is not None:
        hdrs["Content-Length"] = str(len(body))
    conn.request(method, path, body=body, headers=hdrs)
    r = conn.getresponse()
    data = r.read()
    st, h = r.status, {k.lower(): v for k, v in r.getheaders()}
    conn.close()
    return st, h, data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--skip-b", action="store_true")
    a = ap.parse_args()
    port = wait_port(10) or find_port()
    if not port:
        print("no port")
        return 2
    c = sc.Client("127.0.0.1", port)

    # ---------- A. DLNA alignment ----------
    print("\n[A] DLNA extras")
    _, _, x = c.get("/dlna/AVTransport.xml")
    av = x.decode()
    check("AVTransport SCPD lists Next/Previous/SetPlayMode",
          all(f"<name>{n}</name>" in av for n in ["Next", "Previous", "SetPlayMode"]))
    _, _, x = c.get("/dlna/RenderingControl.xml")
    rc = x.decode()
    check("RenderingControl SCPD lists GetVolumeDB/GetVolumeDBRange/VolumeDB",
          all(f">{n}<" in rc for n in ["GetVolumeDB", "GetVolumeDBRange", "VolumeDB"]))
    check("SetPlayMode action present in SCPD xml",
          "<name>NewPlayMode</name>" in av and "CurrentPlayMode" in av)

    out = c.soap("AVTransport", "GetTransportSettings", {"InstanceID": "0"})
    check("GetTransportSettings → PlayMode", out.get("PlayMode") == "NORMAL", str(out))
    r = c.soap("AVTransport", "SetPlayMode", {"InstanceID": "0", "NewPlayMode": "REPEAT_ALL"})
    check("SetPlayMode REPEAT_ALL 200", r == {})
    out = c.soap("AVTransport", "GetTransportSettings", {"InstanceID": "0"})
    check("PlayMode echoes REPEAT_ALL", out.get("PlayMode") == "REPEAT_ALL", str(out))
    c.soap("AVTransport", "SetPlayMode", {"InstanceID": "0", "NewPlayMode": "NORMAL"})

    c.soap("RenderingControl", "SetVolume", {"InstanceID": "0", "Channel": "Master", "DesiredVolume": "50"})
    out = c.soap("RenderingControl", "GetVolumeDB", {"InstanceID": "0", "Channel": "Master"})
    check("GetVolumeDB @50 → CurrentVolume ≈ -77", out.get("CurrentVolume") == "-77", str(out))
    out = c.soap("RenderingControl", "GetVolumeDBRange", {"InstanceID": "0", "Channel": "Master"})
    check("GetVolumeDBRange Min/Max", out.get("MinValue") == "-32767" and out.get("MaxValue") == "32767", str(out))
    c.soap("RenderingControl", "SetVolume", {"InstanceID": "0", "Channel": "Master", "DesiredVolume": "100"})

    sink = sc.EventSink()
    st, sid, _ = c.subscribe("ConnectionManager", f"http://127.0.0.1:{sink.port}/ConnectionManager")
    ev = sink.wait_for("ConnectionManager", "A_ARG_TYPE_Direction", 4.0)
    check("GENA ConnectionManager initial event has A_ARG_TYPE_Direction=Input",
          ev is not None and "Input" in ev[3], (ev[3][:120] if ev else "none"))
    c.unsubscribe("ConnectionManager", sid)

    # SetAVTransportURI alone → auto-plays (Macast set_media_resume)
    c.soap("AVTransport", "SetAVTransportURI", {"InstanceID": "0", "CurrentURI": MEDIA,
                                               "CurrentURIMetaData": sc.didl("自动播放测试", MEDIA)})
    time.sleep(2.2)
    ti = c.soap("AVTransport", "GetTransportInfo", {"InstanceID": "0"})
    pi = c.soap("AVTransport", "GetPositionInfo", {"InstanceID": "0"})
    check("SetAVTransportURI (no Play) → PLAYING", ti.get("CurrentTransportState") == "PLAYING", str(ti.get("CurrentTransportState")))
    check("…and position advances", pi.get("RelTime") not in ("0:00:00", None), str(pi.get("RelTime")))
    c.soap("AVTransport", "Stop", {"InstanceID": "0"})

    if a.skip_b:
        print(f"\n==== {len(PASS)} passed, {len(FAIL)} failed ====")
        return 0 if not FAIL else 1

    # ---------- B. web admin ----------
    print("\n[B] Web admin (advanced setting)")
    st, hd, data = raw(port, "GET", "/")
    html = data.decode("utf-8", "replace")
    check("GET / → 200 HTML", st == 200 and "text/html" in hd.get("content-type", ""), f"{len(data)}B")
    check("page is advanced-settings UI (FAQ + JSON editor)",
          all(k in html for k in ["高级设置", "save-launch-param", "FAQ", "loadCfg", "query=log"]))

    st, hd, data = raw(port, "GET", "/api?query=launch-param")
    s = json.loads(data)
    check("GET /api?query=launch-param → settings JSON",
          st == 200 and "application/json" in hd.get("content-type", "") and "friendlyName" in s and "player" in s,
          f"keys={len(s)}")
    st, hd, data = raw(port, "GET", "/api?query=log")
    j = json.loads(data)
    check("GET /api?query=log → logs tail", "logs" in j and "started http=" in j["logs"], f"{len(j.get('logs',''))} chars")
    st, hd, data = raw(port, "GET", "/api?query=plugin-info")
    j = json.loads(data)
    check("GET /api?query=plugin-info → platform/version/plugins",
          j.get("platform") == "darwin" and j.get("version") and len(j.get("plugins", [])) >= 6,
          f"plugins={len(j.get('plugins', []))}")
    st, hd, data = raw(port, "GET", "/api")
    check("GET /api (no query) → help", "api?query=log" in data.decode())

    # invalid JSON
    body = "save-launch-param=" + urllib.parse.quote("this is not json")
    st, hd, data = raw(port, "POST", "/", {"Content-Type": "application/x-www-form-urlencoded"}, body.encode())
    j = json.loads(data)
    check("POST save-launch-param invalid → code 1 json format error",
          j.get("code") == 1 and j.get("message") == "json format error", str(j))

    # valid JSON: change defaultVolume to 63 → saved + service restarted
    s2 = dict(s)
    s2["defaultVolume"] = 63
    body = "save-launch-param=" + urllib.parse.quote(json.dumps(s2))
    st, hd, data = raw(port, "POST", "/", {"Content-Type": "application/x-www-form-urlencoded"}, body.encode())
    j = json.loads(data)
    check("POST save-launch-param valid → code 0 success", j.get("code") == 0 and j.get("message") == "success", str(j))
    time.sleep(2.5)
    port2 = wait_port(20)
    check("service restarted after save (answering again)", port2 is not None, f"port {port} → {port2}")
    sfile = json.load(open(SETTINGS_PATH))
    check("settings.json persisted defaultVolume=63", sfile.get("defaultVolume") == 63, str(sfile.get("defaultVolume")))
    st, hd, data = raw(port2, "GET", "/api?query=launch-param")
    check("GET launch-param shows new value", json.loads(data).get("defaultVolume") == 63)
    log = open(LOG_PATH, encoding="utf-8", errors="replace").read()
    check("log: settings replaced via web admin", "settings replaced (player=" in log)

    # restore defaultVolume 100
    s3 = dict(sfile)
    s3["defaultVolume"] = 100
    body = "save-launch-param=" + urllib.parse.quote(json.dumps(s3))
    st, hd, data = raw(port2, "POST", "/", {"Content-Type": "application/x-www-form-urlencoded"}, body.encode())
    j = json.loads(data)
    time.sleep(2.0)
    port3 = wait_port(20)
    sfile = json.load(open(SETTINGS_PATH))
    check("restore defaultVolume=100", j.get("code") == 0 and sfile.get("defaultVolume") == 100 and port3 is not None)

    print(f"\n==== {len(PASS)} passed, {len(FAIL)} failed ====")
    for n, d in FAIL:
        print(f"  FAILED: {n} [{d}]")
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
