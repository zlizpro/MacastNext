#!/usr/bin/env python3
"""Host-side SSDP probe for the MacastSwift spike.

Sends an SSDP M-SEARCH and prints only the responses that carry the spike's UUID
(Macast is usually running too and answers the same M-SEARCH — filter by uuid).

Usage:
    python3 Scripts/msearch_probe.py [--uuid UUID] [--st urn:schemas-upnp-org:device:MediaRenderer:1]
                                     [--timeout 3]
Exit 0 if at least one matching response arrived (and its description.xml fetches with 200).
"""
import argparse
import json
import os
import re
import socket
import sys
import time
import urllib.request

SSDP_ADDR = "239.255.255.250"
SSDP_PORT = 1900
DEFAULT_UUID = "7a4e1b2c-3d5f-4a6b-8c9d-0e1f2a3b4c5d"
SETTINGS_PATH = os.path.expanduser("~/Library/Application Support/MacastSwift/settings.json")


def settings_uuid():
    try:
        with open(SETTINGS_PATH, "r", encoding="utf-8") as f:
            return json.load(f).get("uuid")
    except Exception:
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--uuid", default=None)
    ap.add_argument("--st", default="urn:schemas-upnp-org:device:MediaRenderer:1")
    ap.add_argument("--timeout", type=float, default=3.0)
    ap.add_argument("--no-fetch", action="store_true")
    args = ap.parse_args()
    uuid = args.uuid or settings_uuid() or DEFAULT_UUID

    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
    s.settimeout(0.3)
    msg = (
        "M-SEARCH * HTTP/1.1\r\n"
        "HOST: 239.255.255.250:1900\r\n"
        'MAN: "ssdp:discover"\r\n'
        "MX: 1\r\n"
        f"ST: {args.st}\r\n\r\n"
    ).encode()
    s.sendto(msg, (SSDP_ADDR, SSDP_PORT))

    t0 = time.time()
    hits = []
    others = 0
    while time.time() - t0 < args.timeout:
        try:
            data, addr = s.recvfrom(8192)
        except socket.timeout:
            continue
        text = data.decode("utf-8", "replace")
        if uuid in text:
            hits.append((addr, text))
        else:
            others += 1

    print(f"ST={args.st}")
    print(f"responses: MacastSwift={len(hits)}  others={others}")
    if not hits:
        print(f"NO MATCH — no response carrying uuid {uuid}")
        print("check ~/Library/Logs/MacastSwift.log")
        return 1

    addr, text = hits[0]
    fields = {}
    for line in text.split("\r\n"):
        if ":" in line:
            k, v = line.split(":", 1)
            fields[k.strip().lower()] = v.strip()
    print(f"first response from {addr[0]}:{addr[1]}")
    for k in ("st", "usn", "location", "cache-control", "server", "ext"):
        if k in fields:
            print(f"  {k}: {fields[k]}")

    if args.no_fetch:
        return 0

    loc = fields.get("location")
    if not loc:
        print("response has no LOCATION")
        return 1
    try:
        with urllib.request.urlopen(loc, timeout=3) as r:
            body = r.read().decode("utf-8", "replace")
            print(f"GET {loc} -> {r.status}, {len(body)} bytes, content-type={r.headers.get('Content-Type')}")
            checks = {
                "root": "<root" in body,
                "MediaRenderer": "MediaRenderer:1" in body,
                "UDN": f"uuid:{uuid}" in body,
                "friendlyName": "friendlyName" in body,
                "services": body.count("<service>") >= 3,
            }
            print("description.xml checks:", checks)
            if not all(checks.values()):
                return 1
    except Exception as e:  # noqa: BLE001
        print(f"GET {loc} FAILED: {e}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
