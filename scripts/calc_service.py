#!/usr/bin/env python3
"""Calc service: loopback HTTP wrapper around calc_engine (math venv only).

Binds 127.0.0.1:17806. Requires the studio bearer token and X-Studio-Request.
The engine never uses eval/exec; this service adds transport, auth and bounds.
"""
import http.server
import json
import os
import socketserver
import sys

sys.path.insert(0, "/Users/abhijeetmiskin/AI-Studio/scripts")
import calc_engine

HOST = "127.0.0.1"
PORT = int(os.environ.get("AI_STUDIO_CALC_PORT", "17806"))
TOKEN_FILE = os.environ.get("AI_STUDIO_CALC_TOKEN_FILE", "/Users/abhijeetmiskin/AI-Studio/config/api_token")
ALLOWED_HOSTS = {"127.0.0.1:%d" % PORT, "localhost:%d" % PORT, "[::1]:%d" % PORT}
MAX_BODY = 32768


def token():
    try:
        with open(TOKEN_FILE, "r", encoding="utf-8") as f:
            return f.read().strip()
    except Exception:
        return ""


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "CalcService/1"

    def send_json(self, code, obj):
        body = json.dumps(obj, default=str).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)

    def host_ok(self):
        return (self.headers.get("Host") or "").strip().lower() in ALLOWED_HOSTS

    def authed(self):
        h = self.headers.get("Authorization", "")
        real = token()
        return bool(real) and h.startswith("Bearer ") and h[len("Bearer "):].strip() == real

    def do_GET(self):
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        if self.path == "/healthz":
            return self.send_json(200, {"ok": True, "service": "calc",
                                        "engine": "calc-v1"})
        return self.send_json(404, {"ok": False, "error": "unknown path"})

    def do_POST(self):
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        if not self.authed():
            return self.send_json(401, {"ok": False, "error": "unauthorized"})
        if self.headers.get("X-Studio-Request") != "1":
            return self.send_json(403, {"ok": False, "error": "missing X-Studio-Request"})
        if self.path != "/calc":
            return self.send_json(404, {"ok": False, "error": "unknown path"})
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0 or n > MAX_BODY:
            return self.send_json(400, {"ok": False, "error": "invalid body size"})
        try:
            req = json.loads(self.rfile.read(n))
        except Exception:
            return self.send_json(400, {"ok": False, "error": "invalid json"})
        try:
            result = calc_engine.exec_request(req)
        except calc_engine.CalcError as exc:
            return self.send_json(400, {"ok": False, "error": str(exc)})
        except Exception:
            return self.send_json(500, {"ok": False, "error": "engine failure"})
        return self.send_json(200, result)

    def log_message(self, *args):
        pass


class Server(socketserver.TCPServer):
    allow_reuse_address = True


if __name__ == "__main__":
    with Server((HOST, PORT), Handler) as httpd:
        httpd.serve_forever()
