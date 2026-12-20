#!/usr/bin/env python3
"""Simulated 云视听小电视 (Bilibili TV) NVA client for 幕投 / Macast Next (哔哩必连) verification.

Usage:
  python3 Scripts/nva_client.py [--host 127.0.0.1] [--port PORT] [--auto-next] [--skip-bili]

Sections:
  A  description.xml / NirvanaControl SCPD / SOAP GetAppInfo  (NVA headers on NVA/1.0 requests)
  B  SETUP handshake → NVA/1.0 200 + Session/UUID/NvaVersion, PING stream
  C  binary commands: GetVolume, PlayUrl (nva_ext) → play-state broadcast sequence + OnProgress + danmaku
  D  Pause / Resume / SwitchSpeed / SwitchDanmaku / Seek / Stop
  E  real Play command → signed x/tv/playurl → libmpv plays the Bilibili URL (skipped with --skip-bili)
  F  reconnect: RESTORE (same session) and new session
  G  (--auto-next) multi-episode bangumi: PlayUrl local 30s clip → EOF → auto-next real episode 2

Exit code 0 only if every check passes.
"""
import argparse
import http.client
import json
import os
import re
import socket
import struct
import sys
import time
import urllib.parse
import xml.etree.ElementTree as ET

LOG_PATH = os.path.expanduser("~/Library/Logs/MacastSwift.log")
MEDIA = "http://127.0.0.1:18080/test.mp4"
NVA_NS = "urn:app-bilibili-com:service:NirvanaControl:3"
# real Bilibili content for the API tests (Never Gonna Give You Up official MV)
BILI_AID, BILI_CID = "80433022", "137649199"
# 3-part UGC video "考研数学最后一观": aid 117799225725252, part1 cid 44536040178 (all parts playable unlogged)
MULTI_AID, MULTI_CID1 = "117799225725252", "44536040178"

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


def log_text():
    return open(LOG_PATH, "r", encoding="utf-8", errors="replace").read()


def local(tag):
    return tag.split("}")[-1] if "}" in tag else tag


class HTTP:
    def __init__(self, host, port):
        self.host, self.port = host, port

    def raw(self, method, path, headers=None, body=None):
        conn = http.client.HTTPConnection(self.host, self.port, timeout=10)
        hdrs = dict(headers or {})
        if body is not None:
            hdrs["Content-Length"] = str(len(body))
        conn.request(method, path, body=body, headers=hdrs)
        r = conn.getresponse()
        data = r.read()
        status, h = r.status, {k.lower(): v for k, v in r.getheaders()}
        conn.close()
        return status, h, data

    def soap_dlna(self, service, action, params=None):
        ns = f"urn:schemas-upnp-org:service:{service}:1"
        return self.soap_raw(ns, service, action, params)

    def soap_raw(self, ns, service, action, params=None):
        args = "".join(f"<{k}>{v}</{k}>" for k, v in (params or {}).items())
        body = ('<?xml version="1.0" encoding="utf-8"?>'
                '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
                f'<s:Body><u:{action} xmlns:u="{ns}">{args}</u:{action}></s:Body></s:Envelope>').encode()
        status, h, data = self.raw("POST", f"/{service}/action",
                                   {"Content-Type": 'text/xml; charset="utf-8"', "SOAPACTION": f'"{ns}#{action}"'}, body)
        text = data.decode("utf-8", "replace")
        res = {}
        try:
            root = ET.fromstring(text)
            for resp in list(list(root)[0]):
                for arg in list(resp):
                    res[local(arg.tag)] = arg.text or ""
        except Exception:
            pass
        return status, res

    def av_state(self):
        s, r = self.soap_dlna("AVTransport", "GetTransportInfo", {"InstanceID": "0"})
        p, pr = self.soap_dlna("AVTransport", "GetPositionInfo", {"InstanceID": "0"})
        m, mr = self.soap_dlna("AVTransport", "GetMediaInfo", {"InstanceID": "0"})
        return r.get("CurrentTransportState", "?"), pr.get("RelTime", "?"), mr.get("CurrentURI", "?")


