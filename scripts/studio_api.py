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
import contextlib
import secrets
import signal
import socketserver
import sqlite3
import subprocess
import sys
import threading
import time
from datetime import datetime, timezone
from urllib.parse import parse_qs, urlparse

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_DEFAULT_STUDIO = os.path.dirname(_SCRIPT_DIR)
_REPO_ROOT = os.path.dirname(_DEFAULT_STUDIO) if os.path.basename(_DEFAULT_STUDIO) == "candidate" else _DEFAULT_STUDIO
for _p in (_SCRIPT_DIR, _DEFAULT_STUDIO, _REPO_ROOT):
    if _p and _p not in sys.path:
        sys.path.insert(0, _p)
import router as studio_router
import model_estimation as model_est
import studio_diagnostics
import model_discovery
import advanced_inference

HOST = "127.0.0.1"
REMOTE_ENABLED = os.environ.get("AI_STUDIO_REMOTE_ENABLED", "0") == "1"
BIND_HOST = os.environ.get("AI_STUDIO_BIND_HOST", "0.0.0.0" if REMOTE_ENABLED else HOST)
PORT = int(os.environ.get("AI_STUDIO_PORT", "17801"))
CALC_PORT = int(os.environ.get("AI_STUDIO_CALC_PORT", "17806"))
GATEWAY_PORT = int(os.environ.get("AI_STUDIO_GATEWAY_PORT", "17807"))
MAGNITUDE_PORT = int(os.environ.get("AI_STUDIO_MAGNITUDE_PORT", "10100"))
STUDIO = os.environ.get("AI_STUDIO_ROOT", _DEFAULT_STUDIO)
DB = STUDIO + "/registry/studio.db"
TOKEN_FILE = STUDIO + "/config/api_token"
MEMJSON = STUDIO + "/logs/memory.json"
CONFIG = STUDIO + "/config/studio.json"
UI_FILE = STUDIO + "/ui/index.html" if os.path.isfile(STUDIO + "/ui/index.html") else _REPO_ROOT + "/ui/index.html"
OUTROOT = STUDIO + "/outputs"
BENCH = STUDIO + "/benchmarks"
DOWNLOADS = STUDIO + "/logs/downloads.json"

CAPS = {
    "chat", "image", "image_edit", "tts", "stt", "benchmark",
    "model_load", "model_unload", "rag_ingest", "rag_query", "rag_answer",
    "mode_set", "music", "audio_op", "codegen", "vision", "training",
    "fastmetal_video", "wan_video", "ternary_chat", "ltx_video",
}
MODEL_RE = re.compile(r"^[A-Za-z0-9._/:-]{1,160}$")
NAME_RE = re.compile(r"^[A-Za-z0-9._-]{1,120}$")
SESSIONS = {}
MAX_BODY = 262144
MAX_STREAM_BYTES = 1024 * 1024 * 1024
EXPORT_ROOTS = STUDIO + "/config/export_roots.json"
ALLOWED_HOSTS = {"127.0.0.1:%d" % PORT, "localhost:%d" % PORT, "[::1]:%d" % PORT}
ALLOWED_ORIGINS = {"http://127.0.0.1:%d" % PORT, "http://localhost:%d" % PORT}
for _extra_h in os.environ.get("AI_STUDIO_ALLOWED_HOSTS", "").split(","):
    if _extra_h.strip():
        ALLOWED_HOSTS.add(_extra_h.strip().lower())
for _extra_o in os.environ.get("AI_STUDIO_ALLOWED_ORIGINS", "").split(","):
    if _extra_o.strip():
        ALLOWED_ORIGINS.add(_extra_o.strip().lower())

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
          "models:manage", "models:read", "models:use", "vision:analyze",
          "training:execute", "video:generate", "assets:read", "assets:upload",
          "assets:delete", "devices:manage", "requests:read", "embeddings:execute"}
if os.environ.get("AI_STUDIO_CANDIDATE") == "1":
    SCOPES |= {"compute:read", "compute:execute"}

_SESSIONS_LOCK = threading.Lock()
_V1_LOCK = threading.Lock()
_V1_CACHE = {"key": None, "instance": None}

def _get_v1():
    key = (STUDIO, DB, OUTROOT, os.environ.get("AI_STUDIO_PROBE_LIVE", "1"))
    if _V1_CACHE["key"] == key and _V1_CACHE["instance"] is not None:
        return _V1_CACHE["instance"]
    with _V1_LOCK:
        if _V1_CACHE["key"] != key or _V1_CACHE["instance"] is None:
            from integrations.platform.v1_routes import CentralPlatformV1
            _V1_CACHE["instance"] = CentralPlatformV1(
                studio_root=STUDIO,
                db_path=DB,
                outputs_root=OUTROOT,
                valid_scopes=SCOPES,
                probe_live=(os.environ.get("AI_STUDIO_PROBE_LIVE", "1") != "0"),
            )
            _V1_CACHE["key"] = key
        return _V1_CACHE["instance"]
CAP_REGISTRY = STUDIO + "/reports/API_CAPABILITIES.json" if os.path.isfile(STUDIO + "/reports/API_CAPABILITIES.json") else _REPO_ROOT + "/reports/API_CAPABILITIES.json"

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


_CACHE_LOCK = threading.Lock()
_LMS_MODELS_CACHE = {"at": 0.0, "data": []}
_PROBE_CACHE = {}
_DB_READY = False
_DB_READY_LOCK = threading.Lock()


def _ensure_db_schema(c):
    global _DB_READY
    if _DB_READY:
        return
    with _DB_READY_LOCK:
        if _DB_READY:
            return
        try:
            row = c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='model_leases'").fetchone()
            if not row:
                schema_path = os.path.join(_SCRIPT_DIR, "studio_schema.sql")
                if os.path.isfile(schema_path):
                    with open(schema_path, "r", encoding="utf-8") as sf:
                        c.executescript(sf.read())
                    c.commit()
        except Exception:
            pass
        _DB_READY = True


class _ClosingConnection(sqlite3.Connection):
    def __exit__(self, exc_type, exc_val, exc_tb):
        try:
            return super().__exit__(exc_type, exc_val, exc_tb)
        finally:
            try:
                self.close()
            except Exception:
                pass


def db():
    c = sqlite3.connect(DB, timeout=15, factory=_ClosingConnection)
    c.row_factory = sqlite3.Row
    c.execute("PRAGMA busy_timeout=15000")
    c.execute("PRAGMA journal_mode=WAL")
    c.execute("PRAGMA synchronous=NORMAL")
    c.execute("PRAGMA temp_store=MEMORY")
    c.execute("PRAGMA cache_size=-16000")
    _ensure_db_schema(c)
    return c


_TOKEN_CACHE = {"mtime": None, "value": ""}


def token():
    try:
        st = os.stat(TOKEN_FILE)
        if _TOKEN_CACHE["mtime"] == st.st_mtime and _TOKEN_CACHE["value"]:
            return _TOKEN_CACHE["value"]
        with open(TOKEN_FILE, "r", encoding="utf-8") as f:
            val = f.read().strip()
        _TOKEN_CACHE["mtime"] = st.st_mtime
        _TOKEN_CACHE["value"] = val
        return val
    except Exception:
        return _TOKEN_CACHE["value"]


def read_json(path, default):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


_LIVE_MEM_CACHE = {"at": 0.0, "data": None}
_HW_MEMSIZE_BYTES = None


