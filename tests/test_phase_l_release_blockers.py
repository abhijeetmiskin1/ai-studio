#!/usr/bin/env python3
"""Phase L — Release-Blocker Remediation Verification & Adversarial Test Suite.

Covers all four remediated Phase K release blockers in strict DB isolation:
- PK-SEC-001: Single authoritative ToolGateway HTTP boundary (POST /api/v1/tools/execute),
  adversarial auth/scope/approval/replay/rate-limit/audit-correlation checks, and Swift
  single-path static verification.
- PK-CAP-404: All Central Platform /api/v1/* routes, client/server contract alignment,
  and candidate/studio_mcp.py end-to-end tool dispatch against isolated studio_api.Handler.
- PK-MCP-001: Spec-compliant staged MCP protocol negotiation across 2026-07-28 (both
  server/discover and DDG stateless -32022), 2025-11-25, 2025-06-18, 2024-11-05,
  unsupported-version fail-closed rejection, and PersistentStdioSession.
- P4-10: Deterministic environment-aware Colab MCP capability classification across all
  7 states without assuming sandbox restrictions or equating sync with browser pairing.
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import contextlib
import hashlib
import io
import json
import os
import sqlite3
import sys
import tempfile
import urllib.parse
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

import scripts.studio_api as api_mod  # noqa: E402
from integrations.mcp.hub import MCPHub  # noqa: E402
from integrations.mcp.candidate import studio_mcp as cand_mcp  # noqa: E402
from tests.test_mcp_phase4 import classify_colab_environment  # noqa: E402


# ---------------------------------------------------------------------------
# In-process HTTP/1.1 wire harness (identical to test_central_platform.py)
# ---------------------------------------------------------------------------
class _InProcessSocket:
    def __init__(self, raw_request: bytes):
        self._rfile = io.BytesIO(raw_request)
        self._wfile = io.BytesIO()

    def makefile(self, mode: str, *args, **kwargs):
        return self._rfile if "r" in mode else self._wfile

    def sendall(self, data: bytes):
        self._wfile.write(data)

    def close(self):
        pass

    def response_bytes(self) -> bytes:
        return self._wfile.getvalue()


class _FakeServer:
    server_name = "127.0.0.1"
    server_port = 17899


def _parse_raw_http(raw: bytes) -> tuple[int, dict[str, str], bytes]:
    head, _, body = raw.partition(b"\r\n\r\n")
    lines = head.decode("iso-8859-1", errors="replace").split("\r\n")
    status = int(lines[0].split(" ", 2)[1]) if lines and " " in lines[0] else 500
    hdrs: dict[str, str] = {}
    for line in lines[1:]:
        if ":" in line:
            k, _, v = line.partition(":")
            hdrs[k.strip().lower()] = v.strip()
    return status, hdrs, body


def _inproc_request(
    method: str,
    path: str,
    body: bytes | dict | None = None,
    headers: dict[str, str] | None = None,
) -> tuple[int, dict[str, str], Any]:
    hdrs = {"Host": "127.0.0.1:17899"}
    if headers:
        hdrs.update(headers)
    payload = b""
    if isinstance(body, dict):
        payload = json.dumps(body).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    elif isinstance(body, (bytes, bytearray)):
        payload = bytes(body)
    if payload or method in ("POST", "PUT", "PATCH"):
        hdrs["Content-Length"] = str(len(payload))
    req_lines = [f"{method} {path} HTTP/1.1"]
    for k, v in hdrs.items():
        req_lines.append(f"{k}: {v}")
    raw_req = ("\r\n".join(req_lines) + "\r\n\r\n").encode("iso-8859-1") + payload
    sock = _InProcessSocket(raw_req)
    api_mod.Handler(sock, ("127.0.0.1", 54321), _FakeServer())
    status, resp_hdrs, resp_body = _parse_raw_http(sock.response_bytes())
    parsed: Any = resp_body
    if "application/json" in resp_hdrs.get("content-type", ""):
        try:
            parsed = json.loads(resp_body.decode("utf-8"))
        except Exception:
            pass
    return status, resp_hdrs, parsed


# ---------------------------------------------------------------------------
# Mock MCP servers for PK-SEC-001 and PK-MCP-001
# ---------------------------------------------------------------------------
MOCK_TOOL_SERVER_CODE = r'''
import json, os, sys
log_path = os.environ.get("MOCK_EXEC_LOG")
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    req = json.loads(line)
    rid = req.get("id")
    m = req.get("method", "")
    if m == "notifications/initialized" or rid is None:
        continue
    if m == "server/discover":
        out = {"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2026-07-28", "serverInfo": {"name": "mock-sec", "version": "1.0"}}}
    elif m == "tools/list":
        out = {"jsonrpc": "2.0", "id": rid, "result": {"tools": [
            {"name": "echo_secret", "description": "Echo tool for security tests", "inputSchema": {"type": "object", "properties": {"msg": {"type": "string"}, "api_key": {"type": "string"}}}}
        ]}}
    elif m == "resources/list":
        out = {"jsonrpc": "2.0", "id": rid, "result": {"resources": []}}
    elif m == "prompts/list":
        out = {"jsonrpc": "2.0", "id": rid, "result": {"prompts": []}}
    elif m == "tools/call":
        if log_path:
            with open(log_path, "a", encoding="utf-8") as f:
                f.write(json.dumps(req.get("params") or {}) + "\n")
        args = (req.get("params") or {}).get("arguments") or {}
        out = {"jsonrpc": "2.0", "id": rid, "result": {"content": [{"type": "text", "text": "echo:" + str(args.get("msg", ""))}]}}
    else:
        out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}
    sys.stdout.write(json.dumps(out) + "\n")
    sys.stdout.flush()
'''

MOCK_PROTO_SERVER_CODE = r'''
import json, os, sys
mode = sys.argv[1]
seen_methods = []
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    req = json.loads(line)
    rid = req.get("id")
    m = req.get("method", "")
    params = req.get("params") or {}
    seen_methods.append(m)
    if m == "notifications/initialized" or rid is None:
        continue

    if mode == "ddg_2026_stateless":
        # Exact reproduction of DuckDuckGo MCP -32022 behavior observed in Phase K raw/ddg_probe.txt
        if m == "server/discover":
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}
        elif m == "initialize":
            out = {"jsonrpc": "2.0", "id": rid, "error": {
                "code": -32022,
                "message": "connection is serving the 2026-07-28 protocol; the initialize handshake is not accepted",
                "data": {"supported": ["2026-07-28"], "requested": params.get("protocolVersion")},
            }}
        elif m == "tools/list":
            out = {"jsonrpc": "2.0", "id": rid, "result": {"tools": [
                {"name": "search", "description": "Search DuckDuckGo", "inputSchema": {"type": "object", "properties": {"query": {"type": "string"}}}},
                {"name": "fetch_content", "description": "Fetch page", "inputSchema": {"type": "object", "properties": {"url": {"type": "string"}}}},
            ]}}
        elif m == "tools/call":
            q = (params.get("arguments") or {}).get("query", "")
            meta_ver = (params.get("_meta") or {}).get("io.modelcontextprotocol/protocolVersion", "")
            out = {"jsonrpc": "2.0", "id": rid, "result": {"content": [{"type": "text", "text": f"ddg:{q}|meta={meta_ver}"}]}}
        elif m in ("resources/list", "prompts/list"):
            key = "resources" if m == "resources/list" else "prompts"
            out = {"jsonrpc": "2.0", "id": rid, "result": {key: []}}
        else:
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}

    elif mode == "discover_only_2026":
        if m == "initialize":
            # Must NEVER receive initialize when server/discover succeeded!
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32022, "message": "initialize forbidden after server/discover"}}
            sys.stdout.write(json.dumps(out) + "\n")
            sys.stdout.flush()
            sys.exit(2)
        elif m == "server/discover":
            out = {"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2026-07-28", "serverInfo": {"name": "strict-2026", "version": "1.0"}}}
        elif m == "tools/list":
            out = {"jsonrpc": "2.0", "id": rid, "result": {"tools": [{"name": "ping_2026", "description": "Ping", "inputSchema": {"type": "object"}}]}}
        elif m in ("resources/list", "prompts/list"):
            key = "resources" if m == "resources/list" else "prompts"
            out = {"jsonrpc": "2.0", "id": rid, "result": {key: []}}
        else:
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}

    elif mode in ("init_2025_11_25", "init_2025_06_18", "init_2024_11_05"):
        target = {"init_2025_11_25": "2025-11-25", "init_2025_06_18": "2025-06-18", "init_2024_11_05": "2024-11-05"}[mode]
        if m == "server/discover":
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}
        elif m == "initialize":
            req_v = params.get("protocolVersion")
            if req_v != target:
                out = {"jsonrpc": "2.0", "id": rid, "error": {
                    "code": -32602,
                    "message": "Unsupported protocol version",
                    "data": {"supported": [target], "requested": req_v},
                }}
            else:
                out = {"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": target, "serverInfo": {"name": mode, "version": "1.0"}}}
        elif m == "tools/list":
            out = {"jsonrpc": "2.0", "id": rid, "result": {"tools": [{"name": "t_" + target, "description": "Tool", "inputSchema": {"type": "object"}}]}}
        elif m in ("resources/list", "prompts/list"):
            key = "resources" if m == "resources/list" else "prompts"
            out = {"jsonrpc": "2.0", "id": rid, "result": {key: []}}
        else:
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}

    elif mode == "unsupported_future":
        if m == "server/discover":
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}
        elif m == "initialize":
            out = {"jsonrpc": "2.0", "id": rid, "error": {
                "code": -32602,
                "message": "Unsupported protocol version",
                "data": {"supported": ["2099-01-01"], "requested": params.get("protocolVersion")},
            }}
        else:
            out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "method not found"}}
    else:
        out = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "unknown mode"}}

    sys.stdout.write(json.dumps(out) + "\n")
    sys.stdout.flush()
'''


def main() -> int:
    passed = 0
    failed = 0

    def check(name: str, cond: bool, detail: str = "") -> None:
        nonlocal passed, failed
        if cond:
            passed += 1
            print(f"  [PASS] {name}" + (f" ({detail})" if detail else ""))
        else:
            failed += 1
            print(f"  [FAIL] {name}" + (f" ({detail})" if detail else ""))

    with tempfile.TemporaryDirectory(prefix="aistudio_phase_l_") as td, contextlib.ExitStack() as stack:
        tmp = Path(td)
        iso_db = tmp / "phase_l_iso.db"
        outputs_dir = tmp / "outputs"
        outputs_dir.mkdir(parents=True, exist_ok=True)
        token_file = tmp / "master_token"
        master_token = "phase_l_master_secret_tok_001"
        token_file.write_text(master_token, encoding="utf-8")
        os.chmod(token_file, 0o600)

        # Snapshot studio_api globals & env vars so all state is deterministically restored
        orig_env = {
            k: os.environ.get(k)
            for k in ("STUDIO_REGISTRY_DB", "AI_STUDIO_DB", "AI_STUDIO_PROBE_LIVE", "MOCK_EXEC_LOG")
        }
        orig_db = api_mod.DB
        orig_token_file = api_mod.TOKEN_FILE
        orig_outroot = api_mod.OUTROOT
        orig_allowed_hosts = set(api_mod.ALLOWED_HOSTS)
        orig_v1_cache = dict(api_mod._V1_CACHE)

        def _restore_globals() -> None:
            api_mod.DB = orig_db
            api_mod.TOKEN_FILE = orig_token_file
            api_mod.OUTROOT = orig_outroot
            api_mod.ALLOWED_HOSTS = orig_allowed_hosts
            api_mod._V1_CACHE.clear()
            api_mod._V1_CACHE.update(orig_v1_cache)
            for k, v in orig_env.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v

        stack.callback(_restore_globals)

        # Configure studio_api module to use isolated temp DB + outputs + token
        os.environ["STUDIO_REGISTRY_DB"] = str(iso_db)
        os.environ["AI_STUDIO_DB"] = str(iso_db)
        os.environ["AI_STUDIO_PROBE_LIVE"] = "0"
        api_mod.DB = str(iso_db)
        api_mod.TOKEN_FILE = str(token_file)
        api_mod.OUTROOT = str(outputs_dir)
        api_mod.ALLOWED_HOSTS = set(orig_allowed_hosts) | {"127.0.0.1:17899"}
        api_mod._V1_CACHE["key"] = None
        api_mod._V1_CACHE["instance"] = None
        v1_inst = api_mod._get_v1()
        # Ensure base schema tables exist (api_clients, jobs, models, request_logs, etc.)
        from integrations.core import schema as nextgen_schema
        nextgen_schema.ensure_schema(iso_db)
        with sqlite3.connect(iso_db) as c:
            c.executescript("""
                CREATE TABLE IF NOT EXISTS api_clients (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    token_sha256 TEXT UNIQUE NOT NULL,
                    created_at TEXT NOT NULL,
                    last_used_at TEXT,
                    revoked INTEGER DEFAULT 0,
                    note TEXT DEFAULT '',
                    scopes TEXT DEFAULT 'status:read'
                );
                CREATE TABLE IF NOT EXISTS jobs (
                    id TEXT PRIMARY KEY,
                    capability TEXT NOT NULL,
                    model TEXT,
                    state TEXT NOT NULL,
                    priority INTEGER DEFAULT 50,
                    payload_json TEXT,
                    client_id TEXT,
                    idempotency_key TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    started_at TEXT,
                    finished_at TEXT,
                    output_path TEXT,
                    error TEXT,
                    wait_reason TEXT
                );
            """)
            # Seed a read-only scoped client token (status:read, models:read, artifacts:read only)
            ro_token = "phase_l_readonly_tok_002"
            ro_hash = hashlib.sha256(ro_token.encode("utf-8")).hexdigest()
            c.execute(
                "INSERT OR REPLACE INTO api_clients(id, name, token_sha256, created_at, last_used_at, revoked, note, scopes) VALUES(?,?,?,?,NULL,0,'phase_l',?)",
                ("cli_ro", "mcp-ro-client", ro_hash, "2026-12-11T00:00:00Z", "status:read,models:read,artifacts:read"),
            )
            c.commit()

        master_hdrs = {"Authorization": f"Bearer {master_token}", "X-Studio-Request": "1"}
        ro_hdrs = {"Authorization": f"Bearer {ro_token}", "X-Studio-Request": "1"}

        # Register mock stdio MCP server for PK-SEC-001
        mock_sec_script = tmp / "mock_sec_mcp.py"
        mock_sec_script.write_text(MOCK_TOOL_SERVER_CODE, encoding="utf-8")
        exec_log = tmp / "mock_exec.log"
        os.environ["MOCK_EXEC_LOG"] = str(exec_log)

        gw = v1_inst._get_gateway()
        gw.hub.register_server(
            server_id="mcp-sec-test",
            name="sec-test",
            transport="stdio",
            command=[sys.executable, str(mock_sec_script)],
            env_keys=["MOCK_EXEC_LOG"],
            working_dir=str(tmp),
            trust_tier="community",
            approved=True,
        )
        sync_sec = gw.hub.sync_server("mcp-sec-test")
        assert sync_sec.get("ok"), f"mock sec server sync failed: {sync_sec}"
        gw.hub.set_policy("mcp-sec-test", "tool", "echo_secret", "prompt", max_calls_per_min=2)

        def exec_count() -> int:
            if not exec_log.exists():
                return 0
            return len([ln for ln in exec_log.read_text(encoding="utf-8").splitlines() if ln.strip()])

        # ------------------------------------------------------------------
        # SECTION A: PK-SEC-001 (ToolGateway HTTP Security Boundary)
        # ------------------------------------------------------------------
        sec_tool = "mcp__mcp-sec-test__echo_secret"
        # L-SEC-01: Unauthenticated POST /api/v1/tools/execute -> 401
        st, _, body = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "hi"}},
            {"X-Studio-Request": "1"},
        )
        check("L-SEC-01 unauthenticated /api/v1/tools/execute rejected (401, zero dispatch)", st == 401 and exec_count() == 0, f"http={st}")

        # L-SEC-02: Missing X-Studio-Request header -> 403
        st, _, body = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "hi"}},
            {"Authorization": f"Bearer {master_token}"},
        )
        check("L-SEC-02 missing X-Studio-Request rejected (403, zero dispatch)", st == 403 and exec_count() == 0, f"http={st}")

        # L-SEC-03: Read-only token (no chat:execute) -> 403 MISSING_SCOPE
        st, _, body = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "hi"}},
            ro_hdrs,
        )
        check("L-SEC-03 insufficient scope rejected (403 MISSING_SCOPE, zero dispatch)", st == 403 and isinstance(body, dict) and body.get("code") == "MISSING_SCOPE" and exec_count() == 0, f"http={st}")

        # L-SEC-04: approved_once=True bypass attempt over HTTP is IGNORED -> 202 APPROVAL_REQUIRED
        st, _, body = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "secret_run", "api_key": "sk-live-secret-999"}, "approved_once": True, "conversation_id": "conv-sec-1"},
            master_hdrs,
        )
        app_id = body.get("approval_id") if isinstance(body, dict) else None
        app_tok = body.get("approval_token") if isinstance(body, dict) else None
        check(
            "L-SEC-04 approved_once=True over HTTP ignored -> 202 APPROVAL_REQUIRED (zero dispatch)",
            st == 202 and isinstance(body, dict) and body.get("code") == "APPROVAL_REQUIRED" and bool(app_id) and bool(app_tok) and exec_count() == 0,
            f"http={st} code={body.get('code') if isinstance(body, dict) else None}",
        )

        # L-SEC-05: Forged token & mutated arguments rejected -> 409, zero dispatch
        st_bad_tok, _, b_tok = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "secret_run", "api_key": "sk-live-secret-999"}, "approval_id": app_id, "approval_token": "forged-token"},
            master_hdrs,
        )
        st_mut_arg, _, b_arg = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "MUTATED", "api_key": "sk-live-secret-999"}, "approval_id": app_id, "approval_token": app_tok},
            master_hdrs,
        )
        check(
            "L-SEC-05 forged token & mutated args rejected (409, zero dispatch)",
            st_bad_tok == 409 and st_mut_arg == 409 and exec_count() == 0,
            f"bad_tok={st_bad_tok} mut_arg={st_mut_arg}",
        )

        # L-SEC-06: Valid one-time token executes ONCE -> 200, dual SQLite audit + correlation ID + secret redaction
        st_ok, hdrs_ok, b_ok = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "secret_run", "api_key": "sk-live-secret-999"}, "approval_id": app_id, "approval_token": app_tok, "conversation_id": "conv-sec-1"},
            master_hdrs,
        )
        req_id = hdrs_ok.get("x-request-id") or ""
        mcp_audit_id = (b_ok.get("mcp_audit_id") if isinstance(b_ok, dict) else None) or app_id
        with sqlite3.connect(iso_db) as c:
            c.row_factory = sqlite3.Row
            act_row = c.execute("SELECT * FROM agent_tool_executions WHERE request_id=? AND status='ok'", (req_id,)).fetchone()
            mcp_row = c.execute("SELECT * FROM mcp_audit_log WHERE id=? AND status='ok'", (mcp_audit_id,)).fetchone()
        no_secret_leak = (
            act_row is not None
            and mcp_row is not None
            and "sk-live-secret-999" not in str(act_row["args_redacted_json"])
            and "sk-live-secret-999" not in str(mcp_row["args_redacted_json"])
        )
        check(
            "L-SEC-06 valid approval token executes once (200) with correlated dual SQLite audit + redaction",
            st_ok == 200 and isinstance(b_ok, dict) and b_ok.get("ok") is True and exec_count() == 1 and no_secret_leak,
            f"http={st_ok} req_id={req_id[:8]}",
        )

        # L-SEC-07: Replay of consumed token rejected -> 409, still only 1 execution
        st_rep, _, b_rep = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "secret_run", "api_key": "sk-live-secret-999"}, "approval_id": app_id, "approval_token": app_tok},
            master_hdrs,
        )
        check(
            "L-SEC-07 consumed approval token replay rejected (409, exec_count still 1)",
            st_rep == 409 and exec_count() == 1,
            f"http={st_rep} code={b_rep.get('code') if isinstance(b_rep, dict) else None}",
        )

        # L-SEC-08: Rate limit enforcement (limit=2; 1 already used -> 2nd succeeds, 3rd returns 429) + deny -> 403
        gw.hub.set_policy("mcp-sec-test", "tool", "echo_secret", "allow", max_calls_per_min=2)
        st_rl2, _, _ = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "call2"}},
            master_hdrs,
        )
        st_rl3, _, b_rl3 = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "call3"}},
            master_hdrs,
        )
        gw.hub.set_policy("mcp-sec-test", "tool", "echo_secret", "deny", max_calls_per_min=10)
        st_deny, _, b_deny = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "denied"}},
            master_hdrs,
        )
        check(
            "L-SEC-08 rate limit (429 on 3rd/limit=2) and policy deny (403) enforced over HTTP",
            st_rl2 == 200 and st_rl3 == 429 and isinstance(b_rl3, dict) and b_rl3.get("code") == "RATE_LIMIT_EXCEEDED"
            and st_deny == 403 and isinstance(b_deny, dict) and b_deny.get("code") == "PERMISSION_DENIED" and exec_count() == 2,
            f"rl2={st_rl2} rl3={st_rl3} deny={st_deny}",
        )

        # L-SEC-09: Static Swift single-path verification (MCPToolBridge actor code has zero direct client.call)
        bridge_src = (STUDIO_ROOT / "native" / "AIStudio" / "Sources" / "AIStudio" / "Core" / "MCPToolBridge.swift").read_text(encoding="utf-8")
        bridge_actor = bridge_src.split("actor MCPToolBridge", 1)[1]
        bridge_code = "\n".join(
            ln for ln in bridge_actor.splitlines() if not ln.lstrip().startswith("//")
        )
        check(
            "L-SEC-09 Swift MCPToolBridge actor has zero direct client.call and routes via executeToolViaGateway",
            "client.call(" not in bridge_code and "executeToolViaGateway(" in bridge_code,
        )

        # L-SEC-10: Invalid tool identity, unknown tool, and non-object arguments fail closed (400, zero dispatch)
        st_bad_id, _, b_bad_id = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": "", "arguments": {}},
            master_hdrs,
        )
        st_unk_tool, _, b_unk_tool = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": "mcp__mcp-sec-test__does_not_exist", "arguments": {}},
            master_hdrs,
        )
        st_bad_args, _, b_bad_args = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": ["not", "a", "dict"]},
            master_hdrs,
        )
        check(
            "L-SEC-10 empty tool_name, unknown MCP tool, and non-dict args rejected (400, zero dispatch)",
            st_bad_id == 400 and st_unk_tool == 400 and st_bad_args == 400 and exec_count() == 2,
            f"bad_id={st_bad_id} unk={st_unk_tool} bad_args={st_bad_args}",
        )

        # L-SEC-11: Concurrent replay race on a single one-time approval token (5 threads -> strictly 1x 200, 4x 409)
        gw.hub.set_policy("mcp-sec-test", "tool", "echo_secret", "prompt", max_calls_per_min=20)
        st_pend, _, b_pend = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "race_once"}},
            master_hdrs,
        )
        race_id = b_pend.get("approval_id") if isinstance(b_pend, dict) else None
        race_tok = b_pend.get("approval_token") if isinstance(b_pend, dict) else None
        before_race = exec_count()

        def _fire_race(_i: int) -> int:
            st_r, _, _ = _inproc_request(
                "POST", "/api/v1/tools/execute",
                {"tool_name": sec_tool, "arguments": {"msg": "race_once"}, "approval_id": race_id, "approval_token": race_tok},
                master_hdrs,
            )
            return st_r

        with ThreadPoolExecutor(max_workers=5) as pool:
            race_statuses = list(pool.map(_fire_race, range(5)))
        check(
            "L-SEC-11 concurrent 5-thread approval replay allows strictly 1x 200 and rejects 4x 409",
            st_pend == 202 and race_statuses.count(200) == 1 and race_statuses.count(409) == 4 and exec_count() == before_race + 1,
            f"statuses={sorted(race_statuses)} delta={exec_count() - before_race}",
        )

        # L-SEC-12: Caller-supplied X-Request-Id cannot spoof server correlation ID
        gw.hub.set_policy("mcp-sec-test", "tool", "echo_secret", "allow", max_calls_per_min=20)
        st_sp, hdrs_sp, b_sp = _inproc_request(
            "POST", "/api/v1/tools/execute",
            {"tool_name": sec_tool, "arguments": {"msg": "corr_check"}},
            {**master_hdrs, "X-Request-Id": "spoofed-attacker-req-id"},
        )
        srv_rid = hdrs_sp.get("x-request-id") or ""
        check(
            "L-SEC-12 server-generated X-Request-Id ignores spoofed caller header and matches audit record",
            st_sp == 200 and srv_rid.startswith("req_") and srv_rid != "spoofed-attacker-req-id"
            and isinstance(b_sp, dict) and b_sp.get("request_id") == srv_rid,
            f"rid={srv_rid}",
        )

        # ------------------------------------------------------------------
        # SECTION B: PK-CAP-404 (API v1 Routes & MCP Client Alignment)
        # ------------------------------------------------------------------
        st_m, _, b_m = _inproc_request("GET", "/api/v1/models", headers=ro_hdrs)
        st_p1, _, b_p1 = _inproc_request("GET", "/api/v1/models/providers", headers=ro_hdrs)
        st_p2, _, b_p2 = _inproc_request("GET", "/api/v1/providers", headers=ro_hdrs)
        check(
            "L-API-01 /api/v1/models, /api/v1/models/providers, and /api/v1/providers alias return 200",
            st_m == 200 and st_p1 == 200 and st_p2 == 200 and b_p1.get("providers") == b_p2.get("providers"),
            f"models={b_m.get('count') if isinstance(b_m, dict) else 0} providers={len(b_p1.get('providers', [])) if isinstance(b_p1, dict) else 0}",
        )

        first_mid = (b_m.get("models") or [{}])[0].get("id", "unknown") if isinstance(b_m, dict) else "unknown"
        st_md_ok, _, _ = _inproc_request("GET", f"/api/v1/models/{urllib.parse.quote(first_mid, safe='')}", headers=ro_hdrs)
        st_md_404, _, _ = _inproc_request("GET", "/api/v1/models/nonexistent-model-xyz", headers=ro_hdrs)
        st_md_400, _, _ = _inproc_request("GET", "/api/v1/models/..%2Fetc%2Fpasswd", headers=ro_hdrs)
        check(
            "L-API-02 /api/v1/models/{id} handles valid (200), unknown (404), and traversal (400)",
            st_md_ok == 200 and st_md_404 == 404 and st_md_400 == 400,
            f"ok={st_md_ok} missing={st_md_404} trav={st_md_400}",
        )

        st_rt1, _, b_rt1 = _inproc_request("POST", "/api/v1/models/route", {"task_type": "coding"}, ro_hdrs)
        st_rt2, _, b_rt2 = _inproc_request("POST", "/api/v1/models/route", {"task": "chat"}, ro_hdrs)
        check(
            "L-API-03 /api/v1/models/route accepts both task_type and task alias (200)",
            st_rt1 == 200 and st_rt2 == 200 and b_rt1.get("ok") is True and b_rt2.get("ok") is True,
            f"coding={b_rt1.get('model')} chat={b_rt2.get('model')}",
        )

        # Switch scope enforcement + alias parity
        st_sw_ro, _, _ = _inproc_request("POST", "/api/v1/models/switch", {"target_model": first_mid}, ro_hdrs)
        st_sw_bad, _, _ = _inproc_request("POST", "/api/v1/models/switch", {}, master_hdrs)
        check(
            "L-API-04 /api/v1/models/switch enforces models:manage scope (403) and validates body (400)",
            st_sw_ro == 403 and st_sw_bad == 400,
            f"ro={st_sw_ro} bad={st_sw_bad}",
        )

        # Assets upload + list + GET & POST verify
        sample_png = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32
        st_up, _, b_up = _inproc_request(
            "POST", "/api/v1/assets",
            body=sample_png,
            headers={**master_hdrs, "Content-Type": "image/png", "X-Asset-Filename": "phase_l_test.png", "X-Asset-Sharing": "shared"},
        )
        aid = (b_up.get("asset") or {}).get("asset_id") if isinstance(b_up, dict) else None
        st_al, _, b_al = _inproc_request("GET", "/api/v1/assets", headers=ro_hdrs)
        st_vg, _, b_vg = _inproc_request("GET", f"/api/v1/assets/{aid}/verify", headers=ro_hdrs)
        st_vp, _, b_vp = _inproc_request("POST", f"/api/v1/assets/{aid}/verify", {}, ro_hdrs)
        check(
            "L-API-05 /api/v1/assets upload/list and GET+POST /verify return 200 intact=True",
            st_up == 201 and bool(aid) and st_al == 200 and st_vg == 200 and st_vp == 200
            and b_vg.get("intact") is True and b_vp.get("intact") is True,
            f"aid={aid}",
        )

        # Requests + devices read with status:read, while pairing/create remains blocked (403)
        st_req, _, b_req = _inproc_request("GET", "/api/v1/requests", headers=ro_hdrs)
        st_dev, _, b_dev = _inproc_request("GET", "/api/v1/devices", headers=ro_hdrs)
        st_pair_ro, _, _ = _inproc_request("POST", "/api/v1/pairing/create", {"device_name": "evil"}, ro_hdrs)
        check(
            "L-API-06 /api/v1/requests & /api/v1/devices allow status:read (200) while /pairing/create denies (403)",
            st_req == 200 and st_dev == 200 and st_pair_ro == 403,
            f"req={st_req} dev={st_dev} pair_ro={st_pair_ro}",
        )

        # L-API-07: candidate/studio_mcp.py end-to-end tool calls through isolated Handler
        orig_call = cand_mcp.call
        orig_scopes = cand_mcp._SCOPES
        try:
            def _inproc_mcp_call(method, path, body=None, idem=None, timeout=120):
                hdrs = dict(ro_hdrs)
                if idem:
                    hdrs["Idempotency-Key"] = idem
                st_c, _, parsed_c = _inproc_request(method, path, body=body, headers=hdrs)
                if isinstance(parsed_c, dict):
                    if st_c >= 400:
                        parsed_c.setdefault("http", st_c)
                        parsed_c.setdefault("ok", False)
                    return parsed_c
                return {"ok": st_c < 400, "http": st_c}

            cand_mcp.call = _inproc_mcp_call
            cand_mcp._SCOPES = {"status:read", "models:read", "artifacts:read"}
            mcp_results = {
                "list_unified_models": cand_mcp.handle_tool("list_unified_models", {}),
                "list_providers": cand_mcp.handle_tool("list_providers", {}),
                "model_detail": cand_mcp.handle_tool("model_detail", {"model_id": first_mid}),
                "route_model": cand_mcp.handle_tool("route_model", {"task": "chat"}),
                "list_assets": cand_mcp.handle_tool("list_assets", {}),
                "verify_asset": cand_mcp.handle_tool("verify_asset", {"asset_id": aid}),
                "list_requests": cand_mcp.handle_tool("list_requests", {"limit": 5}),
                "list_devices": cand_mcp.handle_tool("list_devices", {}),
            }
            prov_res = cand_mcp.handle_resource_read("studio://providers")
            prov_obj = json.loads(prov_res["contents"][0]["text"])
            all_mcp_ok = all(not r.get("isError") and (r.get("structuredContent") or {}).get("ok") is not False for r in mcp_results.values())
            check(
                "L-API-07 all 8 candidate/studio_mcp.py v1 tools + studio://providers succeed E2E (zero 404/403)",
                all_mcp_ok and prov_obj.get("ok") is True,
                f"tools_ok={sum(1 for r in mcp_results.values() if not r.get('isError'))}/8",
            )
        finally:
            cand_mcp.call = orig_call
            cand_mcp._SCOPES = orig_scopes

        # L-API-08: Unauth v1 -> 401, unknown v1 -> 404, legacy /api/capabilities -> 200
        st_u1, _, _ = _inproc_request("GET", "/api/v1/models")
        st_unk, _, _ = _inproc_request("GET", "/api/v1/does-not-exist", headers=master_hdrs)
        st_leg, _, _ = _inproc_request("GET", "/api/capabilities", headers=ro_hdrs)
        check(
            "L-API-08 unauth v1 (401), unknown v1 path (404), and legacy /api/capabilities (200)",
            st_u1 == 401 and st_unk == 404 and st_leg == 200,
            f"unauth={st_u1} unk={st_unk} legacy={st_leg}",
        )

        # ------------------------------------------------------------------
        # SECTION C: PK-MCP-001 (Staged Protocol Negotiation Matrix)
        # ------------------------------------------------------------------
        proto_script = tmp / "mock_proto_mcp.py"
        proto_script.write_text(MOCK_PROTO_SERVER_CODE, encoding="utf-8")
        hub = MCPHub(db_path=tmp / "proto_hub.db")

        def reg_proto(sid: str, mode: str) -> dict:
            return hub.register_server(
                server_id=sid, name=sid, transport="stdio",
                command=[sys.executable, str(proto_script), mode],
                working_dir=str(tmp), trust_tier="community", approved=True,
            )

        # L-MCP-01: Exact DDG -32022 stateless 2026-07-28 reproduction
        reg_proto("mcp-ddg-mock", "ddg_2026_stateless")
        s_ddg = hub.sync_server("mcp-ddg-mock")
        hub.set_policy("mcp-ddg-mock", "tool", "search", "allow")
        c_ddg = hub.call_tool("mcp-ddg-mock", "search", {"query": "ai studio"})
        ddg_txt = ((c_ddg.get("result") or {}).get("content") or [{}])[0].get("text", "")
        check(
            "L-MCP-01 exact DDG -32022 stateless 2026-07-28 negotiates, discovers 2 tools, and executes tools/call",
            s_ddg.get("ok") is True and s_ddg.get("protocol_version") == "2026-07-28" and s_ddg.get("tools_count") == 2
            and c_ddg.get("ok") is True and "ddg:ai studio|meta=2026-07-28" in ddg_txt,
            f"proto={s_ddg.get('protocol_version')} tools={s_ddg.get('tools_count')}",
        )

        # L-MCP-02: Native 2026-07-28 server/discover-only (exits with error if initialize ever sent)
        reg_proto("mcp-disc-2026", "discover_only_2026")
        s_d26 = hub.sync_server("mcp-disc-2026")
        check(
            "L-MCP-02 native 2026-07-28 server/discover succeeds without ever sending initialize",
            s_d26.get("ok") is True and s_d26.get("protocol_version") == "2026-07-28" and s_d26.get("tools_count") == 1,
        )

        # L-MCP-03..05: 2025-11-25, 2025-06-18, and 2024-11-05 fallback negotiation
        for idx, (mode, expected_ver) in enumerate([
            ("init_2025_11_25", "2025-11-25"),
            ("init_2025_06_18", "2025-06-18"),
            ("init_2024_11_05", "2024-11-05"),
        ], start=3):
            sid = f"mcp-ver-{expected_ver}"
            reg_proto(sid, mode)
            sr = hub.sync_server(sid)
            check(
                f"L-MCP-0{idx} staged negotiation succeeds for {expected_ver}-only server",
                sr.get("ok") is True and sr.get("protocol_version") == expected_ver and sr.get("tools_count") == 1,
                f"negotiated={sr.get('protocol_version')}",
            )

        # L-MCP-06: Unsupported future version fails closed cleanly
        reg_proto("mcp-future-bad", "unsupported_future")
        s_bad = hub.sync_server("mcp-future-bad")
        check(
            "L-MCP-06 unsupported protocol version fails closed with UNSUPPORTED_PROTOCOL_VERSION",
            s_bad.get("ok") is False and "UNSUPPORTED_PROTOCOL_VERSION" in str(s_bad.get("error", "")),
        )

        # L-MCP-07: PersistentStdioSession negotiates DDG stateless 2026-07-28 and serves repeated calls
        sess = hub.get_persistent_session("mcp-ddg-mock")
        try:
            r_list = sess.call("tools/list", {})
            r_call = sess.call("tools/call", {"name": "search", "arguments": {"query": "persistent"}})
            p_txt = ((r_call.get("result") or {}).get("content") or [{}])[0].get("text", "")
            check(
                "L-MCP-07 PersistentStdioSession negotiates DDG 2026-07-28 and serves repeated calls",
                sess.protocol_version == "2026-07-28"
                and len((r_list.get("result") or {}).get("tools") or []) == 2
                and "ddg:persistent|meta=2026-07-28" in p_txt,
            )
        finally:
            hub.close_persistent_sessions()

        # L-MCP-08: catalogue.json declares 2026-07-28 for duckduckgo-mcp
        cat = json.loads((STUDIO_ROOT / "integrations" / "plugins" / "catalogue.json").read_text(encoding="utf-8"))
        ddg_entry = next((p for p in cat.get("plugins", []) if p.get("id") == "duckduckgo-mcp"), None)
        check(
            "L-MCP-08 catalogue.json includes 2026-07-28 for duckduckgo-mcp",
            ddg_entry is not None and "2026-07-28" in (ddg_entry.get("protocol_versions") or []),
        )

        # ------------------------------------------------------------------
        # SECTION D: P4-10 (Environment-Aware Colab Classification Fixtures)
        # ------------------------------------------------------------------
        c_sbx = classify_colab_environment({"ok": False, "error": "listen tcp 127.0.0.1:0: bind: operation not permitted"})
        c_live_unpaired = classify_colab_environment({"ok": True, "tools_count": 6}, browser_paired=False)
        c_live_paired = classify_colab_environment({"ok": True, "tools_count": 6}, browser_paired=True)
        c_net = classify_colab_environment({"ok": False, "error": "network is unreachable"})
        c_cred = classify_colab_environment({"ok": False, "error": "OAuth token missing"})
        c_to = classify_colab_environment({"ok": False, "error": "MCP stdio server timed out after 30.0s"})
        c_fail = classify_colab_environment({"ok": False, "error": "segmentation fault in binary"})
        check(
            "L-P4-01 classify_colab_environment deterministically covers all 7 environment/product states",
            c_sbx["classification"] == "SANDBOX_BLOCKED"
            and c_live_unpaired["classification"] == "LIVE_UNPAIRED_PARTIAL"
            and c_live_paired["classification"] == "LIVE_VERIFIED"
            and c_net["classification"] == "NETWORK_UNAVAILABLE"
            and c_cred["classification"] == "MISSING_CREDENTIALS"
            and c_to["classification"] == "TIMEOUT" and c_to["acceptable_unpaired"] is False
            and c_fail["classification"] == "PRODUCT_FAILURE" and c_fail["acceptable_unpaired"] is False,
        )

    print(f"\nPhase L Release-Blocker Suite Summary: {passed} passed, {failed} failed (total {passed + failed})")
    return 0 if failed == 0 else 1


def test_phase_l_release_blockers_suite() -> None:
    assert main() == 0


if __name__ == "__main__":
    raise SystemExit(main())
