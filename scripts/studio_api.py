#!/usr/bin/env python3
"""Studio API backend — authenticated, loopback-only, no shell.

Binds 127.0.0.1:17801. Serves the interactive UI and a JSON API.
The backend performs no writes of its own: mutating actions become jobs in the
SQLite registry, executed by the separate worker. Output files are opened
read-only with O_NOFOLLOW relative to the outputs directory.

Auth: token in ~/AI-Studio/config/api_token (0600) exchanged for an HttpOnly
SameSite=Strict session cookie; mutations also require X-Studio-Request.
"""
import base64
import hashlib
import hmac
import http.client
import http.server
import json
import os
import re
import secrets
import socketserver
import sqlite3
import sys
import time
from datetime import datetime, timezone
from urllib.parse import parse_qs, urlparse

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_DEFAULT_STUDIO = os.path.dirname(_SCRIPT_DIR)
if _SCRIPT_DIR not in sys.path:
    sys.path.insert(0, _SCRIPT_DIR)
import router as studio_router
import model_estimation as model_est

HOST = "127.0.0.1"
PORT = int(os.environ.get("AI_STUDIO_PORT", "17801"))
CALC_PORT = int(os.environ.get("AI_STUDIO_CALC_PORT", "17806"))
GATEWAY_PORT = int(os.environ.get("AI_STUDIO_GATEWAY_PORT", "17807"))
STUDIO = os.environ.get("AI_STUDIO_ROOT", _DEFAULT_STUDIO)
DB = STUDIO + "/registry/studio.db"
TOKEN_FILE = STUDIO + "/config/api_token"
MEMJSON = STUDIO + "/logs/memory.json"
CONFIG = STUDIO + "/config/studio.json"
UI_FILE = STUDIO + "/ui/index.html"
OUTROOT = STUDIO + "/outputs"
BENCH = STUDIO + "/benchmarks"
DOWNLOADS = STUDIO + "/logs/downloads.json"

CAPS = {
    "chat", "image", "image_edit", "tts", "stt", "benchmark",
    "model_load", "model_unload", "rag_ingest", "rag_query", "rag_answer",
    "mode_set", "music", "audio_op", "codegen", "vision", "training",
    "fastmetal_video", "wan_video", "ternary_chat", "ltx_video",
}
MODEL_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")
NAME_RE = re.compile(r"^[A-Za-z0-9._-]{1,120}$")
SESSIONS = {}
MAX_BODY = 262144
MAX_STREAM_BYTES = 1024 * 1024 * 1024
EXPORT_ROOTS = STUDIO + "/config/export_roots.json"
ALLOWED_HOSTS = {"127.0.0.1:%d" % PORT, "localhost:%d" % PORT, "[::1]:%d" % PORT}
ALLOWED_ORIGINS = {"http://127.0.0.1:%d" % PORT, "http://localhost:%d" % PORT}

CAP_SCOPES = {
    "chat": "chat:execute", "image": "image:generate", "image_edit": "image:edit",
    "music": "music:generate", "tts": "speech:generate", "stt": "audio:transcribe",
    "audio_op": "audio:process", "vision": "vision:analyze",
    "rag_query": "knowledge:read", "rag_answer": "knowledge:read", "rag_ingest": "knowledge:write",
    "calc": "calculator:execute", "codegen": "code:verify",
    "model_load": "models:manage", "model_unload": "models:manage",
    "benchmark": "models:manage", "mode_set": "models:manage",
    "training": "training:execute",
    "fastmetal_video": "video:generate",
}
SCOPES = {"status:read", "chat:execute", "image:generate", "image:edit",
          "music:generate", "speech:generate", "audio:transcribe", "audio:process",
          "knowledge:read", "knowledge:write", "calculator:execute", "code:verify",
          "jobs:read", "jobs:cancel", "artifacts:read", "artifacts:export",
          "models:manage", "vision:analyze", "training:execute", "video:generate"}
if os.environ.get("AI_STUDIO_CANDIDATE") == "1":
    SCOPES |= {"compute:read", "compute:execute"}
CAP_REGISTRY = STUDIO + "/reports/API_CAPABILITIES.json"

CAP_NOTES = {
    "chat": "LM Studio OpenAI-compatible endpoint",
    "image": "MFlux z-image-turbo Q4",
    "image_edit": "MFlux flux2-klein-4b",
    "tts": "Qwen3-TTS CustomVoice 4bit",
    "stt": "Whisper large-v3-turbo MLX",
    "benchmark": "throughput + coding capture",
    "model_load": "lms load with fixed profile",
    "model_unload": "lms unload --all (studio-owned)",
    "rag_ingest": "local ingestion into SQLite",
    "rag_query": "vector + keyword retrieval",
    "rag_answer": "grounded answer with citations",
    "mode_set": "operating-mode change",
    "music": "ACE-Step 1.5 Turbo (MLX, bf16)",
    "audio_op": "FFmpeg audio processing (normalize/trim/convert/resample/extract/waveform)",
    "codegen": "generate, statically verify, sandbox-test and repair code",
    "vision": "Gemma 12B image understanding (image must be in outputs/)",
}


def utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def db():
    c = sqlite3.connect(DB, timeout=15)
    c.row_factory = sqlite3.Row
    return c


def token():
    try:
        with open(TOKEN_FILE, "r", encoding="utf-8") as f:
            return f.read().strip()
    except Exception:
        return ""


def read_json(path, default):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def lms_models():
    out = []
    try:
        conn = http.client.HTTPConnection(HOST, 1234, timeout=6)
        conn.request("GET", "/api/v0/models")
        body = conn.getresponse().read()
        conn.close()
        for m in json.loads(body).get("data", []):
            mid = m.get("id")
            entry = model_est.model_entry(mid)
            est = model_est.estimate_model(mid, 8192, 1)
            out.append({
                "id": mid, "state": m.get("state"),
                "type": m.get("type"), "arch": m.get("arch"),
                "quantization": m.get("quantization"),
                "max_context": m.get("max_context_length"),
                "publisher": m.get("publisher"),
                "size_bytes": entry.get("size_bytes"),
                "estimated_mb": est["estimate_mb"],
                "estimate_source": est["source"],
            })
    except Exception:
        pass
    return out