def _probe_macos_memory():
    global _HW_MEMSIZE_BYTES
    try:
        if _HW_MEMSIZE_BYTES is None:
            p_tot = subprocess.run(["sysctl", "-n", "hw.memsize"], capture_output=True, text=True, timeout=2)
            if p_tot.returncode != 0:
                return None
            _HW_MEMSIZE_BYTES = int(p_tot.stdout.strip())
        p_vm = subprocess.run(["vm_stat"], capture_output=True, text=True, timeout=2)
        if p_vm.returncode != 0:
            return None
        total_bytes = _HW_MEMSIZE_BYTES
        page_size = 16384
        m_ps = re.search(r"page size of (\d+) bytes", p_vm.stdout)
        if m_ps:
            page_size = int(m_ps.group(1))
        stats = {}
        for line in p_vm.stdout.splitlines():
            if ":" not in line:
                continue
            k, v = line.split(":", 1)
            v_num = v.strip().rstrip(".")
            if v_num.isdigit():
                stats[k.strip().lower()] = int(v_num)
        to_mb = lambda pages: int(round((pages * page_size) / (1024 * 1024)))
        total_mb = int(round(total_bytes / (1024 * 1024)))
        free_mb = to_mb(stats.get("pages free", 0))
        active_mb = to_mb(stats.get("pages active", 0))
        inactive_mb = to_mb(stats.get("pages inactive", 0))
        spec_mb = to_mb(stats.get("pages speculative", 0))
        purge_mb = to_mb(stats.get("pages purgeable", 0))
        wired_mb = to_mb(stats.get("pages wired down", 0))
        compressed_mb = to_mb(stats.get("pages occupied by compressor", 0))
        admission_mb = max(0, free_mb + inactive_mb + spec_mb + purge_mb)
        free_pct = int(round((admission_mb * 100.0) / total_mb)) if total_mb > 0 else 0
        compressor_pct = int(round((compressed_mb * 100.0) / total_mb)) if total_mb > 0 else 0
        swap_used_mb = 0
        swap_total_mb = 0
        p_sw = subprocess.run(["sysctl", "-n", "vm.swapusage"], capture_output=True, text=True, timeout=2)
        if p_sw.returncode == 0:
            m_used = re.search(r"used\s*=\s*([0-9.]+)([MGT]?)", p_sw.stdout)
            m_tot = re.search(r"total\s*=\s*([0-9.]+)([MGT]?)", p_sw.stdout)
            mult = {"": 1.0, "M": 1.0, "G": 1024.0, "T": 1048576.0}
            if m_used:
                swap_used_mb = int(round(float(m_used.group(1)) * mult.get(m_used.group(2), 1.0)))
            if m_tot:
                swap_total_mb = int(round(float(m_tot.group(1)) * mult.get(m_tot.group(2), 1.0)))
        pressure = "red" if free_pct < 12 else ("yellow" if free_pct < 25 else "green")
        return {
            "total_mb": total_mb,
            "free_mb": free_mb,
            "active_mb": active_mb,
            "inactive_mb": inactive_mb,
            "wired_mb": wired_mb,
            "compressed_mb": compressed_mb,
            "compressor_pct": compressor_pct,
            "headroom_mb": admission_mb,
            "admission_mb": admission_mb,
            "free_pct": free_pct,
            "swap_used_mb": swap_used_mb,
            "swap_total_mb": swap_total_mb,
            "swap_growth_mb": 0,
            "pressure": pressure,
            "at": utc(),
        }
    except Exception:
        return None


def live_memory(max_age_sec=30.0):
    now = time.monotonic()
    with _CACHE_LOCK:
        if _LIVE_MEM_CACHE["data"] is not None and (now - _LIVE_MEM_CACHE["at"]) < 10.0:
            return dict(_LIVE_MEM_CACHE["data"])
    disk_mem = read_json(MEMJSON, {})
    fresh = False
    if isinstance(disk_mem, dict) and disk_mem.get("at") and disk_mem.get("total_mb"):
        try:
            from datetime import datetime, timezone
            ts_raw = str(disk_mem["at"]).strip()
            if ts_raw.endswith("Z"):
                ts_raw = ts_raw[:-1] + "+00:00"
            ts = datetime.fromisoformat(ts_raw)
            if ts.tzinfo is None:
                ts = ts.replace(tzinfo=timezone.utc)
            age = abs((datetime.now(timezone.utc) - ts).total_seconds())
            if age <= max_age_sec:
                fresh = True
        except Exception:
            pass
    result = disk_mem if fresh else (_probe_macos_memory() or disk_mem or {})
    with _CACHE_LOCK:
        _LIVE_MEM_CACHE["at"] = time.monotonic()
        _LIVE_MEM_CACHE["data"] = dict(result) if isinstance(result, dict) else {}
    return dict(result) if isinstance(result, dict) else {}


def _discover_disk_models():
    """Discover local GGUF/MLX models in ~/.lmstudio/models so newly imported models
    appear immediately in Live Models even before LM Studio rescans."""
    found = []
    seen = set()
    home = os.path.expanduser("~")
    lm_root = os.path.join(home, ".lmstudio", "models")
    if os.path.isdir(lm_root):
        try:
            for root, dirs, files in os.walk(lm_root):
                depth = root[len(lm_root):].count(os.sep)
                if depth > 4:
                    dirs[:] = []
                    continue
                dirs[:] = [d for d in dirs if not d.startswith(".")]
                rel_dir = os.path.relpath(root, lm_root)
                ggufs = [f for f in files if f.lower().endswith(".gguf") and not f.startswith(".")]
                has_mlx = ("config.json" in files and any(f.endswith(".safetensors") for f in files))
                if ggufs:
                    for gf in sorted(ggufs):
                        stem = os.path.splitext(gf)[0]
                        mid = stem if rel_dir in (".", "") else f"{rel_dir}/{stem}"
                        if rel_dir.startswith("local-imports/"):
                            mid = rel_dir
                        if mid in seen:
                            continue
                        seen.add(mid)
                        try:
                            sz = os.path.getsize(os.path.join(root, gf))
                        except Exception:
                            sz = None
                        found.append({
                            "id": mid,
                            "state": "not-loaded",
                            "type": "llm",
                            "arch": "gguf",
                            "quantization": None,
                            "max_context": None,
                            "loaded_context": None,
                            "publisher": rel_dir.split(os.sep)[0] if rel_dir not in (".", "") else "local",
                            "size_bytes": sz,
                            "estimated_mb": int(round((sz * 1.2) / (1024 * 1024))) if sz else None,
                            "estimate_source": "disk-scan",
                        })
                elif has_mlx and rel_dir not in (".", ""):
                    mid = rel_dir
                    if mid not in seen:
                        seen.add(mid)
                        total_sz = 0
                        for f in files:
                            try:
                                total_sz += os.path.getsize(os.path.join(root, f))
                            except Exception:
                                pass
                        found.append({
                            "id": mid,
                            "state": "not-loaded",
                            "type": "llm",
                            "arch": "mlx",
                            "quantization": None,
                            "max_context": None,
                            "loaded_context": None,
                            "publisher": rel_dir.split(os.sep)[0],
                            "size_bytes": total_sz or None,
                            "estimated_mb": int(round((total_sz * 1.15) / (1024 * 1024))) if total_sz else None,
                            "estimate_source": "disk-scan",
                        })
                    dirs[:] = []
        except Exception:
            pass
    return found


def lms_models(force=False):
    now = time.monotonic()
    if not force:
        with _CACHE_LOCK:
            ttl = 5.0 if _LMS_MODELS_CACHE["data"] else 1.0
            if (now - _LMS_MODELS_CACHE["at"]) < ttl:
                return list(_LMS_MODELS_CACHE["data"])
    raw_items = None
    for endpoint in ("/api/v0/models", "/v1/models"):
        conn = None
        try:
            conn = http.client.HTTPConnection(HOST, 1234, timeout=1.5)
            conn.request("GET", endpoint)
            resp = conn.getresponse()
            body = resp.read()
            if resp.status == 200:
                parsed = json.loads(body)
                data = parsed.get("data", []) if isinstance(parsed, dict) else []
                if isinstance(data, list) and (data or endpoint == "/v1/models"):
                    raw_items = data
                    break
        except Exception:
            pass
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass
    out = []
    seen_ids = set()
    seen_basenames = set()
    for m in (raw_items or []):
        if not isinstance(m, dict):
            continue
        mid = m.get("id")
        if not mid:
            continue
        try:
            entry = model_est.model_entry(mid) or {}
            est = model_est.estimate_model(mid, 8192, 1)
        except Exception:
            entry = {}
            est = {"estimate_mb": None, "source": "unavailable"}
        seen_ids.add(mid.lower())
        seen_basenames.add(mid.rsplit("/", 1)[-1].lower())
        out.append({
            "id": mid, "state": m.get("state"),
            "type": m.get("type"), "arch": m.get("arch"),
            "quantization": m.get("quantization"),
            "max_context": m.get("max_context_length"),
            "loaded_context": m.get("loaded_context_length"),
            "publisher": m.get("publisher"),
            "size_bytes": entry.get("size_bytes"),
            "estimated_mb": est.get("estimate_mb"),
            "estimate_source": est.get("source"),
        })
    for dm in _discover_disk_models():
        dmid = dm["id"].lower()
        dbase = dmid.rsplit("/", 1)[-1]
        if dmid not in seen_ids and dbase not in seen_basenames:
            seen_ids.add(dmid)
            seen_basenames.add(dbase)
            out.append(dm)
    with _CACHE_LOCK:
        _LMS_MODELS_CACHE["at"] = time.monotonic()
        _LMS_MODELS_CACHE["data"] = list(out)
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
                 ".webp": "image/webp", ".heic": "image/heic", ".gif": "image/gif",
                 ".wav": "audio/wav", ".mp3": "audio/mpeg", ".m4a": "audio/mp4",
                 ".flac": "audio/flac", ".ogg": "audio/ogg",
                 ".mp4": "video/mp4", ".mov": "video/quicktime", ".m4v": "video/x-m4v",
                 ".webm": "video/webm", ".pdf": "application/pdf",
                 ".txt": "text/plain", ".json": "application/json", ".md": "text/markdown",
                 ".py": "text/x-python", ".csv": "text/csv", ".log": "text/plain"}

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
    c = None
    try:
        c = db()
        row = c.execute("SELECT gid,pid,at FROM gw_lock WHERE id=1").fetchone()
        if not row:
            return "free"
        return "held job=%s pid=%s" % (row["gid"], row["pid"])
    except Exception:
        return "free"
    finally:
        if c is not None:
            try:
                c.close()
            except Exception:
                pass


