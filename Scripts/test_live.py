#!/usr/bin/env python3
"""Test every channel in one or more M3U playlists and report which ones really play.

usage: python3 test_live.py out.json list1.m3u [list2.m3u ...]
For each channel: HTTP GET the playlist (6s), then ffprobe the URL for a video stream.
"""
import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

FFPROBE = "/opt/homebrew/bin/ffprobe"


def parse(path):
    ch = []
    title = None
    for line in open(path, encoding="utf-8", errors="ignore"):
        line = line.strip()
        if not line:
            continue
        if line.startswith("#EXTINF"):
            i = line.rfind(",")
            title = line[i + 1:].strip() if i >= 0 else "unnamed"
        elif line.startswith("#"):
            continue
        elif line.lower().startswith(("http://", "https://")):
            ch.append((title or line[:40], line, path))
            title = None
    return ch


def probe(url):
    """Return (ok, note). ok True only if a video stream is readable."""
    # 1) quick playlist fetch — catches dead hosts/404s fast
    try:
        r = subprocess.run(
            ["curl", "-sL", "-m", "8", "--connect-timeout", "5", "-o", "/dev/null",
             "-w", "%{http_code} %{content_type} %{size_download}", url],
            capture_output=True, text=True, timeout=12)
        code, ctype, size = (r.stdout.strip().split(" ", 2) + ["", ""])[:3]
        if code not in ("200", "206"):
            return False, f"http {code}"
    except Exception as e:
        return False, f"curl err {e}"

    # 2) ffprobe for a video stream (follows HLS / handles segments)
    try:
        r = subprocess.run(
            [FFPROBE, "-v", "error", "-rw_timeout", "7000000", "-select_streams", "v:0",
             "-show_entries", "stream=codec_name,width,height", "-of", "csv=p=0", url],
            capture_output=True, text=True, timeout=15)
        out = r.stdout.strip().splitlines()
        if out and out[0].strip():
            return True, out[0].strip()
        err = (r.stderr or "").strip().splitlines()
        return False, (err[-1][:90] if err else "no video stream")
    except subprocess.TimeoutExpired:
        return False, "ffprobe timeout"
    except Exception as e:
        return False, f"ffprobe err {e}"


def main():
    out_path = sys.argv[1]
    entries = []
    seen = set()
    for p in sys.argv[2:]:
        for t, u, src in parse(p):
            if u in seen:
                continue
            seen.add(u)
            entries.append({"title": t, "url": u, "src": src})

    def work(e):
        ok, note = probe(e["url"])
        return {**e, "ok": ok, "note": note}

    with ThreadPoolExecutor(max_workers=16) as ex:
        results = list(ex.map(work, entries))
    json.dump(results, open(out_path, "w"), ensure_ascii=False, indent=1)
    good = [r for r in results if r["ok"]]
    print(f"tested {len(results)} channels, WORKING {len(good)}")
    for r in good[:60]:
        print(" OK ", r["title"][:44], "|", r["note"], "|", r["url"][:90])


if __name__ == "__main__":
    main()
