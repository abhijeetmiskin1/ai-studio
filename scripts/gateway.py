#!/usr/bin/env python3
"""Managed inference gateway (opt-in) — loopback only, port 17807/17817.

OpenAI-compatible (POST /v1/chat/completions, /v1/embeddings) AND
Anthropic Messages API-compatible (POST /v1/messages, /v1/messages/count_tokens)
gateway that participates in Studio scheduling:
- Bearer token OR x-api-key auth (master token + scoped SHA-256 clients)
- Auto-routing of claude-* / auto / local model aliases to the currently loaded
  local model in AI Studio
- Memory admission (unless already loaded), atomic DB-backed heavy lock,
  model lease for the request duration, visible job row, and streaming with
  release on disconnect.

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
import re
import secrets
import signal
import socket
import socketserver
import sqlite3
import subprocess
import sys
import threading
import time
from datetime import datetime, timezone

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_DEFAULT_STUDIO = os.path.dirname(_SCRIPT_DIR)
STUDIO = os.environ.get("AI_STUDIO_ROOT", _DEFAULT_STUDIO)
if _SCRIPT_DIR not in sys.path:
    sys.path.insert(0, _SCRIPT_DIR)
from model_estimation import estimate_model, recommended_context_for_model
from lms_load_optimized import load_model_optimized

HOST = "127.0.0.1"
UPSTREAM_HOST = os.environ.get("AI_STUDIO_UPSTREAM_HOST", HOST)
UPSTREAM_PORT = int(os.environ.get("AI_STUDIO_UPSTREAM_PORT", "1234"))
MAGNITUDE_PORT = int(os.environ.get("AI_STUDIO_MAGNITUDE_PORT", "10100"))
REMOTE_ENABLED = os.environ.get("AI_STUDIO_REMOTE_ENABLED", "0") == "1"
BIND_HOST = os.environ.get("AI_STUDIO_BIND_HOST", "0.0.0.0" if REMOTE_ENABLED else HOST)
PORT = int(os.environ.get("AI_STUDIO_GATEWAY_PORT", "17807"))
STUDIO_API_PORT = int(os.environ.get("AI_STUDIO_PORT", "17802" if PORT == 17817 else "17801"))
DB = STUDIO + "/registry/studio.db"
TOKEN_FILE = STUDIO + "/config/api_token"
MEMJSON = STUDIO + "/logs/memory.json"
ALLOWED_HOSTS = {"127.0.0.1:%d" % PORT, "localhost:%d" % PORT, "[::1]:%d" % PORT}
for _extra_h in os.environ.get("AI_STUDIO_ALLOWED_HOSTS", "").split(","):
    if _extra_h.strip():
        ALLOWED_HOSTS.add(_extra_h.strip().lower())
MAX_BODY = int(os.environ.get("AI_STUDIO_GATEWAY_MAX_BODY", str(16 * 1024 * 1024)))
UPSTREAM_IDLE_TIMEOUT = 900
MARGIN_MB = 512
LOCK_STALE_S = 7200
LOCK_WAIT_S = float(os.environ.get("AI_STUDIO_GATEWAY_LOCK_WAIT", "60"))

AUTO_MODEL_ALIASES = {"auto", "default", "local"}

_STUDIO_VALID_TTS_VOICES = {
    "serena", "vivian", "uncle_fu", "ryan", "aiden", "ono_anna", "sohee",
    "eric", "dylan", "af_heart", "af_bella", "af_alloy", "af_aoede", "am_adam",
}
_OPENAI_VOICE_MAP = {
    "alloy": "af_alloy",
    "echo": "eric",
    "fable": "aiden",
    "onyx": "ryan",
    "nova": "serena",
    "shimmer": "vivian",
    "coral": "af_bella",
    "sage": "af_aoede",
    "ash": "am_adam",
    "ballad": "af_heart",
    "verse": "dylan",
}
_STUDIO_CAPABILITY_SCOPES = {
    "image": "image:generate",
    "image_edit": "image:generate",
    "tts": "speech:generate",
    "stt": "audio:transcribe",
    "music": "music:generate",
    "fastmetal_video": "video:generate",
    "wan_video": "video:generate",
    "ltx_video": "video:generate",
    "vision": "vision:analyze",
    "codegen": "code:generate",
    "rag_query": "rag:query",
    "rag_answer": "rag:query",
}


def resolve_tts_voice(voice):
    v = str(voice or "").strip().lower()
    if v in _STUDIO_VALID_TTS_VOICES:
        return v
    if v in _OPENAI_VOICE_MAP:
        return _OPENAI_VOICE_MAP[v]
    return "serena"


def parse_image_size(size_str, default_w=512, default_h=512):
    w, h = int(default_w), int(default_h)
    if isinstance(size_str, str) and "x" in size_str.lower():
        parts = size_str.lower().split("x", 1)
        try:
            w = int(parts[0].strip())
            h = int(parts[1].strip())
        except (TypeError, ValueError):
            w, h = int(default_w), int(default_h)
    w = max(128, min(1536, w))
    h = max(128, min(1536, h))
    return w, h


def _studio_api_request(method, path, body_obj=None, timeout_s=30):
    conn = None
    try:
        conn = http.client.HTTPConnection(HOST, STUDIO_API_PORT, timeout=timeout_s)
        conn.connect()
        if conn.sock:
            conn.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        headers = {"X-Studio-Request": "1"}
        tok = token()
        if tok:
            headers["Authorization"] = "Bearer " + tok
        body = None
        if body_obj is not None:
            body = json.dumps(body_obj).encode("utf-8")
            headers["Content-Type"] = "application/json"
        conn.request(method, path, body=body, headers=headers)
        resp = conn.getresponse()
        data = resp.read()
        ctype = resp.getheader("Content-Type") or "application/octet-stream"
        return resp.status, data, ctype
    except Exception as exc:
        return 503, json.dumps({"ok": False, "error": str(exc) or "studio api unavailable"}).encode("utf-8"), "application/json"
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def _studio_run_job(capability, model, payload, timeout_s=300, fetch_artifact=True):
    submit_body = {"capability": capability, "payload": payload or {}}
    if model:
        submit_body["model"] = model
    st, raw, _ = _studio_api_request("POST", "/api/jobs", body_obj=submit_body, timeout_s=30)
    try:
        obj = json.loads(raw.decode("utf-8", "replace"))
    except Exception:
        obj = {}
    if st not in (200, 201) or not obj.get("id"):
        err = obj.get("error") or ("Studio API returned HTTP %d" % st)
        return False, st if st >= 400 else 502, b"", "", obj, str(err)
    jid = str(obj["id"])
    deadline = time.time() + max(5.0, float(timeout_s))
    job_obj = obj
    while True:
        rem = deadline - time.time()
        if rem <= 0:
            return False, 504, b"", "", job_obj, "Studio job timed out"
        wait_slice = max(1, min(20, int(rem)))
        wst, wraw, _ = _studio_api_request("GET", "/api/jobs/%s/wait?timeout=%d" % (jid, wait_slice), timeout_s=wait_slice + 10)
        try:
            wobj = json.loads(wraw.decode("utf-8", "replace"))
        except Exception:
            wobj = {}
        if wst != 200:
            return False, 502, b"", "", job_obj, str(wobj.get("error") or ("wait failed HTTP %d" % wst))
        job_obj = wobj.get("job") if isinstance(wobj.get("job"), dict) else wobj
        state = str(job_obj.get("state") or "").upper()
        if state == "COMPLETED":
            if not fetch_artifact:
                return True, 200, b"", "", job_obj, ""
            ast, araw, actype = _studio_api_request("GET", "/api/artifacts/%s/file" % jid, timeout_s=60)
            if ast == 200:
                return True, 200, araw, actype, job_obj, ""
            return True, 200, b"", "", job_obj, ""
        if state in ("FAILED", "CANCELLED", "INTERRUPTED"):
            return False, 502, b"", "", job_obj, str(job_obj.get("error") or ("job " + state.lower()))


def utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


_FAST_CACHE_LOCK = threading.Lock()
_TOKEN_CACHE = {"mtime": -1.0, "val": ""}
_MEM_CACHE = {"at": 0.0, "val": {}}
_LOADED_INFO_CACHE = {"at": 0.0, "val": []}
_OPT_INFO_CACHE = {"at": 0.0, "val": []}


def token():
    try:
        st = os.stat(TOKEN_FILE)
        mtime = st.st_mtime
        with _FAST_CACHE_LOCK:
            if _TOKEN_CACHE["mtime"] == mtime and _TOKEN_CACHE["val"]:
                return _TOKEN_CACHE["val"]
        with open(TOKEN_FILE, "r", encoding="utf-8") as f:
            val = f.read().strip()
        with _FAST_CACHE_LOCK:
            _TOKEN_CACHE["mtime"] = mtime
            _TOKEN_CACHE["val"] = val
        return val
    except Exception:
        return ""


def mem():
    now = time.monotonic()
    with _FAST_CACHE_LOCK:
        if (now - _MEM_CACHE["at"]) < 2.0 and _MEM_CACHE["val"]:
            return _MEM_CACHE["val"]
    try:
        with open(MEMJSON, "r", encoding="utf-8") as f:
            val = json.load(f)
        with _FAST_CACHE_LOCK:
            _MEM_CACHE["at"] = time.monotonic()
            _MEM_CACHE["val"] = val
        return val
    except Exception:
        return {}


class _ClosingConnection(sqlite3.Connection):
    """sqlite3.Connection subclass that closes its FD on context-manager exit."""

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
    return c


def init_db():
    c = db()
    try:
        c.execute("CREATE TABLE IF NOT EXISTS gw_lock (id INTEGER PRIMARY KEY CHECK (id=1), gid TEXT, pid INTEGER, at INTEGER)")
        c.execute("CREATE TABLE IF NOT EXISTS gw_output (job_id TEXT PRIMARY KEY, body BLOB, at TEXT)")
        c.commit()
    finally:
        c.close()


def loaded_models_info(force=False):
    now = time.monotonic()
    if not force:
        with _FAST_CACHE_LOCK:
            if (now - _LOADED_INFO_CACHE["at"]) < 2.0:
                return list(_LOADED_INFO_CACHE["val"])
    conn = None
    try:
        conn = http.client.HTTPConnection(UPSTREAM_HOST, UPSTREAM_PORT, timeout=3)
        conn.request("GET", "/api/v0/models")
        body = conn.getresponse().read()
        raw = json.loads(body).get("data", [])
        res = raw if isinstance(raw, list) else []
    except Exception:
        res = []
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
    with _FAST_CACHE_LOCK:
        _LOADED_INFO_CACHE["at"] = time.monotonic()
        _LOADED_INFO_CACHE["val"] = list(res)
    return res


def optimized_models_info(force=False):
    now = time.monotonic()
    if not force:
        with _FAST_CACHE_LOCK:
            if (now - _OPT_INFO_CACHE["at"]) < 3.0:
                return list(_OPT_INFO_CACHE["val"])
    conn = None
    try:
        conn = http.client.HTTPConnection(HOST, MAGNITUDE_PORT, timeout=0.6)
        conn.request("GET", "/inference/v1/models")
        resp = conn.getresponse()
        if resp.status != 200:
            res = []
        else:
            body = resp.read()
            raw = json.loads(body).get("data", [])
            res = raw if isinstance(raw, list) else []
    except Exception:
        res = []
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
    with _FAST_CACHE_LOCK:
        _OPT_INFO_CACHE["at"] = time.monotonic()
        _OPT_INFO_CACHE["val"] = list(res)
    return res


def optimized_model_ids(opt_info=None):
    items = optimized_models_info() if opt_info is None else opt_info
    return [str(m["id"]).strip() for m in items if isinstance(m, dict) and str(m.get("id") or "").strip()]


_OPT_LOADED_LOCK = threading.Lock()
_OPT_REFRESH_LOCK = threading.Lock()
_OPT_LOADED_CACHE = {"at": 0.0, "data": []}


def _valid_magnitude_id(val):
    s = str(val or "").strip()
    return bool(s) and not s.startswith("-") and bool(re.match(r"^[A-Za-z0-9._/:@-]{1,160}$", s))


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


def optimized_loaded_model_ids(force=False, opt_info=None):
    """Return ONLY models currently resident in memory on Magnitude (0 or 1), not all on-disk models."""
    now = time.monotonic()
    if not force:
        with _OPT_LOADED_LOCK:
            if (now - _OPT_LOADED_CACHE["at"]) < 2.5:
                return list(_OPT_LOADED_CACHE["data"])
    with _OPT_REFRESH_LOCK:
        now = time.monotonic()
        if not force:
            with _OPT_LOADED_LOCK:
                if (now - _OPT_LOADED_CACHE["at"]) < 2.5:
                    return list(_OPT_LOADED_CACHE["data"])
        if opt_info is not None and len(opt_info) == 0:
            with _OPT_LOADED_LOCK:
                _OPT_LOADED_CACHE["at"] = time.monotonic()
                _OPT_LOADED_CACHE["data"] = []
            return []
        loaded = []
        http_parsed = _parse_magnitude_loaded_json({"data": opt_info}) if opt_info is not None else None
        if http_parsed is None and opt_info is None:
            conn = None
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
                    avail_ids = [m.get("id", "") for m in (opt_info or []) if isinstance(m, dict) and m.get("id")]
                    if not avail_ids:
                        avail_ids = optimized_model_ids(opt_info)
                    try:
                        p = subprocess.run([mbin, "status"], capture_output=True, text=True, timeout=4)
                        if p.returncode == 0:
                            loaded = _parse_magnitude_loaded_status_text(p.stdout, available=avail_ids)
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
                                loaded = _parse_magnitude_loaded_status_text(p.stdout, available=avail_ids)
                        except Exception:
                            pass
        with _OPT_LOADED_LOCK:
            _OPT_LOADED_CACHE["at"] = time.monotonic()
            _OPT_LOADED_CACHE["data"] = list(loaded)
        return loaded


_OPT_QUANT_SUFFIX_RE = re.compile(
    r"(?:-(?:q4-k-s|q4-k-m|q8-0|q6-k|q5-k-m|q5-k-s|q4-0|q3-k-m|q2-k|iq4-xs|iq4-nl))+$"
)


def _is_magnitude_incompatible(mid):
    low = str(mid or "").strip().lower()
    return "ternary-bonsai" in low or "ptq1" in low


def _normalize_opt_slug(mid):
    s = str(mid or "").strip().lower()
    if s.startswith("local:"):
        s = s[6:]
    if ":" in s:
        s = s.split(":", 1)[0]
    s = s.rsplit("/", 1)[-1]
    s = s.replace("_", "-")
    s = _OPT_QUANT_SUFFIX_RE.sub("", s)
    return s.strip("-")


def match_optimized_model(model_id, opt_ids):
    target = str(model_id or "").strip()
    if not target or not opt_ids or _is_magnitude_incompatible(target):
        return None
    candidates = [oid for oid in opt_ids if oid and not _is_magnitude_incompatible(oid)]
    if not candidates:
        return None
    if target in candidates:
        return target
    low = target.lower()
    for oid in candidates:
        if oid.lower() == low:
            return oid
    tail = low.rsplit("/", 1)[-1]
    for oid in candidates:
        if oid.lower().rsplit("/", 1)[-1] == tail:
            return oid
    t_slug = _normalize_opt_slug(target)
    if t_slug:
        for oid in candidates:
            if _normalize_opt_slug(oid) == t_slug:
                return oid
    return None


def _active_api_optimization_profile():
    try:
        with open(STUDIO + "/config/studio.json", encoding="utf-8") as _cf:
            mode = str(json.load(_cf).get("mode", "balanced") or "balanced").strip().lower()
    except Exception:
        mode = "balanced"
    if mode == "eco":
        return "eco", True
    if mode == "power":
        return "performance", False
    return "balanced", True


def _ensure_api_model_optimized_loaded(model, loaded, use_optimized=False):
    power_profile, low_ram = _active_api_optimization_profile()
    target_ctx = recommended_context_for_model(model, low_ram=low_ram, power_profile=power_profile)
    opt_label = f"{power_profile}-low-ram" if low_ram else power_profile
    if use_optimized:
        return False, target_ctx, f"tiered-{opt_label}"
    if loaded.get(model) == "loaded":
        return False, target_ctx, opt_label
    eval_batch = 128 if power_profile == "eco" else (256 if low_ram else 512)
    ok, _detail = load_model_optimized(
        model=model,
        context=target_ctx,
        eval_batch_size=eval_batch,
        flash_attention=True,
        offload_kv_cache_to_gpu=True,
        host=UPSTREAM_HOST,
        port=UPSTREAM_PORT,
    )
    return bool(ok), target_ctx, opt_label


def loaded_models(info=None):
    items = loaded_models_info() if info is None else info
    return {m["id"]: m.get("state") for m in items if isinstance(m, dict) and m.get("id")}


def loaded_model_context(model_id, info=None):
    items = loaded_models_info() if info is None else info
    for m in items:
        if isinstance(m, dict) and m.get("id") == model_id:
            ctx = m.get("loaded_context_length") or m.get("context_length") or 0
            try:
                return int(ctx)
            except (TypeError, ValueError):
                return 0
    return 0


def active_loaded_models(loaded):
    """Return currently loaded local model IDs, preferring chat/LLM models over embeddings."""
    all_loaded = [mid for mid, st in (loaded or {}).items() if st == "loaded"]
    non_embed = [mid for mid in all_loaded if "embed" not in mid.lower()]
    return non_embed or all_loaded


ALIAS_PREFIXES = (
    "claude-", "anthropic/",
    "glm-", "zcode", "z.ai/", "bigmodel/",
    "gpt-", "o1", "o3", "o4", "openai/", "codex",
    "cursor-", "cline-",
)


def is_model_alias(model_id):
    low = (model_id or "").strip().lower()
    return low in AUTO_MODEL_ALIASES or low.startswith(ALIAS_PREFIXES)


def resolve_target_model(requested_model, loaded, is_anthropic=False):
    """Resolve requested model to an actual local model ID.

    Returns (resolved_model, was_auto_routed, error_message).
    """
    req = str(requested_model or "").strip()
    if req and loaded.get(req) == "loaded":
        return req, False, None

    active = active_loaded_models(loaded)
    if is_model_alias(req) or (is_anthropic and req not in loaded):
        if active:
            return active[0], True, None
        return None, False, (
            "No local model is currently loaded in AI Studio. "
            "Load a model in AI Studio first, then retry."
        )

    if (not req) or (".." in req) or (not all(ch.isalnum() or ch in "._/-:@" for ch in req)):
        return None, False, "bad model id"
    return req, False, None


def _extract_text_from_blocks(content):
    """Flatten Anthropic text/tool_result content (str or list of blocks) into a string."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        parts = []
        for block in content:
            if isinstance(block, str):
                parts.append(block)
            elif isinstance(block, dict):
                btype = block.get("type")
                if btype == "text" and isinstance(block.get("text"), str):
                    parts.append(block["text"])
                elif btype == "tool_result":
                    parts.append(_extract_text_from_blocks(block.get("content", "")))
        return "\n".join(p for p in parts if p)
    return "" if content is None else str(content)


