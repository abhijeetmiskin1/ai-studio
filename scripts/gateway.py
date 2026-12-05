#!/usr/bin/env python3
"""Managed inference gateway (opt-in) — loopback only, port 17807.

OpenAI-compatible POST /v1/chat/completions that participates in scheduling:
bearer auth, memory admission (unless already loaded), an atomic DB-backed
heavy lock, a model lease for the request duration, a visible job row, and
streaming pass-through with release on disconnect.

State lives in SQLite, so the gateway writes no files. LM Studio on :1234 is
untouched; this is an alternative path, not a replacement.
"""
import base64
import hashlib
import hmac
import http.client
import http.server
import json
import os
import secrets
import socketserver
import sqlite3
import sys
import time
from datetime import datetime, timezone

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_DEFAULT_STUDIO = os.path.dirname(_SCRIPT_DIR)
STUDIO = os.environ.get("AI_STUDIO_ROOT", _DEFAULT_STUDIO)
if _SCRIPT_DIR not in sys.path:
    sys.path.insert(0, _SCRIPT_DIR)
from model_estimation import estimate_model

HOST = "127.0.0.1"
PORT = int(os.environ.get("AI_STUDIO_GATEWAY_PORT", "17807"))
DB = STUDIO + "/registry/studio.db"
TOKEN_FILE = STUDIO + "/config/api_token"
MEMJSON = STUDIO + "/logs/memory.json"
ALLOWED_HOSTS = {"127.0.0.1:%d" % PORT, "localhost:%d" % PORT, "[::1]:%d" % PORT}
MAX_BODY = 262144
UPSTREAM_IDLE_TIMEOUT = 300
MARGIN_MB = 512
LOCK_STALE_S = 7200


def utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def token():
    try:
        with open(TOKEN_FILE, "r", encoding="utf-8") as f:
            return f.read().strip()
    except Exception:
        return ""


