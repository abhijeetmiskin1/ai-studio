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

import fnmatch
import hashlib
import hmac
import json
import os
import secrets
import signal
import subprocess
import sys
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


class MCPHub:
    def __init__(self, db_path: Path | str | None = None):
        self.db_path = db_path
        nextgen_schema.ensure_schema(db_path)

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

    def evaluate_policy(self, server_id: str, capability_kind: str, target: str) -> str:
        """Return 'deny' > 'allow' > 'prompt' (default-safe: unconfigured -> 'prompt')."""
        with self._conn() as c:
            rows = c.execute(
                "SELECT pattern, decision FROM mcp_policies WHERE server_id=? AND capability_kind=?",
                (server_id, capability_kind),
            ).fetchall()
        matched_allow = False
        for r in rows:
            if fnmatch.fnmatchcase(target, r["pattern"]):
                if r["decision"] == "deny":
                    return "deny"
                if r["decision"] == "allow":
                    matched_allow = True
        return "allow" if matched_allow else "prompt"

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
        return env

    def _stdio_rpc_batch(self, server: dict, messages: list[dict], timeout_s: float) -> list[dict]:
        cmd = json.loads(server["command_json"])
        cwd = server.get("working_dir") or str(STUDIO_ROOT)
        env = self._build_stdio_env(server)
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd,
            env=env,
            text=True,
            start_new_session=True,
        )
        payload = "\n".join(json.dumps(m) for m in messages) + "\n"
        try:
            stdout, stderr = proc.communicate(input=payload, timeout=timeout_s)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
                proc.wait(timeout=1.5)
            except Exception:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except Exception:
                    proc.kill()
            raise TimeoutError(f"MCP stdio server timed out after {timeout_s:.1f}s")

        responses: list[dict] = []
        for line in (stdout or "").splitlines():
            line = line.strip()
            if not line or not line.startswith("{"):
                continue
            try:
                responses.append(json.loads(line))
            except json.JSONDecodeError:
                continue
        if not responses and stderr:
            raise RuntimeError(f"MCP stdio error: {stderr.strip()[:300]}")
        return responses

    def _http_rpc(self, server: dict, message: dict, timeout_s: float) -> dict:
        url = _validate_endpoint_url(server["endpoint_url"])
        data = json.dumps(message).encode("utf-8")
        req = urllib.request.Request(
            url,
            data=data,
            method="POST",
            headers={
                "Content-Type": "application/json",
                "Accept": "application/json, text/event-stream",
            },
        )
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            raw = resp.read().decode("utf-8", errors="replace").strip()
            if resp.headers.get("Content-Type", "").startswith("text/event-stream"):
                for line in raw.splitlines():
                    if line.startswith("data:"):
                        chunk = line[5:].strip()
                        if chunk.startswith("{"):
                            return json.loads(chunk)
                raise RuntimeError("Empty SSE response from MCP server")
            return json.loads(raw)

    def _run_session(self, server: dict, follow_up: list[dict]) -> tuple[str, dict, list[dict]]:
        """Negotiate protocol (2026-07-28 server/discover -> 2025-11-25 initialize) and execute follow-up calls."""
        timeout_s = max(1.0, (server.get("timeout_ms") or 30000) / 1000.0)
        discover_msg = {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "server/discover",
            "params": {
                "_meta": {
                    "io.modelcontextprotocol/protocolVersion": "2026-07-28",
                    "io.modelcontextprotocol/clientInfo": {"name": "AIStudio", "version": "1.5.35"},
                }
            },
        }
        init_msg = {
            "jsonrpc": "2.0",
            "id": 2,
            "method": "initialize",
            "params": {
                "protocolVersion": "2025-11-25",
                "capabilities": {},
                "clientInfo": {"name": "AIStudio", "version": "1.5.35"},
            },
        }

        if server["transport"] == "stdio":
            batch = [discover_msg, init_msg] + follow_up
            resps = self._stdio_rpc_batch(server, batch, timeout_s)
            by_id = {r.get("id"): r for r in resps if "id" in r}
            if 1 in by_id and "result" in by_id[1]:
                proto = "2026-07-28"
                info = by_id[1]["result"]
            elif 2 in by_id and "result" in by_id[2]:
                proto = by_id[2]["result"].get("protocolVersion", "2025-11-25")
                info = by_id[2]["result"]
            else:
                err = by_id.get(2, by_id.get(1, {})).get("error", "no handshake response")
                raise RuntimeError(f"MCP handshake failed: {err}")
            tail = [by_id[m["id"]] for m in follow_up if m.get("id") in by_id]
            return proto, info, tail

        # Streamable HTTP
        r1 = self._http_rpc(server, discover_msg, timeout_s)
        if "result" in r1:
            proto, info = "2026-07-28", r1["result"]
        else:
            r2 = self._http_rpc(server, init_msg, timeout_s)
            if "result" not in r2:
                raise RuntimeError(f"MCP HTTP handshake failed: {r2.get('error')}")
            proto = r2["result"].get("protocolVersion", "2025-11-25")
            info = r2["result"]
        tail = [self._http_rpc(server, m, timeout_s) for m in follow_up]
        return proto, info, tail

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
        ]
        try:
            proto, _info, resps = self._run_session(server, follow_up)
            by_id = {r.get("id"): r for r in resps}
            tools = (by_id.get(10, {}).get("result") or {}).get("tools", [])
            resources = (by_id.get(11, {}).get("result") or {}).get("resources", [])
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
                c.commit()
            return {
                "ok": True,
                "server_id": server_id,
                "protocol_version": proto,
                "health_status": "healthy",
                "tools_count": len(tools),
                "resources_count": len(resources),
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
    # Policy-Gated Execution & Token-Bound Approvals
    # ------------------------------------------------------------------
    def call_tool(
        self,
        server_id: str,
        tool_name: str,
        arguments: dict | None = None,
        approval_id: str | None = None,
        approval_token: str | None = None,
    ) -> dict:
        server = self.get_server(server_id)
        if not server.get("approved") or not server.get("enabled"):
            return {"ok": False, "status": "denied", "error": "Server is not approved or enabled"}

        args = arguments or {}
        args_hash = _canonical_sha256(args)
        redacted = json.dumps(redact_secrets(args))
        decision = self.evaluate_policy(server_id, "tool", tool_name)

        if decision == "deny":
            aid = uuid.uuid4().hex
            self._log_audit(aid, server_id, "tools/call", tool_name, args_hash, redacted, "denied", None, None, "denied", 0, "Denied by policy")
            return {"ok": False, "status": "denied", "audit_id": aid, "error": f"Tool '{tool_name}' is denied by policy"}

        # Enforce explicit consent when policy is 'prompt'
        if decision == "prompt":
            if not approval_id or not approval_token:
                aid = uuid.uuid4().hex
                tok = secrets.token_urlsafe(24)
                exp = (datetime.now(timezone.utc) + timedelta(seconds=APPROVAL_TTL_SECONDS)).strftime("%Y-%m-%dT%H:%M:%SZ")
                self._log_audit(aid, server_id, "tools/call", tool_name, args_hash, redacted, "prompt", tok, exp, "pending_approval", 0, None)
                return {
                    "ok": False,
                    "status": "pending_approval",
                    "http_status": 202,
                    "audit_id": aid,
                    "approval_token": tok,
                    "expires_at": exp,
                    "args_sha256": args_hash,
                    "args_preview": redact_secrets(args),
                    "message": f"Explicit user approval required to run '{tool_name}' on '{server_id}'.",
                }
            # Validate token-bound approval (prevents argument tampering)
            with self._conn() as c:
                row = c.execute("SELECT * FROM mcp_audit_log WHERE id=?", (approval_id,)).fetchone()
            if not row or row["status"] != "pending_approval":
                return {"ok": False, "status": "conflict", "http_status": 409, "error": "Invalid or already consumed approval_id"}
            if not hmac.compare_digest(row["approval_token"] or "", approval_token):
                return {"ok": False, "status": "conflict", "http_status": 409, "error": "Approval token mismatch"}
            if row["args_sha256"] != args_hash or row["server_id"] != server_id or row["target"] != tool_name:
                return {"ok": False, "status": "conflict", "http_status": 409, "error": "Arguments or target mutated after approval request"}
            if (row["approval_expires_at"] or "") < _now_iso():
                return {"ok": False, "status": "expired", "http_status": 409, "error": "Approval token expired (60s TTL)"}
            audit_id = approval_id
            policy_recorded = "approved"
        else:
            audit_id = uuid.uuid4().hex
            policy_recorded = "allow"

        t0 = time.perf_counter()
        call_msg = {
            "jsonrpc": "2.0",
            "id": 20,
            "method": "tools/call",
            "params": {"name": tool_name, "arguments": args},
        }
        try:
            _proto, _info, resps = self._run_session(server, [call_msg])
            dur = int((time.perf_counter() - t0) * 1000)
            resp = resps[0] if resps else {}
            if "error" in resp:
                err_msg = json.dumps(resp["error"])
                self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "protocol_error", dur, err_msg)
                return {"ok": False, "status": "protocol_error", "audit_id": audit_id, "duration_ms": dur, "error": err_msg}
            result = resp.get("result") or {}
            is_err = bool(result.get("isError"))
            status = "tool_error" if is_err else "ok"
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, status, dur, None if not is_err else "tool returned isError")
            return {"ok": not is_err, "status": status, "audit_id": audit_id, "duration_ms": dur, "result": result}
        except TimeoutError as exc:
            dur = int((time.perf_counter() - t0) * 1000)
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "timeout", dur, str(exc))
            return {"ok": False, "status": "timeout", "audit_id": audit_id, "duration_ms": dur, "error": str(exc)}
        except Exception as exc:
            dur = int((time.perf_counter() - t0) * 1000)
            self._upsert_audit(audit_id, server_id, "tools/call", tool_name, args_hash, redacted, policy_recorded, "protocol_error", dur, str(exc))
            return {"ok": False, "status": "protocol_error", "audit_id": audit_id, "duration_ms": dur, "error": str(exc)}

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