def worker_alive():
    for pid_path in (
        STUDIO + "/logs/run/worker.pid",
        STUDIO + "/logs/run/worker.singleton/pid",
        STUDIO + "/logs/run/worker.control.singleton/pid",
    ):
        try:
            with open(pid_path, "r", encoding="utf-8") as f:
                pid = int(f.read().strip())
            if pid > 0:
                os.kill(pid, 0)
                return True
        except Exception:
            continue
    return False


def probe(port, path, marker):
    """True if a loopback service answers with the expected marker (TTL-cached)."""
    key = (port, path, marker)
    now = time.monotonic()
    with _CACHE_LOCK:
        cached = _PROBE_CACHE.get(key)
        if cached and (now - cached[0]) < 3.5:
            return cached[1]
    ok = False
    conn = None
    try:
        conn = http.client.HTTPConnection(HOST, port, timeout=0.6)
        conn.request("GET", path)
        body = conn.getresponse().read().decode("utf-8", "replace")
        ok = marker in body
    except Exception:
        ok = False
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
    with _CACHE_LOCK:
        _PROBE_CACHE[key] = (time.monotonic(), ok)
    return ok


def _magnitude_bin():
    home = os.path.expanduser("~")
    for cand in (
        os.path.join(home, ".magnitude", "bin", "magnitude"),
        "/Applications/Magnitude.app/Contents/Resources/magnitude",
        "/Applications/Magnitude.app/Contents/MacOS/magnitude",
        "/opt/homebrew/bin/magnitude",
        "/usr/local/bin/magnitude",
    ):
        if os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    return None


def _invalidate_magnitude_caches():
    with _CACHE_LOCK:
        _MAGNITUDE_LOADED_CACHE["at"] = 0.0
        _PROBE_CACHE.pop(("magnitude_running", MAGNITUDE_PORT), None)


def _magnitude_running(force=False):
    key = ("magnitude_running", MAGNITUDE_PORT)
    now = time.monotonic()
    if not force:
        with _CACHE_LOCK:
            cached = _PROBE_CACHE.get(key)
            if cached and (now - cached[0]) < 3.5:
                return cached[1]
    ok = False
    for path in ("/inference/v1/models", "/"):
        conn = None
        try:
            conn = http.client.HTTPConnection(HOST, MAGNITUDE_PORT, timeout=0.6)
            conn.request("GET", path)
            resp = conn.getresponse()
            resp.read()
            if 200 <= resp.status < 400:
                ok = True
                break
        except Exception:
            pass
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass
    with _CACHE_LOCK:
        _PROBE_CACHE[key] = (time.monotonic(), ok)
    return ok


_MAGNITUDE_LOADED_CACHE = {"at": 0.0, "data": []}


def _parse_magnitude_loaded_json(raw_obj):
    active_states = {"loaded", "active", "running", "ready", "serving"}
    found_signal = False
    loaded = []
    seen = set()

    def _add(val):
        s = str(val or "").strip()
        if s and s.lower() not in ("none", "null") and s not in seen:
            seen.add(s)
            loaded.append(s)

    def _extract_id(val):
        if isinstance(val, str):
            return val
        if isinstance(val, dict):
            for k in ("id", "modelId", "model_id", "model", "name"):
                if isinstance(val.get(k), str) and val[k].strip():
                    return val[k]
        return None

    def _inspect_item(item):
        nonlocal found_signal
        if not isinstance(item, dict):
            return
        has_state = False
        is_loaded = False
        for bk in ("loaded", "isLoaded", "is_loaded", "active", "isActive", "is_active"):
            if isinstance(item.get(bk), bool):
                has_state = True
                if item[bk]:
                    is_loaded = True
        for sk in ("state", "status", "runtimeStatus", "runtime_status", "runtimeState", "runtime_state", "residency", "residencyState", "residency_state"):
            v = item.get(sk)
            if isinstance(v, str):
                has_state = True
                if v.strip().lower() in active_states:
                    is_loaded = True
            elif isinstance(v, dict):
                for nk in ("state", "status", "phase"):
                    if isinstance(v.get(nk), str):
                        has_state = True
                        if v[nk].strip().lower() in active_states:
                            is_loaded = True
                if isinstance(v.get("loaded"), bool):
                    has_state = True
                    if v["loaded"]:
                        is_loaded = True
        if has_state:
            found_signal = True
            if is_loaded:
                _add(_extract_id(item))

    def _inspect_dict(d):
        nonlocal found_signal
        for sk in ("activeModel", "active_model", "loadedModel", "loaded_model", "currentModel", "current_model"):
            if sk in d:
                found_signal = True
                if d[sk] is not None:
                    _add(_extract_id(d[sk]))
        for lk in ("loadedModels", "loaded_models", "activeModels", "active_models"):
            if isinstance(d.get(lk), list):
                found_signal = True
                for elem in d[lk]:
                    _add(_extract_id(elem))
        for ck in ("models", "data", "items"):
            if isinstance(d.get(ck), list):
                for elem in d[ck]:
                    _inspect_item(elem)
        for nk in ("residency", "runtime", "inference", "service", "engine"):
            if isinstance(d.get(nk), dict):
                _inspect_dict(d[nk])

    if isinstance(raw_obj, dict):
        _inspect_dict(raw_obj)
    elif isinstance(raw_obj, list):
        if not raw_obj:
            return []
        for elem in raw_obj:
            _inspect_item(elem)
    return loaded if found_signal else None


def _match_display_label_to_available(label, available):
    if not label:
        return None
    clean = re.split(r"\s+[—–-]\s+|\s+·\s+", label, maxsplit=1)[0].strip()
    low = clean.lower()
    if not clean or low in ("none", "no", "idle", "-", "n/a"):
        return None
    first_tok = (clean.split() or [""])[0].strip("()[],\"'")
    if first_tok and _valid_magnitude_id(first_tok) and ("/" in first_tok or ":" in first_tok or first_tok == clean) and (not available or first_tok in available):
        return first_tok
    if available:
        tokens = [t for t in re.findall(r"[a-z0-9.]+", low) if len(t) >= 2]
        best_id, best_score = None, 0
        for cid in available:
            clow = cid.lower()
            if tokens and all(t in clow for t in tokens):
                score = sum(len(t) for t in tokens)
                if score > best_score:
                    best_score = score
                    best_id = cid
        if best_id:
            return best_id
    slug = re.sub(r"[^A-Za-z0-9._/:@-]+", "-", clean).strip("-")
    return slug if _valid_magnitude_id(slug) else None


def _parse_magnitude_loaded_status_text(output, available=None):
    output = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", str(output or ""))
    low_all = str(output or "").lower()
    if any(k in low_all for k in ("no active model", "no model loaded", "active model: none", "loaded model: none")):
        return []
    found = []
    seen = set()
    for raw in str(output or "").splitlines():
        line = raw.strip()
        low = line.lower()
        for prefix in ("active model:", "loaded model:", "current model:", "model:"):
            idx = low.find(prefix)
            if idx >= 0:
                rest = line[idx + len(prefix):].strip()
                matched = _match_display_label_to_available(rest, available)
                if matched and matched not in seen:
                    seen.add(matched)
                    found.append(matched)
    lines = [l.strip() for l in str(output or "").splitlines()]
    for i, line in enumerate(lines):
        if line.lower() in ("current model", "active model", "loaded model"):
            for nxt in lines[i + 1:]:
                if not nxt:
                    continue
                matched = _match_display_label_to_available(nxt, available)
                if matched and matched not in seen:
                    seen.add(matched)
                    found.append(matched)
                break
    return found


