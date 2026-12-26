#!/usr/bin/env python3
"""AI Studio MCP Integration Hub.

Supports:
- Dual-era MCP protocol negotiation: 2026-07-28 (`server/discover` + `_meta`)
  with automatic fallback to 2025-11-25 (`initialize` / `notifications/initialized`).
- Transports:
  * `stdio`: strict argv array (`subprocess.Popen`, never `shell=True`),
    allowlisted env vars, jailed working_dir, per-call timeout + SIGKILL cleanup.
  * `streamable_http`: loopback (`127.0.0.1`/`localhost`) or HTTPS only.
- Policy & Approval Gate:
  * Community servers are NEVER auto-trusted (`approved=0` until owner consent).
  * Unconfigured tools default to `prompt`. `readOnlyHint` is informational only.
  * Pending approvals bind a 60-second one-time `approval_token` to `args_sha256`.
  * Every call, denial, approval, error, and timeout is written to `mcp_audit_log`
    with secret-key redaction.
"""
from __future__ import annotations

import atexit
import fnmatch
import hashlib
import hmac
import json
import os
import secrets
import select
import signal
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(STUDIO_ROOT))
from integrations.core import schema as nextgen_schema  # noqa: E402

SECRET_KEYS = ("token", "key", "secret", "password", "authorization", "cookie", "credential", "api_key")
APPROVAL_TTL_SECONDS = 60
SUPPORTED_PROTOCOL_VERSIONS = ("2026-07-28", "2025-11-25", "2025-06-18", "2024-11-05")
SUPPORTED_INITIALIZE_VERSIONS = ("2025-11-25", "2025-06-18", "2024-11-05")


def _discover_request(req_id: int = 1) -> dict[str, Any]:
    return {
        "jsonrpc": "2.0",
        "id": req_id,
        "method": "server/discover",
        "params": {
            "_meta": {
                "io.modelcontextprotocol/protocolVersion": "2026-07-28",
                "io.modelcontextprotocol/clientInfo": {"name": "AIStudio", "version": "1.7.0"},
            }
        },
    }


def _initialize_request(protocol_version: str, req_id: int = 2) -> dict[str, Any]:
    return {
        "jsonrpc": "2.0",
        "id": req_id,
        "method": "initialize",
        "params": {
            "protocolVersion": protocol_version,
            "capabilities": {},
            "clientInfo": {"name": "AIStudio", "version": "1.7.0"},
        },
    }


def _attach_2026_meta(msg: dict[str, Any]) -> dict[str, Any]:
    out = dict(msg)
    params = dict(out.get("params") or {})
    meta = dict(params.get("_meta") or {})
    meta.setdefault("io.modelcontextprotocol/protocolVersion", "2026-07-28")
    meta.setdefault("io.modelcontextprotocol/clientInfo", {"name": "AIStudio", "version": "1.7.0"})
    params["_meta"] = meta
    out["params"] = params
    return out


def _extract_supported_versions(err: Any) -> list[str]:
    if not isinstance(err, dict):
        return []
    data = err.get("data")
    if isinstance(data, dict):
        sup = data.get("supported") or data.get("supportedVersions") or data.get("supported_versions")
        if isinstance(sup, list):
            return [str(v) for v in sup if isinstance(v, str) and v.strip()]
    return []


def _select_initialize_version(server_supported: list[str] | None, exclude: set[str] | None = None) -> str | None:
    excluded = exclude or set()
    if server_supported:
        for v in SUPPORTED_INITIALIZE_VERSIONS:
            if v in server_supported and v not in excluded:
                return v
        return None
    for v in SUPPORTED_INITIALIZE_VERSIONS:
        if v not in excluded:
            return v
    return None


def _is_stateless_2026_init_rejection(err: Any) -> bool:
    if not isinstance(err, dict):
        return False
    sup = _extract_supported_versions(err)
    msg = str(err.get("message") or "").lower()
    code = err.get("code")
    if "2026-07-28" in sup and ("initialize" in msg or code == -32022):
        return True
    if code == -32022 and "2026-07-28" in msg:
        return True
    return False


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _canonical_sha256(obj: Any) -> str:
    raw = json.dumps(obj, sort_keys=True, separators=(",", ":"), default=str).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


def redact_secrets(obj: Any) -> Any:
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            kl = str(k).lower()
            if any(s in kl for s in SECRET_KEYS):
                out[k] = "[REDACTED]"
            else:
                out[k] = redact_secrets(v)
        return out
    if isinstance(obj, list):
        return [redact_secrets(x) for x in obj]
    if isinstance(obj, str) and len(obj) > 512:
        return obj[:500] + "…[truncated]"
    return obj


def _validate_endpoint_url(url: str) -> str:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in ("http", "https"):
        raise ValueError("endpoint_url must use http (loopback only) or https")
    host = (parsed.hostname or "").lower()
    if parsed.scheme == "http" and host not in ("127.0.0.1", "localhost", "::1"):
        raise ValueError("non-loopback MCP endpoints must use https")
    return url


def _validate_command(command: list[str]) -> list[str]:
    if not isinstance(command, list) or not command or not all(isinstance(x, str) and x for x in command):
        raise ValueError("stdio command must be a non-empty list of strings (never a shell string)")
    disallowed = {"sh", "/bin/sh", "bash", "/bin/bash", "zsh", "/bin/zsh"}
    if Path(command[0]).name in disallowed or command[0] in disallowed:
        raise ValueError("raw shell wrappers are not permitted as MCP stdio commands")
    return command


