#!/usr/bin/env python3
"""AI-Studio dashboard: read-only status page on 127.0.0.1:17800.

The server never executes commands. It renders `logs/status.json` (written by
the `ai-studio` CLI refresher) plus the transaction log. Binds loopback only.
"""
import datetime
import html
import http.server
import json
import os
import socketserver

HOST = "127.0.0.1"
PORT = int(os.environ.get("AI_STUDIO_DASHBOARD_PORT", "17800"))
STUDIO = os.environ.get("AI_STUDIO_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
STATUS = os.path.join(STUDIO, "logs", "status.json")
TRANSACTIONS = os.path.join(STUDIO, "logs", "transaction.log")


def load_status():
    try:
        with open(STATUS, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {"note": "status.json not yet written by ai-studio"}


def recent_log(n=10):
    try:
        with open(TRANSACTIONS, "r", encoding="utf-8", errors="replace") as f:
            return "".join(f.readlines()[-n:])
    except Exception:
        return "no log yet"


def render():
    st = load_status()
    rows = []
    for key in ("collected_at", "mode", "memory_free", "swap_used",
                "disk_free", "lmstudio_server", "loaded_models", "model_count"):
        if key in st:
            rows.append((key, st[key]))
    for key, value in st.get("extra", {}).items():
        rows.append((key, value))
    table = "".join(
        "<tr><th>%s</th><td>%s</td></tr>"
        % (html.escape(str(k)), html.escape(str(v)))
        for k, v in rows
    )
    loaded = st.get("loaded_models_text", "")
    return """<!doctype html><html><head><meta charset="utf-8">
<title>AI Studio</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
body{font:15px/1.5 -apple-system,BlinkMacSystemFont,system-ui,sans-serif;margin:0;background:#0f1115;color:#e6e8ee}
.wrap{max-width:900px;margin:0 auto;padding:32px 20px}
h1{font-size:20px;margin:0 0 20px;letter-spacing:.3px}
h2{font-size:13px;text-transform:uppercase;letter-spacing:.08em;color:#8b93a7;margin:26px 0 8px}
table{border-collapse:collapse;width:100%%;background:#171a21;border-radius:10px;overflow:hidden}
th,td{text-align:left;padding:10px 14px;border-bottom:1px solid #232733;font-weight:400}
th{color:#8b93a7;width:40%%}
pre{background:#171a21;padding:14px;border-radius:10px;overflow:auto;font-size:12.5px;color:#c9d1e0}
.badge{display:inline-block;padding:2px 8px;border-radius:999px;background:#1d2b1f;color:#8fe0a0;font-size:12px}
.note{color:#8b93a7;font-size:12.5px;margin-top:22px}
</style></head><body><div class="wrap">
<h1>Local AI Studio <span class="badge">loopback</span></h1>
<table>%s</table>
<h2>Loaded models</h2><pre>%s</pre>
<h2>Recent transactions</h2><pre>%s</pre>
<p class="note">Read-only status, refreshed by the ai-studio CLI. No inference is started here.</p>
</div></body></html>""" % (table, html.escape(loaded), html.escape(recent_log()))


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            st = load_status()
            body = json.dumps({"ok": True, "mode": st.get("mode"),
                               "server": st.get("lmstudio_server")}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        body = render().encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True


if __name__ == "__main__":
    with Server((HOST, PORT), Handler) as httpd:
        httpd.serve_forever()