def _parse_magnitude_loaded_list_text(output):
    found = []
    seen = set()
    active_re = re.compile(r"\b(loaded|active|running|serving)\b", re.IGNORECASE)
    inactive_re = re.compile(r"\b(not\s+loaded|unloaded|stopped|downloaded|available|idle)\b", re.IGNORECASE)
    for raw in str(output or "").splitlines():
        trimmed = raw.strip()
        if not trimmed or trimmed.startswith(("─", "=", "--")):
            continue
        if not active_re.search(trimmed) or inactive_re.search(trimmed):
            continue
        line = trimmed.lstrip("*•>✓ ")
        parts = [p for p in re.split(r"[\s|]+", line) if p]
        if not parts:
            continue
        cand = parts[0].strip("*•[](),")
        if len(cand) >= 3 and _valid_magnitude_id(cand) and any(ch in cand for ch in ("/", "-", ".", ":")):
            if cand not in seen:
                seen.add(cand)
                found.append(cand)
    return found


def _magnitude_available_models():
    """Returns ALL models available on disk / discovered by Magnitude (not necessarily loaded in memory)."""
    conn = None
    try:
        conn = http.client.HTTPConnection(HOST, MAGNITUDE_PORT, timeout=1.2)
        conn.request("GET", "/inference/v1/models")
        resp = conn.getresponse()
        body = resp.read()
        if resp.status == 200:
            parsed = json.loads(body)
            data = parsed.get("data", []) if isinstance(parsed, dict) else []
            if isinstance(data, list):
                return [str(m.get("id")) for m in data if isinstance(m, dict) and m.get("id")]
    except Exception:
        pass
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
    return []


def _magnitude_models(force=False):
    """Returns ONLY models currently loaded/resident in memory on Magnitude (typically 0 or 1)."""
    now = time.monotonic()
    if not force:
        with _CACHE_LOCK:
            if (now - _MAGNITUDE_LOADED_CACHE["at"]) < 8.0:
                return list(_MAGNITUDE_LOADED_CACHE["data"])
    loaded = []
    conn = None
    http_parsed = None
    try:
        conn = http.client.HTTPConnection(HOST, MAGNITUDE_PORT, timeout=1.2)
        conn.request("GET", "/inference/v1/models")
        resp = conn.getresponse()
        body = resp.read()
        if resp.status == 200:
            http_parsed = _parse_magnitude_loaded_json(json.loads(body))
    except Exception:
        pass
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
    if http_parsed is not None:
        loaded = http_parsed
    else:
        mbin = _magnitude_bin()
        if mbin:
            resolved = None
            for args in ([mbin, "status", "--json"], [mbin, "models", "list", "--json"]):
                try:
                    p = subprocess.run(args, capture_output=True, text=True, timeout=4)
                    if p.returncode == 0 and p.stdout.strip():
                        parsed = _parse_magnitude_loaded_json(json.loads(p.stdout))
                        if parsed is not None:
                            resolved = parsed
                            break
                except Exception:
                    pass
            if resolved is not None:
                loaded = resolved
            else:
                try:
                    p = subprocess.run([mbin, "status"], capture_output=True, text=True, timeout=4)
                    if p.returncode == 0:
                        loaded = _parse_magnitude_loaded_status_text(p.stdout, available=_magnitude_available_models())
                except Exception:
                    pass
                if not loaded:
                    try:
                        p = subprocess.run([mbin, "models", "list"], capture_output=True, text=True, timeout=4)
                        if p.returncode == 0:
                            loaded = _parse_magnitude_loaded_list_text(p.stdout)
                    except Exception:
                        pass
                if not loaded:
                    try:
                        p = subprocess.run([mbin, "hardware"], capture_output=True, text=True, timeout=4)
                        if p.returncode == 0:
                            loaded = _parse_magnitude_loaded_status_text(p.stdout, available=_magnitude_available_models())
                    except Exception:
                        pass
    with _CACHE_LOCK:
        _MAGNITUDE_LOADED_CACHE["at"] = time.monotonic()
        _MAGNITUDE_LOADED_CACHE["data"] = list(loaded)
    return loaded


def _parse_magnitude_cli_models(output):
    header_words = {"model", "id", "name", "models", "size", "quant", "status", "source", "local", "available", "no", "none", "---"}
    ids = []
    seen = set()
    for raw in str(output or "").splitlines():
        trimmed = raw.strip()
        if not trimmed or trimmed.startswith(("─", "=", "--")):
            continue
        line = trimmed.lstrip("*•>✓ ")
        parts = [p for p in re.split(r"[\s|]+", line) if p]
        if not parts:
            continue
        cand = parts[0].strip("*•[](),")
        if len(cand) < 3 or cand.lower() in header_words:
            continue
        if any(ch in cand for ch in ("/", "-", ".", ":")):
            if cand not in seen:
                seen.add(cand)
                ids.append(cand)
    return ids


def _match_magnitude_model(requested, available):
    trimmed = str(requested or "").strip()
    if not trimmed or not available:
        return trimmed
    if trimmed in available:
        return trimmed
    lower_req = trimmed.lower()
    for item in available:
        if item.lower() == lower_req:
            return item
    def _norm(s):
        tail = s.rsplit("/", 1)[-1]
        base = tail.split(":", 1)[0]
        clean = base.split("@", 1)[0]
        return clean.lower().replace("_", "-")
    norm_req = _norm(trimmed)
    if not norm_req:
        return trimmed
    for item in available:
        if _norm(item) == norm_req:
            return item
    for item in available:
        n = _norm(item)
        if n and (norm_req in n or n in norm_req):
            return item
    return trimmed


def _magnitude_status():
    mbin = _magnitude_bin()
    version = ""
    if mbin:
        try:
            p = subprocess.run([mbin, "--version"], capture_output=True, text=True, timeout=3)
            version = (p.stdout or p.stderr or "").strip().splitlines()[0] if (p.stdout or p.stderr) else ""
        except Exception:
            pass
    running = _magnitude_running(force=True)
    models = _magnitude_models(force=True) if running else []
    available_models = _magnitude_available_models() if running else []
    base = f"http://127.0.0.1:{MAGNITUDE_PORT}"
    return {
        "installed": bool(mbin),
        "binary": mbin,
        "version": version,
        "running": running,
        "models": models,
        "available_models": available_models,
        "port": MAGNITUDE_PORT,
        "base_url": base,
        "openai_url": f"{base}/inference/v1",
        "anthropic_url": f"{base}/inference/anthropic",
    }


_MAGNITUDE_FOLDERS = {"lm-studio", "huggingface-cache", "ollama", "llama-cpp"}
_MAGNITUDE_HARNESSES = {"claude-code", "codex", "opencode", "cline", "pi", "hermes", "openclaw", "oh-my-pi"}


def _valid_magnitude_id(val):
    s = str(val or "").strip()
    return bool(s) and not s.startswith("-") and bool(re.match(r"^[A-Za-z0-9._/:@-]{1,160}$", s))


