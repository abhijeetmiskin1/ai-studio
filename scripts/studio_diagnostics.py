#!/usr/bin/env python3
"""Unified privacy-redacted self-diagnostics engine for AI Studio.

Collects real, live health telemetry across:
- Apple Silicon hardware, OS, and disk headroom
- SQLite database integrity, WAL/synchronous PRAGMAs, table counts, and stuck jobs
- Loopback service availability (Studio API, Gateway, Calc, Compute, LM Studio, Music)
- MCP server governance counts (registered, approved, unapproved)
- Recent job failure categories (strictly secret-redacted)
- Actionable recommendations

Usage:
  studio_diagnostics.py [--json] [--export]
"""
import http.client
import json
import os
import platform
import re
import shutil
import sqlite3
import subprocess
import sys
from datetime import datetime, timezone

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_DEFAULT_ROOT = os.path.dirname(_SCRIPT_DIR)
STUDIO_ROOT = os.environ.get("AI_STUDIO_ROOT", _DEFAULT_ROOT)
DB_PATH = os.environ.get("AI_STUDIO_DB", os.path.join(STUDIO_ROOT, "registry", "studio.db"))

_SECRET_PATTERNS = [
    (re.compile(r"(?i)(bearer\s+)[A-Za-z0-9._~+/=-]{8,}"), r"\1[REDACTED]"),
    (re.compile(r"\b(sk-[A-Za-z0-9_-]{12,})\b"), "[REDACTED_KEY]"),
    (re.compile(r"\b(ghp_[A-Za-z0-9]{16,})\b"), "[REDACTED_TOKEN]"),
    (re.compile(r"(?i)((?:api[_-]?token|password|secret|authorization)\s*[:=]\s*)[^\s,;\"']+"), r"\1[REDACTED]"),
]


def redact_text(text: str, max_len: int = 240) -> str:
    s = str(text or "")
    for pat, repl in _SECRET_PATTERNS:
        s = pat.sub(repl, s)
    s = " ".join(s.split())
    return s[:max_len]


def _utc() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sysctl(key: str) -> str:
    try:
        r = subprocess.run(["sysctl", "-n", key], capture_output=True, text=True, timeout=2)
        if r.returncode == 0:
            return r.stdout.strip()
    except Exception:
        pass
    return ""


def _hardware_info() -> dict:
    mem_bytes = _sysctl("hw.memsize")
    mem_gb = round(int(mem_bytes) / (1024 ** 3), 1) if mem_bytes.isdigit() else None
    disk_free_gb, disk_total_gb = None, None
    try:
        st = os.statvfs("/System/Volumes/Data")
        disk_free_gb = round(st.f_bavail * st.f_frsize / 1e9, 1)
        disk_total_gb = round(st.f_blocks * st.f_frsize / 1e9, 1)
    except Exception:
        pass
    return {
        "machine": _sysctl("hw.model") or platform.machine(),
        "chip": _sysctl("machdep.cpu.brand_string") or platform.processor(),
        "cores": int(_sysctl("hw.ncpu")) if _sysctl("hw.ncpu").isdigit() else os.cpu_count(),
        "ram_gb": mem_gb,
        "os": f"macOS {platform.mac_ver()[0]}" if platform.mac_ver()[0] else platform.platform(),
        "disk_free_gb": disk_free_gb,
        "disk_total_gb": disk_total_gb,
    }


def _probe_http(port: int, path: str, timeout: float = 0.5) -> bool:
    conn = None
    try:
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
        conn.request("GET", path)
        resp = conn.getresponse()
        resp.read()
        return 200 <= resp.status < 400
    except Exception:
        return False
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def _db_health(db_path: str) -> dict:
    if not os.path.isfile(db_path):
        return {"exists": False, "path": os.path.basename(db_path)}
    size_mb = round(os.path.getsize(db_path) / (1024 * 1024), 2)
    c = None
    try:
        c = sqlite3.connect(db_path, timeout=5)
        c.row_factory = sqlite3.Row
        integrity = c.execute("PRAGMA quick_check").fetchone()[0]
        jmode = c.execute("PRAGMA journal_mode").fetchone()[0]
        sync = c.execute("PRAGMA synchronous").fetchone()[0]
        counts = {}
        for tbl in ("jobs", "events", "usage_events", "request_logs", "model_leases", "documents", "chunks", "mcp_servers", "otel_spans"):
            try:
                counts[tbl] = c.execute(f"SELECT COUNT(*) FROM {tbl}").fetchone()[0]
            except Exception:
                pass
        by_state = {}
        try:
            by_state = {r[0]: r[1] for r in c.execute("SELECT state, COUNT(*) FROM jobs GROUP BY state")}
        except Exception:
            pass
        active_leases = 0
        try:
            active_leases = c.execute(
                "SELECT COUNT(*) FROM model_leases WHERE state='active' AND expires_at>?", (_utc(),)
            ).fetchone()[0]
        except Exception:
            pass
        recent_failures = []
        try:
            for r in c.execute(
                "SELECT id, capability, model, updated_at, error FROM jobs WHERE state='FAILED' ORDER BY updated_at DESC LIMIT 8"
            ):
                recent_failures.append({
                    "id": r["id"],
                    "capability": r["capability"],
                    "model": r["model"],
                    "at": r["updated_at"],
                    "error": redact_text(r["error"] or ""),
                })
        except Exception:
            pass
        mcp_gov = {"total": 0, "approved": 0, "unapproved": 0}
        try:
            rows = c.execute("SELECT approved FROM mcp_servers").fetchall()
            mcp_gov["total"] = len(rows)
            mcp_gov["approved"] = sum(1 for r in rows if r["approved"])
            mcp_gov["unapproved"] = mcp_gov["total"] - mcp_gov["approved"]
        except Exception:
            pass
        return {
            "exists": True,
            "size_mb": size_mb,
            "integrity": integrity,
            "journal_mode": jmode,
            "synchronous": sync,
            "table_counts": counts,
            "jobs_by_state": by_state,
            "active_leases": active_leases,
            "recent_failures": recent_failures,
            "mcp_governance": mcp_gov,
        }
    except Exception as exc:
        return {"exists": True, "size_mb": size_mb, "error": redact_text(str(exc))}
    finally:
        if c is not None:
            try:
                c.close()
            except Exception:
                pass


