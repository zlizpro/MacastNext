#!/usr/bin/env python3
"""Minimal HTTP media server with Range (206) support — for mpv playback tests.

python -m http.server does not support Range requests in Python 3.9, which makes
mpv treat an MP4 as a linear stream and fail ("Cannot seek backward in linear streams").

Usage:
  python3 Scripts/media_server.py --port 18080 --file build/test.mp4
"""
import argparse
import http.server
import os
import re


def make_handler(file_path, content_type, log_headers=False):
    size = os.path.getsize(file_path)

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        chunk = 64 * 1024

        def do_HEAD(self):  # noqa: N802
            self._serve(head=True)

        def do_GET(self):  # noqa: N802
            self._serve(head=False)

        def _serve(self, head):
            start, end, status = 0, size - 1, 200
            rng = self.headers.get("Range")
            if rng:
                m = re.match(r"bytes=(\d*)-(\d*)$", rng.strip())
                if m and (m.group(1) or m.group(2)):
                    if m.group(1):
                        start = int(m.group(1))
                        end = int(m.group(2)) if m.group(2) else size - 1
                    else:
                        start = max(0, size - int(m.group(2)))
                        end = size - 1
                    if start > end or start >= size:
                        self.send_response(416)
                        self.send_header("Content-Range", f"bytes */{size}")
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                        return
                    status = 206
            if log_headers:
                print(f"REQ {self.command} {self.path[:90]} UA={self.headers.get('User-Agent')!r} "
                      f"X-Test={self.headers.get('X-Test')!r} Referer={self.headers.get('Referer')!r}", flush=True)
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(end - start + 1))
            if status == 206:
                self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            self.end_headers()
            if head:
                return
            try:
                with open(file_path, "rb") as f:
                    f.seek(start)
                    remaining = end - start + 1
                    while remaining > 0:
                        buf = f.read(min(self.chunk, remaining))
                        if not buf:
                            break
                        self.wfile.write(buf)
                        remaining -= len(buf)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def log_message(self, fmt, *args):
            pass

    return Handler


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=18080)
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--file", default="build/test.mp4")
    ap.add_argument("--content-type", default="video/mp4")
    ap.add_argument("--log-headers", action="store_true")
    args = ap.parse_args()
    if not os.path.isfile(args.file):
        raise SystemExit(f"file not found: {args.file}")
    srv = http.server.ThreadingHTTPServer((args.bind, args.port), make_handler(args.file, args.content_type, args.log_headers))
    print(f"serving {args.file} ({os.path.getsize(args.file)} bytes) at http://{args.bind}:{args.port}/test.mp4")
    srv.serve_forever()


if __name__ == "__main__":
    main()
