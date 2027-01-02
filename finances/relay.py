"""
relay.py — where the sealed copy for the phone view waits (see away.py).

    finances relay                       # http://0.0.0.0:8790, copies in ./relay
    finances relay --port 8790 --dir /var/lib/finances-relay

A relay holds one sealed copy per link and serves the page that opens it. It
cannot read a copy: the key is in the link, after the ``#``, which browsers do
not send. Put it behind HTTPS (a reverse proxy or a tunnel) before a phone
uses it; the page needs a secure address to decrypt anything.

    PUT    /b/<id>   Authorization: Bearer <write>   store or replace the copy
    GET    /b/<id>                                   the copy, to anyone who knows the id
    DELETE /b/<id>   Authorization: Bearer <write>   forget it
    GET    anything else                             the viewer (the dashboard, read-only)

The public one is relay/cloudflare; this is the same thing to run yourself.

The first PUT to an id decides its write token; only that token replaces or
deletes it afterwards. A copy not replaced for 90 days is dropped.
"""

from __future__ import annotations

import argparse
import hashlib
import mimetypes
import os
import re
import secrets
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from finances.away import MAX_BYTES

ID = re.compile(r"/b/([A-Za-z0-9_-]{16,64})")
KEEP_DAYS = 90
WEB_DIST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web_dist")


class Relay(BaseHTTPRequestHandler):
    store = "relay"
    viewer = WEB_DIST
    server_version = "finances-relay"

    def log_message(self, fmt, *args):            # ids are not for logs
        pass

    def _reply(self, code: int, body: bytes = b"", kind: str = "text/plain; charset=utf-8",
               extra: dict | None = None):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _paths(self):
        m = ID.fullmatch(self.path.split("?", 1)[0])
        if not m:
            return None
        base = os.path.join(self.store, m.group(1))
        return base + ".bin", base + ".key"

    def _may_write(self, key_path: str) -> bool:
        token = (self.headers.get("Authorization") or "").removeprefix("Bearer ").strip()
        if len(token) < 16:
            return False
        digest = hashlib.sha256(token.encode()).hexdigest()
        try:
            with open(key_path) as fh:
                return secrets.compare_digest(fh.read().strip(), digest)
        except FileNotFoundError:
            if self.command != "PUT":
                return False
            os.makedirs(self.store, exist_ok=True)
            with open(key_path, "w") as fh:
                fh.write(digest)
            return True

    def do_PUT(self):
        paths = self._paths()
        if not paths:
            return self._reply(404)
        try:
            length = int(self.headers.get("Content-Length", ""))
        except ValueError:
            return self._reply(411)
        if not 28 <= length <= MAX_BYTES:
            return self._reply(413)
        if not self._may_write(paths[1]):
            return self._reply(403)
        body = self.rfile.read(length)
        tmp = paths[0] + ".tmp" + secrets.token_hex(4)
        with open(tmp, "wb") as fh:
            fh.write(body)
        os.replace(tmp, paths[0])
        self._reply(204)

    def do_DELETE(self):
        paths = self._paths()
        if not paths or not os.path.exists(paths[1]):
            return self._reply(404)
        if not self._may_write(paths[1]):
            return self._reply(403)
        for p in paths:
            try:
                os.remove(p)
            except FileNotFoundError:
                pass
        self._reply(204)

    def do_GET(self):
        paths = self._paths()
        if paths:
            try:
                with open(paths[0], "rb") as fh:
                    body = fh.read()
            except FileNotFoundError:
                return self._reply(404)
            return self._reply(200, body, "application/octet-stream",
                               {"Cache-Control": "no-store"})
        if self.path.startswith("/b/") or self.path.startswith("/api/"):
            return self._reply(404)
        # The viewer: a file of the dashboard, or its page for any other path.
        rel = os.path.normpath(self.path.split("?", 1)[0].lstrip("/"))
        full = os.path.join(self.viewer, rel)
        if rel.startswith("..") or not os.path.isfile(full):
            full = os.path.join(self.viewer, "index.html")
        try:
            with open(full, "rb") as fh:
                body = fh.read()
        except FileNotFoundError:
            return self._reply(404, b"the viewer is not built\n")
        if full.endswith("index.html"):
            # Tells the page it is the away view, with no computer behind it.
            body = body.replace(b"</head>", b"<script>window.FINANCES_AWAY=1</script></head>", 1)
        kind = mimetypes.guess_type(full)[0] or "application/octet-stream"
        cache = "public, max-age=31536000, immutable" if "/assets/" in full else "no-cache"
        self._reply(200, body, kind, {"Cache-Control": cache})

    do_HEAD = do_GET


def sweep(store: str, days: int = KEEP_DAYS) -> int:
    """Drop copies nobody has replaced for a long time."""
    gone, cutoff = 0, time.time() - days * 86400
    try:
        names = os.listdir(store)
    except FileNotFoundError:
        return 0
    for name in names:
        if name.endswith(".bin") and os.path.getmtime(os.path.join(store, name)) < cutoff:
            for ext in (".bin", ".key"):
                try:
                    os.remove(os.path.join(store, name[:-4] + ext))
                except FileNotFoundError:
                    pass
            gone += 1
    return gone


def make_server(host: str, port: int, store: str, viewer: str = WEB_DIST) -> ThreadingHTTPServer:
    cls = type("Relay", (Relay,), {"store": store, "viewer": viewer})
    return ThreadingHTTPServer((host, port), cls)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Hold sealed copies for the phone view, away from home.")
    ap.add_argument("--port", type=int, default=8790)
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--dir", default="relay", help="where the sealed copies are kept")
    args = ap.parse_args(argv)
    sweep(args.dir)
    httpd = make_server(args.host, args.port, args.dir)
    print(f"finances relay on http://{args.host}:{args.port}, copies in {os.path.abspath(args.dir)}")
    print("It cannot read them. Put HTTPS in front before a phone uses it.")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
