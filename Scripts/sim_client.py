#!/usr/bin/env python3
"""Simulated DLNA phone (sender) for MacastSwift verification.

Usage:
  python3 Scripts/sim_client.py [--host 127.0.0.1] [--port PORT] [--media URL] [--suite all]

Covers: description.xml + SCPD fetch, SOAP control (AVTransport / RenderingControl /
ConnectionManager), GENA SUBSCRIBE + initial NOTIFY + state-change NOTIFY.
Exit code 0 only if every check passes.
"""
import argparse
import http.client
import http.server
import os
import re
import socket
import sys
import threading
import time
import xml.etree.ElementTree as ET

LOG_PATH = os.path.expanduser("~/Library/Logs/MacastSwift.log")
MEDIA_DEFAULT = "http://127.0.0.1:18080/test.mp4"

PASS, FAIL = [], []


def check(name, cond, detail=""):
    if cond:
        PASS.append(name)
        print(f"  PASS  {name}" + (f"  [{detail}]" if detail else ""))
    else:
        FAIL.append((name, detail))
        print(f"  FAIL  {name}  [{detail}]")
    return cond


def local(tag):
    return tag.split("}")[-1] if "}" in tag else tag


def find_port():
    try:
        with open(LOG_PATH, "r", encoding="utf-8", errors="replace") as f:
            txt = f.read()
        m = re.findall(r"started http=(\d+)", txt)
        if m:
            return int(m[-1])
    except OSError:
        pass
    return None


# ---------------- GENA callback listener ----------------

class EventSink:
    def __init__(self):
        self.events = []  # (service, seq, sid, body)
        self.lock = threading.Lock()
        sink = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_NOTIFY(self):  # noqa: N802
                length = int(self.headers.get("Content-Length", "0") or 0)
                body = self.rfile.read(length).decode("utf-8", "replace")
                path = self.path.strip("/")
                with sink.lock:
                    sink.events.append((path, self.headers.get("SEQ", ""), self.headers.get("SID", ""), body))
                self.send_response(200)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, fmt, *args):  # silence
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.port = self.server.server_address[1]
        t = threading.Thread(target=self.server.serve_forever, daemon=True)
        t.start()

    def for_service(self, service):
        with self.lock:
            return [e for e in self.events if e[0] == service]

    def wait_for(self, service, substr, timeout=5.0):
        t0 = time.time()
        while time.time() - t0 < timeout:
            for e in self.for_service(service):
                if substr in e[3]:
                    return e
            time.sleep(0.1)
        return None


# ---------------- HTTP / SOAP client ----------------

class Client:
    def __init__(self, host, port):
        self.host = host
        self.port = port

    def raw(self, method, path, headers=None, body=None):
        conn = http.client.HTTPConnection(self.host, self.port, timeout=6)
        hdrs = dict(headers or {})
        if body is not None:
            hdrs["Content-Length"] = str(len(body))
        conn.request(method, path, body=body, headers=hdrs)
        resp = conn.getresponse()
        data = resp.read()
        status, rheaders = resp.status, {k.lower(): v for k, v in resp.getheaders()}
        conn.close()
        return status, rheaders, data

    def get(self, path):
        return self.raw("GET", path)

    def soap(self, service, action, params=None):
        ns = f"urn:schemas-upnp-org:service:{service}:1"
        args = "".join(
            f"<{k}>{escape(str(v))}</{k}>" for k, v in (params or {}).items()
        )
        body = (
            '<?xml version="1.0" encoding="utf-8"?>'
            '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
            's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
            f'<s:Body><u:{action} xmlns:u="{ns}">{args}</u:{action}></s:Body></s:Envelope>'
        ).encode("utf-8")
        headers = {
            "Content-Type": 'text/xml; charset="utf-8"',
            "SOAPACTION": f'"{ns}#{action}"',
        }
        status, _, data = self.raw("POST", f"/{service}/action", headers=headers, body=body)
        text = data.decode("utf-8", "replace")
        if status != 200:
            m = re.search(r"<errorCode>(\d+)</errorCode>", text)
            raise RuntimeError(f"SOAP {action} -> HTTP {status} code={m.group(1) if m else '?'} {text[:120]}")
        result = {}
        try:
            root = ET.fromstring(text)
            body = list(root)[0]            # s:Body
            for resp in list(body):         # u:ActionResponse
                for arg in list(resp):
                    result[local(arg.tag)] = arg.text or ""
        except ET.ParseError:
            pass
        return result

    def subscribe(self, service, callback_url):
        headers = {"CALLBACK": f"<{callback_url}>", "NT": "upnp:event", "TIMEOUT": "Second-1800"}
        status, rh, _ = self.raw("SUBSCRIBE", f"/{service}/event", headers=headers)
        return status, rh.get("sid", ""), rh.get("timeout", "")

    def unsubscribe(self, service, sid):
        status, _, _ = self.raw("UNSUBSCRIBE", f"/{service}/event", headers={"SID": sid})
        return status