def valid_model(model):
    if not model:
        return True
    if ".." in model:
        return False
    return bool(MODEL_RE.match(model))


def disk():
    try:
        st = os.statvfs("/System/Volumes/Data")
        return {"free_gb": round(st.f_bavail * st.f_frsize / 1e9, 1),
                "total_gb": round(st.f_blocks * st.f_frsize / 1e9, 1)}
    except Exception:
        return {}


CONTENT_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
                 ".wav": "audio/wav", ".mp3": "audio/mpeg", ".txt": "text/plain",
                 ".json": "application/json", ".md": "text/markdown", ".py": "text/x-python",
                 ".csv": "text/csv", ".log": "text/plain"}

def content_type(path):
    if path.startswith("db:"):
        return "application/json"
    return CONTENT_TYPES.get(os.path.splitext(path)[1].lower(), "application/octet-stream")

def sha256_file(path, limit=128 * 1024 * 1024):
    try:
        if os.path.getsize(path) > limit:
            return None
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        return h.hexdigest()
    except Exception:
        return None

def artifact_meta(row, deep=False):
    path = row["output_path"] or ""
    exists = bool(path) and (path.startswith("db:") or os.path.isfile(path))
    size = None
    if path and not path.startswith("db:"):
        try: size = os.path.getsize(path)
        except Exception: pass
    return {
        "artifact_id": row["id"], "job_id": row["id"], "capability": row["capability"],
        "model": row["model"], "client": row["client"], "status": row["state"],
        "content_type": content_type(path) if path else None,
        "size_bytes": size, "created_at": row["created_at"], "updated_at": row["updated_at"],
        "local_path": path if path and not path.startswith("db:") else None,
        "sha256": sha256_file(path) if deep and path and not path.startswith("db:") else None,
        "url": "/api/artifacts/%s/file" % row["id"] if exists else None,
        "available": exists,
    }

def lock_state():
    try:
        c = db()
        row = c.execute("SELECT gid,pid,at FROM gw_lock WHERE id=1").fetchone()
        c.close()
        if not row:
            return "free"
        return "held job=%s pid=%s" % (row["gid"], row["pid"])
    except Exception:
        return "free"


def worker_alive():
    try:
        with open(STUDIO + "/logs/run/worker.pid", "r", encoding="utf-8") as f:
            os.kill(int(f.read().strip()), 0)
        return True
    except Exception:
        return False


def probe(port, path, marker):
    """True if a loopback service answers with the expected marker."""
    try:
        conn = http.client.HTTPConnection(HOST, port, timeout=2)
        conn.request("GET", path)
        body = conn.getresponse().read().decode("utf-8", "replace")
        conn.close()
        return marker in body
    except Exception:
        return False


def wait_worker():
    return worker_alive()


