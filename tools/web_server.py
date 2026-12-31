#!/usr/bin/env python3
"""Plunder Tides local gate server: serve www/ behind an unguessable token path.

Access forms:
  https://host:10000/pt/<SECRET>/          -> canonical link (funnel + tailnet, no cookie needed)
  (tailscale path mounts strip "/pt", so /<SECRET>/... is accepted as well)
  /?token=<SECRET>                         -> legacy alias, sets a 30-day cookie
  anything else without the cookie         -> 403
Binds 127.0.0.1:8098, exposed by `tailscale funnel --https=10000 --set-path=/pt http://127.0.0.1:8098`.
"""
import hashlib
import http.server
import mimetypes
import os
import sys
import time
import urllib.parse

ROOT = os.path.expanduser("~/Documents/plunder-tides/www")
HOST = "127.0.0.1"
PORT = int(os.environ.get("PT_PORT", "8098"))
ENV_FILE = os.path.expanduser("~/.config/plunder-tides/gate.env")
MOVABLE = ("/pt/", "/pt")


def load_secret() -> str:
    sec = os.environ.get("PT_SECRET", "")
    if not sec and os.path.exists(ENV_FILE):
        with open(ENV_FILE) as f:
            for line in f:
                if line.strip().startswith("PT_SECRET="):
                    sec = line.strip().split("=", 1)[1]
    return sec


SECRET = load_secret()
PREFIX = "/pt/%s/" % SECRET
COOKIE = "pt_gate=" + hashlib.sha256(("plunder-tides:" + SECRET).encode()).hexdigest()[:32]

MIME = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".wasm": "application/wasm",
    ".pck": "application/octet-stream",
    ".png": "image/png",
    ".svg": "image/svg+xml",
    ".json": "application/json",
    ".css": "text/css",
}

DENIED = b"<!doctype html><title>Plunder Tides</title><body style=\"background:#0d1a26;color:#e8c98c;font:16px sans-serif;padding:3rem\">Plunder Tides &mdash; token required.<br><br><small>received path: __PATH__</small></body>"
LOG_FILE = os.path.expanduser("~/.local/state/plunder-tides/gate.log")


def log_line(msg: str) -> None:
    try:
        os.makedirs(os.path.dirname(LOG_FILE), exist_ok=True)
        if os.path.exists(LOG_FILE) and os.path.getsize(LOG_FILE) > 2_000_000:
            os.replace(LOG_FILE, LOG_FILE + ".1")
        with open(LOG_FILE, "a") as f:
            f.write("%s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg))
    except Exception:
        pass


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "PlunderTidesGate/1.0"

    def log_message(self, format, *args):
        sys.stdout.write("%s %s\n" % (time.strftime("%H:%M:%S"), format % args))
        sys.stdout.flush()

    def _send(self, code: int, body: bytes, ctype: str = "text/html; charset=utf-8", extra=None):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-cache")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _deny(self, path: str):
        self._send(403, DENIED.replace(b"__PATH__", path.encode()[:200]))

    def handle_one(self):
        if not SECRET:
            self._send(500, b"PT_SECRET missing", "text/plain")
            return
        parsed = urllib.parse.urlparse(self.path)
        path = urllib.parse.unquote(parsed.path)
        qs = urllib.parse.parse_qs(parsed.query)
        cookie_ok = COOKIE in (self.headers.get("Cookie") or "")
        token = (qs.get("token") or [""])[0]
        ua = (self.headers.get("User-Agent") or "")[:90]
        low = path.lower()
        pfx_m = low.startswith(PREFIX.lower())
        bare = "/" + SECRET
        bare_l = bare.lower()
        if token:
            if token.lower() == SECRET.lower():
                log_line("302 token-ok %s ua=%r" % (path, ua))
                self._send(302, b"", "text/plain", {"Location": PREFIX,
                                                    "Set-Cookie": COOKIE + "; Path=/; Max-Age=2592000; SameSite=Lax"})
            else:
                log_line("403 token-bad %s ua=%r" % (path, ua))
                self._deny(path)
            return
        if low == PREFIX[:-1].lower():
            log_line("302 no-slash %s ua=%r" % (path, ua))
            self._send(302, b"", "text/plain", {"Location": PREFIX})
            return
        if low == bare_l:
            # reached via a prefix-stripping mount (tailscale funnel --set-path=/pt): add the slash
            log_line("302 mount-no-slash %s ua=%r" % (path, ua))
            self._send(302, b"", "text/plain", {"Location": PREFIX})
            return
        if pfx_m:
            rel = path[len(PREFIX):]
        elif low.startswith(bare_l + "/"):
            rel = path[len(bare) + 1:]
        elif cookie_ok:
            if path == "/" or path == "/index.html":
                log_line("302 cookie-root ua=%r" % ua)
                self._send(302, b"", "text/plain", {"Location": PREFIX})
                return
            rel = path.lstrip("/")
        else:
            log_line("403 no-token %s cookie=%s ua=%r" % (path, cookie_ok, ua))
            self._deny(path)
            return
        if path in ("/favicon.ico", "/pt/favicon.ico"):
            self._send(204, b"", "image/x-icon")
            return
        if rel == "" or rel.endswith("/"):
            rel += "index.html"
        full = os.path.normpath(os.path.join(ROOT, rel))
        if not full.startswith(os.path.normpath(ROOT) + os.sep):
            log_line("403 traversal %s" % path)
            self._deny(path)
            return
        if not os.path.isfile(full):
            log_line("404 %s" % path)
            self._send(404, b"not found: " + rel.encode(), "text/plain")
            return
        ext = os.path.splitext(full)[1].lower()
        ctype = MIME.get(ext) or mimetypes.guess_type(full)[0] or "application/octet-stream"
        with open(full, "rb") as f:
            body = f.read()
        extra = {"Cache-Control": "no-cache"} if ext == ".html" else {"Cache-Control": "public, max-age=300"}
        if not rel.startswith("index.wasm") and not rel.startswith("index.pck"):
            log_line("200 %s %d bytes" % (path, len(body)))
        self._send(200, body, ctype, extra)

    def do_GET(self):
        self.handle_one()

    def do_HEAD(self):
        self.handle_one()


class Server(http.server.ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    print("Plunder Tides gate on http://%s:%d  prefix=%s  root=%s" % (HOST, PORT, PREFIX, ROOT), flush=True)
    Server((HOST, PORT), Handler).serve_forever()