_STRIP_SCHEMA_KEYS = {
    "$schema", "$id", "$defs", "definitions", "$comment",
    "$vocabulary", "$anchor", "$dynamicRef", "$dynamicAnchor",
}

_NON_NEG_INT_SCHEMA_KEYS = {
    "minLength", "maxLength", "minItems", "maxItems", "minProperties", "maxProperties",
}


def _coerce_non_neg_int(val):
    if isinstance(val, bool) or val is None:
        return None
    if isinstance(val, int):
        return val if val >= 0 else None
    if isinstance(val, float):
        if val >= 0 and val.is_integer():
            return int(val)
        return None
    if isinstance(val, str):
        s = val.strip()
        if s.isdigit():
            return int(s)
    return None


def _resolve_json_pointer(root, ref):
    if not isinstance(ref, str) or not ref.startswith("#/"):
        return None
    cur = root
    for raw_part in ref[2:].split("/"):
        part = raw_part.replace("~1", "/").replace("~0", "~")
        if isinstance(cur, dict) and part in cur:
            cur = cur[part]
        else:
            return None
    return cur


def sanitize_json_schema(schema, is_tool_root=False):
    """Inline resolvable $ref pointers and strip dangling $ref/definitions so llama.cpp/LM Studio accepts them."""
    if not isinstance(schema, dict):
        return {"type": "object", "properties": {}} if is_tool_root else {}

    root = schema

    def _walk(node, seen_refs):
        if isinstance(node, list):
            return [_walk(item, seen_refs) for item in node]
        if not isinstance(node, dict):
            return node

        if "$ref" in node:
            ref = node.get("$ref")
            target = None
            if isinstance(ref, str) and ref not in seen_refs:
                target = _resolve_json_pointer(root, ref)
            siblings = {k: v for k, v in node.items() if k != "$ref" and k not in _STRIP_SCHEMA_KEYS}
            if isinstance(target, dict):
                merged = dict(target)
                merged.update(siblings)
                return _walk(merged, seen_refs | {ref})
            # Dangling or cyclic $ref (e.g. #/definitions/GraphOsKeyType with no definitions): degrade safely
            out = {}
            for k, v in siblings.items():
                out[k] = _walk(v, seen_refs)
            return out

        out = {}
        for k, v in node.items():
            if k in _STRIP_SCHEMA_KEYS:
                continue
            if k in ("properties", "patternProperties", "dependentSchemas") and isinstance(v, dict):
                out[k] = {pk: _walk(pv, seen_refs) for pk, pv in v.items()}
            elif k in ("anyOf", "oneOf", "allOf", "prefixItems") and isinstance(v, list):
                out[k] = [_walk(item, seen_refs) for item in v]
            elif k in ("items", "additionalProperties", "not", "if", "then", "else") and isinstance(v, (dict, list)):
                out[k] = _walk(v, seen_refs)
            elif k in _NON_NEG_INT_SCHEMA_KEYS:
                coerced = _coerce_non_neg_int(v)
                if coerced is not None:
                    out[k] = coerced
            else:
                out[k] = v
        return out

    cleaned = _walk(schema, frozenset())
    if not isinstance(cleaned, dict):
        cleaned = {}
    if is_tool_root:
        cleaned.setdefault("type", "object")
        if cleaned.get("type") == "object" and not isinstance(cleaned.get("properties"), dict):
            cleaned["properties"] = {}
    return cleaned