def _benchmark_magnitude_model(model=""):
    active = _magnitude_models()
    target = _match_magnitude_model(model, active) if model else (active[0] if active else "")
    if not target:
        return False, 400, "No active optimized model to benchmark. Load a model in Optimized Mode first."
    payload = json.dumps({
        "model": target,
        "messages": [{"role": "user", "content": "Count from 1 to 20 separated by spaces. Output only the numbers."}],
        "max_tokens": 64,
        "temperature": 0.0,
        "stream": False,
    }).encode("utf-8")
    t0 = time.monotonic()
    conn = None
    try:
        conn = http.client.HTTPConnection(HOST, MAGNITUDE_PORT, timeout=60)
        conn.request("POST", "/inference/v1/chat/completions", body=payload, headers={"Content-Type": "application/json"})
        resp = conn.getresponse()
        raw = resp.read()
        dt_s = max(0.001, time.monotonic() - t0)
        if resp.status != 200:
            return False, resp.status, f"Benchmark HTTP {resp.status}: {raw.decode('utf-8', 'replace')[:300]}"
        obj = json.loads(raw)
        usage = obj.get("usage") if isinstance(obj, dict) else {}
        comp = int((usage or {}).get("completion_tokens") or 0)
        if comp <= 0:
            txt = ""
            choices = obj.get("choices") or []
            if choices and isinstance(choices[0], dict):
                txt = str((choices[0].get("message") or {}).get("content") or "")
            comp = max(1, len(txt.split()))
        tps = round(comp / dt_s, 2)
        summary = f"Model: {target}\nLatency: {int(dt_s * 1000)} ms | Output: {comp} tokens | Speed: {tps} tok/s (tiered VRAM/RAM/NVMe)"
        return True, 0, summary
    except Exception as exc:
        return False, 502, f"Benchmark failed: {exc}"
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def _magnitude_action(action, model="", extra=""):
    cli = os.path.join(_REPO_ROOT, "scripts", "ai-studio-candidate" if os.environ.get("AI_STUDIO_CANDIDATE") == "1" else "ai-studio")
    env = os.environ.copy()
    home = os.path.expanduser("~")
    env["PATH"] = f"/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:{home}/.magnitude/bin:{home}/.lmstudio/bin:{home}/.local/bin"
    env["AI_STUDIO_MAGNITUDE_PORT"] = str(MAGNITUDE_PORT)
    if action == "benchmark":
        return _benchmark_magnitude_model(model)
    if action in ("install", "start", "stop", "restart", "status"):
        timeout = 180 if action == "install" else 30
        p = subprocess.run([cli, "magnitude", action], capture_output=True, text=True, timeout=timeout, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    mbin = _magnitude_bin()
    if not mbin:
        return False, 127, "Optimization runtime CLI not installed. Click Install Engine first."
    cmd_map = {
        "hardware": [mbin, "hardware"],
        "recommend": [mbin, "models", "recommend"],
        "models_list": [mbin, "models", "list", "--all"],
        "families": [mbin, "models", "families"],
        "folders_list": [mbin, "models", "folders", "list"],
        "enable_lm_studio": [mbin, "models", "folders", "enable", "lm-studio"],
        "connections_list": [mbin, "connections", "list"],
        "connections_sync": [mbin, "connections", "sync"],
        "update_check": [mbin, "update", "check"],
        "update_install": [mbin, "update"],
    }
    if action in cmd_map:
        timeout = 180 if action == "update_install" else 45
        p = subprocess.run(cmd_map[action], capture_output=True, text=True, timeout=timeout, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action in ("enable_folder", "disable_folder"):
        folder = str(model or extra or "").strip().lower()
        if folder not in _MAGNITUDE_FOLDERS:
            return False, 400, "Unsupported folder source (allowed: lm-studio, huggingface-cache, ollama, llama-cpp)"
        sub = "enable" if action == "enable_folder" else "disable"
        p = subprocess.run([mbin, "models", "folders", sub, folder], capture_output=True, text=True, timeout=30, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action in ("connections_connect", "connections_remove"):
        harness = str(model or extra or "").strip().lower()
        if harness not in _MAGNITUDE_HARNESSES:
            return False, 400, "Unsupported agent harness"
        sub = "connect" if action == "connections_connect" else "remove"
        p = subprocess.run([mbin, "connections", sub, harness], capture_output=True, text=True, timeout=45, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action == "search":
        query = str(model or extra or "").strip()
        if not query or query.startswith("-") or len(query) > 120 or not re.match(r"^[A-Za-z0-9._/:@ -]{1,120}$", query):
            return False, 400, "Invalid search query"
        p = subprocess.run([mbin, "models", "search", query, "--limit", "12"], capture_output=True, text=True, timeout=45, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action in ("show", "cancel", "remove"):
        if not _valid_magnitude_id(model):
            return False, 400, "Invalid model identifier"
        sub = {"show": "show", "cancel": "cancel", "remove": "rm"}[action]
        p = subprocess.run([mbin, "models", sub, str(model).strip()], capture_output=True, text=True, timeout=45, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action == "drafter":
        drafter_val = str(extra or "auto").strip()
        if not _valid_magnitude_id(model) or not _valid_magnitude_id(drafter_val):
            return False, 400, "Invalid model or drafter identifier"
        p = subprocess.run([mbin, "models", "drafter", str(model).strip(), drafter_val], capture_output=True, text=True, timeout=45, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action == "unload":
        model = str(model or "").strip()
        cmd = [mbin, "models", "stop"]
        if model:
            if not _valid_magnitude_id(model):
                return False, 400, "Invalid model identifier"
            cmd.append(_match_magnitude_model(model, _magnitude_models()))
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=45, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    if action in ("pull", "load"):
        model = str(model or "").strip()
        if not _valid_magnitude_id(model):
            return False, 400, "Invalid model identifier"
        if action == "load":
            if not _magnitude_running():
                subprocess.run([cli, "magnitude", "start"], capture_output=True, text=True, timeout=30, env=env)
            for folder in ("lm-studio", "huggingface-cache"):
                try:
                    subprocess.run([mbin, "models", "folders", "enable", folder], capture_output=True, text=True, timeout=15, env=env)
                except Exception:
                    pass
            candidates = list(_magnitude_models(force=True)) + list(_magnitude_available_models())
            try:
                lp = subprocess.run([mbin, "models", "list", "--all"], capture_output=True, text=True, timeout=15, env=env)
                if lp.returncode == 0:
                    candidates.extend(_parse_magnitude_cli_models(lp.stdout))
            except Exception:
                pass
            model = _match_magnitude_model(model, candidates)
        sub = "pull" if action == "pull" else "load"
        timeout = 600 if action == "pull" else 90
        p = subprocess.run([mbin, "models", sub, model], capture_output=True, text=True, timeout=timeout, env=env)
        out = ((p.stdout or "") + ("\n" + p.stderr if p.stderr else "")).strip()
        return p.returncode == 0, p.returncode, out
    return False, 400, "Unsupported magnitude action"


def wait_worker():
    return worker_alive()


def status_payload():
    mem = live_memory()
    mode = read_json(CONFIG, {}).get("mode", "?")
    c = db()
    try:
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
    finally:
        c.close()
    models = lms_models()
    lms_ok = bool(models) or probe(1234, "/api/v0/models", '"data"')
    calc_ok = probe(CALC_PORT, "/healthz", '"ok": true')
    gw_ok = probe(GATEWAY_PORT, "/healthz", '"ok": true')
    music_ok = probe(8001, "/health", '"status":"ok"')
    magnitude_ok = _magnitude_running()
    return {
        "at": utc(), "mode": mode, "memory": mem, "disk": disk(),
        "models_available": len(models),
        "models_loaded": [m for m in models if m.get("state") == "loaded"],
        "active_jobs": active, "job_counts": counts,
        "approvals_pending": pending, "lock": lock_state(),
        "worker": worker_alive(), "leases_active": leases, "jobs_waiting": waiting,
        "services": {
            "lmstudio": lms_ok,
            "calc": calc_ok,
            "gateway": gw_ok,
            "music": music_ok,
            "magnitude": magnitude_ok,
        },
        "unavailable": {
            **({} if lms_ok else {
                "lmstudio": "LM Studio server not running on 127.0.0.1:1234; start with: lms server start --port 1234 --bind 127.0.0.1",
            }),
            **({} if music_ok else {
                "music": "ACE-Step server not running; start with: ai-studio music start",
            }),
        },
    }


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "StudioAPI/3"

    def setup(self):
        super().setup()
        try:
            self.request.settimeout(30)
        except Exception:
            pass

    def _begin_request(self):
        self.request_id = "req_" + secrets.token_hex(8)
        self._t0 = time.monotonic()
        self._started_at = utc()
        self._last_status = 200
        self._logged_asset_ids = []
        self._logged_requested_model = None
        self._logged_selected_model = None
        self._logged_provider = None
        self._logged_task_type = None
        self._logged_job_id = None
        self._logged_error_code = None
        self.client_id = None
        self.client_name = None
        self.device_id = None
        self.app_name = None
        self.platform = None
        self.credential_id = None
        self.rate_limit_rpm = 0

    def send_json(self, code, obj, extra_headers=None):
        self._last_status = code
        body = json.dumps(obj, default=str).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-store")
        if getattr(self, "request_id", None):
            self.send_header("X-Request-Id", self.request_id)
        for k, v in (extra_headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass

    _QUIET_POLL_PATHS = frozenset({
        "/healthz", "/api/v1/requests", "/api/v1/activity/stream",
        "/api/status", "/api/models", "/api/jobs", "/api/leases",
        "/api/memory", "/api/usage", "/api/outputs", "/api/benchmarks",
        "/api/magnitude/status", "/api/whoami",
    })

    def _log_authenticated_request(self, method, path):
        if not getattr(self, "client_id", None):
            return
        code = int(getattr(self, "_last_status", 200))
        if path in ("/healthz", "/api/v1/requests", "/api/v1/activity/stream"):
            return
        if method == "GET" and code < 400 and path in self._QUIET_POLL_PATHS:
            return
        try:
            v1 = _get_v1()
            elapsed_ms = int((time.monotonic() - getattr(self, "_t0", time.monotonic())) * 1000)
            code = int(getattr(self, "_last_status", 200))
            status = "completed" if code < 400 else ("denied" if code in (401, 403, 429) else "failed")
            v1.auth.log_request(
                request_id=self.request_id,
                client_id=self.client_id,
                client_name=self.client_name or "unknown",
                device_id=self.device_id,
                app_name=self.app_name,
                platform=self.platform,
                credential_id=self.credential_id,
                source_ip=(self.client_address[0] if self.client_address else None),
                method=method,
                endpoint=path,
                requested_model=getattr(self, "_logged_requested_model", None),
                selected_model=getattr(self, "_logged_selected_model", None),
                provider=getattr(self, "_logged_provider", None),
                task_type=getattr(self, "_logged_task_type", None),
                job_id=getattr(self, "_logged_job_id", None),
                status_code=code,
                status=status,
                exec_ms=elapsed_ms,
                asset_ids=getattr(self, "_logged_asset_ids", None),
                error_code=getattr(self, "_logged_error_code", None),
                started_at=getattr(self, "_started_at", None),
            )
        except Exception:
            pass

    def cookie_token(self):
        for part in self.headers.get("Cookie", "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "studio_session":
                return v
        return None

    def authed(self):
        self.client_scopes = ""
        self._rate_limited = False
        sess = self.cookie_token()
        with _SESSIONS_LOCK:
            sess_ok = bool(sess and sess in SESSIONS and SESSIONS[sess] > time.time())
        if sess_ok:
            self.client_id = "master"
            self.client_name = "AI Studio (web)"
            self.app_name = "AI Studio Web"
            self.platform = "macos"
            self.client_scopes = "*"
            return True
        h = self.headers.get("Authorization", "")
        if not h.startswith("Bearer "):
            return False
        supplied = h[len("Bearer "):].strip()
        real = token()
        if real and hmac.compare_digest(supplied, real):
            self.client_id = "master"
            self.client_name = self.headers.get("X-Studio-Client", "local")
            self.app_name = self.headers.get("X-Studio-App", "AI Studio Master")
            self.platform = "macos"
            self.client_scopes = "*"
            return True
        digest = hashlib.sha256(supplied.encode()).hexdigest()
        with contextlib.closing(db()) as c:
            row = c.execute("SELECT id, name, scopes FROM api_clients WHERE token_sha256=? AND revoked=0",
                            (digest,)).fetchone()
            if row:
                c.execute("UPDATE api_clients SET last_used_at=? WHERE token_sha256=?",
                          (utc(), digest))
                c.commit()
        if row:
            self.client_id = row["id"]
            # Strictly ignore caller-supplied X-Studio-Client for scoped tokens (anti-spoofing).
            self.client_name = row["name"]
            self.client_scopes = row["scopes"] or "status:read"
            try:
                v1 = _get_v1()
                meta = v1.auth.get_device_meta(self.client_id)
                if meta:
                    exp = meta.get("expires_at")
                    if exp and exp < utc():
                        return False
                    self.device_id = meta.get("device_id")
                    self.app_name = meta.get("app_name")
                    self.platform = meta.get("platform")
                    self.credential_id = meta.get("credential_id")
                    self.rate_limit_rpm = int(meta.get("rate_limit_rpm") or 0)
                    if self.client_address:
                        v1.auth.touch_client_ip(self.client_id, self.client_address[0])
                    if self.rate_limit_rpm > 0:
                        allowed, retry = v1.auth.limiter.allow(self.client_id, self.rate_limit_rpm)
                        if not allowed:
                            self._rate_limited = True
                            self._retry_after = retry
                            return False
            except Exception:
                pass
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
        with _SESSIONS_LOCK:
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
        self._begin_request()
        path = self.path.split("?")[0]

        if not self.host_ok():
            return self.reject_host()

        if path == "/healthz":
            return self.send_json(200, {"ok": True, "worker": worker_alive(),
                                        "lock": lock_state(), "api_version": "v1"})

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
                "style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; "
                "frame-src 'none'")
            self.end_headers()
            self.wfile.write(html_body)
            return

        try:
            is_authed = self.authed()
        except Exception as exc:
            return self.send_json(503, {"ok": False, "error": f"auth unavailable: {type(exc).__name__}"})
        if not is_authed:
            if getattr(self, "_rate_limited", False):
                self._logged_error_code = "RATE_LIMITED"
                self.send_json(429, {"ok": False, "error": "rate limit exceeded", "code": "RATE_LIMITED"},
                               {"Retry-After": str(getattr(self, "_retry_after", 10))})
                self._log_authenticated_request("GET", path)
                return
            return self.send_json(401, {"ok": False, "error": "unauthorized"})

        try:
            if path.startswith("/api/v1/"):
                if _get_v1().handle_get(self, path):
                    return
                return self.send_json(404, {"ok": False, "error": "unknown v1 path"})
            return self._do_get_legacy(path)
        except Exception as exc:
            self._logged_error_code = "INTERNAL_ERROR"
            try:
                self.send_json(500, {"ok": False, "error": f"internal error: {type(exc).__name__}"})
            except Exception:
                pass
        finally:
            self._log_authenticated_request("GET", path)

    def _do_get_legacy(self, path):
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
            qs = parse_qs(urlparse(self.path).query)
            q = qs.get("task", [""])[0]
            override = qs.get("override", [""])[0] or None
            mem = live_memory()
            live = lms_models()
            installed_ids = [m["id"] for m in live if m.get("id")] if live else None
            resident_ids = [m["id"] for m in live if m.get("state") == "loaded" and m.get("id")]
            decision = studio_router.route(
                q,
                int(mem.get("admission_mb", 0) or 0),
                read_json(CONFIG, {}).get("mode", "balanced"),
                override=override,
                installed_models=installed_ids,
                resident_models=resident_ids,
            )
            return self.send_json(200, {"ok": True, "decision": decision})

        if path == "/api/diagnostics":
            if self.scope_denied("status:read"): return
            export_flag = self.param("export", "0") in ("1", "true", "yes")
            probe_flag = self.param("probe", "1") not in ("0", "false", "no")
            bundle = studio_diagnostics.collect_diagnostics(
                studio_root=STUDIO, db_path=DB, probe_services=probe_flag
            )
            if export_flag:
                bundle["exported_path"] = studio_diagnostics.export_diagnostics(bundle, studio_root=STUDIO)
            return self.send_json(200, {"ok": True, "diagnostics": bundle})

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
                                        "current": live_memory(),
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
                rows = [{**dict(r), "status": r["state"]} for r in c.execute(
                    "SELECT * FROM jobs ORDER BY created_at DESC LIMIT 50")]
            else:
                rows = [{**dict(r), "status": r["state"]} for r in c.execute(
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
                job_obj = {**dict(row), "status": row["state"]}
                if row["state"] in ("COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"):
                    return self.send_json(200, {"ok": True, "job": job_obj, "timed_out": False})
                if time.time() >= end:
                    return self.send_json(200, {"ok": True, "job": job_obj, "timed_out": True})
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
            job_obj = {**dict(row), "status": row["state"]}
            return self.send_json(200, {"ok": True, "job": job_obj, "events": ev,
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

        if path == "/api/magnitude/status":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "magnitude": _magnitude_status()})

        if path == "/api/storage":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True,
                                        "storage": read_json(STUDIO + "/logs/storage.json", {}),
                                        "disk": disk()})

        if path == "/api/hardware/profile":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "hardware": model_discovery.detect_hardware_profile()})

        if path == "/api/discovery/catalog":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, **model_discovery.get_catalog_payload()})

        if path == "/api/discovery/search":
            if self.scope_denied("status:read"): return
            q = self.param("q", "").strip()
            limit = self.int_param("limit", 20, 1, 50)
            pipeline = self.param("pipeline", "").strip()
            res = model_discovery.search_hf_live(query=q, limit=limit, filter_tag=pipeline)
            return self.send_json(200, {"ok": True, **res})

        if path == "/api/discovery/variants":
            if self.scope_denied("status:read"): return
            repo_id = self.param("repo", "").strip()
            if not repo_id or "/" not in repo_id or not valid_model(repo_id):
                return self.send_json(400, {"ok": False, "error": "valid repo=owner/name required"})
            res = model_discovery.resolve_repo_variants(repo_id)
            return self.send_json(200, {"ok": True, **res})

        if path == "/api/advanced/backends":
            if self.scope_denied("status:read"): return
            hw = model_discovery.detect_hardware_profile()
            return self.send_json(200, {
                "ok": True,
                "hardware": hw,
                "magnitude": advanced_inference.MagnitudeAdapter().detect_installation(),
                "backends": advanced_inference.get_backend_capability_matrix(hw),
            })

        if path == "/api/advanced/recommend":
            if self.scope_denied("status:read"): return
            mid = self.param("model_id", "gemma-4-12b-q4").strip()
            override = self.param("backend", "").strip() or None
            return self.send_json(200, {
                "ok": True,
                "recommendation": advanced_inference.recommend_backend_for_model(mid, manual_override=override),
            })

        if path == "/api/advanced/optimizers":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "optimizers": advanced_inference.get_optimization_registry()})

        if path == "/api/advanced/moe":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "moe_models": advanced_inference.MOE_CATALOG})

        if path == "/api/advanced/trending":
            if self.scope_denied("status:read"): return
            return self.send_json(200, {"ok": True, "repositories": advanced_inference.TRENDING_REPOS})

        if path == "/api/advanced/lab/candidates":
            if self.scope_denied("status:read"): return
            mid = self.param("model_id", "gemma-4-12b-q4").strip()
            return self.send_json(200, {"ok": True, **advanced_inference.build_lab_candidates(mid)})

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
        dirfd = None
        try:
            dirfd = os.open(base, os.O_RDONLY)
            fd = os.open(rel, os.O_RDONLY | os.O_NOFOLLOW, dir_fd=dirfd)
        except Exception:
            if dirfd is not None:
                try:
                    os.close(dirfd)
                except Exception:
                    pass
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

    # ---------------------------------------------------------------- POST / PATCH / DELETE
    def do_PATCH(self):
        self._begin_request()
        path = self.path.split("?")[0]
        if not self.host_ok():
            return self.reject_host()
        if not self.origin_ok():
            return self.send_json(403, {"ok": False, "error": "cross-origin rejected"})
        try:
            is_authed = self.authed()
        except Exception as exc:
            return self.send_json(503, {"ok": False, "error": f"auth unavailable: {type(exc).__name__}"})
        if not is_authed:
            if getattr(self, "_rate_limited", False):
                return self.send_json(429, {"ok": False, "error": "rate limit exceeded"},
                                      {"Retry-After": str(getattr(self, "_retry_after", 10))})
            return self.send_json(401, {"ok": False, "error": "unauthorized"})
        if not self.mutate_ok():
            return self.send_json(403, {"ok": False, "error": "missing X-Studio-Request"})
        try:
            if path.startswith("/api/v1/") and _get_v1().handle_patch(self, path):
                return
            return self.send_json(404, {"ok": False, "error": "unknown path"})
        except Exception as exc:
            self._logged_error_code = "INTERNAL_ERROR"
            try:
                self.send_json(500, {"ok": False, "error": f"internal error: {type(exc).__name__}"})
            except Exception:
                pass
        finally:
            self._log_authenticated_request("PATCH", path)

    def do_DELETE(self):
        self._begin_request()
        path = self.path.split("?")[0]
        if not self.host_ok():
            return self.reject_host()
        if not self.origin_ok():
            return self.send_json(403, {"ok": False, "error": "cross-origin rejected"})
        try:
            is_authed = self.authed()
        except Exception as exc:
            return self.send_json(503, {"ok": False, "error": f"auth unavailable: {type(exc).__name__}"})
        if not is_authed:
            if getattr(self, "_rate_limited", False):
                return self.send_json(429, {"ok": False, "error": "rate limit exceeded"},
                                      {"Retry-After": str(getattr(self, "_retry_after", 10))})
            return self.send_json(401, {"ok": False, "error": "unauthorized"})
        if not self.mutate_ok():
            return self.send_json(403, {"ok": False, "error": "missing X-Studio-Request"})
        try:
            if path.startswith("/api/v1/") and _get_v1().handle_delete(self, path):
                return
            return self.send_json(404, {"ok": False, "error": "unknown path"})
        except Exception as exc:
            self._logged_error_code = "INTERNAL_ERROR"
            try:
                self.send_json(500, {"ok": False, "error": f"internal error: {type(exc).__name__}"})
            except Exception:
                pass
        finally:
            self._log_authenticated_request("DELETE", path)

    def do_POST(self):
        self._begin_request()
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
                sess = secrets.token_urlsafe(24)
                with _SESSIONS_LOCK:
                    for k in [k for k, exp in SESSIONS.items() if exp <= now_ts]:
                        SESSIONS.pop(k, None)
                    if len(SESSIONS) >= 256:
                        for k, _ in sorted(SESSIONS.items(), key=lambda kv: kv[1])[:len(SESSIONS) - 255]:
                            SESSIONS.pop(k, None)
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

        if path == "/api/v1/pairing/claim":
            if not self.mutate_ok():
                return self.send_json(403, {"ok": False, "error": "missing X-Studio-Request"})
            body = self.body() or {}
            code = str(body.get("pairing_code") or "").strip()
            if not code:
                return self.send_json(400, {"ok": False, "error": "pairing_code required"})
            try:
                claimed = _get_v1().auth.claim_pairing(
                    pairing_code=code,
                    source_ip=(self.client_address[0] if self.client_address else None),
                    token_ttl_days=body.get("token_ttl_days"),
                )
                return self.send_json(201, {"ok": True, **claimed})
            except ValueError as exc:
                return self.send_json(401, {"ok": False, "error": str(exc)})

        try:
            is_authed = self.authed()
        except Exception as exc:
            return self.send_json(503, {"ok": False, "error": f"auth unavailable: {type(exc).__name__}"})
        if not is_authed:
            if getattr(self, "_rate_limited", False):
                self._logged_error_code = "RATE_LIMITED"
                self.send_json(429, {"ok": False, "error": "rate limit exceeded", "code": "RATE_LIMITED"},
                               {"Retry-After": str(getattr(self, "_retry_after", 10))})
                self._log_authenticated_request("POST", path)
                return
            return self.send_json(401, {"ok": False, "error": "unauthorized"})
        if not self.mutate_ok():
            return self.send_json(403, {"ok": False,
                                        "error": "missing X-Studio-Request"})

        try:
            if path.startswith("/api/v1/"):
                if _get_v1().handle_post(self, path):
                    return
                return self.send_json(404, {"ok": False, "error": "unknown v1 path"})
            return self._do_post_legacy(path)
        except Exception as exc:
            self._logged_error_code = "INTERNAL_ERROR"
            try:
                self.send_json(500, {"ok": False, "error": f"internal error: {type(exc).__name__}"})
            except Exception:
                pass
        finally:
            self._log_authenticated_request("POST", path)

    def _do_post_legacy(self, path):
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

        if path == "/api/magnitude/action":
            if self.scope_denied("models:manage"): return
            body = self.body() or {}
            action = str(body.get("action") or "").strip()
            model = str(body.get("model") or "").strip()
            extra = str(body.get("extra") or "").strip()
            try:
                ok, code, output = _magnitude_action(action, model, extra)
            except subprocess.TimeoutExpired:
                _invalidate_magnitude_caches()
                return self.send_json(504, {"ok": False, "error": f"magnitude {action} timed out"})
            except OSError as exc:
                _invalidate_magnitude_caches()
                return self.send_json(502, {"ok": False, "error": f"magnitude {action} failed: {exc}"})
            _invalidate_magnitude_caches()
            return self.send_json(200 if ok else 400, {
                "ok": ok, "exit_code": code, "output": output, "magnitude": _magnitude_status()
            })

        if path == "/api/calc":
            if self.scope_denied("calculator:execute"): return
            body = self.body()
            if not isinstance(body, dict):
                return self.send_json(400, {"ok": False, "error": "json object required"})
            conn = None
            try:
                conn = http.client.HTTPConnection(HOST, CALC_PORT, timeout=10)
                conn.request("POST", "/calc", body=json.dumps(body),
                             headers={"Content-Type": "application/json",
                                      "Authorization": "Bearer " + token(),
                                      "X-Studio-Request": "1"})
                raw = conn.getresponse().read()
                return self.send_json(200, json.loads(raw))
            except Exception:
                return self.send_json(503, {"ok": False, "error": "calc service unavailable"})
            finally:
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:
                        pass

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

        if path == "/api/advanced/lab/benchmark":
            if self.scope_denied("models:manage"): return
            body = self.body() or {}
            mid = str(body.get("model_id") or "").strip() or None
            trials = max(1, min(5, int(body.get("trials") or 3)))
            max_tok = max(16, min(256, int(body.get("max_tokens") or 96)))
            port = int(body.get("port") or 1234)
            res = advanced_inference.run_live_local_benchmark(model_id=mid, trials=trials, max_tokens=max_tok, port=port)
            return self.send_json(200, {"ok": res.get("status") == "PASS", **res})

        if path == "/api/advanced/lab/profiles":
            if self.scope_denied("models:manage"): return
            body = self.body() or {}
            if not body.get("name"):
                return self.send_json(400, {"ok": False, "error": "profile name required"})
            saved = advanced_inference.save_optimization_profile(body)
            return self.send_json(201, {"ok": True, "profile": saved})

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
            self._logged_error_code = "UNSUPPORTED_CAPABILITY"
            return self.send_json(400, {"ok": False,
                                        "error": "unsupported capability"})
        required = CAP_SCOPES.get(cap)
        if required and self.scope_denied(required):
            self._logged_error_code = "MISSING_SCOPE"
            return
        model = str(data.get("model") or "")
        if not valid_model(model):
            return self.send_json(400, {"ok": False, "error": "bad model id"})
        raw_payload = data.get("payload") or {}
        if not isinstance(raw_payload, dict):
            return self.send_json(400, {"ok": False,
                                        "error": "payload must be object"})
        payload = dict(raw_payload)
        if "est_mb" in data:
            return self.send_json(400, {"ok": False,
                                        "error": "est_mb is server-owned and cannot be supplied"})
        # Safe authorized asset-to-model consumption bridge (zero raw server path exposure)
        input_asset_id = str(data.get("input_asset_id") or payload.get("input_asset_id") or "").strip()
        if input_asset_id:
            asset_cap_map = {
                "vision": ({"image"}, "image_path"),
                "image_edit": ({"image"}, "image_path"),
                "stt": ({"audio", "video"}, "audio_path"),
                "audio_op": ({"audio", "video"}, "audio_path"),
                "rag_ingest": ({"document"}, "path"),
            }
            if cap not in asset_cap_map:
                self._logged_error_code = "ASSET_UNSUPPORTED_FOR_CAPABILITY"
                return self.send_json(422, {"ok": False, "error": f"input_asset_id not supported for capability '{cap}'"})
            allowed_mods, target_key = asset_cap_map[cap]
            code, resolved = _get_v1().media.resolve_authorized_asset_for_job(
                input_asset_id,
                requester_client_id=getattr(self, "client_id", "master"),
                is_master=self.is_master(),
                allowed_modalities=allowed_mods,
            )
            if code != 200:
                self._logged_error_code = resolved.get("code")
                return self.send_json(code, resolved)
            payload[target_key] = resolved["path"]
            payload["input_asset_id"] = input_asset_id
            self._logged_asset_ids = [input_asset_id]
        if cap == "chat" and not model:
            cfg_routing = read_json(CONFIG, {}).get("routing", {})
            model = str(cfg_routing.get("simple_local") or "qwen3.8-9b-distill")
        if cap == "vision":
            if not model:
                cfg_routing = read_json(CONFIG, {}).get("routing", {})
                model = str(cfg_routing.get("image_understanding") or "gemma-4-12b-it-heretic")
            if "image_b64" in payload and payload.get("image_b64") is not None:
                raw_b64 = payload.get("image_b64")
                if not isinstance(raw_b64, str) or not raw_b64.strip():
                    return self.send_json(400, {"ok": False, "error": "image_b64 must be non-empty base64 string"})
                cleaned_b64 = re.sub(r"\s+", "", raw_b64)
                try:
                    decoded = base64.b64decode(cleaned_b64, validate=True)
                except Exception:
                    return self.send_json(400, {"ok": False, "error": "invalid base64 in image_b64"})
                if not decoded or len(decoded) > 196608:
                    return self.send_json(400, {"ok": False, "error": "image_b64 decoded size out of bounds (1..196608 bytes)"})
                mime = str(payload.get("mime_type") or "image/png").strip().lower()
                if mime not in ("image/png", "image/jpeg", "image/webp", "image/gif"):
                    return self.send_json(400, {"ok": False, "error": "unsupported vision mime_type"})
                payload["image_b64"] = cleaned_b64
                payload["mime_type"] = mime
        if cap == "rag_answer":
            pm = str(payload.get("model") or "").strip()
            if pm and not valid_model(pm):
                return self.send_json(400, {"ok": False, "error": "bad payload model id"})
            if pm and model and pm != model:
                return self.send_json(400, {"ok": False,
                                            "error": "job model and payload model disagree"})
            model = model or pm or "qwen3.8-9b-distill"
            payload["model"] = model
        self._logged_task_type = cap
        self._logged_requested_model = model or None
        self._logged_selected_model = model or None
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
                self._logged_job_id = existing["id"]
                return self.send_json(200, {"ok": True, "id": existing["id"],
                                            "deduplicated": True,
                                            "poll": "/api/jobs/" + existing["id"]})
        est = model_est.estimate_capability(cap, model, payload)
        return self.insert_job(cap, model, payload, est, key or None)

    def create_job_record(self, cap, model, payload, est, idem=None):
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
        c.execute(
            "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner,payload_b64,est_memory_mb,client,idempotency_key) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
            (jid, t, t, cap, "QUEUED", model or None, "studio", pb64,
             int(est) if est else None, getattr(self, "client_name", None), idem))
        c.execute("INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
                  (jid, t, "created", cap))
        c.commit()
        c.close()
        return jid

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
                self._logged_job_id = existing["id"]
                return self.send_json(200, {"ok": True, "id": existing["id"],
                                            "deduplicated": True,
                                            "poll": "/api/jobs/" + existing["id"]})
            return self.send_json(409, {"ok": False, "error": "duplicate key"})
        self._logged_job_id = jid
        self._logged_task_type = self._logged_task_type or cap
        self._logged_selected_model = self._logged_selected_model or (model or None)
        return self.send_json(201, {"ok": True, "id": jid, "status": "QUEUED",
                                    "submitted_at": t,
                                    "resource_estimate_mb": int(est) if est else None,
                                    "poll": "/api/jobs/" + jid,
                                    "wait": "/api/jobs/" + jid + "/wait?timeout=20"})

    def model_action(self, path):
        parts = path.split("/")
        if len(parts) < 5:
            return self.send_json(400, {"ok": False, "error": "bad path"})
        model, action = "/".join(parts[3:-1]), parts[-1]
        if not valid_model(model):
            return self.send_json(400, {"ok": False, "error": "bad model"})
        if action == "load":
            body = self.body() or {}
            try:
                power_profile = str(body.get("power_profile") or "balanced").strip().lower()
                if power_profile not in ("eco", "balanced", "performance"):
                    power_profile = "balanced"
                low_ram = bool(body.get("low_ram", power_profile != "performance"))
                raw_ctx = body.get("context")
                if raw_ctx is None or int(raw_ctx) <= 0:
                    ctx = model_est.recommended_context_for_model(
                        model, low_ram=low_ram, power_profile=power_profile
                    )
                else:
                    ctx = int(raw_ctx)
                par = int(body.get("parallel", 1))
                default_ttl = 180 if power_profile == "eco" else (300 if low_ram else 600)
                ttl = int(body.get("ttl", default_ttl))
                flash_attn = bool(body.get("flash_attention", True))
                offload_kv = bool(body.get("offload_kv_cache_to_gpu", True))
                default_batch = 128 if power_profile == "eco" else (256 if low_ram else 512)
                eval_batch = int(body.get("eval_batch_size", default_batch))
                unload_others = bool(body.get("unload_others", low_ram or power_profile == "eco"))
            except (TypeError, ValueError):
                return self.send_json(400, {"ok": False, "error": "invalid load parameters"})
            eval_batch = max(64, min(2048, eval_batch))
            if power_profile == "eco":
                eco_cap = model_est.recommended_context_for_model(model, low_ram=True, power_profile="eco")
                ctx = min(ctx, eco_cap)
                par = 1
                ttl = min(ttl, 180)
                eval_batch = min(eval_batch, 128)
                flash_attn = True
                low_ram = True
                unload_others = True
            elif low_ram:
                lr_cap = max(8192, model_est.recommended_context_for_model(model, low_ram=True, power_profile="balanced"))
                ctx = min(ctx, lr_cap)
                par = 1
                ttl = min(ttl, 300)
                eval_batch = min(eval_batch, 256)
                flash_attn = True
                unload_others = True
            payload = {
                "context": ctx,
                "parallel": par,
                "ttl": ttl,
                "low_ram": low_ram,
                "power_profile": power_profile,
                "flash_attention": flash_attn,
                "eval_batch_size": eval_batch,
                "offload_kv_cache_to_gpu": offload_kv,
                "unload_others": unload_others,
            }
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
    request_queue_size = 64

    def handle_error(self, request, client_address):
        exc = sys.exc_info()[1]
        if isinstance(exc, (ConnectionResetError, BrokenPipeError, ConnectionAbortedError, TimeoutError)):
            return
        super().handle_error(request, client_address)


if __name__ == "__main__":
    try:
        import resource
        _soft, _hard = resource.getrlimit(resource.RLIMIT_NOFILE)
        _target = min(4096, _hard if _hard > 0 else 4096)
        if _soft < _target:
            resource.setrlimit(resource.RLIMIT_NOFILE, (_target, _hard))
    except Exception:
        pass
    with Server((BIND_HOST, PORT), Handler) as httpd:
        def _handle_stop(signum, frame):
            threading.Thread(target=httpd.shutdown, daemon=True).start()
        signal.signal(signal.SIGTERM, _handle_stop)
        signal.signal(signal.SIGINT, _handle_stop)
        httpd.serve_forever()