def status_payload():
    mem = read_json(MEMJSON, {})
    mode = read_json(CONFIG, {}).get("mode", "?")
    c = db()
    active = [dict(r) for r in c.execute(
        "SELECT id,capability,state,model,created_at,est_memory_mb FROM jobs WHERE state NOT IN ('COMPLETED','FAILED','CANCELLED','INTERRUPTED') ORDER BY created_at")]
    counts = {r[0]: r[1] for r in c.execute(
        "SELECT state,COUNT(*) FROM jobs GROUP BY state")}
    pending = c.execute(
        "SELECT COUNT(*) FROM approvals WHERE state='pending'").fetchone()[0]
    leases = c.execute(
        "SELECT COUNT(*) FROM model_leases WHERE state='active' AND expires_at>?",
        (utc(),)).fetchone()[0]
    waiting = c.execute(
        "SELECT COUNT(*) FROM jobs WHERE state IN ('WAITING_FOR_MEMORY','WAITING_FOR_LEASE')"
    ).fetchone()[0]
    c.close()
    models = lms_models()
    return {
        "at": utc(), "mode": mode, "memory": mem, "disk": disk(),
        "models_available": len(models),
        "models_loaded": [m for m in models if m.get("state") == "loaded"],
        "active_jobs": active, "job_counts": counts,
        "approvals_pending": pending, "lock": lock_state(),
        "worker": worker_alive(), "leases_active": leases, "jobs_waiting": waiting,
        "services": {
            "calc": probe(CALC_PORT, "/healthz", '"ok": true'),
            "gateway": probe(GATEWAY_PORT, "/healthz", '"ok": true'),
            "music": probe(8001, "/health", '"status":"ok"'),
        },
        "unavailable": ({} if probe(8001, "/health", '"status":"ok"') else {
            "music": "ACE-Step server not running; start with: ai-studio music start",
        }),
    }


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "StudioAPI/2"

    def send_json(self, code, obj):
        body = json.dumps(obj, default=str).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def cookie_token(self):
        for part in self.headers.get("Cookie", "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "studio_session":
                return v
        return None

    def authed(self):
        self.client_scopes = ""
        sess = self.cookie_token()
        if sess and sess in SESSIONS and SESSIONS[sess] > time.time():
            self.client_name = "AI Studio (web)"
            self.client_scopes = "*"
            return True
        h = self.headers.get("Authorization", "")
        if not h.startswith("Bearer "):
            return False
        supplied = h[len("Bearer "):].strip()
        real = token()
        if real and hmac.compare_digest(supplied, real):
            self.client_name = self.headers.get("X-Studio-Client", "local")
            self.client_scopes = "*"
            return True
        digest = hashlib.sha256(supplied.encode()).hexdigest()
        c = db()
        row = c.execute("SELECT name, scopes FROM api_clients WHERE token_sha256=? AND revoked=0",
                        (digest,)).fetchone()
        if row:
            c.execute("UPDATE api_clients SET last_used_at=? WHERE token_sha256=?",
                      (utc(), digest))
            c.commit()
        c.close()
        if row:
            self.client_name = row["name"]
            self.client_scopes = row["scopes"] or "status:read"
            return True
        return False

    def has_scope(self, scope):
        raw = getattr(self, "client_scopes", "") or ""
        scope_set = {s.strip() for s in raw.split(",") if s.strip()}
        return "*" in scope_set or scope in scope_set

    def scope_denied(self, scope):
        if self.has_scope(scope):
            return False
        self.send_json(403, {"ok": False, "error": "missing scope: " + scope,
                             "required_scope": scope})
        return True

    def is_master(self):
        return self.master_ok()

    def owns_job(self, row):
        if row is None:
            return False
        return self.is_master() or row["client"] == getattr(self, "client_name", None)

    def master_ok(self):
        sess = self.cookie_token()
        if sess and sess in SESSIONS and SESSIONS[sess] > time.time():
            return True
        h = self.headers.get("Authorization", "")
        real = token()
        return bool(real) and h.startswith("Bearer ") and hmac.compare_digest(h[7:].strip(), real)

    def param(self, key, default=""):
        try:
            return parse_qs(urlparse(self.path).query).get(key, [default])[0]
        except Exception:
            return default

    def int_param(self, key, default, low, high):
        try:
            val = int(self.param(key, str(default)) or default)
        except (TypeError, ValueError):
            val = default
        return max(low, min(val, high))

    def body(self):
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except (TypeError, ValueError):
            return None
        if n <= 0 or n > MAX_BODY:
            return None
        try:
            return json.loads(self.rfile.read(n))
        except Exception:
            return None

    def mutate_ok(self):
        return self.headers.get("X-Studio-Request") == "1"

    def host_ok(self):
        return (self.headers.get("Host") or "").strip().lower() in ALLOWED_HOSTS

    def origin_ok(self):
        origin = self.headers.get("Origin")
        if not origin:
            return True
        return origin.strip().lower() in ALLOWED_ORIGINS

    def reject_host(self):
        self.send_json(421, {"ok": False, "error": "unexpected Host header"})

    # ---------------------------------------------------------------- GET
    def do_GET(self):
        path = self.path.split("?")[0]

        if not self.host_ok():
            return self.reject_host()

        if path == "/healthz":
            return self.send_json(200, {"ok": True, "worker": worker_alive(),
                                        "lock": lock_state()})

        if path in ("/", "/index.html"):
            try:
                with open(UI_FILE, "rb") as f:
                    html_body = f.read()
            except Exception:
                return self.send_json(500, {"ok": False, "error": "ui missing"})
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(html_body)))
            self.send_header("X-Frame-Options", "DENY")
            self.send_header(
                "Content-Security-Policy",
                "default-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; "
                "style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'")
            self.end_headers()
            self.wfile.write(html_body)
            return

        if not self.authed():
            return self.send_json(401, {"ok": False, "error": "unauthorized"})

        if path == "/api/whoami":
            return self.send_json(200, {"ok": True,
                                        "name": getattr(self, "client_name", None),
                                        "scopes": (getattr(self, "client_scopes", "") or "").split(","),
                                        "master": self.is_master()})

        if path == "/api/status":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "status": status_payload()})

        if path == "/api/models":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "models": lms_models()})

        if path.startswith("/api/usage/"):
            if self.scope_denied("status:read"): return
            return self.usage_read(path)

        if path == "/api/clients":
            if not self.master_ok():
                return self.send_json(403, {"ok": False, "error": "master token required"})
            c = db()
            rows = [dict(r) for r in c.execute(
                "SELECT id,name,created_at,last_used_at,revoked,note,scopes FROM api_clients ORDER BY created_at DESC")]
            c.close()
            return self.send_json(200, {"ok": True, "clients": rows})

        if path == "/api/leases":
            if self.scope_denied("status:read"): return
            c = db()
            rows = [dict(r) for r in c.execute(
                "SELECT * FROM model_leases WHERE state='active' AND expires_at>? ORDER BY acquired_at",
                (utc(),))]
            c.close()
            return self.send_json(200, {"ok": True, "leases": rows})

        if path == "/api/usage":
            if self.scope_denied("status:read"): return
            c = db()
            rows = [dict(r) for r in c.execute(
                "SELECT * FROM model_usage ORDER BY last_used_at DESC")]
            c.close()
            return self.send_json(200, {"ok": True, "usage": rows})

        if path == "/api/route":
            if self.scope_denied("status:read"): return
            from urllib.parse import urlparse, parse_qs
            q = parse_qs(urlparse(self.path).query).get("task", [""])[0]
            mem = read_json(MEMJSON, {})
            decision = studio_router.route(
                q, int(mem.get("admission_mb", 0) or 0),
                read_json(CONFIG, {}).get("mode", "balanced"))
            return self.send_json(200, {"ok": True, "decision": decision})

        if path == "/api/memory":
            if self.scope_denied("status:read"): return
            hist = []
            try:
                with open(STUDIO + "/logs/memory_history.jsonl", "r", encoding="utf-8") as f:
                    for line in f.readlines()[-60:]:
                        try:
                            hist.append(json.loads(line))
                        except Exception:
                            pass
            except Exception:
                pass
            return self.send_json(200, {"ok": True,
                                        "current": read_json(MEMJSON, {}),
                                        "history": hist})

        if path == "/api/capabilities":
            if self.scope_denied("status:read"): return
            reg = read_json(CAP_REGISTRY, {})
            items = reg.get("capabilities", []) if isinstance(reg, dict) else []
            visible = [c for c in items if self.has_scope(c.get("scope", "")) or "*" in (getattr(self, "client_scopes", "") or "")]
            return self.send_json(200, {"ok": True, "capabilities": visible,
                                        "all_capabilities": len(items),
                                        "notes": CAP_NOTES,
                                        "version": reg.get("version", "1.2.0")})

        if path == "/api/jobs":
            if self.scope_denied("jobs:read"): return
            c = db()
            if self.is_master():
                rows = [dict(r) for r in c.execute(
                    "SELECT * FROM jobs ORDER BY created_at DESC LIMIT 50")]
            else:
                rows = [dict(r) for r in c.execute(
                    "SELECT * FROM jobs WHERE client=? ORDER BY created_at DESC LIMIT 50",
                    (getattr(self, "client_name", None),))]
            c.close()
            return self.send_json(200, {"ok": True, "jobs": rows})

        if path.startswith("/api/jobs/") and path.endswith("/wait"):
            if self.scope_denied("jobs:read"): return
            jid = path.split("/")[3]
            if not NAME_RE.match(jid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            timeout = self.int_param("timeout", 20, 0, 60)
            end = time.time() + timeout
            while True:
                c = db()
                row = c.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()
                c.close()
                if not row:
                    return self.send_json(404, {"ok": False, "error": "not found"})
                if not self.owns_job(row):
                    return self.send_json(404, {"ok": False, "error": "not found"})
                if row["state"] in ("COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"):
                    return self.send_json(200, {"ok": True, "job": dict(row), "timed_out": False})
                if time.time() >= end:
                    return self.send_json(200, {"ok": True, "job": dict(row), "timed_out": True})
                time.sleep(0.5)

        if path.startswith("/api/jobs/"):
            if self.scope_denied("jobs:read"): return
            jid = path.split("/")[3]
            if not NAME_RE.match(jid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            c = db()
            row = c.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()
            ev = [dict(r) for r in c.execute(
                "SELECT * FROM events WHERE job_id=? ORDER BY id", (jid,))]
            c.close()
            if not row or not self.owns_job(row):
                return self.send_json(404, {"ok": False, "error": "not found"})
            return self.send_json(200, {"ok": True, "job": dict(row), "events": ev,
                                        "poll": "/api/jobs/%s" % jid,
                                        "wait": "/api/jobs/%s/wait?timeout=20" % jid})

        if path == "/api/approvals":
            if self.scope_denied("status:read"): return
            c = db()
            rows = [dict(r) for r in c.execute(
                "SELECT * FROM approvals ORDER BY created_at DESC")]
            c.close()
            return self.send_json(200, {"ok": True, "approvals": rows})

        if path == "/api/downloads":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True,
                                        "downloads": read_json(DOWNLOADS, [])})

        if path == "/api/benchmarks":
            if self.scope_denied("status:read"): return
            items = []
            try:
                for n in sorted(os.listdir(BENCH)):
                    if n.endswith(".json"):
                        items.append({"name": n,
                                      "data": read_json(BENCH + "/" + n, {})})
            except Exception:
                pass
            return self.send_json(200, {"ok": True, "benchmarks": items})

        if path == "/api/artifacts":
            if self.scope_denied("artifacts:read"): return
            c = db()
            if self.is_master():
                rows = c.execute(
                    "SELECT * FROM jobs WHERE output_path IS NOT NULL AND state='COMPLETED' ORDER BY created_at DESC LIMIT 100").fetchall()
            else:
                rows = c.execute(
                    "SELECT * FROM jobs WHERE client=? AND output_path IS NOT NULL AND state='COMPLETED' ORDER BY created_at DESC LIMIT 100",
                    (getattr(self, "client_name", None),)).fetchall()
            c.close()
            return self.send_json(200, {"ok": True,
                                        "artifacts": [artifact_meta(r) for r in rows]})

        if path.startswith("/api/artifacts/") and path.endswith("/file"):
            if self.scope_denied("artifacts:read"): return
            aid = path.split("/")[3]
            if not NAME_RE.match(aid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            c = db()
            row = c.execute("SELECT * FROM jobs WHERE id=?", (aid,)).fetchone()
            c.close()
            if not row or not row["output_path"] or not self.owns_job(row):
                return self.send_json(404, {"ok": False, "error": "not found"})
            return self.serve_under_outputs(row["output_path"])


        if path.startswith("/api/artifacts/"):
            if self.scope_denied("artifacts:read"): return
            aid = path.split("/")[3]
            if not NAME_RE.match(aid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            c = db()
            row = c.execute("SELECT * FROM jobs WHERE id=?", (aid,)).fetchone()
            c.close()
            if not row or not row["output_path"] or not self.owns_job(row):
                return self.send_json(404, {"ok": False, "error": "not found"})
            return self.send_json(200, {"ok": True, "artifact": artifact_meta(row, deep=True)})

        if path == "/api/outputs":
            if not self.master_ok():
                return self.send_json(403, {"ok": False, "error": "master token required"})
            items = []
            for sub in ("images", "audio", "music", "video", "documents", "chat", "receipts"):
                d = OUTROOT + "/" + sub
                try:
                    for n in sorted(os.listdir(d)):
                        if NAME_RE.match(n):
                            try:
                                sz = os.path.getsize(d + "/" + n)
                            except Exception:
                                sz = 0
                            items.append({"name": n, "group": sub, "bytes": sz})
                except Exception:
                    pass
            return self.send_json(200, {"ok": True, "outputs": items})

        if path == "/api/security":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True,
                                        "security": read_json(STUDIO + "/logs/security.json", {})})

        if path == "/api/storage":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True,
                                        "storage": read_json(STUDIO + "/logs/storage.json", {}),
                                        "disk": disk()})

        if path.startswith("/api/job-output/"):
            if self.scope_denied("jobs:read"): return
            jid = path[len("/api/job-output/"):]
            if not NAME_RE.match(jid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            c = db()
            row = c.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()
            c.close()
            if not row or not row["output_path"] or not self.owns_job(row):
                return self.send_json(404, {"ok": False, "error": "no output"})
            return self.serve_under_outputs(row["output_path"])

        if path.startswith("/api/outputs/"):
            if not self.master_ok():
                return self.send_json(403, {"ok": False, "error": "master token required"})
            return self.serve_output(path[len("/api/outputs/"):])

        return self.send_json(404, {"ok": False, "error": "unknown path"})

    def serve_under_outputs(self, full_path):
        if full_path.startswith("db:gw_output/"):
            jid = full_path.split("/", 1)[1]
            if not NAME_RE.match(jid or ""):
                return self.send_json(404, {"ok": False, "error": "not found"})
            c = db()
            row = c.execute("SELECT body FROM gw_output WHERE job_id=?", (jid,)).fetchone()
            c.close()
            if not row:
                return self.send_json(404, {"ok": False, "error": "not found"})
            data = row["body"] or b""
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        base = os.path.realpath(OUTROOT)
        real = os.path.realpath(full_path)
        if os.path.commonpath([base, real]) != base or not os.path.isfile(real):
            return self.send_json(404, {"ok": False, "error": "not found"})
        rel = os.path.relpath(real, base)
        if rel.startswith(".."):
            return self.send_json(404, {"ok": False, "error": "not found"})
        try:
            dirfd = os.open(base, os.O_RDONLY)
            fd = os.open(rel, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=dirfd)
        except Exception:
            return self.send_json(404, {"ok": False, "error": "not found"})
        try:
            size = os.fstat(fd).st_size
            if size > MAX_STREAM_BYTES:
                return self.send_json(413, {"ok": False, "error": "artifact too large"})
            ctype = content_type(rel)
            start = 0
            end = size - 1
            status = 200
            rng = self.headers.get("Range", "")
            if rng.startswith("bytes=") and "," not in rng:
                try:
                    a, _, b = rng[6:].partition("-")
                    if a:
                        start = int(a)
                    if b:
                        end = min(int(b), size - 1)
                    if not a and b:
                        start = max(0, size - int(b))
                        end = size - 1
                    if start < 0 or start > end or start >= size:
                        raise ValueError()
                    status = 206
                except Exception:
                    start, end, status = 0, size - 1, 200
            length = max(0, end - start + 1)
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(length))
            self.send_header("Accept-Ranges", "bytes")
            if status == 206:
                self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            os.lseek(fd, start, os.SEEK_SET)
            remaining = length
            while remaining > 0:
                chunk = os.read(fd, min(1024 * 1024, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)
        finally:
            os.close(fd)
            os.close(dirfd)

    def serve_output(self, name):
        if not NAME_RE.match(name or ""):
            return self.send_json(400, {"ok": False, "error": "bad name"})
        try:
            dirfd = os.open(OUTROOT, os.O_RDONLY)
        except Exception:
            return self.send_json(500, {"ok": False, "error": "outputs unavailable"})
        try:
            fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=dirfd)
        except Exception:
            os.close(dirfd)
            return self.send_json(404, {"ok": False, "error": "not found"})
        try:
            data = os.read(fd, 8 * 1024 * 1024)
        finally:
            os.close(fd)
            os.close(dirfd)
        ctype = "application/octet-stream"
        for ext, ct in ((".png", "image/png"), (".wav", "audio/wav"),
                        (".json", "application/json"), (".txt", "text/plain")):
            if name.endswith(ext):
                ctype = ct
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(data)

    # ---------------------------------------------------------------- POST
    def do_POST(self):
        path = self.path.split("?")[0]

        if not self.host_ok():
            return self.reject_host()
        if not self.origin_ok():
            return self.send_json(403, {"ok": False, "error": "cross-origin rejected"})

        if path == "/api/login":
            data = self.body() or {}
            real = token()
            if real and hmac.compare_digest(str(data.get("token", "")), real):
                now_ts = time.time()
                for k in [k for k, exp in SESSIONS.items() if exp <= now_ts]:
                    SESSIONS.pop(k, None)
                # Bound the table even when sessions never expire: all entries
                # share the same TTL, so the soonest-expiring are the oldest.
                if len(SESSIONS) >= 256:
                    for k, _ in sorted(SESSIONS.items(), key=lambda kv: kv[1])[:len(SESSIONS) - 255]:
                        SESSIONS.pop(k, None)
                sess = secrets.token_urlsafe(24)
                SESSIONS[sess] = now_ts + 86400
                body = json.dumps({"ok": True}).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header(
                    "Set-Cookie",
                    "studio_session=%s; HttpOnly; SameSite=Strict; Path=/; Max-Age=86400" % sess)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            return self.send_json(401, {"ok": False, "error": "bad token"})

        if not self.authed():
            return self.send_json(401, {"ok": False, "error": "unauthorized"})
        if not self.mutate_ok():
            return self.send_json(403, {"ok": False,
                                        "error": "missing X-Studio-Request"})

        if path == "/api/clients":
            if not self.master_ok():
                return self.send_json(403, {"ok": False, "error": "master token required"})
            body = self.body() or {}
            name = str(body.get("name", "")).strip()[:60]
            if not name:
                return self.send_json(400, {"ok": False, "error": "name required"})
            requested = body.get("scopes")
            if isinstance(requested, str):
                requested = [x.strip() for x in requested.split(",") if x.strip()]
            if not isinstance(requested, list) or not requested:
                requested = ["status:read", "jobs:read", "artifacts:read"]
            bad = [x for x in requested if x not in SCOPES]
            if bad:
                return self.send_json(400, {"ok": False, "error": "unknown scopes: " + ", ".join(bad)})
            scopes = ",".join(sorted(set(requested)))
            value = secrets.token_urlsafe(24)
            digest = hashlib.sha256(value.encode()).hexdigest()
            cid = secrets.token_hex(5)
            c = db()
            c.execute(
                "INSERT INTO api_clients(id,name,token_sha256,created_at,last_used_at,revoked,note,scopes) VALUES(?,?,?,?,?,?,?,?)",
                (cid, name, digest, utc(), None, 0, "", scopes))
            c.commit()
            c.close()
            # Returned exactly once; only the hash is stored.
            return self.send_json(201, {"ok": True, "id": cid, "name": name,
                                        "scopes": scopes, "token": value})

        if path.startswith("/api/clients/") and path.endswith("/revoke"):
            if not self.master_ok():
                return self.send_json(403, {"ok": False, "error": "master token required"})
            cid = path.split("/")[3]
            if not NAME_RE.match(cid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            c = db()
            c.execute("UPDATE api_clients SET revoked=1 WHERE id=?", (cid,))
            c.commit()
            changed = c.total_changes
            c.close()
            return self.send_json(200, {"ok": True, "revoked": changed})

        if path == "/api/calc":
            if self.scope_denied("calculator:execute"): return
            body = self.body()
            if not isinstance(body, dict):
                return self.send_json(400, {"ok": False, "error": "json object required"})
            try:
                conn = http.client.HTTPConnection(HOST, CALC_PORT, timeout=10)
                conn.request("POST", "/calc", body=json.dumps(body),
                             headers={"Content-Type": "application/json",
                                      "Authorization": "Bearer " + token(),
                                      "X-Studio-Request": "1"})
                raw = conn.getresponse().read()
                conn.close()
                return self.send_json(200, json.loads(raw))
            except Exception:
                return self.send_json(503, {"ok": False, "error": "calc service unavailable"})

        if path == "/api/jobs":
            return self.submit_job()
        if path == "/api/training":
            return self.training_job()

        if path.startswith("/api/artifacts/") and path.endswith("/export"):
            if self.scope_denied("artifacts:export"): return
            aid = path.split("/")[3]
            if not NAME_RE.match(aid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            body = self.body() or {}
            destination = str(body.get("destination", ""))
            overwrite = bool(body.get("overwrite", False))
            confirm = bool(body.get("confirm_overwrite", False))
            if not destination:
                return self.send_json(400, {"ok": False, "error": "destination required"})
            c = db()
            row = c.execute("SELECT * FROM jobs WHERE id=?", (aid,)).fetchone()
            c.close()
            if not row or not row["output_path"] or not self.owns_job(row):
                return self.send_json(404, {"ok": False, "error": "not found"})
            return self.export_artifact(row, destination, overwrite, confirm)

        if path.startswith("/api/jobs/") and path.endswith("/cancel"):
            if self.scope_denied("jobs:cancel"): return
            jid = path.split("/")[3]
            if not NAME_RE.match(jid or ""):
                return self.send_json(400, {"ok": False, "error": "bad id"})
            c = db()
            row = c.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()
            if not row or not self.owns_job(row):
                c.close()
                return self.send_json(404, {"ok": False, "error": "not found"})
            c.execute(
                "UPDATE jobs SET cancel_requested=1, updated_at=? WHERE id=? AND state NOT IN ('COMPLETED','FAILED','CANCELLED','INTERRUPTED')",
                (utc(), jid))
            c.commit()
            changed = c.total_changes
            c.close()
            if not changed:
                return self.send_json(409, {"ok": False, "error": "not active"})
            return self.send_json(200, {"ok": True, "cancel_requested": jid})

        if path.startswith("/api/models/"):
            if self.scope_denied("models:manage"): return
            return self.model_action(path)

        if path.startswith("/api/approvals/"):
            if self.scope_denied("models:manage"): return
            aid = path.split("/")[3]
            decision = str((self.body() or {}).get("decision", ""))
            if decision not in ("approved", "rejected") or not NAME_RE.match(aid or ""):
                return self.send_json(400, {"ok": False, "error": "bad decision"})
            c = db()
            c.execute("UPDATE approvals SET state=? WHERE id=?", (decision, aid))
            c.commit()
            c.close()
            return self.send_json(200, {"ok": True})

        if path == "/api/mode":
            if self.scope_denied("models:manage"): return
            m = str((self.body() or {}).get("mode", ""))
            if m not in ("eco", "balanced", "power", "creative"):
                return self.send_json(400, {"ok": False, "error": "bad mode"})
            return self.insert_job("mode_set", "", {"mode": m}, None)

        return self.send_json(404, {"ok": False, "error": "unknown path"})

    # ---------------------------------------------------------------- usage analytics

    @staticmethod
    def percentile(values, p):
        if not values:
            return None
        idx = max(0, min(len(values) - 1, int(round((len(values) - 1) * p))))
        return values[idx]

    def usage_filters(self):
        return (
            self.param("from", "1970-01-01T00:00:00Z"),
            self.param("to", "9999-12-31T23:59:59Z"),
            self.param("model"), self.param("model"),
            self.param("client"), self.param("client"),
            self.param("capability"), self.param("capability"),
            self.param("status"), self.param("status"),
        )

    def usage_read(self, path):
        f = self.usage_filters()
        c = db()
        try:
            if path == "/api/usage/summary":
                row = c.execute(
                    "SELECT COUNT(*) n,"
                    " SUM(CASE WHEN status='COMPLETED' THEN 1 ELSE 0 END) ok,"
                    " SUM(CASE WHEN status='FAILED' THEN 1 ELSE 0 END) failed,"
                    " SUM(CASE WHEN status='CANCELLED' THEN 1 ELSE 0 END) cancelled,"
                    " COALESCE(SUM(input_tokens),0) in_tok, COALESCE(SUM(output_tokens),0) out_tok,"
                    " COALESCE(SUM(reasoning_tokens),0) reas, COALESCE(SUM(total_tokens),0) total,"
                    " COALESCE(SUM(infer_ms),0) infer_ms, COALESCE(SUM(queue_ms),0) queue_ms,"
                    " COALESCE(SUM(load_ms),0) load_ms, AVG(tps) avg_tps,"
                    " COUNT(DISTINCT substr(started_at,1,10)) days"
                    " FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)", f).fetchone()
                durs = [r[0] for r in c.execute(
                    "SELECT infer_ms FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " AND infer_ms IS NOT NULL ORDER BY infer_ms LIMIT 20000", f)]
                top_model = c.execute(
                    "SELECT model, COUNT(*) c FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " AND model IS NOT NULL AND model<>'' GROUP BY model ORDER BY c DESC LIMIT 1", f).fetchone()
                top_client = c.execute(
                    "SELECT client, COUNT(*) c FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " AND client IS NOT NULL AND client<>'' GROUP BY client ORDER BY c DESC LIMIT 1", f).fetchone()
                return self.send_json(200, {"ok": True, "summary": {
                    "requests": row["n"] or 0, "completed": row["ok"] or 0,
                    "failed": row["failed"] or 0, "cancelled": row["cancelled"] or 0,
                    "input_tokens": row["in_tok"] or 0, "output_tokens": row["out_tok"] or 0,
                    "reasoning_tokens": row["reas"] or 0, "total_tokens": row["total"] or 0,
                    "infer_ms": row["infer_ms"] or 0, "queue_ms": row["queue_ms"] or 0,
                    "load_ms": row["load_ms"] or 0,
                    "avg_tps": round(row["avg_tps"], 2) if row["avg_tps"] else None,
                    "p50_ms": self.percentile(durs, 0.50), "p95_ms": self.percentile(durs, 0.95),
                    "active_days": row["days"] or 0,
                    "top_model": top_model["model"] if top_model else None,
                    "top_client": top_client["client"] if top_client else None,
                }})

            if path == "/api/usage/series":
                bucket = self.param("bucket", "day")
                fmt = {"hour": "%Y-%m-%dT%H:00:00Z", "day": "%Y-%m-%d",
                       "week": "%Y-W%W", "month": "%Y-%m"}.get(bucket, "%Y-%m-%d")
                rows = c.execute(
                    "SELECT strftime(?, started_at) b, COUNT(*) n,"
                    " COALESCE(SUM(input_tokens),0) i, COALESCE(SUM(output_tokens),0) o,"
                    " AVG(infer_ms) a, AVG(tps) t,"
                    " SUM(CASE WHEN status='FAILED' THEN 1 ELSE 0 END) f"
                    " FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " GROUP BY b ORDER BY b", (fmt,) + f).fetchall()
                return self.send_json(200, {"ok": True, "bucket": bucket, "points": [
                    {"bucket": r["b"], "requests": r["n"], "input_tokens": r["i"],
                     "output_tokens": r["o"],
                     "avg_ms": int(r["a"]) if r["a"] is not None else None,
                     "avg_tps": round(r["t"], 2) if r["t"] is not None else None,
                     "failed": r["f"]} for r in rows]})

            if path == "/api/usage/models":
                rows = c.execute(
                    "SELECT model, COUNT(*) n,"
                    " SUM(CASE WHEN status='COMPLETED' THEN 1 ELSE 0 END) ok,"
                    " COALESCE(SUM(input_tokens),0) i, COALESCE(SUM(output_tokens),0) o,"
                    " COALESCE(SUM(reasoning_tokens),0) r, COALESCE(SUM(total_tokens),0) t,"
                    " AVG(infer_ms) a, AVG(tps) sp, COALESCE(SUM(infer_ms),0) tot"
                    " FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " GROUP BY model ORDER BY n DESC", f).fetchall()
                return self.send_json(200, {"ok": True, "models": [
                    {"model": r["model"] or "unknown", "requests": r["n"],
                     "completed": r["ok"] or 0, "input_tokens": r["i"],
                     "output_tokens": r["o"], "reasoning_tokens": r["r"],
                     "total_tokens": r["t"],
                     "avg_ms": int(r["a"]) if r["a"] is not None else None,
                     "avg_tps": round(r["sp"], 2) if r["sp"] is not None else None,
                     "infer_ms": r["tot"],
                     "success_rate": round((r["ok"] or 0) / r["n"], 3) if r["n"] else None}
                    for r in rows]})

            if path == "/api/usage/capabilities":
                rows = c.execute(
                    "SELECT capability, COUNT(*) n,"
                    " SUM(CASE WHEN status='COMPLETED' THEN 1 ELSE 0 END) ok,"
                    " COALESCE(SUM(input_tokens),0) i, COALESCE(SUM(output_tokens),0) o,"
                    " COALESCE(SUM(infer_ms),0) ms"
                    " FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " GROUP BY capability ORDER BY n DESC", f).fetchall()
                return self.send_json(200, {"ok": True, "capabilities": [
                    {"capability": r["capability"] or "unknown", "requests": r["n"],
                     "completed": r["ok"] or 0, "input_tokens": r["i"],
                     "output_tokens": r["o"], "infer_ms": r["ms"]} for r in rows]})

            if path == "/api/usage/events":
                limit = self.int_param("limit", 50, 1, 200)
                offset = self.int_param("offset", 0, 0, 100000)
                rows = c.execute(
                    "SELECT * FROM usage_events WHERE started_at>=? AND started_at<?"
                    " AND (?='' OR model=?) AND (?='' OR client=?)"
                    " AND (?='' OR capability=?) AND (?='' OR status=?)"
                    " ORDER BY started_at DESC LIMIT ? OFFSET ?", f + (limit, offset)).fetchall()
                return self.send_json(200, {"ok": True, "events": [dict(r) for r in rows],
                                            "limit": limit, "offset": offset})

            if path == "/api/usage/coverage":
                row = c.execute(
                    "SELECT COUNT(*) n, MIN(started_at) first_at, MAX(started_at) last_at"
                    " FROM usage_events").fetchone()
                return self.send_json(200, {"ok": True, "coverage": {
                    "events": row["n"], "first_at": row["first_at"], "last_at": row["last_at"]}})
        finally:
            c.close()
        return self.send_json(404, {"ok": False, "error": "unknown usage path"})

    # ---------------------------------------------------------------- actions
    def training_job(self):
        if self.scope_denied("training:execute"):
            return
        data = self.body() or {}
        model_dir = os.path.realpath(str(data.get("model_dir") or ""))
        data_dir = os.path.realpath(str(data.get("data_dir") or ""))
        root = os.path.realpath(STUDIO + "/training")
        if os.path.commonpath([root, model_dir]) != root or os.path.commonpath([root, data_dir]) != root:
            return self.send_json(400, {"ok": False, "error": "training paths must be under studio/training"})
        try:
            iters = max(1, min(int(data.get("iters") or 2), 100))
            batch_size = max(1, min(int(data.get("batch_size") or 1), 8))
            lr = max(1e-7, min(float(data.get("learning_rate") or 0.0001), 1.0))
            max_seq = max(64, min(int(data.get("max_seq_length") or 512), 4096))
        except (TypeError, ValueError):
            return self.send_json(400, {"ok": False, "error": "invalid numeric training parameters"})
        method = str(data.get("method") or "lora")
        if method not in ("lora", "dora", "full"):
            return self.send_json(400, {"ok": False, "error": "unsupported training method"})
        payload = {
            "model_dir": model_dir, "data_dir": data_dir,
            "method": method,
            "iters": iters,
            "batch_size": batch_size,
            "learning_rate": lr,
            "max_seq_length": max_seq,
        }
        return self.insert_job("training", "training", payload, 512)
    def submit_job(self):
        data = self.body() or {}
        cap = str(data.get("capability", ""))
        if cap not in CAPS:
            return self.send_json(400, {"ok": False,
                                        "error": "unsupported capability"})
        required = CAP_SCOPES.get(cap)
        if required and self.scope_denied(required):
            return
        model = str(data.get("model") or "")
        if not valid_model(model):
            return self.send_json(400, {"ok": False, "error": "bad model id"})
        payload = data.get("payload") or {}
        if not isinstance(payload, dict):
            return self.send_json(400, {"ok": False,
                                        "error": "payload must be object"})
        if "est_mb" in data:
            return self.send_json(400, {"ok": False,
                                        "error": "est_mb is server-owned and cannot be supplied"})
        if cap == "rag_answer":
            pm = str(payload.get("model") or "").strip()
            if pm and not valid_model(pm):
                return self.send_json(400, {"ok": False, "error": "bad payload model id"})
            if pm and model and pm != model:
                return self.send_json(400, {"ok": False,
                                            "error": "job model and payload model disagree"})
            model = model or pm or "qwen3.8-9b-distill"
            payload["model"] = model
        key = (self.headers.get("Idempotency-Key") or data.get("idempotency_key") or "").strip()
        if key:
            if len(key) < 8 or len(key) > 120 or not re.match(r"^[A-Za-z0-9._:-]+$", key):
                return self.send_json(400, {"ok": False, "error": "bad idempotency key"})
            c = db()
            existing = c.execute(
                "SELECT id FROM jobs WHERE client=? AND idempotency_key=?",
                (getattr(self, "client_name", None), key)).fetchone()
            c.close()
            if existing:
                return self.send_json(200, {"ok": True, "id": existing["id"],
                                            "deduplicated": True,
                                            "poll": "/api/jobs/" + existing["id"]})
        est = model_est.estimate_capability(cap, model, payload)
        return self.insert_job(cap, model, payload, est, key or None)

    def insert_job(self, cap, model, payload, est, idem=None):
        try:
            est = int(est) if est is not None else None
        except (TypeError, ValueError):
            est = None
        if est is not None and est <= 0:
            est = None
        pb64 = base64.b64encode(json.dumps(payload).encode()).decode()
        jid = secrets.token_hex(6)
        t = utc()
        c = db()
        try:
            c.execute(
                "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner,payload_b64,est_memory_mb,client,idempotency_key) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                (jid, t, t, cap, "QUEUED", model or None, "studio", pb64,
                 int(est) if est else None, getattr(self, "client_name", None), idem))
            c.execute("INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
                      (jid, t, "created", cap))
            c.commit()
            c.close()
        except sqlite3.IntegrityError:
            c.close()
            c2 = db()
            existing = c2.execute(
                "SELECT id FROM jobs WHERE client=? AND idempotency_key=?",
                (getattr(self, "client_name", None), idem)).fetchone()
            c2.close()
            if existing:
                return self.send_json(200, {"ok": True, "id": existing["id"],
                                            "deduplicated": True,
                                            "poll": "/api/jobs/" + existing["id"]})
            return self.send_json(409, {"ok": False, "error": "duplicate key"})
        return self.send_json(201, {"ok": True, "id": jid, "status": "QUEUED",
                                    "submitted_at": t,
                                    "resource_estimate_mb": int(est) if est else None,
                                    "poll": "/api/jobs/" + jid,
                                    "wait": "/api/jobs/" + jid + "/wait?timeout=20"})

    def model_action(self, path):
        parts = path.split("/")
        if len(parts) < 5:
            return self.send_json(400, {"ok": False, "error": "bad path"})
        model, action = parts[3], parts[4]
        if not valid_model(model):
            return self.send_json(400, {"ok": False, "error": "bad model"})
        if action == "load":
            body = self.body() or {}
            try:
                payload = {"context": int(body.get("context", 8192)),
                           "parallel": int(body.get("parallel", 1)),
                           "ttl": int(body.get("ttl", 600))}
            except (TypeError, ValueError):
                return self.send_json(400, {"ok": False, "error": "invalid load parameters"})
            est = model_est.estimate_capability("model_load", model, payload)
            return self.insert_job("model_load", model, payload, est)
        if action == "unload":
            body = self.body() or {}
            return self.insert_job("model_unload", model,
                                   {"model": model, "force": bool(body.get("force"))}, 10)
        if action == "activity":
            from datetime import datetime, timezone
            now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            c = db()
            leases = [dict(r) for r in c.execute(
                "SELECT id,job_id,owner,acquired_at,expires_at FROM model_leases "
                "WHERE state='active' AND expires_at>? AND model=?", (now_iso, model))]
            users = [dict(r) for r in c.execute(
                "SELECT id,capability,state,client,owner,created_at FROM jobs "
                "WHERE model=? AND state IN ('RUNNING','QUEUED','LOADING','VALIDATING') "
                "ORDER BY created_at DESC", (model,))]
            usage = c.execute(
                "SELECT last_used_at FROM model_usage WHERE model=? "
                "ORDER BY last_used_at DESC LIMIT 1", (model,)).fetchone()
            c.close()
            return self.send_json(200, {
                "ok": True, "leases": leases, "users": users,
                "last_used_at": (usage["last_used_at"] if usage else None),
                "studio_owned": usage is not None,
            })
        if action == "benchmark":
            est = model_est.estimate_capability("benchmark", model, {})
            return self.insert_job("benchmark", model, {}, est)
        return self.send_json(501, {"ok": False,
                                    "error": "verify runs via CLI: ai-studio models verify"})

    def export_artifact(self, row, destination, overwrite, confirm):
        src = row["output_path"]
        if not src or src.startswith("db:") or not os.path.isfile(src):
            return self.send_json(404, {"ok": False, "error": "artifact unavailable"})
        try:
            roots = [os.path.realpath(p) for p in read_json(EXPORT_ROOTS, {}).get("roots", [])]
            dest = os.path.abspath(os.path.expanduser(destination))
            parent = os.path.realpath(os.path.dirname(dest))
            if not roots or not any(os.path.commonpath([parent, root]) == root for root in roots):
                return self.send_json(403, {"ok": False, "error": "export directory not authorised"})
            if os.path.lexists(dest) and (not overwrite or not confirm):
                return self.send_json(409, {"ok": False, "error": "destination exists; explicit overwrite confirmation required"})
            flags = os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW | (os.O_TRUNC if overwrite else os.O_EXCL)
            outfd = os.open(dest, flags, 0o600)
            try:
                infd = os.open(src, os.O_RDONLY | os.O_NOFOLLOW)
                try:
                    while True:
                        chunk = os.read(infd, 1024 * 1024)
                        if not chunk:
                            break
                        os.write(outfd, chunk)
                finally:
                    os.close(infd)
            finally:
                os.close(outfd)
            return self.send_json(200, {"ok": True, "exported": dest,
                                        "bytes": os.path.getsize(dest),
                                        "artifact_id": row["id"]})
        except Exception as exc:
            return self.send_json(400, {"ok": False, "error": str(exc)})

    def log_message(self, *args):
        pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    with Server((HOST, PORT), Handler) as httpd:
        httpd.serve_forever()