def sanitize_openai_request_schemas(req):
    """Sanitize tool parameter schemas and response_format schemas before forwarding to LM Studio."""
    if not isinstance(req, dict):
        return req
    tools = req.get("tools")
    if isinstance(tools, list):
        for tool in tools:
            if not isinstance(tool, dict):
                continue
            fn = tool.get("function")
            if isinstance(fn, dict) and "parameters" in fn:
                fn["parameters"] = sanitize_json_schema(fn.get("parameters"), is_tool_root=True)
    rf = req.get("response_format")
    if isinstance(rf, dict) and rf.get("type") == "json_schema":
        js = rf.get("json_schema")
        if isinstance(js, dict) and isinstance(js.get("schema"), dict):
            js["schema"] = sanitize_json_schema(js["schema"], is_tool_root=False)
    return req


_CORE_TOOL_HINTS = (
    "read", "write", "edit", "patch", "bash", "shell", "exec", "run", "term",
    "cmd", "grep", "search", "find", "glob", "list", "ls", "file", "dir",
    "view", "create", "delete", "diff", "fetch", "web",
)


def _est_tokens_obj(obj):
    if obj is None:
        return 0
    if isinstance(obj, str):
        return max(1, len(obj) // 3)
    try:
        return max(1, len(json.dumps(obj, ensure_ascii=False)) // 3)
    except Exception:
        return max(1, len(str(obj)) // 3)


def _truncate_text(text, max_chars):
    if not isinstance(text, str) or len(text) <= max_chars:
        return text
    if max_chars < 80:
        return text[:max_chars]
    head = int(max_chars * 0.65)
    tail = max_chars - head - 48
    if tail <= 20:
        return text[:max_chars]
    return text[:head] + "\n...[truncated to fit local context window]...\n" + text[-tail:]


def _compact_tool_schema(node):
    if isinstance(node, list):
        return [_compact_tool_schema(x) for x in node]
    if not isinstance(node, dict):
        return node
    out = {}
    for k, v in node.items():
        if k in ("description", "title", "examples", "default"):
            continue
        if k in ("properties", "patternProperties") and isinstance(v, dict):
            out[k] = {pk: _compact_tool_schema(pv) for pk, pv in v.items()}
        elif k in ("items", "additionalProperties", "anyOf", "oneOf", "allOf") and isinstance(v, (dict, list)):
            out[k] = _compact_tool_schema(v)
        else:
            out[k] = v
    return out


def _compact_tools_list(tools, max_tokens, aggressive=False):
    if not isinstance(tools, list) or not tools or max_tokens <= 0:
        return []
    desc_cap = 48 if aggressive else 120
    compacted = []
    for t in tools:
        if not isinstance(t, dict):
            continue
        fn = t.get("function")
        if not isinstance(fn, dict):
            continue
        new_fn = {
            "name": fn.get("name", ""),
            "description": _truncate_text(str(fn.get("description") or ""), desc_cap),
            "parameters": _compact_tool_schema(fn.get("parameters") or {"type": "object", "properties": {}}),
        }
        compacted.append({"type": t.get("type", "function"), "function": new_fn})
    if _est_tokens_obj(compacted) <= max_tokens:
        return compacted
    # Prioritize core coding tools first so essential file/shell/search tools survive tight contexts.
    def _score(item):
        name = str((item.get("function") or {}).get("name") or "").lower()
        for idx, hint in enumerate(_CORE_TOOL_HINTS):
            if hint in name:
                return (0, idx, len(name))
        return (1, 0, len(name))
    compacted.sort(key=_score)
    kept = []
    used = 0
    for item in compacted:
        cost = _est_tokens_obj(item)
        if used + cost <= max_tokens:
            kept.append(item)
            used += cost
    return kept


def _flatten_text_content_list(content):
    """Flatten pure-text OpenAI content arrays into a plain string so Jinja chat templates accept them."""
    if not isinstance(content, list):
        return content
    parts = []
    for block in content:
        if isinstance(block, str):
            parts.append(block)
        elif isinstance(block, dict):
            btype = str(block.get("type") or "").lower()
            if btype in ("image_url", "input_audio", "image"):
                return content  # Preserve genuine multimodal content arrays
            txt = block.get("text")
            if isinstance(txt, str):
                parts.append(txt)
            elif block.get("content") is not None:
                parts.append(str(block.get("content")))
    return "\n".join(p for p in parts if p)


def _is_valid_user_query(msg):
    if not isinstance(msg, dict) or msg.get("role") != "user":
        return False
    c = msg.get("content")
    if isinstance(c, str):
        s = c.strip()
        return bool(s) and not (s.startswith("<tool_response>") and s.endswith("</tool_response>"))
    return isinstance(c, list) and len(c) > 0


def normalize_openai_messages(req):
    """Normalize developer roles, max_completion_tokens, text-only arrays, system placement, and user query."""
    if not isinstance(req, dict):
        return req
    if "max_completion_tokens" in req:
        mct = req.pop("max_completion_tokens")
        if req.get("max_tokens") is None and mct is not None:
            req["max_tokens"] = mct
    raw_msgs = req.get("messages")
    if not isinstance(raw_msgs, list):
        return req
    sys_parts = []
    rest = []
    for m in raw_msgs:
        if not isinstance(m, dict):
            continue
        item = dict(m)
        role = item.get("role")
        if role == "developer":
            role = "system"
            item["role"] = "system"
        if isinstance(item.get("content"), list):
            item["content"] = _flatten_text_content_list(item["content"])
        elif item.get("content") is None and role != "assistant":
            item["content"] = ""
        if role == "system":
            sc = item.get("content")
            if isinstance(sc, str) and sc.strip():
                sys_parts.append(sc)
            elif sc:
                sys_parts.append(json.dumps(sc, ensure_ascii=False))
        else:
            # Merge consecutive plain-string user messages so strict alternating-role templates (Gemma/Mistral) succeed.
            if (
                role == "user"
                and rest
                and rest[-1].get("role") == "user"
                and isinstance(rest[-1].get("content"), str)
                and isinstance(item.get("content"), str)
            ):
                prev_c = rest[-1]["content"].strip()
                cur_c = item["content"].strip()
                if prev_c and cur_c:
                    rest[-1]["content"] = prev_c + "\n\n" + cur_c
                elif cur_c:
                    rest[-1]["content"] = cur_c
            else:
                rest.append(item)

    norm = []
    if sys_parts:
        norm.append({"role": "system", "content": "\n\n".join(sys_parts)})
    norm.extend(rest)

    if not any(_is_valid_user_query(m) for m in norm):
        upgraded = False
        for m in reversed(norm):
            if m.get("role") == "user" and isinstance(m.get("content"), str) and not m["content"].strip():
                m["content"] = "Continue."
                upgraded = True
                break
        if not upgraded:
            insert_at = 0
            while insert_at < len(norm) and norm[insert_at].get("role") == "system":
                insert_at += 1
            norm.insert(insert_at, {"role": "user", "content": "Continue based on the instructions and context."})

    req["messages"] = norm
    return req


def fit_openai_request_to_context(req, n_ctx, aggressive=False):
    """Fit an OpenAI chat completion request within n_ctx tokens so local models don't 400 or Jinja-500."""
    if not isinstance(req, dict):
        return req, False
    normalize_openai_messages(req)
    if not n_ctx or n_ctx <= 0:
        return req, False
    ratio = 0.62 if aggressive else 0.78
    prompt_budget = max(1024, int(n_ctx * ratio))
    total_est = _est_tokens_obj(req.get("messages")) + _est_tokens_obj(req.get("tools"))
    if not aggressive and total_est <= prompt_budget:
        return req, False

    out = dict(req)
    requested_out = int(out.get("max_tokens") or 32768)

    # 1. Compact or cap tools
    tools = out.get("tools")
    tool_tokens = 0
    if isinstance(tools, list) and tools:
        tool_budget = int(prompt_budget * (0.20 if aggressive else 0.35))
        if aggressive and n_ctx <= 8192 and _est_tokens_obj(tools) > n_ctx * 2:
            # Massive agent toolsets cannot coexist with prompt in 8K when retrying after 400.
            out.pop("tools", None)
            out.pop("tool_choice", None)
        else:
            kept_tools = _compact_tools_list(tools, tool_budget, aggressive=aggressive)
            if kept_tools:
                out["tools"] = kept_tools
                tool_tokens = _est_tokens_obj(kept_tools)
            else:
                out.pop("tools", None)
                out.pop("tool_choice", None)

    # 2. Compact system prompt & conversation messages
    msg_budget = max(512, prompt_budget - tool_tokens)
    messages = [dict(m) for m in (out.get("messages") or []) if isinstance(m, dict)]
    sys_texts = []
    convo = []
    for m in messages:
        if m.get("role") == "system" and not convo:
            c = m.get("content")
            sys_texts.append(c if isinstance(c, str) else json.dumps(c, ensure_ascii=False))
        else:
            convo.append(m)

    result_msgs = []
    used_msg_tokens = 0
    if sys_texts:
        sys_budget = max(256, int(msg_budget * 0.22))
        sys_joined = _truncate_text("\n\n".join(sys_texts), sys_budget * 3)
        sys_msg = {"role": "system", "content": sys_joined}
        result_msgs.append(sys_msg)
        used_msg_tokens += _est_tokens_obj(sys_msg)

    rem_budget = max(256, msg_budget - used_msg_tokens)
    last_user_msg = None
    for m in reversed(convo):
        if _is_valid_user_query(m):
            last_user_msg = dict(m)
            break

    if convo:
        # Group trailing turns from newest to oldest, ensuring tool results stay attached to their assistant call.
        kept_rev = []
        used_convo = 0
        i = len(convo) - 1
        while i >= 0:
            m = dict(convo[i])
            per_msg_cap = max(256, int(rem_budget * (0.75 if i == len(convo) - 1 else 0.45)))
            if isinstance(m.get("content"), str) and _est_tokens_obj(m["content"]) > per_msg_cap:
                m["content"] = _truncate_text(m["content"], per_msg_cap * 3)
            cost = _est_tokens_obj(m)
            if kept_rev and used_convo + cost > rem_budget:
                break
            kept_rev.append(m)
            used_convo += cost
            i -= 1
        kept_convo = list(reversed(kept_rev))
        # Drop any leading orphaned role='tool' messages whose assistant tool_calls was trimmed.
        while kept_convo and kept_convo[0].get("role") == "tool":
            kept_convo.pop(0)
        if not kept_convo:
            if last_user_msg:
                u = dict(last_user_msg)
                if isinstance(u.get("content"), str):
                    u["content"] = _truncate_text(u["content"], int(rem_budget * 2))
                if convo[-1].get("role") == "tool" and isinstance(convo[-1].get("content"), str):
                    tool_snip = _truncate_text(convo[-1]["content"], max(200, int(rem_budget * 0.9)))
                    u["content"] = str(u.get("content") or "") + "\n\n[Latest tool output]:\n" + tool_snip
                kept_convo = [u]
            else:
                tail_txt = str(convo[-1].get("content") or "Continue.")
                kept_convo = [{"role": "user", "content": _truncate_text(tail_txt, rem_budget * 3)}]
        elif not any(_is_valid_user_query(m) for m in kept_convo):
            # Preserve the latest user query ahead of trailing assistant/tool turns so Qwen3 Jinja never fails.
            if last_user_msg:
                u = dict(last_user_msg)
                if isinstance(u.get("content"), str):
                    u["content"] = _truncate_text(u["content"], max(300, int(rem_budget * 0.75)))
                kept_convo.insert(0, u)
            else:
                kept_convo.insert(0, {"role": "user", "content": "Continue based on the instructions and context."})
        result_msgs.extend(kept_convo)

    out["messages"] = result_msgs
    normalize_openai_messages(out)
    actual_prompt = _est_tokens_obj(out.get("messages")) + _est_tokens_obj(out.get("tools"))
    remaining_for_out = max(2048, n_ctx - actual_prompt - 256)
    out["max_tokens"] = max(512, min(requested_out, remaining_for_out))
    return out, True


def _parse_exceed_context_n_ctx(status, detail_text):
    if status != 400:
        return 0
    if "exceed_context_size_error" not in detail_text and "exceeds the available context size" not in detail_text:
        return 0
    try:
        obj = json.loads(detail_text)
        err = obj.get("error") if isinstance(obj, dict) else None
        if isinstance(err, dict) and err.get("n_ctx"):
            return int(err["n_ctx"])
    except Exception:
        pass
    m = re.search(r"available context size\s*\((\d+)\s*tokens\)", detail_text)
    if m:
        return int(m.group(1))
    return 8192


def anthropic_to_openai_request(anth_req, resolved_model):
    """Translate an Anthropic /v1/messages request into an OpenAI /v1/chat/completions payload."""
    messages = []

    system = anth_req.get("system")
    if system:
        sys_text = _extract_text_from_blocks(system) if isinstance(system, list) else str(system)
        if sys_text.strip():
            messages.append({"role": "system", "content": sys_text})

    for msg in anth_req.get("messages") or []:
        if not isinstance(msg, dict):
            continue
        role = msg.get("role") or "user"
        content = msg.get("content")

        if isinstance(content, str):
            messages.append({"role": role, "content": content})
            continue

        if not isinstance(content, list):
            messages.append({"role": role, "content": "" if content is None else str(content)})
            continue

        if role == "assistant":
            text_parts = []
            tool_calls = []
            for block in content:
                if not isinstance(block, dict):
                    continue
                btype = block.get("type")
                if btype == "text":
                    text_parts.append(str(block.get("text") or ""))
                elif btype == "tool_use":
                    tc_id = str(block.get("id") or ("toolu_" + secrets.token_hex(8)))
                    tc_name = str(block.get("name") or "")
                    tc_input = block.get("input")
                    if isinstance(tc_input, str):
                        args_str = tc_input
                    else:
                        args_str = json.dumps(tc_input if tc_input is not None else {})
                    tool_calls.append({
                        "id": tc_id,
                        "type": "function",
                        "function": {"name": tc_name, "arguments": args_str},
                    })
                # thinking blocks are skipped in OpenAI assistant history
            entry = {"role": "assistant"}
            joined = "".join(text_parts)
            if joined or not tool_calls:
                entry["content"] = joined
            else:
                entry["content"] = None
            if tool_calls:
                entry["tool_calls"] = tool_calls
            messages.append(entry)
        else:
            # user message: may contain tool_result blocks and/or text/image blocks
            tool_results = []
            user_parts = []
            has_image = False
            for block in content:
                if not isinstance(block, dict):
                    if isinstance(block, str):
                        user_parts.append({"type": "text", "text": block})
                    continue
                btype = block.get("type")
                if btype == "tool_result":
                    tool_results.append({
                        "role": "tool",
                        "tool_call_id": str(block.get("tool_use_id") or ""),
                        "content": _extract_text_from_blocks(block.get("content", "")),
                    })
                elif btype == "text":
                    user_parts.append({"type": "text", "text": str(block.get("text") or "")})
                elif btype == "image":
                    src = block.get("source") or {}
                    if src.get("type") == "base64" and src.get("data"):
                        media_type = src.get("media_type") or "image/png"
                        has_image = True
                        user_parts.append({
                            "type": "image_url",
                            "image_url": {"url": "data:%s;base64,%s" % (media_type, src["data"])},
                        })
                    elif src.get("type") == "url" and src.get("url"):
                        has_image = True
                        user_parts.append({
                            "type": "image_url",
                            "image_url": {"url": src["url"]},
                        })
            for tr in tool_results:
                messages.append(tr)
            if user_parts:
                if has_image:
                    messages.append({"role": role, "content": user_parts})
                else:
                    messages.append({
                        "role": role,
                        "content": "\n".join(p["text"] for p in user_parts if p.get("text")),
                    })

    oai = {
        "model": resolved_model,
        "messages": messages,
        "stream": bool(anth_req.get("stream", False)),
    }
    if anth_req.get("max_tokens") is not None:
        oai["max_tokens"] = int(anth_req["max_tokens"])
    else:
        oai["max_tokens"] = 32768
    if anth_req.get("temperature") is not None:
        oai["temperature"] = anth_req["temperature"]
    if anth_req.get("top_p") is not None:
        oai["top_p"] = anth_req["top_p"]
    if anth_req.get("stop_sequences"):
        oai["stop"] = list(anth_req["stop_sequences"])

    tools = anth_req.get("tools")
    if isinstance(tools, list) and tools:
        oai_tools = []
        for t in tools:
            if not isinstance(t, dict) or not t.get("name"):
                continue
            schema = sanitize_json_schema(t.get("input_schema"), is_tool_root=True)
            oai_tools.append({
                "type": "function",
                "function": {
                    "name": t["name"],
                    "description": t.get("description") or "",
                    "parameters": schema,
                },
            })
        if oai_tools:
            oai["tools"] = oai_tools

    tc = anth_req.get("tool_choice")
    if isinstance(tc, dict):
        tc_type = tc.get("type")
        if tc_type == "auto":
            oai["tool_choice"] = "auto"
        elif tc_type == "any":
            oai["tool_choice"] = "required"
        elif tc_type == "none":
            oai["tool_choice"] = "none"
        elif tc_type == "tool" and tc.get("name"):
            oai["tool_choice"] = {"type": "function", "function": {"name": tc["name"]}}

    return oai


def _map_stop_reason(finish_reason, has_tool_use=False):
    if has_tool_use or finish_reason in ("tool_calls", "function_call"):
        return "tool_use"
    if finish_reason == "length":
        return "max_tokens"
    return "end_turn"


def openai_to_anthropic_response(oai_resp, response_model):
    """Translate a non-streaming OpenAI chat completion response into an Anthropic Message object."""
    choices = oai_resp.get("choices") or []
    choice = choices[0] if choices else {}
    msg = choice.get("message") or {}
    finish_reason = choice.get("finish_reason")
    usage = oai_resp.get("usage") or {}

    content_blocks = []
    reasoning = msg.get("reasoning_content") or msg.get("reasoning") or ""
    text = msg.get("content") or ""
    tool_calls = msg.get("tool_calls") or []

    if reasoning and (text or tool_calls):
        content_blocks.append({"type": "thinking", "thinking": str(reasoning)})
    elif reasoning and not text and not tool_calls:
        # Ensure reasoning-only models never return an empty assistant message.
        content_blocks.append({"type": "text", "text": str(reasoning)})

    if text:
        content_blocks.append({"type": "text", "text": str(text)})

    has_tool_use = False
    for tc in tool_calls:
        if not isinstance(tc, dict):
            continue
        fn = tc.get("function") or {}
        raw_args = fn.get("arguments")
        if isinstance(raw_args, dict):
            parsed_input = raw_args
        elif isinstance(raw_args, str) and raw_args.strip():
            try:
                parsed = json.loads(raw_args)
                parsed_input = parsed if isinstance(parsed, dict) else {"value": parsed}
            except Exception:
                parsed_input = {"raw": raw_args}
        else:
            parsed_input = {}
        content_blocks.append({
            "type": "tool_use",
            "id": str(tc.get("id") or ("toolu_" + secrets.token_hex(8))),
            "name": str(fn.get("name") or ""),
            "input": parsed_input,
        })
        has_tool_use = True

    if not content_blocks:
        content_blocks.append({"type": "text", "text": ""})

    return {
        "id": "msg_" + secrets.token_hex(12),
        "type": "message",
        "role": "assistant",
        "model": response_model,
        "content": content_blocks,
        "stop_reason": _map_stop_reason(finish_reason, has_tool_use),
        "stop_sequence": None,
        "usage": {
            "input_tokens": int(usage.get("prompt_tokens") or 0),
            "output_tokens": int(usage.get("completion_tokens") or 0),
        },
    }


def estimate_anthropic_input_tokens(anth_req):
    """Fast heuristic token estimator for POST /v1/messages/count_tokens."""
    chars = 0
    if anth_req.get("system"):
        chars += len(_extract_text_from_blocks(anth_req["system"]))
    for msg in anth_req.get("messages") or []:
        if isinstance(msg, dict):
            chars += len(json.dumps(msg.get("content", ""), ensure_ascii=False))
    if anth_req.get("tools"):
        chars += len(json.dumps(anth_req["tools"], ensure_ascii=False))
    return max(1, (chars + 3) // 4)


def _pid_alive(pid):
    try:
        if int(pid) <= 0:
            return False
        os.kill(int(pid), 0)
        return True
    except Exception:
        return False


def lock_acquire(gid, timeout=None):
    wait_s = LOCK_WAIT_S if timeout is None else float(timeout)
    end = time.time() + wait_s
    sleep_s = 0.03
    while True:
        c = db()
        try:
            now_ts = int(time.time())
            c.execute("INSERT INTO gw_lock(id,gid,pid,at) VALUES(1,?,?,?)",
                      (gid, os.getpid(), now_ts))
            c.commit()
            return True
        except sqlite3.IntegrityError:
            row = c.execute("SELECT gid,pid,at FROM gw_lock WHERE id=1").fetchone()
            # Reclaim a provably dead owner or a lock older than LOCK_STALE_S.
            is_stale = bool(row and (int(time.time()) - int(row["at"] or 0)) > LOCK_STALE_S)
            if row and (not _pid_alive(row["pid"]) or is_stale):
                c.execute("DELETE FROM gw_lock WHERE id=1 AND gid=? AND pid=? AND at=?",
                          (row["gid"], row["pid"], row["at"]))
                c.commit()
                continue
            c.rollback()
        finally:
            c.close()
        if time.time() >= end:
            return False
        time.sleep(sleep_s)
        sleep_s = min(0.12, sleep_s * 1.35)


def lock_release(gid):
    c = None
    try:
        c = db()
        c.execute("DELETE FROM gw_lock WHERE id=1 AND gid=?", (gid,))
        c.commit()
    except Exception:
        pass
    finally:
        if c is not None:
            try:
                c.close()
            except Exception:
                pass


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "StudioGateway/1"
    protocol_version = "HTTP/1.1"

    def setup(self):
        super().setup()
        try:
            self.request.settimeout(30)
            self.request.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except Exception:
            pass

    def _send_cors_headers(self):
        origin = (self.headers.get("Origin") or "").strip()
        if origin:
            self.send_header("Access-Control-Allow-Origin", origin)
            self.send_header("Vary", "Origin")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type, x-api-key, anthropic-version, anthropic-beta, X-Studio-Client")

    def do_OPTIONS(self):
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        self.send_response(204)
        self._send_cors_headers()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def send_json(self, code, obj, extra=None):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self._send_cors_headers()
        if getattr(self, "request_id", None):
            self.send_header("X-Request-Id", self.request_id)
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass

    def send_anthropic_error(self, code, err_type, message, extra=None):
        return self.send_json(
            code,
            {"type": "error", "error": {"type": err_type, "message": message}},
            extra=extra,
        )

    def host_ok(self):
        return (self.headers.get("Host") or "").strip().lower() in ALLOWED_HOSTS

    def _extract_supplied_token(self):
        header = self.headers.get("Authorization", "")
        if header.startswith("Bearer "):
            return header[len("Bearer "):].strip()
        x_api_key = self.headers.get("x-api-key", "")
        if x_api_key:
            return x_api_key.strip()
        return ""

    def identity(self):
        """Return (ok, client_name, scopes, is_master) for Bearer or x-api-key token."""
        supplied = self._extract_supplied_token()
        if not supplied:
            return False, None, set(), False
        master = token()
        if master and hmac.compare_digest(supplied, master):
            default_client = "claude-code" if self.headers.get("anthropic-version") else "local"
            return True, self.headers.get("X-Studio-Client", default_client), {"*"}, True
        digest = hashlib.sha256(supplied.encode()).hexdigest()
        c = db()
        try:
            row = c.execute(
                "SELECT name, scopes FROM api_clients WHERE token_sha256=? AND revoked=0", (digest,)).fetchone()
            if row:
                c.execute("UPDATE api_clients SET last_used_at=? WHERE token_sha256=?",
                          (utc(), digest))
                c.commit()
        finally:
            c.close()
        if not row:
            return False, None, set(), False
        scopes = {s.strip() for s in (row["scopes"] or "status:read").split(",") if s.strip()}
        return True, row["name"], scopes, False

    def authed(self, required_scope=None, anthropic_errors=False):
        ok, name, scopes, _ = self.identity()
        self.client_name = name
        self.client_scopes = scopes
        if not ok:
            if anthropic_errors:
                self.send_anthropic_error(401, "authentication_error", "Invalid API key or bearer token")
            else:
                self.send_json(401, {"ok": False, "error": "unauthorized"})
            return False
        if required_scope and "*" not in scopes and required_scope not in scopes:
            if anthropic_errors:
                self.send_anthropic_error(403, "permission_error", "missing scope: " + required_scope)
            else:
                self.send_json(403, {"ok": False, "error": "missing scope: " + required_scope,
                                     "required_scope": required_scope})
            return False
        return True

    def _clean_path(self):
        p = self.path.split("?", 1)[0].rstrip("/") or "/"
        if p.startswith("/v1/v1/"):
            p = p[3:]
        return p

    def do_GET(self):
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        path = self._clean_path()
        if path == "/healthz":
            lm = loaded_models()
            opt_info = optimized_models_info()
            opt_avail = optimized_model_ids(opt_info)
            opt_loaded = optimized_loaded_model_ids(opt_info=opt_info)
            combined = list(active_loaded_models(lm))
            for oid in opt_loaded:
                if oid not in combined:
                    combined.append(oid)
            return self.send_json(200, {
                "ok": True,
                "service": "gateway",
                "upstream": "%s:%d" % (UPSTREAM_HOST, UPSTREAM_PORT),
                "optimized_upstream": "%s:%d" % (HOST, MAGNITUDE_PORT),
                "studio_api": "%s:%d" % (HOST, STUDIO_API_PORT),
                "anthropic_messages": True,
                "images_generations": True,
                "audio_speech": True,
                "studio_tasks": True,
                "loaded_models": combined,
                "available_optimized_models": opt_avail,
            })
        if path.startswith("/v1/artifacts/"):
            if not self.authed("status:read"):
                return
            jid = path[len("/v1/artifacts/"):].strip("/")
            if not jid or not re.match(r"^[A-Za-z0-9._-]{1,64}$", jid):
                return self.send_json(400, {"ok": False, "error": "bad artifact id"})
            ast, araw, actype = _studio_api_request("GET", "/api/artifacts/%s/file" % jid, timeout_s=60)
            if ast != 200:
                return self.send_json(ast if ast >= 400 else 404, {"ok": False, "error": "artifact not found"})
            self.send_response(200)
            self.send_header("Content-Type", actype)
            self.send_header("Content-Length", str(len(araw)))
            self._send_cors_headers()
            self.end_headers()
            try:
                self.wfile.write(araw)
            except (BrokenPipeError, ConnectionResetError, TimeoutError):
                pass
            return
        if path == "/v1/models":
            if not self.authed("status:read"):
                return
            payload = None
            lm = {}
            conn = None
            try:
                conn = http.client.HTTPConnection(UPSTREAM_HOST, UPSTREAM_PORT, timeout=10)
                conn.request("GET", "/v1/models")
                body = conn.getresponse().read()
                payload = json.loads(body)
                lm = loaded_models()
            except Exception:
                payload = None
            finally:
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:
                        pass
            opt_info = optimized_models_info()
            opt_avail = optimized_model_ids(opt_info)
            opt_loaded = optimized_loaded_model_ids(opt_info=opt_info)
            if payload is None and not opt_avail:
                return self.send_json(503, {"ok": False, "error": "upstream unavailable"})
            if not isinstance(payload, dict):
                payload = {"object": "list", "data": []}
            items = payload.get("data")
            if not isinstance(items, list):
                items = []
            existing_ids = {m.get("id") for m in items if isinstance(m, dict) and m.get("id")}
            for oid in opt_avail:
                if oid not in existing_ids:
                    items.append({"id": oid, "object": "model", "owned_by": "ai-studio-optimized"})
            for cap_id in ("z-image-turbo", "qwen3-tts", "kokoro-tts"):
                if cap_id not in existing_ids:
                    items.append({"id": cap_id, "object": "model", "owned_by": "ai-studio-creative"})
            active = list(active_loaded_models(lm))
            for oid in opt_loaded:
                if oid not in active:
                    active.append(oid)
            active_set = set(active)
            loaded_first = [m for m in items if isinstance(m, dict) and m.get("id") in active_set]
            others = [m for m in items if not (isinstance(m, dict) and m.get("id") in active_set)]
            alias_entry = [{"id": "local", "object": "model", "owned_by": "ai-studio"}] if active else []
            payload["data"] = alias_entry + loaded_first + others
            return self.send_json(200, payload)
        return self.send_json(404, {"ok": False, "error": "unknown path"})

    def _read_json_body(self, anthropic_errors=False):
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except (TypeError, ValueError):
            if anthropic_errors:
                self.send_anthropic_error(400, "invalid_request_error", "invalid content-length")
            else:
                self.send_json(400, {"ok": False, "error": "invalid content-length"})
            return None
        if n <= 0 or n > MAX_BODY:
            if anthropic_errors:
                self.send_anthropic_error(400, "invalid_request_error", "invalid body size")
            else:
                self.send_json(400, {"ok": False, "error": "invalid body size"})
            return None
        try:
            return json.loads(self.rfile.read(n))
        except Exception:
            if anthropic_errors:
                self.send_anthropic_error(400, "invalid_request_error", "invalid json")
            else:
                self.send_json(400, {"ok": False, "error": "invalid json"})
            return None

    def _check_admission(self, model, loaded, anthropic_errors=False):
        m = mem()
        power_profile, low_ram = _active_api_optimization_profile()
        rec_ctx = recommended_context_for_model(model, low_ram=low_ram, power_profile=power_profile)
        est_mb = estimate_model(
            model, rec_ctx, 1,
            flash_attention=True, low_ram=low_ram, power_profile=power_profile, kv_quant="q8_0"
        )["estimate_mb"]
        if loaded.get(model) != "loaded":
            admission = int(m.get("admission_mb", 0) or 0)
            if int(m.get("free_pct", 0) or 0) < 10:
                msg = "memory pressure; free memory and retry"
                if anthropic_errors:
                    self.send_anthropic_error(503, "overloaded_error", msg, {"Retry-After": "15"})
                else:
                    self.send_json(503, {"ok": False, "error": msg}, {"Retry-After": "15"})
                return None
            try:
                with open(STUDIO + "/config/studio.json", encoding="utf-8") as _cf:
                    mode = json.load(_cf).get("mode", "balanced")
            except Exception:
                mode = "balanced"
            target = {"eco": 5120, "balanced": 10240, "power": 16384, "creative": 10240}.get(mode, 10240)
            if mode != "power" and est_mb > target:
                msg = "admission refused: estimate %dMB exceeds %s target %dMB" % (est_mb, mode, target)
                if anthropic_errors:
                    self.send_anthropic_error(503, "overloaded_error", msg, {"Retry-After": "15"})
                else:
                    self.send_json(503, {"ok": False, "error": msg}, {"Retry-After": "15"})
                return None
            if admission < est_mb + MARGIN_MB:
                msg = "admission refused: needs %dMB, have %dMB" % (est_mb + MARGIN_MB, admission)
                if anthropic_errors:
                    self.send_anthropic_error(503, "overloaded_error", msg, {"Retry-After": "15"})
                else:
                    self.send_json(503, {"ok": False, "error": msg}, {"Retry-After": "15"})
                return None
        return est_mb

    def _register_job(self, gid, model, est_mb, capability="chat_gateway"):
        c = None
        try:
            c = db()
            t = utc()
            lease = secrets.token_hex(6)
            c.execute(
                "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner,payload_b64,est_memory_mb,client) VALUES(?,?,?,?,?,?,?,?,?,?)",
                (gid, t, t, capability, "RUNNING", model, "studio",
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
            return t, lease
        except Exception:
            try:
                if c is not None:
                    c.close()
            except Exception:
                pass
            return None, None

    def _finalize_job(self, gid, lease, t_start, t0, model, est_mb, state, err, collected, is_stream, ttft, usage_override=None, runtime_override=None):
        # Release heavy lock immediately so the next queued request starts without waiting for telemetry writes.
        lock_release(gid)
        body = b"".join(collected)[: 8 * 1024 * 1024]
        c = None
        try:
            c = db()
            c.execute("INSERT INTO gw_output(job_id,body,at) VALUES(?,?,?) ON CONFLICT(job_id) DO UPDATE SET body=excluded.body, at=excluded.at",
                      (gid, body, utc()))
            c.execute("UPDATE jobs SET state=?, output_path=?, error=?, updated_at=? WHERE id=?",
                      (state, "db:gw_output/" + gid, err if state == "FAILED" else "", utc(), gid))
            c.execute("UPDATE model_leases SET state='released' WHERE id=?", (lease,))
            c.execute("INSERT INTO events(job_id,at,kind,detail) VALUES(?,?,?,?)",
                      (gid, utc(), state.lower(), "gateway request"))
            usage = usage_override
            if usage is None:
                body_all = b"".join(collected)
                if not is_stream:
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
            in_tok = out_tok = reas = completion = None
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
            runtime_name = runtime_override or ("mlx" if "mlx" in model.lower() else "llama.cpp")
            c.execute(
                "INSERT OR IGNORE INTO usage_events(id,job_id,started_at,completed_at,model,instance,runtime,capability,client,source,status,input_tokens,output_tokens,reasoning_tokens,cached_tokens,total_tokens,ttft_ms,queue_ms,load_ms,infer_ms,e2e_ms,tps,prompt_tps,est_mem_mb,peak_mem_mb,error_category,cancelled,measurement,meta_json) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                ("u-" + gid, gid, t_start, utc(), model, model, runtime_name, "chat_gateway",
                 getattr(self, "client_name", None), "gateway", state, in_tok, out_tok, reas,
                 None, total_tokens,
                 int(ttft * 1000) if ttft is not None else None, 0, None,
                 int(duration * 1000), int(duration * 1000), tps, None, est_mb, None,
                 errcat, 1 if state == "CANCELLED" else 0,
                 "exact" if usage else "partial", "{}"))
            c.commit()
        except Exception as exc:
            try:
                sys.stderr.write("[gateway] finalize_job %s failed: %s\n" % (gid, exc))
                sys.stderr.flush()
            except Exception:
                pass
        finally:
            if c is not None:
                try:
                    c.close()
                except Exception:
                    pass
            lock_release(gid)

    def do_POST(self):
        self.request_id = "req_" + secrets.token_hex(8)
        if not self.host_ok():
            return self.send_json(421, {"ok": False, "error": "bad host"})
        path = self._clean_path()
        if path == "/v1/embeddings":
            return self._proxy_embeddings()
        if path == "/v1/images/generations":
            return self._handle_images_generations()
        if path == "/v1/audio/speech":
            return self._handle_audio_speech()
        if path == "/v1/studio/tasks":
            return self._handle_studio_tasks()
        if path == "/v1/messages/count_tokens":
            return self._handle_anthropic_count_tokens()
        if path == "/v1/messages":
            return self._handle_anthropic_messages()
        if path != "/v1/chat/completions":
            return self.send_json(404, {"ok": False, "error": "unknown path"})
        return self._handle_openai_chat_completions()

    def _authed_any(self, allowed_scopes):
        ok, name, scopes, _ = self.identity()
        self.client_name = name
        self.client_scopes = scopes
        if not ok:
            self.send_json(401, {"ok": False, "error": "unauthorized"})
            return False
        if "*" in scopes or any(s in scopes for s in allowed_scopes):
            return True
        self.send_json(403, {"ok": False, "error": "missing scope: " + allowed_scopes[0]})
        return False

    def _handle_images_generations(self):
        if not self._authed_any(["image:generate", "chat:execute"]):
            return
        req = self._read_json_body(anthropic_errors=False)
        if req is None:
            return
        prompt = str(req.get("prompt") or "").strip()
        if not prompt:
            return self.send_json(400, {"error": {"message": "prompt is required", "type": "invalid_request_error"}})
        try:
            n = max(1, min(4, int(req.get("n") or 1)))
        except (TypeError, ValueError):
            n = 1
        w, h = parse_image_size(req.get("size"), default_w=req.get("width") or 512, default_h=req.get("height") or 512)
        try:
            steps = max(1, min(50, int(req.get("steps") or 8)))
        except (TypeError, ValueError):
            steps = 8
        try:
            base_seed = int(req["seed"]) if req.get("seed") is not None else secrets.randbelow(2147483647)
        except (TypeError, ValueError):
            base_seed = 42
        response_format = str(req.get("response_format") or "b64_json").strip().lower()
        model = str(req.get("model") or "MFlux z-image-turbo Q4").strip()
        if model.lower() in ("dall-e-3", "dall-e-2", "gpt-image-1", "z-image-turbo", "auto", "local", ""):
            model = "MFlux z-image-turbo Q4"
        try:
            self.request.settimeout(UPSTREAM_IDLE_TIMEOUT)
        except Exception:
            pass
        host_hdr = (self.headers.get("Host") or ("%s:%d" % (HOST, PORT))).strip()
        url_prefix = "http" + "://" + host_hdr
        data_out = []
        for idx in range(n):
            payload = {"prompt": prompt, "width": w, "height": h, "steps": steps, "seed": base_seed + idx}
            ok, code, raw_bytes, _, job_obj, err = _studio_run_job("image", model, payload, timeout_s=300, fetch_artifact=(response_format != "url"))
            if not ok:
                return self.send_json(code if code >= 400 else 502, {"error": {"message": err or "image generation failed", "type": "server_error"}})
            jid = str((job_obj or {}).get("id") or "")
            if response_format == "url":
                data_out.append({"url": "%s/v1/artifacts/%s" % (url_prefix, jid), "revised_prompt": prompt})
            else:
                data_out.append({"b64_json": base64.b64encode(raw_bytes).decode("ascii"), "revised_prompt": prompt})
        return self.send_json(200, {"created": int(time.time()), "data": data_out})

    def _handle_audio_speech(self):
        if not self._authed_any(["speech:generate", "chat:execute"]):
            return
        req = self._read_json_body(anthropic_errors=False)
        if req is None:
            return
        text = str(req.get("input") or req.get("text") or "").strip()
        if not text:
            return self.send_json(400, {"error": {"message": "input text is required", "type": "invalid_request_error"}})
        voice = resolve_tts_voice(req.get("voice"))
        lang_code = str(req.get("lang_code") or "en").strip().lower()[:2] or "en"
        req_model = str(req.get("model") or "").strip()
        if "kokoro" in req_model.lower():
            model = "Kokoro-82M-bf16"
        elif req_model.lower() in ("", "tts-1", "tts-1-hd", "gpt-4o-mini-tts", "qwen3-tts", "auto", "local"):
            model = "Qwen3-TTS CustomVoice 4bit"
        else:
            model = req_model
        try:
            self.request.settimeout(UPSTREAM_IDLE_TIMEOUT)
        except Exception:
            pass
        ok, code, raw_bytes, ctype, job_obj, err = _studio_run_job(
            "tts", model, {"text": text, "voice": voice, "lang_code": lang_code}, timeout_s=300, fetch_artifact=True
        )
        if not ok:
            return self.send_json(code if code >= 400 else 502, {"error": {"message": err or "speech synthesis failed", "type": "server_error"}})
        self.send_response(200)
        self.send_header("Content-Type", ctype or "audio/wav")
        self.send_header("Content-Length", str(len(raw_bytes)))
        self._send_cors_headers()
        self.send_header("X-Request-Id", self.request_id)
        if isinstance(job_obj, dict) and job_obj.get("id"):
            self.send_header("X-Studio-Job-Id", str(job_obj["id"]))
        self.end_headers()
        try:
            self.wfile.write(raw_bytes)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass

    def _handle_studio_tasks(self):
        req = self._read_json_body(anthropic_errors=False)
        if req is None:
            return
        cap = str(req.get("capability") or "").strip()
        if not cap or not re.match(r"^[a-z0-9_]{1,40}$", cap):
            return self.send_json(400, {"ok": False, "error": "valid capability is required"})
        req_scope = _STUDIO_CAPABILITY_SCOPES.get(cap, "jobs:read")
        if not self._authed_any([req_scope, "chat:execute"]):
            return
        model = str(req.get("model") or "").strip() or None
        payload = req.get("payload") if isinstance(req.get("payload"), dict) else {}
        wait = bool(req.get("wait", True))
        include_b64 = bool(req.get("include_artifact_b64", False))
        try:
            timeout_s = max(5, min(900, int(req.get("timeout") or 300)))
        except (TypeError, ValueError):
            timeout_s = 300
        if not wait:
            submit_body = {"capability": cap, "payload": payload}
            if model:
                submit_body["model"] = model
            st, raw, _ = _studio_api_request("POST", "/api/jobs", body_obj=submit_body, timeout_s=30)
            try:
                obj = json.loads(raw.decode("utf-8", "replace"))
            except Exception:
                obj = {"ok": False, "error": "invalid studio response"}
            if st in (200, 201) and obj.get("id"):
                obj["artifact_url"] = "/v1/artifacts/" + str(obj["id"])
            return self.send_json(st, obj)
        try:
            self.request.settimeout(UPSTREAM_IDLE_TIMEOUT)
        except Exception:
            pass
        ok, code, raw_bytes, ctype, job_obj, err = _studio_run_job(cap, model, payload, timeout_s=timeout_s, fetch_artifact=include_b64)
        if not ok:
            return self.send_json(code if code >= 400 else 502, {"ok": False, "error": err or "studio task failed", "job": job_obj})
        jid = str((job_obj or {}).get("id") or "")
        out = {"ok": True, "id": jid, "state": "COMPLETED", "artifact_url": "/v1/artifacts/" + jid, "job": job_obj}
        if include_b64 and raw_bytes:
            out["content_type"] = ctype
            out["artifact_b64"] = base64.b64encode(raw_bytes).decode("ascii")
        return self.send_json(200, out)

    def _handle_anthropic_count_tokens(self):
        if not self.authed("chat:execute", anthropic_errors=True):
            return
        req = self._read_json_body(anthropic_errors=True)
        if req is None:
            return
        return self.send_json(200, {"input_tokens": estimate_anthropic_input_tokens(req)})

    def _send_upstream_chat(self, payload_req, is_stream, n_ctx, use_optimized=False):
        """Send chat completions to upstream (LM Studio or Optimized Engine), auto-recovering from context/template errors."""
        headers = {
            "Content-Type": "application/json",
            "Accept": "text/event-stream" if is_stream else "application/json",
        }
        target_host = HOST if use_optimized else UPSTREAM_HOST
        target_port = MAGNITUDE_PORT if use_optimized else UPSTREAM_PORT
        target_path = "/inference/v1/chat/completions" if use_optimized else "/v1/chat/completions"
        body_json = json.dumps(payload_req)
        upstream = None
        resp = None
        for attempt in range(2):
            upstream = http.client.HTTPConnection(target_host, target_port, timeout=UPSTREAM_IDLE_TIMEOUT)
            try:
                upstream.connect()
                if upstream.sock:
                    upstream.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                upstream.request("POST", target_path, body=body_json, headers=headers)
                resp = upstream.getresponse()
                break
            except (http.client.RemoteDisconnected, ConnectionResetError, BrokenPipeError):
                try:
                    upstream.close()
                except Exception:
                    pass
                if attempt == 1:
                    raise
                time.sleep(0.08)
            except Exception:
                try:
                    upstream.close()
                except Exception:
                    pass
                raise
        if resp.status == 200:
            return upstream, resp, ""
        detail = resp.read()[:1024].decode("utf-8", "replace")
        reported_ctx = _parse_exceed_context_n_ctx(resp.status, detail)
        retry_req = None
        if reported_ctx > 0:
            target_ctx = min(reported_ctx, n_ctx) if n_ctx and n_ctx > 0 else reported_ctx
            retry_req, _ = fit_openai_request_to_context(payload_req, target_ctx, aggressive=True)
        elif resp.status in (400, 500):
            low = detail.lower()
            if "system role not supported" in low or "roles must alternate" in low or "jinja" in low or "template" in low or "json schema error" in low:
                retry_req = dict(payload_req)
                msgs = [dict(m) for m in (retry_req.get("messages") or []) if isinstance(m, dict)]
                if "system role not supported" in low and msgs and msgs[0].get("role") == "system":
                    sys_txt = str(msgs.pop(0).get("content") or "").strip()
                    if msgs and msgs[0].get("role") == "user" and isinstance(msgs[0].get("content"), str):
                        msgs[0]["content"] = (sys_txt + "\n\n" + msgs[0]["content"]).strip()
                    else:
                        msgs.insert(0, {"role": "user", "content": sys_txt or "Continue."})
                if "tools" in retry_req and ("jinja" in low or "tool" in low or "template" in low or "json schema error" in low):
                    retry_req.pop("tools", None)
                    retry_req.pop("tool_choice", None)
                retry_req["messages"] = msgs
                normalize_openai_messages(retry_req)

        if retry_req is not None:
            try:
                upstream.close()
            except Exception:
                pass
            upstream = http.client.HTTPConnection(target_host, target_port, timeout=UPSTREAM_IDLE_TIMEOUT)
            try:
                upstream.request("POST", target_path, body=json.dumps(retry_req), headers=headers)
                resp = upstream.getresponse()
            except Exception:
                try:
                    upstream.close()
                except Exception:
                    pass
                raise
            if resp.status == 200:
                return upstream, resp, ""
            detail = resp.read()[:300].decode("utf-8", "replace")
        return upstream, resp, detail[:300]

    def _handle_anthropic_messages(self):
        if not self.authed("chat:execute", anthropic_errors=True):
            return
        anth_req = self._read_json_body(anthropic_errors=True)
        if anth_req is None:
            return
        requested_model = str(anth_req.get("model") or "")
        models_info = loaded_models_info()
        lm_loaded = loaded_models(models_info)
        opt_info = optimized_models_info()
        opt_avail = optimized_model_ids(opt_info)
        opt_loaded = optimized_loaded_model_ids(opt_info=opt_info)
        loaded = dict(lm_loaded)
        for oid in opt_loaded:
            if loaded.get(oid) != "loaded":
                loaded[oid] = "loaded"
        model, auto_routed, model_err = resolve_target_model(requested_model, loaded, is_anthropic=True)
        if model_err or not model:
            code = 503 if "No local model" in (model_err or "") else 400
            etype = "overloaded_error" if code == 503 else "invalid_request_error"
            return self.send_anthropic_error(code, etype, model_err or "invalid model")
        opt_loaded_match = match_optimized_model(model, opt_loaded)
        if opt_loaded_match:
            use_optimized = True
            model = opt_loaded_match
            loaded[model] = "loaded"
        else:
            opt_avail_match = match_optimized_model(model, opt_avail)
            use_optimized = bool(opt_avail_match and lm_loaded.get(model) != "loaded")
            if use_optimized:
                model = opt_avail_match

        est_mb = self._check_admission(model, loaded, anthropic_errors=True)
        if est_mb is None:
            return

        gid = "gw" + secrets.token_hex(5)
        if not lock_acquire(gid):
            return self.send_anthropic_error(
                429, "rate_limit_error", "a heavy workload is running", {"Retry-After": "10"}
            )

        t_start, lease = self._register_job(gid, model, est_mb)
        if not lease:
            lock_release(gid)
            return self.send_anthropic_error(503, "api_error", "could not register gateway job")

        oai_req = anthropic_to_openai_request(anth_req, model)
        is_stream = bool(oai_req.get("stream"))
        if is_stream:
            opts = oai_req.get("stream_options") or {}
            opts["include_usage"] = True
            oai_req["stream_options"] = opts

        response_model = requested_model if (auto_routed and requested_model) else model
        upstream = None
        collected = []
        state = "FAILED"
        err = ""
        t0 = time.time()
        ttft = None
        captured_usage = None

        did_preload, target_ctx, opt_label = _ensure_api_model_optimized_loaded(model, loaded, use_optimized=use_optimized)
        if did_preload:
            models_info = loaded_models_info(force=True)
        n_ctx = loaded_model_context(model, models_info) or target_ctx
        oai_req, compacted = fit_openai_request_to_context(oai_req, n_ctx, aggressive=False)
        est_in_tok = estimate_anthropic_input_tokens(anth_req)
        try:
            upstream, resp, detail = self._send_upstream_chat(oai_req, is_stream, n_ctx, use_optimized=use_optimized)
            if resp.status != 200:
                err = ("upstream HTTP %d: %s" % (resp.status, detail))[:300]
                return self.send_anthropic_error(
                    502, "api_error", "Local model backend returned HTTP %d: %s" % (resp.status, detail)
                )

            if is_stream:
                ttft, captured_usage = self._stream_anthropic_sse(
                    resp, response_model, model, t0, collected, est_input_tokens=est_in_tok, use_optimized=use_optimized,
                    opt_label=opt_label, context_length=n_ctx
                )
            else:
                raw_body = resp.read()
                collected.append(raw_body)
                oai_resp = json.loads(raw_body)
                if isinstance(oai_resp.get("usage"), dict):
                    captured_usage = oai_resp["usage"]
                anth_resp = openai_to_anthropic_response(oai_resp, response_model)
                self.send_json(200, anth_resp, extra={
                    "X-Studio-Resolved-Model": model,
                    "X-Studio-Engine": "optimized" if use_optimized else "standard",
                    "X-Studio-Optimization": opt_label,
                    "X-Studio-Context-Length": str(n_ctx),
                })
            state = "COMPLETED"
        except (BrokenPipeError, ConnectionResetError):
            state = "CANCELLED"
        except Exception as exc:
            state = "FAILED"
            err = (str(exc) or exc.__class__.__name__)[:300]
            try:
                if not is_stream:
                    self.send_anthropic_error(502, "api_error", err)
            except Exception:
                pass
        finally:
            try:
                if upstream:
                    upstream.close()
            except Exception:
                pass
            self._finalize_job(
                gid, lease, t_start, t0, model, est_mb, state, err,
                collected, is_stream, ttft, usage_override=captured_usage,
                runtime_override="optimized-moe" if use_optimized else None,
            )

    def _sse_write(self, event_name, payload_obj):
        data = "event: %s\ndata: %s\n\n" % (event_name, json.dumps(payload_obj, separators=(",", ":")))
        self.wfile.write(data.encode("utf-8"))
        self.wfile.flush()

    def _stream_anthropic_sse(self, resp, response_model, resolved_model, t0, collected, est_input_tokens=0, use_optimized=False, opt_label="balanced-low-ram", context_length=0):
        """Convert an upstream OpenAI SSE stream into Anthropic Messages SSE events."""
        try:
            self.request.settimeout(UPSTREAM_IDLE_TIMEOUT)
        except Exception:
            pass
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "close")
        self._send_cors_headers()
        self.send_header("X-Request-Id", self.request_id)
        self.send_header("X-Studio-Resolved-Model", resolved_model)
        self.send_header("X-Studio-Engine", "optimized" if use_optimized else "standard")
        self.send_header("X-Studio-Optimization", opt_label)
        if context_length:
            self.send_header("X-Studio-Context-Length", str(context_length))
        self.end_headers()
        self.close_connection = True

        msg_id = "msg_" + secrets.token_hex(12)
        self._sse_write("message_start", {
            "type": "message_start",
            "message": {
                "id": msg_id,
                "type": "message",
                "role": "assistant",
                "model": response_model,
                "content": [],
                "stop_reason": None,
                "stop_sequence": None,
                "usage": {"input_tokens": int(est_input_tokens or 0), "output_tokens": 0},
            },
        })

        next_block_idx = 0
        thinking_block_idx = None
        text_block_idx = None
        tool_blocks = {}  # openai tool_call index -> block_idx
        finish_reason = None
        usage = None
        ttft = None

        def close_thinking():
            nonlocal thinking_block_idx
            if thinking_block_idx is not None:
                self._sse_write("content_block_stop", {"type": "content_block_stop", "index": thinking_block_idx})
                thinking_block_idx = None

        def close_text():
            nonlocal text_block_idx
            if text_block_idx is not None:
                self._sse_write("content_block_stop", {"type": "content_block_stop", "index": text_block_idx})
                text_block_idx = None

        while True:
            raw_line = resp.readline()
            if not raw_line:
                break
            collected.append(raw_line)
            line = raw_line.decode("utf-8", "replace").strip()
            if not line or not line.startswith("data:"):
                continue
            payload = line[5:].strip()
            if payload == "[DONE]":
                break
            try:
                chunk = json.loads(payload)
            except Exception:
                continue
            if not isinstance(chunk, dict):
                continue
            if isinstance(chunk.get("usage"), dict):
                usage = chunk["usage"]
            choices = chunk.get("choices") or []
            if not choices:
                continue
            choice = choices[0] or {}
            if choice.get("finish_reason"):
                finish_reason = choice["finish_reason"]
            delta = choice.get("delta") or {}

            reasoning_delta = delta.get("reasoning_content") or delta.get("reasoning")
            if reasoning_delta:
                if ttft is None:
                    ttft = time.time() - t0
                close_text()
                if thinking_block_idx is None:
                    thinking_block_idx = next_block_idx
                    next_block_idx += 1
                    self._sse_write("content_block_start", {
                        "type": "content_block_start",
                        "index": thinking_block_idx,
                        "content_block": {"type": "thinking", "thinking": ""},
                    })
                self._sse_write("content_block_delta", {
                    "type": "content_block_delta",
                    "index": thinking_block_idx,
                    "delta": {"type": "thinking_delta", "thinking": str(reasoning_delta)},
                })

            content_delta = delta.get("content")
            if content_delta:
                if ttft is None:
                    ttft = time.time() - t0
                close_thinking()
                if text_block_idx is None:
                    text_block_idx = next_block_idx
                    next_block_idx += 1
                    self._sse_write("content_block_start", {
                        "type": "content_block_start",
                        "index": text_block_idx,
                        "content_block": {"type": "text", "text": ""},
                    })
                self._sse_write("content_block_delta", {
                    "type": "content_block_delta",
                    "index": text_block_idx,
                    "delta": {"type": "text_delta", "text": str(content_delta)},
                })

            tc_deltas = delta.get("tool_calls")
            if isinstance(tc_deltas, list) and tc_deltas:
                if ttft is None:
                    ttft = time.time() - t0
                close_thinking()
                close_text()
                for tc in tc_deltas:
                    if not isinstance(tc, dict):
                        continue
                    oai_idx = tc.get("index", 0)
                    fn = tc.get("function") or {}
                    if oai_idx not in tool_blocks:
                        blk_idx = next_block_idx
                        next_block_idx += 1
                        tool_blocks[oai_idx] = blk_idx
                        self._sse_write("content_block_start", {
                            "type": "content_block_start",
                            "index": blk_idx,
                            "content_block": {
                                "type": "tool_use",
                                "id": str(tc.get("id") or ("toolu_" + secrets.token_hex(8))),
                                "name": str(fn.get("name") or ""),
                                "input": {},
                            },
                        })
                    args_piece = fn.get("arguments")
                    if args_piece:
                        self._sse_write("content_block_delta", {
                            "type": "content_block_delta",
                            "index": tool_blocks[oai_idx],
                            "delta": {"type": "input_json_delta", "partial_json": str(args_piece)},
                        })

        close_thinking()
        close_text()
        for blk_idx in sorted(tool_blocks.values()):
            self._sse_write("content_block_stop", {"type": "content_block_stop", "index": blk_idx})

        if next_block_idx == 0:
            self._sse_write("content_block_start", {
                "type": "content_block_start",
                "index": 0,
                "content_block": {"type": "text", "text": ""},
            })
            self._sse_write("content_block_stop", {"type": "content_block_stop", "index": 0})

        stop_reason = _map_stop_reason(finish_reason, has_tool_use=bool(tool_blocks))
        out_tokens = int((usage or {}).get("completion_tokens") or 0)
        self._sse_write("message_delta", {
            "type": "message_delta",
            "delta": {"stop_reason": stop_reason, "stop_sequence": None},
            "usage": {"output_tokens": out_tokens},
        })
        self._sse_write("message_stop", {"type": "message_stop"})
        return ttft, usage

    def _handle_openai_chat_completions(self):
        if not self.authed("chat:execute"):
            return
        req = self._read_json_body(anthropic_errors=False)
        if req is None:
            return
        requested_model = str(req.get("model") or "")
        models_info = loaded_models_info()
        lm_loaded = loaded_models(models_info)
        opt_info = optimized_models_info()
        opt_avail = optimized_model_ids(opt_info)
        opt_loaded = optimized_loaded_model_ids(opt_info=opt_info)
        loaded = dict(lm_loaded)
        for oid in opt_loaded:
            if loaded.get(oid) != "loaded":
                loaded[oid] = "loaded"
        model, auto_routed, model_err = resolve_target_model(requested_model, loaded, is_anthropic=False)
        if model_err or not model:
            code = 503 if "No local model" in (model_err or "") else 400
            return self.send_json(code, {"ok": False, "error": model_err or "bad model id"})
        opt_loaded_match = match_optimized_model(model, opt_loaded)
        if opt_loaded_match:
            use_optimized = True
            model = opt_loaded_match
            loaded[model] = "loaded"
            req["model"] = model
        else:
            opt_avail_match = match_optimized_model(model, opt_avail)
            use_optimized = bool(opt_avail_match and lm_loaded.get(model) != "loaded")
            if use_optimized:
                model = opt_avail_match
                req["model"] = model
            elif auto_routed:
                req["model"] = model
        sanitize_openai_request_schemas(req)

        est_mb = self._check_admission(model, loaded, anthropic_errors=False)
        if est_mb is None:
            return

        gid = "gw" + secrets.token_hex(5)
        if not lock_acquire(gid):
            return self.send_json(429, {"ok": False, "error": "a heavy workload is running"},
                                  {"Retry-After": "10"})

        t_start, lease = self._register_job(gid, model, est_mb)
        if not lease:
            lock_release(gid)
            return self.send_json(503, {"ok": False, "error": "could not register gateway job"})

        upstream = None
        collected = []
        state = "FAILED"
        err = ""
        t0 = time.time()
        ttft = None
        is_stream = bool(req.get("stream"))
        if is_stream:
            opts = req.get("stream_options") or {}
            opts["include_usage"] = True
            req["stream_options"] = opts
        did_preload, target_ctx, opt_label = _ensure_api_model_optimized_loaded(model, loaded, use_optimized=use_optimized)
        if did_preload:
            models_info = loaded_models_info(force=True)
        n_ctx = loaded_model_context(model, models_info) or target_ctx
        req, compacted = fit_openai_request_to_context(req, n_ctx, aggressive=False)
        try:
            upstream, resp, detail = self._send_upstream_chat(req, is_stream, n_ctx, use_optimized=use_optimized)
            if resp.status != 200:
                err = ("upstream HTTP %d: %s" % (resp.status, detail))[:300]
                err_msg = detail or ("Local model backend returned HTTP %d" % resp.status)
                return self.send_json(502, {
                    "ok": False,
                    "error": {"message": err_msg, "type": "server_error", "code": resp.status},
                    "detail": detail,
                })
            if is_stream:
                try:
                    self.request.settimeout(UPSTREAM_IDLE_TIMEOUT)
                except Exception:
                    pass
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Cache-Control", "no-cache")
                self.send_header("Connection", "close")
                self._send_cors_headers()
                self.send_header("X-Request-Id", self.request_id)
                self.send_header("X-Studio-Resolved-Model", model)
                self.send_header("X-Studio-Engine", "optimized" if use_optimized else "standard")
                self.send_header("X-Studio-Optimization", opt_label)
                self.send_header("X-Studio-Context-Length", str(n_ctx))
                self.end_headers()
                self.close_connection = True
                while True:
                    chunk = resp.readline()
                    if not chunk:
                        break
                    collected.append(chunk)
                    if ttft is None and (b'"content"' in chunk or b'"reasoning' in chunk or b'"tool_calls"' in chunk) and b'"content":""' not in chunk:
                        ttft = time.time() - t0
                    self.wfile.write(chunk)
                    self.wfile.flush()
            else:
                body = resp.read()
                try:
                    oai_obj = json.loads(body)
                    if isinstance(oai_obj, dict) and isinstance(oai_obj.get("choices"), list) and oai_obj["choices"]:
                        m0 = oai_obj["choices"][0].get("message")
                        if isinstance(m0, dict) and not (m0.get("content") or "") and not m0.get("tool_calls"):
                            reas = m0.get("reasoning_content") or m0.get("reasoning") or ""
                            if reas:
                                m0["content"] = str(reas)
                                body = json.dumps(oai_obj).encode("utf-8")
                except Exception:
                    pass
                collected.append(body)
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self._send_cors_headers()
                self.send_header("X-Request-Id", self.request_id)
                self.send_header("X-Studio-Resolved-Model", model)
                self.send_header("X-Studio-Engine", "optimized" if use_optimized else "standard")
                self.send_header("X-Studio-Optimization", opt_label)
                self.send_header("X-Studio-Context-Length", str(n_ctx))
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
            self._finalize_job(
                gid, lease, t_start, t0, model, est_mb, state, err, collected, is_stream, ttft,
                runtime_override="optimized-moe" if use_optimized else None,
            )

    def _proxy_embeddings(self):
        ok, name, scopes, _ = self.identity()
        self.client_name = name
        self.client_scopes = scopes
        if not ok:
            return self.send_json(401, {"ok": False, "error": "unauthorized"})
        if "*" not in scopes and "embeddings:execute" not in scopes and "chat:execute" not in scopes:
            return self.send_json(403, {"ok": False, "error": "missing scope: embeddings:execute"})
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except (TypeError, ValueError):
            return self.send_json(400, {"ok": False, "error": "invalid content-length"})
        if n <= 0 or n > MAX_BODY:
            return self.send_json(400, {"ok": False, "error": "invalid body size"})
        raw = self.rfile.read(n)
        upstream = None
        try:
            upstream = http.client.HTTPConnection(UPSTREAM_HOST, UPSTREAM_PORT, timeout=60)
            upstream.request("POST", "/v1/embeddings", body=raw, headers={"Content-Type": "application/json"})
            resp = upstream.getresponse()
            body = resp.read()
            self.send_response(resp.status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("X-Request-Id", self.request_id)
            self.end_headers()
            self.wfile.write(body)
        except Exception:
            return self.send_json(503, {"ok": False, "error": "embeddings upstream unavailable"})
        finally:
            if upstream is not None:
                try:
                    upstream.close()
                except Exception:
                    pass

    def log_message(self, *args):
        pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
    request_queue_size = 128

    def handle_error(self, request, client_address):
        exc = sys.exc_info()[1]
        if isinstance(exc, (ConnectionResetError, BrokenPipeError, ConnectionAbortedError, TimeoutError)):
            return
        super().handle_error(request, client_address)


if __name__ == "__main__":
    try:
        import resource
        _soft, _hard = resource.getrlimit(resource.RLIMIT_NOFILE)
        _target = min(4096, _hard) if _hard > 0 else 4096
        if _soft < _target:
            resource.setrlimit(resource.RLIMIT_NOFILE, (_target, _hard))
    except Exception:
        pass
    init_db()
    with Server((BIND_HOST, PORT), Handler) as httpd:
        def _handle_stop(signum, frame):
            threading.Thread(target=httpd.shutdown, daemon=True).start()
        signal.signal(signal.SIGTERM, _handle_stop)
        signal.signal(signal.SIGINT, _handle_stop)
        httpd.serve_forever()