def mem():
    try:
        with open(MEMJSON, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


def db():
    c = sqlite3.connect(DB, timeout=15)
    c.row_factory = sqlite3.Row
    c.execute("PRAGMA busy_timeout=15000")
    return c


def init_db():
    c = db()
    c.execute("CREATE TABLE IF NOT EXISTS gw_lock (id INTEGER PRIMARY KEY CHECK (id=1), gid TEXT, pid INTEGER, at INTEGER)")
    c.execute("CREATE TABLE IF NOT EXISTS gw_output (job_id TEXT PRIMARY KEY, body BLOB, at TEXT)")
    c.commit()
    c.close()


def loaded_models():
    try:
        conn = http.client.HTTPConnection(HOST, 1234, timeout=5)
        conn.request("GET", "/api/v0/models")
        body = conn.getresponse().read()
        conn.close()
        return {m["id"]: m.get("state") for m in json.loads(body).get("data", [])}
    except Exception:
        return {}


def _pid_alive(pid):
    try:
        if int(pid) <= 0:
            return False
        import os
        os.kill(int(pid), 0)
        return True
    except Exception:
        return False


def lock_acquire(gid, timeout=5.0):
    end = time.time() + timeout
    while time.time() < end:
        c = db()
        try:
            c.execute("INSERT INTO gw_lock(id,gid,pid,at) VALUES(1,?,?,?)",
                      (gid, os.getpid(), int(time.time())))
            c.commit()
            return True
        except sqlite3.IntegrityError:
            row = c.execute("SELECT gid,pid,at FROM gw_lock WHERE id=1").fetchone()
            # Reclaim only a provably dead owner, and only the exact row observed.
            if row and not _pid_alive(row["pid"]):
                c.execute("DELETE FROM gw_lock WHERE id=1 AND gid=? AND pid=? AND at=?",
                          (row["gid"], row["pid"], row["at"]))
                c.commit()
                continue
            c.rollback()
            time.sleep(0.5)
        finally:
            c.close()
    return False


def lock_release(gid):
    try:
        c = db()
        c.execute("DELETE FROM gw_lock WHERE id=1 AND gid=?", (gid,))
        c.commit()
        c.close()
    except Exception:
        pass


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "StudioGateway/1"
    protocol_version = "HTTP/1.1"

    def send_json(self, code, obj, extra=None):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def host_ok(self):
        return (self.headers.get("Host") or "").strip().lower() in ALLOWED_HOSTS

    def identity(self):
        """Return (ok, client_name, scopes, is_master) for the presented bearer token."""
        header = self.headers.get("Authorization", "")
        if not header.startswith("Bearer "):
            return False, None, set(), False
        supplied = header[len("Bearer "):].strip()
        master = token()
        if master and hmac.compare_digest(supplied, master):
            return True, self.headers.get("X-Studio-Client", "local"), {"*"}, True
        digest = hashlib.sha256(supplied.encode()).hexdigest()
        c = db()
        row = c.execute(
            "SELECT name, scopes FROM api_clients WHERE token_sha256=? AND revoked=0", (digest,)).fetchone()
        if row:
            c.execute("UPDATE api_clients SET last_used_at=? WHERE token_sha256=?",
                      (utc(), digest))
            c.commit()
        c.close()
        if not row:
            return False, None, set(), False
        scopes = {s.strip() for s in (row["scopes"] or "status:read").split(",") if s.strip()}
        return True, row["name"], scopes, False

    def authed(self, required_scope=None):
        ok, name, scopes, _ = self.identity()
        self.client_name = name
        self.client_scopes = scopes
        if not ok:
            self.send_json(401, {"ok": False, "error": "unauthorized"})
            return False
        if required_scope and "*" not in scopes and required_scope not in scopes:
            self.send_json(403, {"ok": False, "error": "missing scope: " + required_scope,
                                 "required_scope": required_scope})
            return False
        return True

    def do_GET(self):
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        if self.path == "/healthz":
            return self.send_json(200, {"ok": True, "service": "gateway",
                                        "upstream": "127.0.0.1:1234"})
        if self.path == "/v1/models":
            if not self.authed("status:read"):
                return
            try:
                conn = http.client.HTTPConnection(HOST, 1234, timeout=10)
                conn.request("GET", "/v1/models")
                body = conn.getresponse().read()
                conn.close()
                return self.send_json(200, json.loads(body))
            except Exception:
                return self.send_json(503, {"ok": False, "error": "upstream unavailable"})
        return self.send_json(404, {"ok": False, "error": "unknown path"})

    def do_POST(self):
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        if self.path != "/v1/chat/completions":
            return self.send_json(404, {"ok": False, "error": "unknown path"})
        if not self.authed("chat:execute"):
            return
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except (TypeError, ValueError):
            return self.send_json(400, {"ok": False, "error": "invalid content-length"})
        if n <= 0 or n > MAX_BODY:
            return self.send_json(400, {"ok": False, "error": "invalid body size"})
        try:
            req = json.loads(self.rfile.read(n))
        except Exception:
            return self.send_json(400, {"ok": False, "error": "invalid json"})
        model = str(req.get("model") or "")
        if (not model) or (".." in model) or (not all(ch.isalnum() or ch in "._/-" for ch in model)):
            return self.send_json(400, {"ok": False, "error": "bad model id"})

        loaded = loaded_models()
        m = mem()
        est_mb = estimate_model(model, 8192, 1)["estimate_mb"]
        if loaded.get(model) != "loaded":
            admission = int(m.get("admission_mb", 0) or 0)
            if int(m.get("free_pct", 0) or 0) < 10:
                return self.send_json(503, {"ok": False,
                                            "error": "memory pressure; free memory and retry"},
                                      {"Retry-After": "15"})
            try:
                mode = json.load(open(STUDIO + "/config/studio.json", encoding="utf-8")).get("mode", "balanced")
            except Exception:
                mode = "balanced"
            target = {"eco": 5120, "balanced": 10240, "power": 16384, "creative": 10240}.get(mode, 10240)
            if mode != "power" and est_mb > target:
                return self.send_json(
                    503, {"ok": False,
                          "error": "admission refused: estimate %dMB exceeds %s target %dMB" % (est_mb, mode, target)},
                    {"Retry-After": "15"})
            if admission < est_mb + MARGIN_MB:
                return self.send_json(
                    503, {"ok": False,
                          "error": "admission refused: needs %dMB, have %dMB" % (est_mb + MARGIN_MB, admission)},
                    {"Retry-After": "15"})

        gid = "gw" + secrets.token_hex(5)
        if not lock_acquire(gid):
            return self.send_json(429, {"ok": False, "error": "a heavy workload is running"},
                                  {"Retry-After": "10"})

        c = None
        try:
            c = db()
            t = utc()
            lease = secrets.token_hex(6)
            c.execute(
                "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner,payload_b64,est_memory_mb,client) VALUES(?,?,?,?,?,?,?,?,?,?)",
                (gid, t, t, "chat_gateway", "RUNNING", model, "studio",
                 base64.b64encode(b"{}").decode(), est_mb, getattr(self, "client_name", None)))
            c.execute("INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
                      (gid, t, "gateway", "managed request"))
            c.execute(
                "INSERT INTO model_leases(id,model,job_id,owner,acquired_at,renewed_at,expires_at,state) VALUES(?,?,?,?,?,?,?,?)",
                (lease, model, gid, "studio", t, t,
                 datetime.fromtimestamp(time.time() + 900, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                 "active"))
            c.commit()
            c.close()
        except Exception:
            try:
                if c is not None:
                    c.close()
            except Exception:
                pass
            lock_release(gid)
            return self.send_json(503, {"ok": False, "error": "could not register gateway job"})

        upstream = None
        collected = []
        state = "FAILED"
        err = ""
        t0 = time.time()
        ttft = None
        if req.get("stream"):
            opts = req.get("stream_options") or {}
            opts["include_usage"] = True
            req["stream_options"] = opts
        try:
            upstream = http.client.HTTPConnection(HOST, 1234, timeout=UPSTREAM_IDLE_TIMEOUT)
            upstream.request("POST", "/v1/chat/completions", body=json.dumps(req),
                             headers={"Content-Type": "application/json",
                                      "Accept": "text/event-stream" if req.get("stream") else "application/json"})
            resp = upstream.getresponse()
            if resp.status != 200:
                detail = resp.read()[:200].decode("utf-8", "replace")
                err = ("upstream HTTP %d: %s" % (resp.status, detail))[:300]
                return self.send_json(502, {"ok": False,
                                            "error": "upstream %d" % resp.status,
                                            "detail": detail})
            if req.get("stream"):
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Cache-Control", "no-cache")
                self.send_header("Connection", "close")
                self.end_headers()
                self.close_connection = True
                while True:
                    chunk = resp.readline()
                    if not chunk:
                        break
                    collected.append(chunk)
                    if ttft is None and b'"content":"' in chunk and b'"content":""' not in chunk:
                        ttft = time.time() - t0
                    self.wfile.write(chunk)
                    self.wfile.flush()
            else:
                body = resp.read()
                collected.append(body)
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            state = "COMPLETED"
        except (BrokenPipeError, ConnectionResetError):
            state = "CANCELLED"
        except Exception as exc:
            state = "FAILED"
            err = (str(exc) or exc.__class__.__name__)[:300]
        finally:
            try:
                if upstream:
                    upstream.close()
            except Exception:
                pass
            body = b"".join(collected)[: 8 * 1024 * 1024]
            c = db()
            c.execute("INSERT INTO gw_output(job_id,body,at) VALUES(?,?,?) ON CONFLICT(job_id) DO UPDATE SET body=excluded.body, at=excluded.at",
                      (gid, body, utc()))
            c.execute("UPDATE jobs SET state=?, output_path=?, error=?, updated_at=? WHERE id=?",
                      (state, "db:gw_output/" + gid, err if state == "FAILED" else "", utc(), gid))
            c.execute("UPDATE model_leases SET state='released' WHERE id=?", (lease,))
            c.execute("INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
                      (gid, utc(), state.lower(), "gateway request"))
            # Usage ledger: one idempotent event per gateway request.
            # Non-stream replies are a single (possibly pretty-printed) JSON
            # document, so parse the whole body; only streams are SSE lines.
            usage = None
            body_all = b"".join(collected)
            if not req.get("stream"):
                try:
                    obj = json.loads(body_all)
                    if isinstance(obj, dict) and isinstance(obj.get("usage"), dict):
                        usage = obj["usage"]
                except Exception:
                    usage = None
            else:
                for raw in collected:
                    for line in raw.splitlines():
                        payload = line[6:] if line.startswith(b"data: ") else line
                        try:
                            obj = json.loads(payload)
                        except Exception:
                            continue
                        if isinstance(obj, dict) and isinstance(obj.get("usage"), dict):
                            usage = obj["usage"]
            in_tok = out_tok = reas = None
            if usage:
                in_tok = usage.get("prompt_tokens")
                completion = usage.get("completion_tokens")
                details = usage.get("completion_tokens_details") or {}
                reas = details.get("reasoning_tokens")
                if isinstance(completion, int):
                    out_tok = completion - (reas if isinstance(reas, int) else 0)
            duration = max(time.time() - t0, 0.001)
            tps = None
            if isinstance(out_tok, int) and out_tok > 0:
                tps = round(out_tok / duration, 2)
            total_tokens = (in_tok + completion) if usage and isinstance(in_tok, int) and isinstance(completion, int) else None
            errcat = None if state == "COMPLETED" else ("cancelled" if state == "CANCELLED" else "runtime")
            runtime_name = "mlx" if "mlx" in model.lower() else "llama.cpp"
            c.execute(
                "INSERT OR IGNORE INTO usage_events(id,job_id,started_at,completed_at,model,instance,runtime,capability,client,source,status,input_tokens,output_tokens,reasoning_tokens,cached_tokens,total_tokens,ttft_ms,queue_ms,load_ms,infer_ms,e2e_ms,tps,prompt_tps,est_mem_mb,peak_mem_mb,error_category,cancelled,measurement,meta_json) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                ("u-" + gid, gid, t, utc(), model, model, runtime_name, "chat_gateway",
                 getattr(self, "client_name", None), "gateway", state, in_tok, out_tok, reas,
                 None, total_tokens,
                 int(ttft * 1000) if ttft is not None else None, 0, None,
                 int(duration * 1000), int(duration * 1000), tps, None, est_mb, None,
                 errcat, 1 if state == "CANCELLED" else 0,
                 "exact" if usage else "partial", "{}"))
            try:
                c.commit()
            finally:
                c.close()
                lock_release(gid)

    def log_message(self, *args):
        pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    init_db()
    with Server((HOST, PORT), Handler) as httpd:
        httpd.serve_forever()