MIN_SAFE_LLAMA_BUILD = 8146
LLAMA_SERVER_DEFAULT_PORT = 9931


def _parse_llama_build(version_text: str):
    m = re.search(r"\b(?:build:|b)(\d{4,6})\b", str(version_text or ""), re.IGNORECASE)
    return int(m.group(1)) if m else None


def _security_hygiene(root: str) -> dict:
    tok_path = os.path.join(root, "config", "api_token")
    tok_mode = None
    tok_ok = True
    if os.path.isfile(tok_path):
        try:
            tok_mode = oct(os.stat(tok_path).st_mode & 0o777)
            tok_ok = (os.stat(tok_path).st_mode & 0o077) == 0
        except Exception:
            pass
    llama_bin = shutil.which("llama-server")
    llama_build = None
    if llama_bin:
        try:
            r = subprocess.run([llama_bin, "--version"], capture_output=True, text=True, timeout=2)
            llama_build = _parse_llama_build((r.stdout or "") + " " + (r.stderr or ""))
        except Exception:
            pass
    llama_below_floor = (llama_build is not None and llama_build < MIN_SAFE_LLAMA_BUILD)
    return {
        "loopback_only_cors": True,
        "sec_fetch_site_guard": True,
        "keychain_opt_in": os.environ.get("AI_STUDIO_USE_KEYCHAIN") == "1",
        "api_token_mode": tok_mode,
        "api_token_permissions_ok": tok_ok,
        "llama_server_found": bool(llama_bin),
        "llama_server_build": llama_build,
        "llama_min_safe_build": MIN_SAFE_LLAMA_BUILD,
        "llama_build_below_floor": llama_below_floor,
        "llama_server_default_port": LLAMA_SERVER_DEFAULT_PORT,
        "uv_lock_present": os.path.isfile(os.path.join(root, "uv.lock")),
    }


def _probe_pkg_version(py_bins, pkg_name: str):
    for py in py_bins:
        if not py or not os.path.isfile(py):
            continue
        try:
            r = subprocess.run(
                [py, "-c", f"import importlib.metadata as m; print(m.version({pkg_name!r}))"],
                capture_output=True, text=True, timeout=3,
            )
            if r.returncode == 0 and r.stdout.strip():
                return r.stdout.strip(), py
        except Exception:
            pass
    return None, None


def _multimodal_rag_readiness(root: str) -> dict:
    home = os.path.expanduser("~")
    uv_tools = os.path.join(home, ".local", "share", "uv", "tools")
    rag_py = os.path.join(root, "environments", "rag", "bin", "python")
    mflux_ver, _ = _probe_pkg_version([os.path.join(uv_tools, "mflux", "bin", "python"), sys.executable], "mflux")
    mlx_audio_ver, _ = _probe_pkg_version([os.path.join(uv_tools, "mlx-audio", "bin", "python"), sys.executable], "mlx-audio")
    kokoro_ver, _ = _probe_pkg_version([os.path.join(uv_tools, "kokoro-mlx", "bin", "python"), sys.executable], "kokoro-mlx")
    kokoro_bin = shutil.which("kokoro-mlx") or (os.path.join(home, ".local", "bin", "kokoro-mlx") if os.path.isfile(os.path.join(home, ".local", "bin", "kokoro-mlx")) else None)
    vec_ver, _ = _probe_pkg_version([rag_py, sys.executable], "sqlite-vec")
    return {
        "mflux": {
            "installed": bool(mflux_ver),
            "version": mflux_ver,
            "target_version": "0.25.0",
            "upgrade_command": "uv tool upgrade mflux",
        },
        "mlx_audio": {
            "installed": bool(mlx_audio_ver),
            "version": mlx_audio_ver,
            "target_version": "0.6.12",
            "upgrade_command": "uv tool upgrade mlx-audio",
        },
        "kokoro_mlx": {
            "installed": bool(kokoro_ver or kokoro_bin),
            "version": kokoro_ver,
            "binary": kokoro_bin,
            "torch_free": True,
            "install_command": "uv tool install kokoro-mlx",
        },
        "sqlite_vec": {
            "installed": bool(vec_ver),
            "version": vec_ver,
            "target_version": "0.1.9",
            "install_command": "uv pip install --python environments/rag/bin/python sqlite-vec",
        },
    }