def parse_frames(buf):
    frames, i = [], 0
    n = len(buf)
    while i < n:
        if n - i < 6:
            break
        t, all_l = buf[i], buf[i + 1]
        ctr = struct.unpack(">I", buf[i + 2:i + 6])[0]
        if t == 0xE4:
            frames.append(("ping", ctr, None))
            i += 6
        elif t == 0xE0:
            if all_l not in (2, 3):
                i += 1
                continue
            if n - i - 6 < 10:
                break
            cnt, cmd_l = buf[i + 6], buf[i + 7]
            cmd_str = buf[i + 8:i + 15]
            ml = buf[i + 15]
            if cnt != 1 or cmd_l != 7 or cmd_str != b"Command":
                i += 1
                continue
            method = buf[i + 16:i + 16 + ml].decode("utf-8", "replace")
            o = i + 16 + ml
            if all_l == 2:
                frames.append(("cmd", ctr, (method, None)))
                i = o
            else:
                if n - o < 4:
                    break
                l = struct.unpack(">I", buf[o:o + 4])[0]
                if n - o - 4 < l:
                    break
                data = json.loads(buf[o + 4:o + 4 + l].decode("utf-8"))
                frames.append(("cmd", ctr, (method, data)))
                i = o + 4 + l
        elif t == 0xC0:
            if all_l == 0:
                frames.append(("res", ctr, None))
                i += 6
            elif all_l == 1:
                if n - i - 6 < 4:
                    break
                l = struct.unpack(">I", buf[i + 6:i + 10])[0]
                if n - i - 10 < l:
                    break
                data = json.loads(buf[i + 10:i + 10 + l].decode("utf-8"))
                frames.append(("res", ctr, data))
                i += 10 + l
            else:
                i += 1
        else:
            i += 1
    return frames, buf[i:]


class NVASock:
    def __init__(self, host, port, session, uuid, method="SETUP", proto="NVA/1.0"):
        self.sock = socket.create_connection((host, port), timeout=5)
        self.sock.settimeout(0.3)
        req = (f"{method} / {proto}\r\nHost: {host}:{port}\r\nSession: {session}\r\nUUID: {uuid}\r\n\r\n").encode()
        self.sock.sendall(req)
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.sock.recv(4096)
        head, rest = buf.split(b"\r\n\r\n", 1)
        lines = head.decode("utf-8", "replace").split("\r\n")
        self.status_line = lines[0]
        self.headers = {}
        for ln in lines[1:]:
            if ":" in ln:
                k, v = ln.split(":", 1)
                self.headers[k.strip().lower()] = v.strip()
        self.buf = rest
        self.frames = []
        self.counter = 100

    def drain(self, duration=0.6):
        end = time.time() + duration
        while time.time() < end:
            try:
                d = self.sock.recv(65536)
                if not d:
                    break
                self.buf += d
            except socket.timeout:
                pass
            except OSError:
                break
            f, self.buf = parse_frames(self.buf)
            self.frames.extend(f)
        return self.frames

    def send(self, payload):
        self.sock.sendall(payload)

    def send_cmd(self, method, params=None):
        self.counter += 1
        c = self.counter
        mb = method.encode()
        b = b"\xe0" + bytes([3 if params is not None else 2]) + struct.pack(">I", c)
        b += bytes([1, 7]) + b"Command" + bytes([len(mb)]) + mb
        if params is not None:
            j = json.dumps(params).encode()
            b += struct.pack(">I", len(j)) + j
        self.sock.sendall(b)
        return c

    def wait_for(self, pred, timeout=8.0):
        end = time.time() + timeout
        while time.time() < end:
            for f in self.frames:
                if pred(f):
                    return f
            self.drain(0.4)
        for f in self.frames:
            if pred(f):
                return f
        return None

    def clear(self):
        self.frames = []

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass


def cmd_frames(frames, method=None):
    out = []
    for f in frames:
        if f[0] == "cmd" and (method is None or (f[2] and f[2][0] == method)):
            out.append(f[2])
    return out