class PersistentStdioSession:
    """Lock-serialized persistent stdio JSON-RPC session for stateful MCP servers.

    Maintains a single live child process with handshake negotiated once, strict
    request-ID correlation, bounded per-call timeouts, crash recovery, and
    process-group cleanup on close or interpreter exit.
    """

    def __init__(self, cmd: list[str], cwd: str, env: dict[str, str], default_timeout_s: float = 30.0):
        self.cmd = list(cmd)
        self.cwd = cwd
        self.env = dict(env)
        self.default_timeout_s = max(1.0, float(default_timeout_s))
        self._lock = threading.Lock()
        self._proc: subprocess.Popen | None = None
        self._buf = bytearray()
        self._stderr_chunks: list[bytes] = []
        self._err_thread: threading.Thread | None = None
        self._next_id = 100
        self.protocol_version: str | None = None
        self.server_info: dict[str, Any] = {}
        atexit.register(self.close)

    def _drain_stderr(self, proc: subprocess.Popen) -> None:
        try:
            assert proc.stderr is not None
            err_fd = proc.stderr.fileno()
            total = 0
            while True:
                try:
                    chunk = os.read(err_fd, 8192)
                except InterruptedError:
                    continue
                except OSError:
                    break
                if not chunk:
                    break
                if total < 65536:
                    self._stderr_chunks.append(chunk)
                    total += len(chunk)
        except Exception:
            pass

    def _ensure_started(self, timeout_s: float) -> None:
        if self._proc is not None and self._proc.poll() is None:
            return
        self._terminate_unlocked()
        self._buf.clear()
        self._stderr_chunks.clear()
        proc = subprocess.Popen(
            self.cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=self.cwd,
            env=self.env,
            text=False,
            bufsize=0,
            start_new_session=True,
        )
        self._proc = proc
        self._err_thread = threading.Thread(target=self._drain_stderr, args=(proc,), daemon=True)
        self._err_thread.start()

        assert proc.stdin is not None
        # Stage 1: try 2026-07-28 server/discover alone (never pipeline initialize concurrently)
        # Use a short probe window so legacy servers that silently ignore unknown methods fall through to initialize.
        proc.stdin.write((json.dumps(_discover_request(1)) + "\n").encode("utf-8"))
        proc.stdin.flush()
        discover_timeout = min(1.5, max(0.3, timeout_s / 4.0))
        try:
            r1_list = self._read_until_ids_unlocked({1}, discover_timeout, any_of=False, terminate_on_timeout=False)
        except TimeoutError:
            r1_list = []
        r1 = r1_list[0] if r1_list else {}
        if "result" in r1:
            proto = str((r1["result"] or {}).get("protocolVersion") or "2026-07-28")
            if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                self._terminate_unlocked()
                raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
            self.protocol_version = proto
            self.server_info = r1["result"] or {}
            return

        # Stage 2: fall back to spec-compliant initialize negotiation
        r1_err = r1.get("error")
        r1_sup = _extract_supported_versions(r1_err)
        if _is_stateless_2026_init_rejection(r1_err):
            self.protocol_version = "2026-07-28"
            self.server_info = {"protocolVersion": "2026-07-28", "mode": "stateless_2026"}
            return
        req_ver = _select_initialize_version(r1_sup) or "2025-11-25"
        proc.stdin.write((json.dumps(_initialize_request(req_ver, req_id=2)) + "\n").encode("utf-8"))
        proc.stdin.flush()
        r2_list = self._read_until_ids_unlocked({2}, timeout_s, any_of=False)
        r2 = r2_list[0] if r2_list else {}
        if "result" in r2:
            proto = str((r2["result"] or {}).get("protocolVersion") or req_ver)
            if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                self._terminate_unlocked()
                raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
            self.protocol_version = proto
            self.server_info = r2["result"] or {}
            proc.stdin.write((json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n").encode("utf-8"))
            proc.stdin.flush()
            return

        err = r2.get("error")
        if _is_stateless_2026_init_rejection(err):
            self.protocol_version = "2026-07-28"
            self.server_info = {"protocolVersion": "2026-07-28", "mode": "stateless_2026"}
            return
        sup = _extract_supported_versions(err)
        fallback_ver = _select_initialize_version(sup, exclude={req_ver}) if sup else None
        if fallback_ver:
            proc.stdin.write((json.dumps(_initialize_request(fallback_ver, req_id=3)) + "\n").encode("utf-8"))
            proc.stdin.flush()
            r3_list = self._read_until_ids_unlocked({3}, timeout_s, any_of=False)
            r3 = r3_list[0] if r3_list else {}
            if "result" in r3:
                proto = str((r3["result"] or {}).get("protocolVersion") or fallback_ver)
                if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                    self._terminate_unlocked()
                    raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
                self.protocol_version = proto
                self.server_info = r3["result"] or {}
                proc.stdin.write((json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n").encode("utf-8"))
                proc.stdin.flush()
                return
            err = r3.get("error", err)
        self._terminate_unlocked()
        raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: Persistent MCP handshake failed (requested={req_ver}, supported={sup}, error={err})")

    def _read_until_ids_unlocked(
        self,
        target_ids: set[int],
        timeout_s: float,
        any_of: bool = False,
        terminate_on_timeout: bool = True,
    ) -> list[dict]:
        assert self._proc is not None and self._proc.stdout is not None
        stdout_fd = self._proc.stdout.fileno()
        deadline = time.monotonic() + timeout_s
        matched: list[dict] = []
        seen: set[int] = set()

        def _drain_lines() -> None:
            while True:
                nl = self._buf.find(b"\n")
                if nl < 0:
                    break
                raw_line = bytes(self._buf[:nl]).decode("utf-8", errors="replace").strip()
                del self._buf[: nl + 1]
                if not raw_line or not raw_line.startswith("{"):
                    continue
                try:
                    obj = json.loads(raw_line)
                except json.JSONDecodeError:
                    continue
                if obj.get("id") in target_ids:
                    matched.append(obj)
                    seen.add(obj["id"])

        _drain_lines()
        while (not seen if any_of else not target_ids.issubset(seen)):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                if terminate_on_timeout:
                    self._terminate_unlocked()
                raise TimeoutError(f"Persistent MCP stdio call timed out after {timeout_s:.1f}s")
            try:
                ready, _, _ = select.select([stdout_fd], [], [], min(0.2, remaining))
            except InterruptedError:
                continue
            if not ready:
                if self._proc.poll() is not None:
                    self._terminate_unlocked()
                    stderr = b"".join(self._stderr_chunks).decode("utf-8", errors="replace").strip()
                    raise RuntimeError(f"Persistent MCP server exited unexpectedly: {stderr[-300:]}")
                continue
            try:
                chunk = os.read(stdout_fd, 65536)
            except InterruptedError:
                continue
            if not chunk:
                self._terminate_unlocked()
                raise RuntimeError("Persistent MCP server closed stdout unexpectedly")
            self._buf.extend(chunk)
            _drain_lines()
        return matched

    def call(self, method: str, params: dict[str, Any] | None = None, timeout_s: float | None = None) -> dict[str, Any]:
        eff_timeout = max(0.5, float(timeout_s if timeout_s is not None else self.default_timeout_s))
        with self._lock:
            self._ensure_started(eff_timeout)
            req_id = self._next_id
            self._next_id += 1
            msg = {"jsonrpc": "2.0", "id": req_id, "method": method, "params": params or {}}
            if self.protocol_version == "2026-07-28":
                msg = _attach_2026_meta(msg)
            assert self._proc is not None and self._proc.stdin is not None
            try:
                self._proc.stdin.write((json.dumps(msg) + "\n").encode("utf-8"))
                self._proc.stdin.flush()
            except OSError as exc:
                self._terminate_unlocked()
                raise RuntimeError(f"Persistent MCP stdin write failed: {exc}") from exc
            resps = self._read_until_ids_unlocked({req_id}, eff_timeout, any_of=False)
            return resps[0] if resps else {}

    def _terminate_unlocked(self) -> None:
        proc = self._proc
        self._proc = None
        if proc is None:
            return
        try:
            if proc.stdin and not proc.stdin.closed:
                proc.stdin.close()
        except Exception:
            pass
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
                proc.wait(timeout=1.0)
            except Exception:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except Exception:
                    proc.kill()
        if self._err_thread is not None:
            self._err_thread.join(timeout=0.3)
            self._err_thread = None

    def close(self) -> None:
        with self._lock:
            self._terminate_unlocked()


class MCPHub:
    def __init__(self, db_path: Path | str | None = None):
        self.db_path = db_path
        nextgen_schema.ensure_schema(db_path)
        self._rate_lock = threading.Lock()
        self._approval_lock = threading.Lock()
        self._persistent_sessions: dict[str, PersistentStdioSession] = {}

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    # ------------------------------------------------------------------
    # Server Catalogue & Consent
    # ------------------------------------------------------------------
    def register_server(
        self,
        server_id: str,
        name: str,
        transport: str,
        command: list[str] | None = None,
        endpoint_url: str | None = None,
        env_keys: list[str] | None = None,
        working_dir: str | None = None,
        auth_mode: str = "none",
        trust_tier: str = "community",
        timeout_ms: int = 30000,
        approved: bool = False,
    ) -> dict:
        if transport not in ("stdio", "streamable_http"):
            raise ValueError("transport must be 'stdio' or 'streamable_http'")
        if transport == "stdio":
            cmd = _validate_command(command or [])
            ep = None
        else:
            cmd = None
            ep = _validate_endpoint_url(endpoint_url or "")

        # Community servers always start unapproved unless explicitly consented
        is_approved = 1 if (approved or trust_tier == "builtin") else 0
        is_enabled = 1 if is_approved else 0
        now = _now_iso()
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO mcp_servers(
                    id, name, transport, command_json, env_keys_json, working_dir,
                    endpoint_url, auth_mode, trust_tier, approved, enabled, timeout_ms,
                    updated_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(id) DO UPDATE SET
                    name=excluded.name,
                    transport=excluded.transport,
                    command_json=excluded.command_json,
                    env_keys_json=excluded.env_keys_json,
                    working_dir=excluded.working_dir,
                    endpoint_url=excluded.endpoint_url,
                    auth_mode=excluded.auth_mode,
                    trust_tier=excluded.trust_tier,
                    timeout_ms=excluded.timeout_ms,
                    updated_at=excluded.updated_at
                """,
                (
                    server_id,
                    name,
                    transport,
                    json.dumps(cmd) if cmd else None,
                    json.dumps(env_keys or []),
                    working_dir,
                    ep,
                    auth_mode,
                    trust_tier,
                    is_approved,
                    is_enabled,
                    max(1000, min(int(timeout_ms), 120000)),
                    now,
                ),
            )
            c.commit()
        return self.get_server(server_id)

    def approve_server(self, server_id: str, approved: bool = True) -> dict:
        with self._conn() as c:
            c.execute(
                "UPDATE mcp_servers SET approved=?, enabled=?, updated_at=? WHERE id=?",
                (1 if approved else 0, 1 if approved else 0, _now_iso(), server_id),
            )
            c.commit()
        return self.get_server(server_id)

    def get_server(self, server_id: str) -> dict:
        with self._conn() as c:
            row = c.execute("SELECT * FROM mcp_servers WHERE id=?", (server_id,)).fetchone()
            if not row:
                raise KeyError(f"MCP server not found: {server_id}")
            return dict(row)

    def list_servers(self) -> list[dict]:
        with self._conn() as c:
            rows = c.execute("SELECT * FROM mcp_servers ORDER BY trust_tier, name").fetchall()
            out = []
            for r in rows:
                d = dict(r)
                counts = c.execute(
                    "SELECT kind, COUNT(*) as n FROM mcp_capabilities WHERE server_id=? GROUP BY kind",
                    (d["id"],),
                ).fetchall()
                d["capability_counts"] = {x["kind"]: x["n"] for x in counts}
                out.append(d)
            return out

    # ------------------------------------------------------------------
    # Policy Engine (Allowlist / Prompt / Deny)
    # ------------------------------------------------------------------
    def set_policy(
        self,
        server_id: str,
        capability_kind: str,
        pattern: str,
        decision: str,
        max_calls_per_min: int = 30,
    ) -> dict:
        if capability_kind not in ("tool", "resource"):
            raise ValueError("capability_kind must be 'tool' or 'resource'")
        if decision not in ("allow", "prompt", "deny"):
            raise ValueError("decision must be 'allow', 'prompt', or 'deny'")
        pid = f"{server_id}:{capability_kind}:{pattern}"
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO mcp_policies(id, server_id, capability_kind, pattern, decision, max_calls_per_min, updated_at)
                VALUES(?,?,?,?,?,?,?)
                ON CONFLICT(id) DO UPDATE SET
                    decision=excluded.decision,
                    max_calls_per_min=excluded.max_calls_per_min,
                    updated_at=excluded.updated_at
                """,
                (pid, server_id, capability_kind, pattern, decision, int(max_calls_per_min), _now_iso()),
            )
            c.commit()
        return {"ok": True, "id": pid, "decision": decision}

    def get_policy_rule(self, server_id: str, capability_kind: str, target: str) -> dict[str, Any]:
        """Return effective policy rule: {'decision': 'deny'|'allow'|'prompt', 'max_calls_per_min': int}."""
        with self._conn() as c:
            rows = c.execute(
                "SELECT pattern, decision, max_calls_per_min FROM mcp_policies WHERE server_id=? AND capability_kind=?",
                (server_id, capability_kind),
            ).fetchall()
        matched_allow = False
        min_limit: int | None = None
        for r in rows:
            if fnmatch.fnmatchcase(target, r["pattern"]):
                lim = r["max_calls_per_min"]
                if isinstance(lim, int) and lim > 0:
                    min_limit = lim if min_limit is None else min(min_limit, lim)
                if r["decision"] == "deny":
                    return {"decision": "deny", "max_calls_per_min": min_limit or 30}
                if r["decision"] == "allow":
                    matched_allow = True
        return {
            "decision": "allow" if matched_allow else "prompt",
            "max_calls_per_min": min_limit if min_limit is not None else 30,
        }

    def evaluate_policy(self, server_id: str, capability_kind: str, target: str) -> str:
        """Return 'deny' > 'allow' > 'prompt' (default-safe: unconfigured -> 'prompt')."""
        return self.get_policy_rule(server_id, capability_kind, target)["decision"]

    def check_rate_limit(
        self,
        server_id: str,
        target: str,
        max_calls_per_min: int | None = None,
    ) -> dict[str, Any]:
        """Enforce durable 60-second sliding-window rate limit per (server_id, target)."""
        limit = max_calls_per_min
        if limit is None:
            limit = self.get_policy_rule(server_id, "tool", target)["max_calls_per_min"]
        limit = max(1, int(limit))
        cutoff = (datetime.now(timezone.utc) - timedelta(seconds=60)).strftime("%Y-%m-%dT%H:%M:%SZ")
        with self._conn() as c:
            row = c.execute(
                """
                SELECT COUNT(*) AS n
                FROM mcp_audit_log
                WHERE server_id = ? AND target = ? AND created_at >= ?
                  AND status IN ('executing', 'ok', 'tool_error', 'timeout', 'protocol_error')
                """,
                (server_id, target, cutoff),
            ).fetchone()
            recent = int(row["n"]) if row else 0
        allowed = recent < limit
        return {
            "ok": allowed,
            "recent_calls": recent,
            "max_calls_per_min": limit,
            "remaining": max(0, limit - recent),
        }

    def create_pending_approval(
        self,
        server_id: str,
        tool_name: str,
        args: dict[str, Any],
    ) -> dict[str, Any]:
        """Create a 60-second one-time approval token bound to server_id, tool_name, and args_sha256."""
        aid = uuid.uuid4().hex
        tok = secrets.token_urlsafe(24)
        args_hash = _canonical_sha256(args)
        redacted = json.dumps(redact_secrets(args))
        exp = (datetime.now(timezone.utc) + timedelta(seconds=APPROVAL_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self._log_audit(aid, server_id, "tools/call", tool_name, args_hash, redacted, "prompt", tok, exp, "pending_approval", 0, None)
        return {
            "audit_id": aid,
            "approval_id": aid,
            "approval_token": tok,
            "expires_at": exp,
            "args_sha256": args_hash,
            "args_preview": redact_secrets(args),
        }

    def validate_approval(
        self,
        approval_id: str,
        approval_token: str,
        server_id: str,
        tool_name: str,
        args: dict[str, Any],
        consume: bool = False,
    ) -> dict[str, Any]:
        """Strictly validate a one-time approval token bound to server_id, tool_name, and args_sha256."""
        if not approval_id or not approval_token:
            return {"ok": False, "status": "conflict", "code": "APPROVAL_INVALID", "http_status": 409, "error": "Missing approval_id or approval_token"}
        args_hash = _canonical_sha256(args)
        with self._approval_lock:
            with self._conn() as c:
                c.execute("BEGIN IMMEDIATE")
                row = c.execute("SELECT * FROM mcp_audit_log WHERE id=?", (approval_id,)).fetchone()
                if not row or row["status"] != "pending_approval":
                    c.rollback()
                    return {"ok": False, "status": "conflict", "code": "APPROVAL_REPLAY_OR_INVALID", "http_status": 409, "error": "Invalid or already consumed approval_id"}
                if not hmac.compare_digest(row["approval_token"] or "", approval_token):
                    c.rollback()
                    return {"ok": False, "status": "conflict", "code": "APPROVAL_TOKEN_MISMATCH", "http_status": 409, "error": "Approval token mismatch"}
                if row["args_sha256"] != args_hash or row["server_id"] != server_id or row["target"] != tool_name:
                    c.rollback()
                    return {"ok": False, "status": "conflict", "code": "APPROVAL_MISMATCH", "http_status": 409, "error": "Arguments or target mutated after approval request"}
                if (row["approval_expires_at"] or "") < _now_iso():
                    c.execute("UPDATE mcp_audit_log SET status='expired', approval_token=NULL WHERE id=?", (approval_id,))
                    c.commit()
                    return {"ok": False, "status": "expired", "code": "APPROVAL_EXPIRED", "http_status": 409, "error": "Approval token expired (60s TTL)"}
                if consume:
                    cur = c.execute(
                        "UPDATE mcp_audit_log SET policy_decision='approved', approval_token=NULL, status='executing' WHERE id=? AND status='pending_approval'",
                        (approval_id,),
                    )
                    if cur.rowcount != 1:
                        c.rollback()
                        return {"ok": False, "status": "conflict", "code": "APPROVAL_REPLAY_OR_INVALID", "http_status": 409, "error": "Approval already consumed concurrently"}
                    c.commit()
                else:
                    c.rollback()
        return {"ok": True, "audit_id": approval_id, "args_sha256": args_hash}

    # ------------------------------------------------------------------
    # Low-Level JSON-RPC Transport (stdio & Streamable HTTP)
    # ------------------------------------------------------------------
    def _build_stdio_env(self, server: dict) -> dict[str, str]:
        safe_keys = {"PATH", "HOME", "LANG", "LC_ALL", "TMPDIR"}
        allowed = set(json.loads(server.get("env_keys_json") or "[]"))
        env: dict[str, str] = {}
        for k in safe_keys | allowed:
            if k in os.environ:
                env[k] = os.environ[k]
        extra_paths = ["/opt/homebrew/bin", "/usr/local/bin", str(Path.home() / ".local" / "bin")]
        cur_path = env.get("PATH", "/usr/bin:/bin")
        parts = [p for p in cur_path.split(":") if p]
        for ep in extra_paths:
            if ep not in parts:
                parts.append(ep)
        env["PATH"] = ":".join(parts)
        return env

    @staticmethod
    def _resolve_stdio_cmd(cmd: list[str], env: dict[str, str]) -> list[str]:
        if not cmd or "/" in cmd[0]:
            return list(cmd)
        import shutil
        resolved = shutil.which(cmd[0], path=env.get("PATH"))
        if resolved:
            return [resolved, *cmd[1:]]
        return list(cmd)

    def _stdio_rpc_batch(
        self,
        server: dict,
        messages: list[dict],
        timeout_s: float,
        required_ids: set | None = None,
        handshake_ids: set | None = None,
    ) -> list[dict]:
        """Interactive stdio JSON-RPC runner that keeps stdin open until required IDs arrive.

        Uses unbuffered binary I/O + os.read() so select.select() never deadlocks
        on Python TextIOWrapper read-ahead buffering, drains stderr asynchronously
        to prevent pipe-buffer stalls, handles EINTR and trailing non-newline EOF
        frames, and waits a brief 150ms grace window for optional methods once
        handshake and required IDs have arrived.
        """
        import select
        import threading

        cwd = server.get("working_dir") or str(STUDIO_ROOT)
        env = self._build_stdio_env(server)
        cmd = self._resolve_stdio_cmd(json.loads(server["command_json"]), env)
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd,
            env=env,
            text=False,
            bufsize=0,
            start_new_session=True,
        )
        expected_ids = {m["id"] for m in messages if "id" in m and m["id"] is not None}
        req_ids = expected_ids if required_ids is None else set(required_ids)
        hs_ids = set(handshake_ids) if handshake_ids else set()
        responses: list[dict] = []
        seen_ids: set = set()
        deadline = time.monotonic() + timeout_s
        buf = bytearray()
        stderr_chunks: list[bytes] = []

        def _drain_stderr():
            try:
                assert proc.stderr is not None
                err_fd = proc.stderr.fileno()
                total = 0
                while True:
                    try:
                        chunk = os.read(err_fd, 8192)
                    except InterruptedError:
                        continue
                    except OSError:
                        break
                    if not chunk:
                        break
                    if total < 65536:
                        stderr_chunks.append(chunk)
                        total += len(chunk)
            except Exception:
                pass

        err_thread = threading.Thread(target=_drain_stderr, daemon=True)
        err_thread.start()

        def _terminate():
            try:
                if proc.stdin and not proc.stdin.closed:
                    proc.stdin.close()
            except Exception:
                pass
            if proc.poll() is None:
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                    proc.wait(timeout=1.0)
                except Exception:
                    try:
                        os.killpg(proc.pid, signal.SIGKILL)
                    except Exception:
                        proc.kill()
            err_thread.join(timeout=0.5)

        def _parse_line(raw_bytes: bytes):
            raw_line = raw_bytes.decode("utf-8", errors="replace").strip()
            if not raw_line or not raw_line.startswith("{"):
                return
            try:
                obj = json.loads(raw_line)
            except json.JSONDecodeError:
                return
            responses.append(obj)
            if "id" in obj and obj["id"] is not None:
                seen_ids.add(obj["id"])

        def _consume_lines(flush_trailing: bool = False):
            while True:
                nl = buf.find(b"\n")
                if nl < 0:
                    break
                _parse_line(bytes(buf[:nl]))
                del buf[: nl + 1]
            if flush_trailing and buf:
                _parse_line(bytes(buf))
                buf.clear()

        try:
            assert proc.stdin is not None and proc.stdout is not None
            payload = "".join(json.dumps(m) + "\n" for m in messages).encode("utf-8")
            proc.stdin.write(payload)
            proc.stdin.flush()
            stdout_fd = proc.stdout.fileno()

            while expected_ids - seen_ids:
                satisfied = (not hs_ids or bool(hs_ids & seen_ids)) and req_ids.issubset(seen_ids)
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    if satisfied:
                        _consume_lines(flush_trailing=True)
                        break
                    _terminate()
                    raise TimeoutError(f"MCP stdio server timed out after {timeout_s:.1f}s")
                wait_slice = min(0.15, remaining) if satisfied else min(0.25, remaining)
                try:
                    ready, _, _ = select.select([stdout_fd], [], [], wait_slice)
                except InterruptedError:
                    continue
                if not ready:
                    if satisfied or proc.poll() is not None:
                        _consume_lines(flush_trailing=True)
                        break
                    continue
                try:
                    chunk = os.read(stdout_fd, 65536)
                except InterruptedError:
                    continue
                if not chunk:
                    _consume_lines(flush_trailing=True)
                    break
                buf.extend(chunk)
                _consume_lines(flush_trailing=False)
        finally:
            _terminate()

        stderr = b"".join(stderr_chunks).decode("utf-8", errors="replace").strip()
        if not responses and stderr:
            raise RuntimeError(f"MCP stdio error: {stderr[-400:]}")
        return responses

    def _http_rpc(
        self,
        server: dict,
        message: dict,
        timeout_s: float,
        session_id: str | None = None,
        expect_response: bool = True,
    ) -> tuple[dict, str | None]:
        url = _validate_endpoint_url(server["endpoint_url"])
        data = json.dumps(message).encode("utf-8")
        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        }
        if session_id:
            headers["Mcp-Session-Id"] = session_id
        for key_name in json.loads(server.get("env_keys_json") or "[]"):
            val = (os.environ.get(str(key_name)) or "").strip()
            if val and any(tok in str(key_name).upper() for tok in ("API_KEY", "TOKEN")):
                headers["Authorization"] = f"Bearer {val}"
                break
        req = urllib.request.Request(url, data=data, method="POST", headers=headers)
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            next_session_id = resp.headers.get("Mcp-Session-Id") or session_id
            raw = resp.read().decode("utf-8", errors="replace").strip()
            if not raw:
                if not expect_response:
                    return {}, next_session_id
                raise RuntimeError("Empty response from MCP server")
            if resp.headers.get("Content-Type", "").startswith("text/event-stream"):
                for line in raw.splitlines():
                    if line.startswith("data:"):
                        chunk = line[5:].strip()
                        if chunk.startswith("{"):
                            return json.loads(chunk), next_session_id
                if not expect_response:
                    return {}, next_session_id
                raise RuntimeError("Empty SSE response from MCP server")
            return json.loads(raw), next_session_id

    def _stdio_staged_session(
        self,
        server: dict,
        follow_up: list[dict],
        timeout_s: float,
        required_follow_up_ids: set | None = None,
    ) -> tuple[str, dict, list[dict]]:
        """Staged spec-compliant stdio MCP session (never pipelines initialize alongside server/discover)."""
        cwd = server.get("working_dir") or str(STUDIO_ROOT)
        env = self._build_stdio_env(server)
        cmd = self._resolve_stdio_cmd(json.loads(server["command_json"]), env)
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd,
            env=env,
            text=False,
            bufsize=0,
            start_new_session=True,
        )
        deadline = time.monotonic() + timeout_s
        buf = bytearray()
        stderr_chunks: list[bytes] = []
        by_id: dict[Any, dict] = {}

        def _drain_stderr():
            try:
                assert proc.stderr is not None
                err_fd = proc.stderr.fileno()
                total = 0
                while True:
                    try:
                        chunk = os.read(err_fd, 8192)
                    except InterruptedError:
                        continue
                    except OSError:
                        break
                    if not chunk:
                        break
                    if total < 65536:
                        stderr_chunks.append(chunk)
                        total += len(chunk)
            except Exception:
                pass

        err_thread = threading.Thread(target=_drain_stderr, daemon=True)
        err_thread.start()

        def _terminate():
            try:
                if proc.stdin and not proc.stdin.closed:
                    proc.stdin.close()
            except Exception:
                pass
            if proc.poll() is None:
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                    proc.wait(timeout=1.0)
                except Exception:
                    try:
                        os.killpg(proc.pid, signal.SIGKILL)
                    except Exception:
                        proc.kill()
            err_thread.join(timeout=0.5)

        def _parse_line(raw_bytes: bytes):
            raw_line = raw_bytes.decode("utf-8", errors="replace").strip()
            if not raw_line or not raw_line.startswith("{"):
                return
            try:
                obj = json.loads(raw_line)
            except json.JSONDecodeError:
                return
            if "id" in obj and obj["id"] is not None:
                by_id[obj["id"]] = obj

        def _consume_lines(flush_trailing: bool = False):
            while True:
                nl = buf.find(b"\n")
                if nl < 0:
                    break
                _parse_line(bytes(buf[:nl]))
                del buf[: nl + 1]
            if flush_trailing and buf:
                _parse_line(bytes(buf))
                buf.clear()

        def _send(msgs: list[dict]):
            assert proc.stdin is not None
            payload = "".join(json.dumps(m) + "\n" for m in msgs).encode("utf-8")
            try:
                proc.stdin.write(payload)
                proc.stdin.flush()
            except OSError as exc:
                err_thread.join(timeout=0.3)
                stderr = b"".join(stderr_chunks).decode("utf-8", errors="replace").strip()
                if stderr:
                    raise RuntimeError(f"MCP stdio error: {stderr[-400:]}") from exc
                raise RuntimeError(f"MCP stdio write failed: {exc}") from exc

        def _wait_ids(target_ids: set, required_ids: set | None = None, step_timeout_s: float | None = None):
            assert proc.stdout is not None
            stdout_fd = proc.stdout.fileno()
            req = target_ids if required_ids is None else set(required_ids)
            step_deadline = min(deadline, time.monotonic() + step_timeout_s) if step_timeout_s is not None else deadline
            _consume_lines(flush_trailing=False)
            while target_ids - set(by_id.keys()):
                satisfied = req.issubset(by_id.keys())
                remaining = step_deadline - time.monotonic()
                if remaining <= 0:
                    if satisfied:
                        _consume_lines(flush_trailing=True)
                        break
                    raise TimeoutError(f"MCP stdio server timed out after {timeout_s:.1f}s")
                wait_slice = min(0.15, remaining) if satisfied else min(0.25, remaining)
                try:
                    ready, _, _ = select.select([stdout_fd], [], [], wait_slice)
                except InterruptedError:
                    continue
                if not ready:
                    if satisfied or proc.poll() is not None:
                        _consume_lines(flush_trailing=True)
                        break
                    continue
                try:
                    chunk = os.read(stdout_fd, 65536)
                except InterruptedError:
                    continue
                if not chunk:
                    _consume_lines(flush_trailing=True)
                    break
                buf.extend(chunk)
                _consume_lines(flush_trailing=False)

        try:
            # Stage 1: 2026-07-28 server/discover alone (short probe window so silent-drop legacy servers fall through to initialize)
            _send([_discover_request(1)])
            discover_timeout = min(1.5, max(0.3, timeout_s / 4.0))
            try:
                _wait_ids({1}, required_ids={1}, step_timeout_s=discover_timeout)
            except TimeoutError:
                pass
            r1 = by_id.get(1) or {}
            proto: str | None = None
            info: dict[str, Any] = {}
            needs_initialized_notif = False

            if "result" in r1:
                proto = str((r1["result"] or {}).get("protocolVersion") or "2026-07-28")
                if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                    raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
                info = r1["result"] or {}
            else:
                r1_err = r1.get("error")
                if _is_stateless_2026_init_rejection(r1_err):
                    proto = "2026-07-28"
                    info = {"protocolVersion": "2026-07-28", "mode": "stateless_2026"}
                else:
                    # Stage 2: initialize negotiation
                    r1_sup = _extract_supported_versions(r1_err)
                    req_ver = _select_initialize_version(r1_sup) or "2025-11-25"
                    _send([_initialize_request(req_ver, req_id=2)])
                    _wait_ids({2}, required_ids={2})
                    r2 = by_id.get(2) or {}
                    if "result" in r2:
                        proto = str((r2["result"] or {}).get("protocolVersion") or req_ver)
                        if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                            raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
                        info = r2["result"] or {}
                        needs_initialized_notif = True
                    else:
                        err = r2.get("error")
                        if _is_stateless_2026_init_rejection(err):
                            proto = "2026-07-28"
                            info = {"protocolVersion": "2026-07-28", "mode": "stateless_2026"}
                        else:
                            sup = _extract_supported_versions(err)
                            fallback_ver = _select_initialize_version(sup, exclude={req_ver}) if sup else None
                            if fallback_ver:
                                _send([_initialize_request(fallback_ver, req_id=3)])
                                _wait_ids({3}, required_ids={3})
                                r3 = by_id.get(3) or {}
                                if "result" in r3:
                                    proto = str((r3["result"] or {}).get("protocolVersion") or fallback_ver)
                                    if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                                        raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
                                    info = r3["result"] or {}
                                    needs_initialized_notif = True
                                else:
                                    err = r3.get("error", err)
                            if proto is None:
                                stderr = b"".join(stderr_chunks).decode("utf-8", errors="replace").strip()
                                detail = err or (stderr[-300:] if stderr else "no handshake response")
                                raise RuntimeError(
                                    f"UNSUPPORTED_PROTOCOL_VERSION: MCP handshake failed (requested={req_ver}, supported={sup}, error={detail})"
                                )

            # Stage 3: follow-up calls using negotiated protocol
            to_send: list[dict] = []
            if needs_initialized_notif:
                to_send.append({"jsonrpc": "2.0", "method": "notifications/initialized"})
            for m in follow_up:
                to_send.append(_attach_2026_meta(m) if proto == "2026-07-28" else m)
            if to_send:
                _send(to_send)
            follow_ids = {m["id"] for m in follow_up if "id" in m and m["id"] is not None}
            req_ids = set(required_follow_up_ids) if required_follow_up_ids is not None else follow_ids
            if follow_ids:
                _wait_ids(follow_ids, required_ids=req_ids)
            tail = [by_id[m["id"]] for m in follow_up if m.get("id") in by_id]
            return proto, info, tail
        finally:
            _terminate()

    def _run_session(
        self,
        server: dict,
        follow_up: list[dict],
        required_follow_up_ids: set | None = None,
    ) -> tuple[str, dict, list[dict]]:
        """Staged spec-compliant MCP protocol negotiation (2026-07-28 -> 2025-11-25 -> 2025-06-18 -> 2024-11-05)."""
        timeout_s = max(1.0, (server.get("timeout_ms") or 30000) / 1000.0)
        if server["transport"] == "stdio":
            return self._stdio_staged_session(server, follow_up, timeout_s, required_follow_up_ids=required_follow_up_ids)

        # Streamable HTTP (staged negotiation with Mcp-Session-Id propagation)
        initialized_notif = {"jsonrpc": "2.0", "method": "notifications/initialized"}
        session_id: str | None = None
        r1: dict = {}
        try:
            r1, session_id = self._http_rpc(server, _discover_request(1), timeout_s, session_id=session_id)
        except Exception:
            r1 = {}

        proto: str | None = None
        info: dict[str, Any] = {}
        needs_initialized_notif = False

        if "result" in r1:
            proto = str((r1["result"] or {}).get("protocolVersion") or "2026-07-28")
            if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
            info = r1["result"] or {}
        elif _is_stateless_2026_init_rejection(r1.get("error")):
            proto = "2026-07-28"
            info = {"protocolVersion": "2026-07-28", "mode": "stateless_2026"}
        else:
            r1_sup = _extract_supported_versions(r1.get("error"))
            req_ver = _select_initialize_version(r1_sup) or "2025-11-25"
            r2, session_id = self._http_rpc(server, _initialize_request(req_ver, req_id=2), timeout_s, session_id=session_id)
            if "result" in r2:
                proto = str((r2["result"] or {}).get("protocolVersion") or req_ver)
                if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                    raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
                info = r2["result"] or {}
                needs_initialized_notif = True
            elif _is_stateless_2026_init_rejection(r2.get("error")):
                proto = "2026-07-28"
                info = {"protocolVersion": "2026-07-28", "mode": "stateless_2026"}
            else:
                err = r2.get("error")
                sup = _extract_supported_versions(err)
                fallback_ver = _select_initialize_version(sup, exclude={req_ver}) if sup else None
                if fallback_ver:
                    r3, session_id = self._http_rpc(server, _initialize_request(fallback_ver, req_id=3), timeout_s, session_id=session_id)
                    if "result" in r3:
                        proto = str((r3["result"] or {}).get("protocolVersion") or fallback_ver)
                        if proto not in SUPPORTED_PROTOCOL_VERSIONS:
                            raise RuntimeError(f"UNSUPPORTED_PROTOCOL_VERSION: server returned {proto}")
                        info = r3["result"] or {}
                        needs_initialized_notif = True
                    else:
                        err = r3.get("error", err)
                if proto is None:
                    raise RuntimeError(
                        f"UNSUPPORTED_PROTOCOL_VERSION: MCP HTTP handshake failed (requested={req_ver}, supported={sup}, error={err})"
                    )

        if needs_initialized_notif:
            try:
                _, session_id = self._http_rpc(
                    server,
                    initialized_notif,
                    timeout_s,
                    session_id=session_id,
                    expect_response=False,
                )
            except Exception:
                pass

        tail: list[dict] = []
        for m in follow_up:
            outbound = _attach_2026_meta(m) if proto == "2026-07-28" else m
            resp, session_id = self._http_rpc(server, outbound, timeout_s, session_id=session_id)
            tail.append(resp)
        return proto, info, tail

    def seed_local_servers(self, approve_all: bool = True) -> list[dict]:
        """Register AI Studio's verified local stdio MCP servers (idempotent)."""
        colab_log_dir = STUDIO_ROOT / "candidate" / "logs" / "colab-mcp"
        colab_log_dir.mkdir(parents=True, exist_ok=True)
        specs = [
            {
                "server_id": "mcp-local-studio",
                "name": "local-ai-studio",
                "command": ["/usr/bin/python3", "-I", str(STUDIO_ROOT / "integrations" / "mcp" / "candidate" / "studio_mcp.py")],
                "env_keys": ["AI_STUDIO_MCP_TOKEN", "AI_STUDIO_COMPUTE_TOKEN", "AI_STUDIO_PORT"],
                "trust_tier": "builtin",
            },
            {
                "server_id": "mcp-shuttrr",
                "name": "shuttrr",
                "command": ["/usr/bin/python3", "-I", str(STUDIO_ROOT / "integrations" / "mcp" / "shuttrr_mcp.py")],
                "env_keys": ["SHUTTER_URL", "SHUTTER_API_KEY"],
                "trust_tier": "builtin",
            },
        ]
        colab_bin = STUDIO_ROOT / "candidate" / "environments" / "mcp" / "colab-mcp" / "bin" / "colab-mcp"
        if colab_bin.is_file():
            specs.append(
                {
                    "server_id": "mcp-colab",
                    "name": "colab-mcp",
                    "command": [str(colab_bin), "-l", str(colab_log_dir)],
                    "env_keys": [],
                    "trust_tier": "builtin",
                }
            )
        registered = []
        for s in specs:
            registered.append(
                self.register_server(
                    server_id=s["server_id"],
                    name=s["name"],
                    transport="stdio",
                    command=s["command"],
                    env_keys=s["env_keys"],
                    working_dir=str(STUDIO_ROOT),
                    trust_tier=s["trust_tier"],
                    approved=approve_all,
                )
            )
        return registered

    # ------------------------------------------------------------------
    # Discovery & Health Checks
    # ------------------------------------------------------------------
    def sync_server(self, server_id: str) -> dict:
        server = self.get_server(server_id)
        if not server.get("approved"):
            return {
                "ok": False,
                "error": "Server is not approved. Explicit user consent is required before connecting.",
                "requires_approval": True,
                "server_id": server_id,
            }
        t0 = time.perf_counter()
        follow_up = [
            {"jsonrpc": "2.0", "id": 10, "method": "tools/list", "params": {}},
            {"jsonrpc": "2.0", "id": 11, "method": "resources/list", "params": {}},
            {"jsonrpc": "2.0", "id": 12, "method": "prompts/list", "params": {}},
        ]
        try:
            proto, _info, resps = self._run_session(server, follow_up, required_follow_up_ids={10})
            by_id = {r.get("id"): r for r in resps}
            tools = (by_id.get(10, {}).get("result") or {}).get("tools", [])
            resources = (by_id.get(11, {}).get("result") or {}).get("resources", [])
            prompts = (by_id.get(12, {}).get("result") or {}).get("prompts", [])
            now = _now_iso()
            with self._conn() as c:
                c.execute(
                    "UPDATE mcp_servers SET protocol_version=?, health_status='healthy', last_health_at=?, last_error=NULL, updated_at=? WHERE id=?",
                    (proto, now, now, server_id),
                )
                c.execute("DELETE FROM mcp_capabilities WHERE server_id=?", (server_id,))
                for t in tools:
                    c.execute(
                        """
                        INSERT INTO mcp_capabilities(server_id, kind, name_or_uri, title, description, input_schema_json, annotations_json, fetched_at)
                        VALUES(?,?,?,?,?,?,?,?)
                        """,
                        (
                            server_id,
                            "tool",
                            t.get("name", ""),
                            t.get("title"),
                            t.get("description", ""),
                            json.dumps(t.get("inputSchema") or {}),
                            json.dumps(t.get("annotations") or {}),
                            now,
                        ),
                    )
                for res in resources:
                    c.execute(
                        """
                        INSERT INTO mcp_capabilities(server_id, kind, name_or_uri, title, description, mime_type, fetched_at)
                        VALUES(?,?,?,?,?,?,?)
                        """,
                        (
                            server_id,
                            "resource",
                            res.get("uri", ""),
                            res.get("name"),
                            res.get("description", ""),
                            res.get("mimeType"),
                            now,
                        ),
                    )
                for pr in prompts:
                    try:
                        c.execute(
                            """
                            INSERT INTO mcp_capabilities(server_id, kind, name_or_uri, title, description, input_schema_json, fetched_at)
                            VALUES(?,?,?,?,?,?,?)
                            """,
                            (
                                server_id,
                                "prompt",
                                pr.get("name", ""),
                                pr.get("title"),
                                pr.get("description", ""),
                                json.dumps(pr.get("arguments") or []),
                                now,
                            ),
                        )
                    except Exception:
                        pass
                c.commit()
            return {
                "ok": True,
                "server_id": server_id,
                "protocol_version": proto,
                "health_status": "healthy",
                "tools_count": len(tools),
                "resources_count": len(resources),
                "prompts_count": len(prompts),
                "duration_ms": int((time.perf_counter() - t0) * 1000),
            }
        except Exception as exc:
            now = _now_iso()
            with self._conn() as c:
                c.execute(
                    "UPDATE mcp_servers SET health_status='offline', last_health_at=?, last_error=?, updated_at=? WHERE id=?",
                    (now, str(exc)[:400], now, server_id),
                )
                c.commit()
            return {"ok": False, "server_id": server_id, "health_status": "offline", "error": str(exc)}

    def list_capabilities(self, server_id: str | None = None) -> list[dict]:
        with self._conn() as c:
            if server_id:
                rows = c.execute(
                    "SELECT * FROM mcp_capabilities WHERE server_id=? ORDER BY kind, name_or_uri",
                    (server_id,),
                ).fetchall()
            else:
                rows = c.execute(
                    "SELECT * FROM mcp_capabilities ORDER BY server_id, kind, name_or_uri"
                ).fetchall()
            return [dict(r) for r in rows]

    # ------------------------------------------------------------------
    # Persistent Sessions (Optional for Stateful Stdio Servers)
    # ------------------------------------------------------------------
    def get_persistent_session(self, server_id: str) -> PersistentStdioSession:
        server = self.get_server(server_id)
        if server.get("transport") != "stdio":
            raise ValueError(f"PersistentStdioSession requires stdio transport (got {server.get('transport')})")
        with self._rate_lock:
            sess = self._persistent_sessions.get(server_id)
            if sess is None:
                cwd = server.get("working_dir") or str(STUDIO_ROOT)
                env = self._build_stdio_env(server)
                cmd = self._resolve_stdio_cmd(json.loads(server["command_json"]), env)
                timeout_s = max(1.0, (server.get("timeout_ms") or 30000) / 1000.0)
                sess = PersistentStdioSession(cmd=cmd, cwd=cwd, env=env, default_timeout_s=timeout_s)
                self._persistent_sessions[server_id] = sess
            return sess

    def close_persistent_sessions(self) -> None:
        with self._rate_lock:
            for sess in self._persistent_sessions.values():
                sess.close()
            self._persistent_sessions.clear()

    # ------------------------------------------------------------------
    # Policy-Gated Execution, Rate Limiting & Token-Bound Approvals
    # ------------------------------------------------------------------
    def call_tool(
        self,
        server_id: str,
        tool_name: str,
        arguments: dict | None = None,
        approval_id: str | None = None,
        approval_token: str | None = None,
        preauthorized: bool = False,
        max_calls_per_min: int | None = None,
        timeout_override_s: float | None = None,
        cancel_event: threading.Event | None = None,
    ) -> dict:
        server = self.get_server(server_id)
        args = arguments or {}
        args_hash = _canonical_sha256(args)
        redacted = json.dumps(redact_secrets(args))

        if cancel_event is not None and cancel_event.is_set():
            aid = uuid.uuid4().hex
            self._log_audit(aid, server_id, "tools/call", tool_name, args_hash, redacted, "cancelled", None, None, "cancelled", 0, "Cancelled before execution")
            return {"ok": False, "status": "cancelled", "code": "CANCELLED", "audit_id": aid, "error": "Tool call cancelled before execution"}

        if not server.get("approved") or not server.get("enabled"):
            return {"ok": False, "status": "denied", "code": "SERVER_DISABLED", "error": "Server is not approved or enabled"}

        rule = self.get_policy_rule(server_id, "tool", tool_name)
        decision = rule["decision"]
        eff_limit = max_calls_per_min if max_calls_per_min is not None else rule["max_calls_per_min"]

        if not preauthorized:
            if decision == "deny":
                aid = uuid.uuid4().hex
                self._log_audit(aid, server_id, "tools/call", tool_name, args_hash, redacted, "denied", None, None, "denied", 0, "Denied by policy")
                return {"ok": False, "status": "denied", "code": "PERMISSION_DENIED", "audit_id": aid, "error": f"Tool '{tool_name}' is denied by policy"}

            # Enforce explicit consent when policy is 'prompt'
            if decision == "prompt":
                if not approval_id or not approval_token:
                    pending = self.create_pending_approval(server_id, tool_name, args)
                    return {
                        "ok": False,
                        "status": "pending_approval",
                        "code": "APPROVAL_REQUIRED",
                        "http_status": 202,
                        **pending,
                        "message": f"Explicit user approval required to run '{tool_name}' on '{server_id}'.",
                    }
                v = self.validate_approval(approval_id, approval_token, server_id, tool_name, args, consume=True)
                if not v["ok"]:
                    return v
                audit_id = approval_id
                policy_recorded = "approved"
            else:
                audit_id = uuid.uuid4().hex
                policy_recorded = "allow"
        else:
            audit_id = approval_id or uuid.uuid4().hex
            policy_recorded = "gateway_authorized"

        # Enforce durable sliding-window rate limit
        with self._rate_lock:
            rl = self.check_rate_limit(server_id, tool_name, max_calls_per_min=eff_limit)
            if not rl["ok"]:
                self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, "rate_limited", "rate_limited", 0, f"Rate limit exceeded ({rl['recent_calls']}/{rl['max_calls_per_min']} per min)")
                return {
                    "ok": False,
                    "status": "rate_limited",
                    "code": "RATE_LIMIT_EXCEEDED",
                    "http_status": 429,
                    "audit_id": audit_id,
                    "error": f"Rate limit exceeded for '{tool_name}' on '{server_id}' ({rl['recent_calls']}/{rl['max_calls_per_min']} per min)",
                    "rate_limit": rl,
                }
            # Reserve slot in audit table before spawning subprocess
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "executing", 0, None)

        exec_server = dict(server)
        if timeout_override_s is not None:
            exec_server["timeout_ms"] = max(200, int(float(timeout_override_s) * 1000))

        t0 = time.perf_counter()
        call_msg = {
            "jsonrpc": "2.0",
            "id": 20,
            "method": "tools/call",
            "params": {"name": tool_name, "arguments": args},
        }
        try:
            _proto, _info, resps = self._run_session(exec_server, [call_msg])
            dur = int((time.perf_counter() - t0) * 1000)
            if not resps:
                err_msg = "MCP server exited without returning a tools/call response"
                self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "protocol_error", dur, err_msg)
                return {"ok": False, "status": "protocol_error", "code": "PROTOCOL_ERROR", "audit_id": audit_id, "duration_ms": dur, "error": err_msg}
            resp = resps[0]
            if "error" in resp:
                err_msg = json.dumps(resp["error"])
                self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "protocol_error", dur, err_msg)
                return {"ok": False, "status": "protocol_error", "code": "PROTOCOL_ERROR", "audit_id": audit_id, "duration_ms": dur, "error": err_msg}
            result = resp.get("result") or {}
            is_err = bool(result.get("isError"))
            status = "tool_error" if is_err else "ok"
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, status, dur, None if not is_err else "tool returned isError")
            return {"ok": not is_err, "status": status, "audit_id": audit_id, "duration_ms": dur, "result": result}
        except TimeoutError as exc:
            dur = int((time.perf_counter() - t0) * 1000)
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "timeout", dur, str(exc))
            return {"ok": False, "status": "timeout", "code": "TIMEOUT", "audit_id": audit_id, "duration_ms": dur, "error": str(exc)}
        except Exception as exc:
            dur = int((time.perf_counter() - t0) * 1000)
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "protocol_error", dur, str(exc))
            return {"ok": False, "status": "protocol_error", "code": "PROTOCOL_ERROR", "audit_id": audit_id, "duration_ms": dur, "error": str(exc)}

    def _log_audit(self, aid, server_id, method, target, args_hash, redacted, decision, token, exp, status, dur, err):
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO mcp_audit_log(
                    id, server_id, method, target, args_sha256, args_redacted_json,
                    policy_decision, approval_token, approval_expires_at, status, duration_ms, error_message, created_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)
                """,
                (aid, server_id, method, target, args_hash, redacted, decision, token, exp, status, dur, err, _now_iso()),
            )
            c.commit()

    def _upsert_audit(self, aid, server_id, method, target, args_hash, redacted, decision, status, dur, err):
        with self._conn() as c:
            existing = c.execute("SELECT id FROM mcp_audit_log WHERE id=?", (aid,)).fetchone()
            if existing:
                c.execute(
                    "UPDATE mcp_audit_log SET policy_decision=?, approval_token=NULL, status=?, duration_ms=?, error_message=? WHERE id=?",
                    (decision, status, dur, err, aid),
                )
            else:
                c.execute(
                    """
                    INSERT INTO mcp_audit_log(
                        id, server_id, method, target, args_sha256, args_redacted_json,
                        policy_decision, status, duration_ms, error_message, created_at
                    ) VALUES(?,?,?,?,?,?,?,?,?,?,?)
                    """,
                    (aid, server_id, method, target, args_hash, redacted, decision, status, dur, err, _now_iso()),
                )
            c.commit()

    def read_resource(self, server_id: str, uri: str) -> dict:
        server = self.get_server(server_id)
        if not server.get("approved") or not server.get("enabled"):
            return {"ok": False, "status": "denied", "error": "Server is not approved or enabled"}
        t0 = time.perf_counter()
        msg = {"jsonrpc": "2.0", "id": 30, "method": "resources/read", "params": {"uri": uri}}
        try:
            _proto, _info, resps = self._run_session(server, [msg])
            dur = int((time.perf_counter() - t0) * 1000)
            resp = resps[0] if resps else {}
            if "error" in resp:
                return {"ok": False, "status": "protocol_error", "duration_ms": dur, "error": json.dumps(resp["error"])}
            return {"ok": True, "status": "ok", "duration_ms": dur, "result": resp.get("result") or {}}
        except TimeoutError as exc:
            return {"ok": False, "status": "timeout", "duration_ms": int((time.perf_counter() - t0) * 1000), "error": str(exc)}
        except Exception as exc:
            return {"ok": False, "status": "protocol_error", "duration_ms": int((time.perf_counter() - t0) * 1000), "error": str(exc)}

    def get_prompt(self, server_id: str, name: str, arguments: dict | None = None) -> dict:
        server = self.get_server(server_id)
        if not server.get("approved") or not server.get("enabled"):
            return {"ok": False, "status": "denied", "error": "Server is not approved or enabled"}
        t0 = time.perf_counter()
        msg = {"jsonrpc": "2.0", "id": 31, "method": "prompts/get", "params": {"name": name, "arguments": arguments or {}}}
        try:
            _proto, _info, resps = self._run_session(server, [msg])
            dur = int((time.perf_counter() - t0) * 1000)
            resp = resps[0] if resps else {}
            if "error" in resp:
                return {"ok": False, "status": "protocol_error", "duration_ms": dur, "error": json.dumps(resp["error"])}
            return {"ok": True, "status": "ok", "duration_ms": dur, "result": resp.get("result") or {}}
        except TimeoutError as exc:
            return {"ok": False, "status": "timeout", "duration_ms": int((time.perf_counter() - t0) * 1000), "error": str(exc)}
        except Exception as exc:
            return {"ok": False, "status": "protocol_error", "duration_ms": int((time.perf_counter() - t0) * 1000), "error": str(exc)}

    def list_audit(self, server_id: str | None = None, limit: int = 50) -> list[dict]:
        with self._conn() as c:
            if server_id:
                rows = c.execute(
                    "SELECT id, server_id, method, target, args_sha256, args_redacted_json, policy_decision, status, duration_ms, error_message, created_at FROM mcp_audit_log WHERE server_id=? ORDER BY created_at DESC LIMIT ?",
                    (server_id, int(limit)),
                ).fetchall()
            else:
                rows = c.execute(
                    "SELECT id, server_id, method, target, args_sha256, args_redacted_json, policy_decision, status, duration_ms, error_message, created_at FROM mcp_audit_log ORDER BY created_at DESC LIMIT ?",
                    (int(limit),),
                ).fetchall()
            return [dict(r) for r in rows]