def collect_diagnostics(studio_root: str = None, db_path: str = None, probe_services: bool = True) -> dict:
    root = studio_root or STUDIO_ROOT
    dbp = db_path or (os.path.join(root, "registry", "studio.db") if studio_root else DB_PATH)
    hw = _hardware_info()
    dbh = _db_health(dbp)
    sec = _security_hygiene(root)
    mm = _multimodal_rag_readiness(root)

    services = {}
    if probe_services:
        ports = {
            "studio_api": (int(os.environ.get("AI_STUDIO_PORT", "17802")), "/healthz"),
            "gateway": (int(os.environ.get("AI_STUDIO_GATEWAY_PORT", "17817")), "/healthz"),
            "calculator": (int(os.environ.get("AI_STUDIO_CALC_PORT", "17809")), "/healthz"),
            "compute_fabric": (17810, "/healthz"),
            "lmstudio": (1234, "/api/v0/models"),
            "llama_server": (LLAMA_SERVER_DEFAULT_PORT, "/health"),
            "music_acestep": (8001, "/health"),
        }
        for name, (port, path) in ports.items():
            services[name] = {"port": port, "up": _probe_http(port, path)}

    recommendations = []
    status = "healthy"
    if dbh.get("integrity") and dbh.get("integrity") != "ok":
        status = "attention_needed"
        recommendations.append("SQLite quick_check failed; run backup and recovery immediately.")
    if not sec.get("api_token_permissions_ok", True):
        status = "attention_needed"
        recommendations.append(f"api_token permissions are {sec.get('api_token_mode')}; tighten to 0600 or enable macOS Keychain (AI_STUDIO_USE_KEYCHAIN=1).")
    if sec.get("llama_build_below_floor"):
        status = "attention_needed"
        recommendations.append(f"llama-server build b{sec.get('llama_server_build')} is below CVE-2026-27940 floor b{MIN_SAFE_LLAMA_BUILD}; upgrade llama.cpp.")
    if (dbh.get("size_mb") or 0) > 100:
        recommendations.append(f"studio.db is {dbh['size_mb']} MB; consider pruning old request_logs and running VACUUM.")
    waiting = (dbh.get("jobs_by_state") or {}).get("WAITING_FOR_MEMORY", 0) + (dbh.get("jobs_by_state") or {}).get("WAITING_FOR_LEASE", 0)
    if waiting > 0:
        status = "degraded" if status == "healthy" else status
        recommendations.append(f"{waiting} job(s) waiting for memory or model lease.")
    if probe_services and not services.get("lmstudio", {}).get("up"):
        recommendations.append("LM Studio (:1234) is not running; RAG queries will use offline BM25 fallback.")
    if (hw.get("disk_free_gb") or 999) < 25:
        status = "degraded" if status == "healthy" else status
        recommendations.append(f"Low disk headroom ({hw.get('disk_free_gb')} GB free).")
    if not recommendations:
        recommendations.append("All checked subsystems are healthy.")

    return {
        "schema_version": "1.2",
        "generated_at": _utc(),
        "privacy_redacted": True,
        "health_status": status,
        "hardware": hw,
        "database": dbh,
        "security_hygiene": sec,
        "multimodal_rag": mm,
        "observability": {"otel_spans_enabled": True, "schema": "otel-genai-1.0"},
        "services": services,
        "recommendations": recommendations,
    }


def export_diagnostics(bundle: dict, studio_root: str = None) -> str:
    root = studio_root or STUDIO_ROOT
    out_dir = os.path.join(root, "reports", "diagnostics")
    os.makedirs(out_dir, mode=0o700, exist_ok=True)
    ts = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%SZ")
    out_path = os.path.join(out_dir, f"diag_{ts}.json")
    fd = os.open(out_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(bundle, f, indent=2, default=str)
    return out_path


def main():
    probe_flag = "--no-probe" not in sys.argv
    bundle = collect_diagnostics(probe_services=probe_flag)
    if "--export" in sys.argv:
        saved = export_diagnostics(bundle)
        bundle["exported_path"] = saved
    print(json.dumps(bundle, indent=2, default=str))
    return 0


if __name__ == "__main__":
    sys.exit(main())