def escape(s):
    return (s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
            .replace('"', "&quot;"))


def to_seconds(t):
    parts = [int(x) for x in t.split(":")]
    return parts[0] * 3600 + parts[1] * 60 + parts[2]


def didl(title, url):
    return (
        '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
        f'<item id="1" parentID="0" restricted="1"><dc:title>{escape(title)}</dc:title>'
        f'<upnp:class>object.item.videoItem</upnp:class>'
        f'<res protocolInfo="http-get:*:video/mp4:*">{escape(url)}</res></item></DIDL-Lite>'
    )


# ---------------- main suite ----------------

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--media", default=MEDIA_DEFAULT)
    ap.add_argument("--suite", default="all")
    args = ap.parse_args()

    port = args.port or find_port()
    if not port:
        print("cannot determine port (pass --port)")
        return 2
    print(f"MacastSwift at {args.host}:{port}  media={args.media}")

    c = Client(args.host, port)

    # 1. description + SCPD
    print("\n[1] description + SCPD")
    st, _, data = c.get("/description.xml")
    desc = data.decode("utf-8", "replace")
    check("GET /description.xml 200", st == 200, f"status={st}")
    check("description has MediaRenderer:1", "MediaRenderer:1" in desc)
    check("description has friendlyName", "<friendlyName>" in desc)
    for svc in ("AVTransport", "RenderingControl", "ConnectionManager"):
        st, _, d = c.get(f"/dlna/{svc}.xml")
        check(f"GET /dlna/{svc}.xml 200", st == 200 and b"<scpd" in d, f"{len(d)}B")

    # 2. GENA subscribe
    print("\n[2] GENA SUBSCRIBE")
    sink = EventSink()
    sids = {}
    for svc in ("AVTransport", "RenderingControl", "ConnectionManager"):
        st, sid, timeout = c.subscribe(svc, f"http://127.0.0.1:{sink.port}/{svc}")
        sids[svc] = sid
        check(f"SUBSCRIBE {svc} 200 + SID", st == 200 and sid.startswith("uuid:"), f"{sid} {timeout}")
    time.sleep(1.0)
    for svc in sids:
        check(f"initial NOTIFY {svc} (SEQ 0)", sink.wait_for(svc, "", 3.0) is not None,
              f"events={len(sink.for_service(svc))}")
    # renew with SID header
    st, rh, _ = c.raw("SUBSCRIBE", "/AVTransport/event", headers={"SID": sids["AVTransport"], "TIMEOUT": "Second-600"})
    check("SUBSCRIBE renew 200", st == 200 and rh.get("sid") == sids["AVTransport"], f"status={st}")

    # 3. AVTransport control
    print("\n[3] AVTransport: SetAVTransportURI → Play → PositionInfo")
    before = c.soap("AVTransport", "GetTransportInfo")
    check("GetTransportInfo (before)", before.get("CurrentTransportState") in ("NO_MEDIA_PRESENT", "STOPPED"),
          before.get("CurrentTransportState", "?"))

    out = c.soap("AVTransport", "SetAVTransportURI", {
        "InstanceID": "0", "CurrentURI": args.media,
        "CurrentURIMetaData": didl("test.mp4", args.media),
    })
    check("SetAVTransportURI 200", out == {}, str(out))
    time.sleep(1.0)
    ti = c.soap("AVTransport", "GetTransportInfo")
    check("state after SetAVTransportURI ∈ {PLAYING, PAUSED_PLAYBACK}",
          ti.get("CurrentTransportState") in ("PLAYING", "PAUSED_PLAYBACK"), ti.get("CurrentTransportState", "?"))

    c.soap("AVTransport", "Play", {"InstanceID": "0", "Speed": "1"})
    time.sleep(1.5)
    ti = c.soap("AVTransport", "GetTransportInfo")
    check("Play → PLAYING", ti.get("CurrentTransportState") == "PLAYING", ti.get("CurrentTransportState", "?"))

    pi1 = c.soap("AVTransport", "GetPositionInfo", {"InstanceID": "0"})
    time.sleep(2.2)
    pi2 = c.soap("AVTransport", "GetPositionInfo", {"InstanceID": "0"})
    r1, r2 = pi1.get("RelTime", "0:00:00"), pi2.get("RelTime", "0:00:00")
    check("RelTime advancing", to_seconds(r2) > to_seconds(r1), f"{r1} → {r2}")
    check("TrackURI == media", pi2.get("TrackURI") == args.media, pi2.get("TrackURI", ""))
    mi = c.soap("AVTransport", "GetMediaInfo", {"InstanceID": "0"})
    check("GetMediaInfo duration != 00:00:00", mi.get("MediaDuration", "0:00:00") != "0:00:00",
          f"duration={mi.get('MediaDuration')} nrTracks={mi.get('NrTracks')}")

    # 4. RenderingControl
    print("\n[4] RenderingControl: volume / mute")
    c.soap("RenderingControl", "SetVolume", {"InstanceID": "0", "Channel": "Master", "DesiredVolume": "55"})
    v = c.soap("RenderingControl", "GetVolume", {"InstanceID": "0", "Channel": "Master"})
    check("SetVolume 55 → GetVolume 55", v.get("CurrentVolume") == "55", str(v))
    c.soap("RenderingControl", "SetMute", {"InstanceID": "0", "Channel": "Master", "DesiredMute": "1"})
    m = c.soap("RenderingControl", "GetMute", {"InstanceID": "0", "Channel": "Master"})
    check("SetMute 1 → GetMute 1", m.get("CurrentMute") == "1", str(m))
    c.soap("RenderingControl", "SetMute", {"InstanceID": "0", "Channel": "Master", "DesiredMute": "0"})

    # 5. Pause / Seek / Stop
    print("\n[5] Pause → Seek → Stop")
    c.soap("AVTransport", "Pause", {"InstanceID": "0"})
    time.sleep(0.7)
    ti = c.soap("AVTransport", "GetTransportInfo")
    check("Pause → PAUSED_PLAYBACK", ti.get("CurrentTransportState") == "PAUSED_PLAYBACK", ti.get("CurrentTransportState", "?"))
    c.soap("AVTransport", "Play", {"InstanceID": "0", "Speed": "1"})
    time.sleep(0.5)
    c.soap("AVTransport", "Seek", {"InstanceID": "0", "Unit": "REL_TIME", "Target": "00:00:08"})
    time.sleep(1.0)
    pi3 = c.soap("AVTransport", "GetPositionInfo", {"InstanceID": "0"})
    t3 = to_seconds(pi3.get("RelTime", "0:00:00"))
    check("Seek 00:00:08 → RelTime ≥ 8s", 8 <= t3 <= 13, pi3.get("RelTime", "?"))

    # ConnectionManager
    print("\n[6] ConnectionManager")
    proto = c.soap("ConnectionManager", "GetProtocolInfo")
    check("GetProtocolInfo Sink has video/mp4", "video/mp4" in proto.get("Sink", ""), f"{len(proto.get('Sink',''))} chars")
    ids = c.soap("ConnectionManager", "GetCurrentConnectionIDs")
    check("GetCurrentConnectionIDs == 0", ids.get("ConnectionIDs") == "0", str(ids))

    # GENA events
    print("\n[7] GENA events")
    ev_play = sink.wait_for("AVTransport", "PLAYING", 2.0)
    check("NOTIFY AVTransport TransportState=PLAYING", ev_play is not None,
          f"seq={ev_play[1]}" if ev_play else "not seen")
    ev_vol = sink.wait_for("RenderingControl", "55", 2.0)
    check("NOTIFY RenderingControl Volume=55", ev_vol is not None,
          f"seq={ev_vol[1]}" if ev_vol else "not seen")

    c.soap("AVTransport", "Stop", {"InstanceID": "0"})
    time.sleep(0.7)
    ti = c.soap("AVTransport", "GetTransportInfo")
    check("Stop → STOPPED", ti.get("CurrentTransportState") == "STOPPED", ti.get("CurrentTransportState", "?"))
    ev_stop = sink.wait_for("AVTransport", "STOPPED", 2.0)
    check("NOTIFY AVTransport TransportState=STOPPED", ev_stop is not None,
          f"seq={ev_stop[1]}" if ev_stop else "not seen")

    # unsubscribe
    st = c.unsubscribe("AVTransport", sids["AVTransport"])
    check("UNSUBSCRIBE 200", st == 200, f"status={st}")

    print("\n[8] GENA event log (first 12)")
    for e in sink.events[:12]:
        body = e[3].replace("\n", " ")
        snippet = re.sub(r"<[^>]+>", " ", body)
        snippet = re.sub(r"\s+", " ", snippet).strip()[:90]
        print(f"  {e[0]:<18} SEQ={e[1]:<3} {snippet}")

    print(f"\n==== {len(PASS)} passed, {len(FAIL)} failed ====")
    for name, detail in FAIL:
        print(f"  FAILED: {name} [{detail}]")
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