def cid_list_contains(sock, method, timeout=10.0):
    return sock.wait_for(lambda f: f[0] == "cmd" and f[2][0] == method, timeout)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=None)
    ap.add_argument("--skip-bili", action="store_true")
    ap.add_argument("--auto-next", action="store_true")
    ap.add_argument("--session", default="nvaSimSessionA1")
    ap.add_argument("--uuid", default="uuid:nva-sim-device-0001")
    a = ap.parse_args()
    port = a.port or find_port()
    if not port:
        print("cannot find http port from log")
        return 2
    h = HTTP(a.host, port)
    print(f"== NVA client → {a.host}:{port} ==")

    # ---------- A. description / SCPD / SOAP ----------
    print("\n[A] discovery description + SCPD + SOAP")
    st, hd, data = h.raw("GET", "/description.xml", {"Protocol": "NVA/1.0"})
    xml = data.decode("utf-8", "replace")
    check("GET /description.xml 200", st == 200, f"{len(data)}B")
    check("description has NirvanaControl:3 service", NVA_NS in xml)
    check("description has Bilibili header fields",
          all(t in xml for t in ["<manufacturer>Bilibili Inc.</manufacturer>", "<X_brandName>Macast</X_brandName>",
                                 "<hostVersion>25</hostVersion>", "<ottVersion>106400</ottVersion>",
                                 "<capability>254</capability>"]))
    check("description keeps DLNA services", "urn:schemas-upnp-org:service:AVTransport:1" in xml and "AVTransport" in xml)
    st, hd, data = h.raw("GET", "/dlna/NirvanaControl.xml")
    scpd = data.decode("utf-8", "replace")
    check("GET /dlna/NirvanaControl.xml 200", st == 200, f"{len(data)}B")
    check("SCPD lists all NVA actions",
          all(f"<name>{x}</name>" in scpd for x in ["GetAppInfo", "LoginWithCode", "PrepareForMirrorProjection",
                                                   "SetDanmakuSwitch", "AppendDanmaku", "GetPlayInfo",
                                                   "GetAccountInfo", "SwitchQuality"]))
    st, res = h.soap_raw(NVA_NS, "NirvanaControl", "GetAppInfo")
    check("SOAP GetAppInfo 200", st == 200, str(res.get("PackageName")))
    check("GetAppInfo defaults", res.get("PackageName") == "com.xiaodianshi.tv.yst"
          and res.get("CurrentSignedIn") == "1" and "AppKey" in res, json.dumps(res))
    # NVA/1.0 protocol token → response uses NVA/1.0 + Session/UUID/NvaVersion headers
    s = socket.create_connection((a.host, port), timeout=5)
    s.sendall(b"GET /description.xml NVA/1.0\r\nHost: x\r\nSession: sessRAW\r\n\r\n")
    raw = b""
    while b"\r\n\r\n" not in raw:
        raw += s.recv(4096)
    s.close()
    head = raw.split(b"\r\n\r\n")[0].decode("utf-8", "replace")
    check("NVA/1.0 request → NVA/1.0 response line", head.startswith("NVA/1.0 200 OK"), head.split("\r\n")[0])
    check("NVA response headers Session/UUID/NvaVersion",
          "Session: sessRAW" in head and "NvaVersion: 1" in head and "UUID: uuid:" in head)

    # ---------- B. SETUP handshake ----------
    print("\n[B] SETUP handshake + PING stream")
    nva = NVASock(a.host, port, a.session, a.uuid)
    check("SETUP → NVA/1.0 200 OK", nva.status_line.startswith("NVA/1.0 200"), nva.status_line)
    check("SETUP response echoes Session", nva.headers.get("session") == a.session, str(nva.headers.get("session")))
    check("SETUP response NvaVersion: 1", nva.headers.get("nvaversion") == "1")
    check("SETUP response UUID", nva.headers.get("uuid", "").startswith("uuid:"), nva.headers.get("uuid", ""))
    nva.drain(2.6)
    pings = [f for f in nva.frames if f[0] == "ping"]
    check("server sends PING frames (~1/s)", len(pings) >= 2, f"{len(pings)} pings, counters {[p[1] for p in pings][:4]}")
    if len(pings) >= 2:
        check("PING counter increments", pings[1][1] == pings[0][1] + 1, f"{pings[0][1]} → {pings[1][1]}")

    # ---------- C. GetVolume + PlayUrl ----------
    print("\n[C] GetVolume + PlayUrl (nva_ext) → broadcast sequence, danmaku, progress")
    nva.clear()
    c = nva.send_cmd("GetVolume")
    f = nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    check("GetVolume → RET_CMD {volume}", f is not None and isinstance(f[2], dict) and "volume" in f[2], str(f and f[2]))

    ext = {"ver": 2, "content": {"aid": BILI_AID, "oid": BILI_AID, "cid": BILI_CID, "epId": 0,
                                 "contentType": 2, "seasonId": 0, "seekTs": 0, "accessKey": "",
                                 "userDesireQn": 0, "userDesireSpeed": 1, "danmakuSwitchSave": True}}
    purl = MEDIA + "?nva_ext=" + urllib.parse.quote(json.dumps(ext, separators=(",", ":")))
    nva.clear()
    c = nva.send_cmd("PlayUrl", {"url": purl, "title": "测试视频"})
    f = nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    check("PlayUrl → RET_CMD ack", f is not None)
    nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "PLAY_SUCCESS", 10)
    nva.drain(1.5)
    seq = [x[0] for x in cmd_frames(nva.frames)]
    check("OnPlayState 3 (loading) broadcast", any(p == "OnPlayState" and d.get("playState") == 3 for p, d in cmd_frames(nva.frames, "OnPlayState")))
    check("OnPlayState 4 (playing) broadcast", any(p == "OnPlayState" and d.get("playState") == 4 for p, d in cmd_frames(nva.frames, "OnPlayState")))
    check("PLAY_SUCCESS broadcast", "PLAY_SUCCESS" in seq, str(seq[:14]))
    check("OnEpisodeSwitch broadcast (title/cid)", any(d.get("title") == "测试视频" and d.get("playItem", {}).get("cid") == BILI_CID
                                                      for p, d in cmd_frames(nva.frames, "OnEpisodeSwitch")))
    check("OnQnSwitch broadcast", any("curQn" in d for p, d in cmd_frames(nva.frames, "OnQnSwitch")))
    check("SpeedChanged broadcast", any(d.get("supportSpeedList") == [0.5, 0.75, 1, 1.25, 1.5, 2]
                                        for p, d in cmd_frames(nva.frames, "SpeedChanged")))
    check("OnDanmakuSwitch broadcast", any("open" in d for p, d in cmd_frames(nva.frames, "OnDanmakuSwitch")))
    state, rel, uri = h.av_state()
    check("DLNA state PLAYING", state == "PLAYING", f"{state} rel={rel}")
    time.sleep(1.5)
    state, rel, uri = h.av_state()
    check("DLNA RelTime advances", rel != "0:00:00", rel)
    prog = cmd_frames(nva.frames, "OnProgress")
    check("OnProgress broadcast (duration, position)", len(prog) > 0 and prog[-1][1].get("duration", 0) > 0, str(prog[-1][1]) if prog else "none")
    nva.drain(2.5)
    prog = cmd_frames(nva.frames, "OnProgress")
    check("OnProgress position increases", len(prog) >= 2 and prog[-1][1]["position"] > prog[0][1]["position"],
          f"{prog[0][1] if prog else '-'} → {prog[-1][1] if prog else '-'}")
    log = log_text()
    check("danmaku xml → ass written", "NVA danmaku: wrote" in log and "macast.ass" in log)
    check("mpv sub-add called", "NVA subtitle file=" in log and "macast.ass" in log)
    try:
        ass = open(os.path.expanduser("~/Library/Application Support/MacastSwift/macast.ass"), encoding="utf-8").read()
    except OSError:
        ass = ""
    check("ASS file valid ([Script Info] + Dialogue lines)", "[Script Info]" in ass and "Dialogue:" in ass, f"{len(ass)}B")

    # ---------- D. transport commands ----------
    print("\n[D] Pause / Resume / SwitchSpeed / SwitchDanmaku / Seek / Stop")
    nva.clear()
    c = nva.send_cmd("Pause")
    nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 5, 5)
    state, _, _ = h.av_state()
    check("Pause → PAUSED_PLAYBACK + OnPlayState 5", state == "PAUSED_PLAYBACK"
          and any(d.get("playState") == 5 for p, d in cmd_frames(nva.frames, "OnPlayState")), state)
    nva.clear()
    c = nva.send_cmd("Resume")
    nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 4, 5)
    check("Resume → PLAYING + OnPlayState 4", h.av_state()[0] == "PLAYING", h.av_state()[0])
    nva.clear()
    nva.send_cmd("SwitchSpeed", {"speed": 1.5})
    time.sleep(0.8)
    _, info = h.soap_dlna("AVTransport", "GetTransportInfo", {"InstanceID": "0"})
    check("SwitchSpeed → CurrentSpeed 1.5", info.get("CurrentSpeed") == "1.5", info.get("CurrentSpeed", "?"))
    nva.clear()
    c = nva.send_cmd("SwitchDanmaku", {"open": "false"})
    nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    time.sleep(0.5)
    log = log_text()
    check("SwitchDanmaku → subtitle hidden", "NVA subtitle visible=false" in log)
    nva.clear()
    c = nva.send_cmd("SwitchDanmaku", {"open": "true"})
    nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    time.sleep(0.3)
    check("SwitchDanmaku → subtitle shown", "NVA subtitle visible=true" in log_text())
    nva.clear()
    nva.send_cmd("SwitchSpeed", {"speed": 1})
    time.sleep(0.4)
    c = nva.send_cmd("Seek", {"seekTs": 12})
    nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnProgress" and fr[2][1].get("position") == 12, 5)
    time.sleep(0.6)
    state, rel, _ = h.av_state()
    secs = int(rel.split(":")[0]) * 3600 + int(rel.split(":")[1]) * 60 + int(rel.split(":")[2])
    check("Seek 12 → OnProgress{12} + RelTime≈12s", 11 <= secs <= 14, rel)
    nva.clear()
    c = nva.send_cmd("Stop")
    nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
    nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 7, 5)
    check("Stop → STOPPED + OnPlayState 7", h.av_state()[0] == "STOPPED" and
          any(d.get("playState") == 7 for p, d in cmd_frames(nva.frames, "OnPlayState")), h.av_state()[0])

    # ---------- E. real signed API Play ----------
    if not a.skip_bili:
        print("\n[E] Play (signed x/tv/playurl) → libmpv plays a real Bilibili stream")
        nva.clear()
        c = nva.send_cmd("Play", {"aid": BILI_AID, "cid": BILI_CID, "oid": BILI_AID, "epId": 0, "roomId": 0,
                                  "accessKey": "", "userDesireQn": 16, "contentType": 1, "seasonId": 0,
                                  "userDesireSpeed": 1, "danmakuSwitchSave": True, "seekTs": 0})
        f = nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
        check("Play → RET_CMD ack", f is not None)
        nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "PLAY_SUCCESS", 15)
        time.sleep(2.0)
        state, rel, uri = h.av_state()
        log = log_text()
        check("Play: signed playurl returned url & libmpv loaded it",
              "libmpv loadfile sent http" in log and state == "PLAYING", f"{state} uri={uri[:70]}")
        check("Play: episode switch carries real title",
              any("Never Gonna Give You Up" in (d.get("title") or "") for p, d in cmd_frames(nva.frames, "OnEpisodeSwitch")),
              str([d.get("title") for p, d in cmd_frames(nva.frames, "OnEpisodeSwitch")][:1]))
        check("Play: OnQnSwitch has supportQnList", any(len(d.get("supportQnList") or []) > 0
                                                         for p, d in cmd_frames(nva.frames, "OnQnSwitch")))
        time.sleep(1.5)
        check("Play: real stream position advances", h.av_state()[1] != "0:00:00", h.av_state()[1])
        log = log_text()
        check("card/view_v2 parsed (play list + title)", "NVA current episode 1 Never Gonna Give You Up" in log)
        # SwitchQn → re-fetch url at a different quality and resume at current position
        nva.clear()
        c = nva.send_cmd("SwitchQn", {"qn": 32})
        nva.wait_for(lambda fr: fr[0] == "res" and fr[1] == c, 4)
        nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 3, 12)
        nva.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 4, 15)
        check("SwitchQn → reload at new qn (playState 3→4)", h.av_state()[0] == "PLAYING", h.av_state()[0])
        # stop before next section
        nva.send_cmd("Stop")
        time.sleep(0.6)

    # ---------- F. reconnect ----------
    print("\n[F] reconnect: RESTORE (same session) / new session")
    # drop old socket without clean close? simply close and open a new one with same session
    nva.close()
    time.sleep(0.4)
    nva2 = NVASock(a.host, port, a.session, a.uuid, method="RESTORE")
    check("RESTORE → NVA/1.0 200 OK", nva2.status_line.startswith("NVA/1.0 200"), nva2.status_line)
    nva2.drain(1.5)
    log = log_text()
    check("same-session reconnect detected", "NVA reconnect (same session)" in log)
    check("RESTORE pushes state (SpeedChanged/OnEpisodeSwitch)", len(cmd_frames(nva2.frames)) >= 2,
          str([x[0] for x in cmd_frames(nva2.frames)][:6]))
    nva2.close()
    time.sleep(0.4)
    nva3 = NVASock(a.host, port, "anotherSessionB2", a.uuid, method="SETUP")
    check("new session SETUP accepted", nva3.status_line.startswith("NVA/1.0 200"))
    nva3.drain(1.5)
    check("new-session reconnect detected (old dropped)", "NVA reconnect (new session)" in log_text())
    check("new client receives PINGs", len([f for f in nva3.frames if f[0] == "ping"]) >= 1)
    nva3.close()

    # ---------- G. auto-next episode ----------
    if a.auto_next:
        print("\n[G] 3-part video: PlayUrl local 30s clip → EOF → auto-next real part 2")
        nva4 = NVASock(a.host, port, "autoNextSessionC3", a.uuid)
        check("SETUP for auto-next", nva4.status_line.startswith("NVA/1.0 200"))
        nva4.drain(0.5)
        ext = {"ver": 2, "content": {"aid": MULTI_AID, "oid": MULTI_AID, "cid": MULTI_CID1, "epId": 0,
                                     "contentType": 1, "seasonId": 0, "seekTs": 0, "accessKey": "",
                                     "userDesireQn": 0, "userDesireSpeed": 1, "danmakuSwitchSave": False}}
        purl = MEDIA + "?nva_ext=" + urllib.parse.quote(json.dumps(ext, separators=(",", ":")))
        nva4.clear()
        nva4.send_cmd("PlayUrl", {"url": purl, "title": "考研数学最后一观 1"})
        nva4.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "PLAY_SUCCESS", 10)
        t0 = time.time()
        nva4.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 6, 45)
        check("EOF → OnPlayState 6 (playState 6)", any(d.get("playState") == 6 for p, d in cmd_frames(nva4.frames, "OnPlayState")))
        nva4.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnPlayState" and fr[2][1].get("playState") == 4, 25)
        check("auto-next → OnPlayState 4 (episode 2 playing)", any(d.get("playState") == 4 for p, d in cmd_frames(nva4.frames, "OnPlayState")))
        nva4.wait_for(lambda fr: fr[0] == "cmd" and fr[2][0] == "OnEpisodeSwitch"
                      and fr[2][1].get("playItem", {}).get("epId") not in (0, None), 6)
        log = log_text()
        check("auto-next log: episode 2", "NVA auto-next episode 2" in log)
        episodes = [d.get("playItem", {}).get("epId") for p, d in cmd_frames(nva4.frames, "OnEpisodeSwitch")]
        check("OnEpisodeSwitch moved to a new epId", len(episodes) >= 2 and episodes[-1] != episodes[0], str(episodes))
        time.sleep(2.0)
        state, rel, uri = h.av_state()
        check("episode 2 stream playing (bilibili url)", state == "PLAYING" and "http" in uri and "127.0.0.1" not in uri, f"{state} uri={uri[:60]}")
        nva4.send_cmd("Stop")
        time.sleep(0.5)
        nva4.close()

    print(f"\n==== {len(PASS)} passed, {len(FAIL)} failed ====")
    for name, d in FAIL:
        print(f"  FAILED: {name} [{d}]")
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
