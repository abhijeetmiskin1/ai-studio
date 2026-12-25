#!/usr/bin/env python3
"""Phase G.3 Comprehensive Security Remediation Verification Suite.

Independently verifies root-cause fixes for:
  - QA-G2-001: Strict token-bound MCP approval enforcement (no approved_once=True bypass)
  - QA-G2-002: Atomic native rate-limit reservation under synchronized concurrency (100+ iterations)
  - QA-G2-003: Version metadata source of truth (1.7.0 / build 2) & Phase F.2 preservation

Runs 100% offline in an isolated temporary directory and temporary SQLite database.
Never modifies canonical `registry/studio.db`, `candidate/registry/studio.db`, or existing `.app` bundles.
"""
from __future__ import annotations

import concurrent.futures
import hashlib
import json
import plistlib
import sqlite3
import sys
import tempfile
import threading
import time
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.agent.gateway import ToolGateway
from integrations.core import schema as core_schema
from integrations.mcp.hub import MCPHub
from integrations.plugins.registry import PluginRegistry

PHASE_F2_APP_BIN = (
    STUDIO_ROOT
    / "native"
    / "AIStudio"
    / "build"
    / "AI Studio 1.7.0-phaseF2-subprocess-hardened.app"
    / "Contents"
    / "MacOS"
    / "AIStudio"
)
PHASE_F2_EXPECTED_SHA256 = "915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109"

# Instrumented stdio MCP server that logs every tools/call invocation to a file
INSTRUMENTED_MCP_SERVER_CODE = '''#!/usr/bin/env python3
import json, os, sys
log_path = sys.argv[1]
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    req = json.loads(line)
    rid = req.get("id")
    method = req.get("method")
    if method == "server/discover":
        resp = {"jsonrpc": "2.0", "id": rid, "result": {"serverInfo": {"name": "inst-srv", "version": "1.7.0"}, "capabilities": {"tools": {}}}}
    elif method == "initialize":
        resp = {"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2025-11-25", "serverInfo": {"name": "inst-srv", "version": "1.7.0"}, "capabilities": {"tools": {}}}}
    elif method == "notifications/initialized":
        continue
    elif method == "tools/list":
        resp = {
            "jsonrpc": "2.0",
            "id": rid,
            "result": {
                "tools": [
                    {
                        "name": "get_model_status",
                        "description": "Return mock model status",
                        "inputSchema": {"type": "object", "properties": {"model": {"type": "string"}}, "additionalProperties": False},
                        "annotations": {"readOnlyHint": True},
                    },
                    {
                        "name": "ping",
                        "description": "Simple ping tool",
                        "inputSchema": {"type": "object", "properties": {"msg": {"type": "string"}}, "additionalProperties": False},
                        "annotations": {"readOnlyHint": True},
                    },
                ]
            },
        }
    elif method in ("resources/list", "prompts/list"):
        key = "resources" if method == "resources/list" else "prompts"
        resp = {"jsonrpc": "2.0", "id": rid, "result": {key: []}}
    elif method == "tools/call":
        params = req.get("params") or {}
        tname = params.get("name")
        args = params.get("arguments") or {}
        with open(log_path, "a", encoding="utf-8") as f:
            f.write(json.dumps({"tool": tname, "args": args}) + "\\n")
        payload = {"ok": True, "tool": tname, "args": args}
        resp = {
            "jsonrpc": "2.0",
            "id": rid,
            "result": {
                "content": [{"type": "text", "text": json.dumps(payload)}],
                "structuredContent": payload,
                "isError": False,
            },
        }
    else:
        resp = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": f"Unknown method {method}"}}
    sys.stdout.write(json.dumps(resp) + "\\n")
    sys.stdout.flush()
'''


def _read_dispatch_log(path: Path) -> list[dict]:
    if not path.is_file():
        return []
    lines = [ln.strip() for ln in path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    return [json.loads(ln) for ln in lines]


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def run_all_tests() -> dict:
    passed = 0
    failed = 0
    results: list[tuple[str, bool, str]] = []
    metrics: dict = {}

    def check(name: str, fn):
        nonlocal passed, failed
        try:
            fn()
            passed += 1
            results.append((name, True, "OK"))
            print(f"  [PASS] {name}")
        except Exception as exc:
            failed += 1
            results.append((name, False, str(exc)))
            print(f"  [FAIL] {name}: {exc}")

    with tempfile.TemporaryDirectory(prefix="aistudio_g3_") as tmp:
        tmp_path = Path(tmp)
        db_path = tmp_path / "g3_test.db"
        ws_dir = tmp_path / "workspace"
        ws_dir.mkdir(parents=True, exist_ok=True)
        (ws_dir / "alpha.txt").write_text("phase g3 test file", encoding="utf-8")

        srv_script = tmp_path / "instrumented_mcp.py"
        srv_script.write_text(INSTRUMENTED_MCP_SERVER_CODE, encoding="utf-8")
        dispatch_log_a = tmp_path / "dispatch_a.jsonl"
        dispatch_log_b = tmp_path / "dispatch_b.jsonl"

        reg = PluginRegistry(db_path=db_path)
        for pid in ("studio-filesystem", "studio-web-search", "studio-browser"):
            r = reg.install_plugin(pid, approved_roots=[str(ws_dir)])
            assert r["ok"], f"Install failed for {pid}: {r}"
            reg.set_enabled(pid, True)
        reg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
        reg.set_permission("studio-browser", "browser_reading", "allow_plugin")
        reg.set_permission("studio-web-search", "network_search", "allow_once")

        hub = MCPHub(db_path=db_path)
        gw = ToolGateway(db_path=db_path)

        # Register two instrumented MCP servers: 'mcp-local-studio' (exact G.2 target) and 'srv-other'
        hub.register_server(
            server_id="mcp-local-studio",
            name="Instrumented Local Studio",
            transport="stdio",
            command=[sys.executable, str(srv_script), str(dispatch_log_a)],
            working_dir=str(tmp_path),
            trust_tier="builtin",
            timeout_ms=5000,
            approved=True,
        )
        assert hub.sync_server("mcp-local-studio")["ok"]

        hub.register_server(
            server_id="srv-other",
            name="Instrumented Secondary Server",
            transport="stdio",
            command=[sys.executable, str(srv_script), str(dispatch_log_b)],
            working_dir=str(tmp_path),
            trust_tier="builtin",
            timeout_ms=5000,
            approved=True,
        )
        assert hub.sync_server("srv-other")["ok"]

        # Default policy is 'prompt' for both servers
        hub.set_policy("mcp-local-studio", "tool", "get_model_status", "prompt", max_calls_per_min=60)
        hub.set_policy("mcp-local-studio", "tool", "ping", "allow", max_calls_per_min=60)
        hub.set_policy("srv-other", "tool", "get_model_status", "prompt", max_calls_per_min=60)

        # =====================================================================
        # PART 1: QA-G2-001 — APPROVAL SECURITY MATRIX
        # =====================================================================
        def t_g2_001_exact_reproduction_blocked():
            before = len(_read_dispatch_log(dispatch_log_a))
            # Exact Phase G.2 attack vector
            r = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {}, approved_once=True)
            after = len(_read_dispatch_log(dispatch_log_a))
            assert not r["ok"] and r["code"] == "APPROVAL_REQUIRED", f"Expected APPROVAL_REQUIRED, got {r}"
            assert r.get("approval_request", {}).get("approval_id"), "Missing pending approval_id"
            assert r.get("approval_request", {}).get("approval_token"), "Missing pending approval_token"
            assert after == before == 0, f"Rejected call reached MCP server! dispatches={after}"

        check("qa_g2_001_exact_bypass_attack_blocked_zero_dispatch", t_g2_001_exact_reproduction_blocked)

        def t_g2_001_missing_fields_matrix():
            before = len(_read_dispatch_log(dispatch_log_a))
            # 1. No approval fields
            r_none = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {})
            assert not r_none["ok"] and r_none["code"] == "APPROVAL_REQUIRED"
            aid = r_none["approval_request"]["approval_id"]
            tok = r_none["approval_request"]["approval_token"]

            # 2. Approval ID without token (even with approved_once=True)
            r_no_tok = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {}, approved_once=True, approval_id=aid)
            assert not r_no_tok["ok"] and r_no_tok["code"] == "APPROVAL_REQUIRED"

            # 3. Token without approval ID (even with approved_once=True)
            r_no_id = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {}, approved_once=True, approval_token=tok)
            assert not r_no_id["ok"] and r_no_id["code"] == "APPROVAL_REQUIRED"

            after = len(_read_dispatch_log(dispatch_log_a))
            assert after == before == 0, f"Rejected missing-field calls reached server: {after}"

        check("qa_g2_001_missing_id_or_token_returns_approval_required", t_g2_001_missing_fields_matrix)

        def t_g2_001_tampered_invalid_wrong_server_tool_expired():
            before_a = len(_read_dispatch_log(dispatch_log_a))
            before_b = len(_read_dispatch_log(dispatch_log_b))

            req = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "qwen2.5"})
            assert not req["ok"] and req["code"] == "APPROVAL_REQUIRED"
            aid = req["approval_request"]["approval_id"]
            tok = req["approval_request"]["approval_token"]

            # Invalid token
            r_bad_tok = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "qwen2.5"}, approval_id=aid, approval_token="forged-token")
            assert not r_bad_tok["ok"] and r_bad_tok["code"] == "APPROVAL_TOKEN_MISMATCH"

            # Wrong server
            r_wrong_srv = gw.execute_tool("mcp__srv-other__get_model_status", {"model": "qwen2.5"}, approval_id=aid, approval_token=tok)
            assert not r_wrong_srv["ok"] and r_wrong_srv["code"] == "APPROVAL_MISMATCH"

            # Wrong tool (temporarily set ping to prompt)
            hub.set_policy("mcp-local-studio", "tool", "ping", "prompt", max_calls_per_min=60)
            r_wrong_tool = gw.execute_tool("mcp__mcp-local-studio__ping", {"msg": "qwen2.5"}, approval_id=aid, approval_token=tok)
            assert not r_wrong_tool["ok"] and r_wrong_tool["code"] == "APPROVAL_MISMATCH"
            hub.set_policy("mcp-local-studio", "tool", "ping", "allow", max_calls_per_min=60)

            # Different arguments
            r_diff_args = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "llama3"}, approval_id=aid, approval_token=tok)
            assert not r_diff_args["ok"] and r_diff_args["code"] == "APPROVAL_MISMATCH"

            # Valid approval succeeds ONCE
            r_ok = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "qwen2.5"}, approval_id=aid, approval_token=tok)
            assert r_ok["ok"], f"Valid approval failed: {r_ok}"
            assert len(_read_dispatch_log(dispatch_log_a)) == before_a + 1
            assert len(_read_dispatch_log(dispatch_log_b)) == before_b

            # Reused approval rejected
            r_reuse = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "qwen2.5"}, approval_id=aid, approval_token=tok)
            assert not r_reuse["ok"] and r_reuse["code"] == "APPROVAL_REPLAY_OR_INVALID"
            assert len(_read_dispatch_log(dispatch_log_a)) == before_a + 1

            # Expired approval rejected
            req2 = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "exp-test"})
            aid2 = req2["approval_request"]["approval_id"]
            tok2 = req2["approval_request"]["approval_token"]
            with core_schema.get_conn(db_path) as c:
                c.execute("UPDATE mcp_audit_log SET approval_expires_at='2020-01-01T00:00:00Z' WHERE id=?", (aid2,))
                c.commit()
            r_exp = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": "exp-test"}, approval_id=aid2, approval_token=tok2)
            assert not r_exp["ok"] and r_exp["code"] == "APPROVAL_EXPIRED"
            assert len(_read_dispatch_log(dispatch_log_a)) == before_a + 1

        check("qa_g2_001_invalid_wrong_server_tool_args_expired_reuse", t_g2_001_tampered_invalid_wrong_server_tool_expired)

        def t_g2_001_concurrent_replay_exactly_one_wins():
            iterations = 10
            threads_per_iter = 8
            for it in range(iterations):
                before = len(_read_dispatch_log(dispatch_log_a))
                req = gw.execute_tool("mcp__mcp-local-studio__get_model_status", {"model": f"conc-{it}"})
                aid = req["approval_request"]["approval_id"]
                tok = req["approval_request"]["approval_token"]
                barrier = threading.Barrier(threads_per_iter)

                def _replay(idx: int):
                    barrier.wait()
                    return gw.execute_tool(
                        "mcp__mcp-local-studio__get_model_status",
                        {"model": f"conc-{it}"},
                        request_id=f"replay-{it}-{idx}",
                        approval_id=aid,
                        approval_token=tok,
                    )

                with concurrent.futures.ThreadPoolExecutor(max_workers=threads_per_iter) as pool:
                    outs = list(pool.map(_replay, range(threads_per_iter)))
                ok_count = sum(1 for o in outs if o["ok"])
                rej_count = sum(1 for o in outs if not o["ok"] and o["code"] == "APPROVAL_REPLAY_OR_INVALID")
                after = len(_read_dispatch_log(dispatch_log_a))
                assert ok_count == 1, f"Iter {it}: expected 1 ok, got {ok_count}"
                assert rej_count == threads_per_iter - 1, f"Iter {it}: expected {threads_per_iter-1} replay rejections, got {rej_count}"
                assert after == before + 1, f"Iter {it}: expected 1 server dispatch, got {after - before}"
            metrics["concurrent_replay_iterations"] = iterations
            metrics["concurrent_replay_threads"] = threads_per_iter

        check("qa_g2_001_concurrent_replay_8x10_exactly_one_execution", t_g2_001_concurrent_replay_exactly_one_wins)

        def t_g2_001_no_approval_mcp_and_native_legacy_compat():
            # No-approval MCP tool ('allow' policy) still works without tokens
            before = len(_read_dispatch_log(dispatch_log_a))
            r_allow = gw.execute_tool("mcp__mcp-local-studio__ping", {"msg": "ok"})
            assert r_allow["ok"] and len(_read_dispatch_log(dispatch_log_a)) == before + 1

            # Native legacy caller with approved_once=True still works for native tools
            gw_custom = ToolGateway(db_path=db_path, allow_custom_handlers=True, custom_handlers={"web_search": lambda a: {"ok": True, "results": []}})
            r_nat_deny = gw_custom.execute_tool("web_search", {"query": "test"}, approved_once=False)
            assert not r_nat_deny["ok"] and r_nat_deny["code"] == "APPROVAL_REQUIRED"
            r_nat_ok = gw_custom.execute_tool("web_search", {"query": "test"}, approved_once=True)
            assert r_nat_ok["ok"], f"Native legacy approved_once=True regressed: {r_nat_ok}"

        check("qa_g2_001_no_approval_mcp_and_native_legacy_preserved", t_g2_001_no_approval_mcp_and_native_legacy_compat)

        # =====================================================================
        # PART 2: QA-G2-002 — ATOMIC NATIVE RATE-LIMIT RESERVATION
        # =====================================================================
        def t_g2_002_exact_4_concurrent_limit_2_x100_iterations():
            iterations = 100
            total_accepted = 0
            total_rejected = 0
            total_handler_calls = 0

            for it in range(iterations):
                iter_db = tmp_path / f"rl_iter_{it:03d}.db"
                ireg = PluginRegistry(db_path=iter_db)
                assert ireg.install_plugin("studio-filesystem", approved_roots=[str(ws_dir)])["ok"]
                ireg.set_enabled("studio-filesystem", True)
                ireg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
                ihub = MCPHub(db_path=iter_db)
                ihub.set_policy("studio-filesystem", "tool", "fs_list_dir", "allow", max_calls_per_min=2)

                call_counter = {"n": 0}
                cnt_lock = threading.Lock()

                def _slow_list(args: dict) -> dict:
                    with cnt_lock:
                        call_counter["n"] += 1
                    time.sleep(0.015)
                    return {"ok": True, "entries": ["alpha.txt"]}

                igw = ToolGateway(db_path=iter_db, allow_custom_handlers=True, custom_handlers={"fs_list_dir": _slow_list})
                barrier = threading.Barrier(4)

                def _worker(idx: int):
                    barrier.wait()
                    return igw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id=f"r-{it}-{idx}")

                with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                    outs = list(pool.map(_worker, range(4)))

                ok_n = sum(1 for o in outs if o["ok"])
                rl_n = sum(1 for o in outs if not o["ok"] and o["code"] == "RATE_LIMIT_EXCEEDED")
                assert ok_n == 2 and rl_n == 2, f"Iter {it}: expected 2 ok + 2 rate_limited, got {ok_n} ok, {rl_n} rl ({outs})"
                assert call_counter["n"] == 2, f"Iter {it}: expected 2 handler calls, got {call_counter['n']}"

                with core_schema.get_conn(iter_db) as c:
                    statuses = [r["status"] for r in c.execute("SELECT status FROM agent_tool_executions WHERE tool_name='fs_list_dir'").fetchall()]
                assert statuses.count("ok") == 2 and statuses.count("rate_limited") == 2 and statuses.count("executing") == 0, f"Iter {it}: bad audit statuses {statuses}"

                total_accepted += ok_n
                total_rejected += rl_n
                total_handler_calls += call_counter["n"]

            metrics["rl_4x_limit2_iterations"] = iterations
            metrics["rl_4x_limit2_total_accepted"] = total_accepted
            metrics["rl_4x_limit2_total_rejected"] = total_rejected
            metrics["rl_4x_limit2_total_handler_calls"] = total_handler_calls

        check("qa_g2_002_4_concurrent_limit_2_100_iterations_zero_races", t_g2_002_exact_4_concurrent_limit_2_x100_iterations)

        def t_g2_002_concurrency_matrix_2_10_cross_instance_and_scope():
            # 2 concurrent at limit 2, 10 concurrent at limit 2, cross-instance, different tools
            cdb = tmp_path / "rl_matrix.db"
            creg = PluginRegistry(db_path=cdb)
            assert creg.install_plugin("studio-filesystem", approved_roots=[str(ws_dir)])["ok"]
            creg.set_enabled("studio-filesystem", True)
            creg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
            chub = MCPHub(db_path=cdb)
            chub.set_policy("studio-filesystem", "tool", "fs_list_dir", "allow", max_calls_per_min=2)
            chub.set_policy("studio-filesystem", "tool", "fs_read_file", "allow", max_calls_per_min=2)

            # 10 concurrent on fs_list_dir with limit 2
            cnt = {"n": 0}
            lk = threading.Lock()
            def _h(a):
                with lk:
                    cnt["n"] += 1
                time.sleep(0.01)
                return {"ok": True, "entries": []}

            gw1 = ToolGateway(db_path=cdb, allow_custom_handlers=True, custom_handlers={"fs_list_dir": _h, "fs_read_file": _h})
            gw2 = ToolGateway(db_path=cdb, allow_custom_handlers=True, custom_handlers={"fs_list_dir": _h, "fs_read_file": _h})
            b10 = threading.Barrier(10)
            def _w10(i: int):
                b10.wait()
                # Alternate across two separate ToolGateway instances to test SQLite BEGIN IMMEDIATE isolation
                target_gw = gw1 if (i % 2 == 0) else gw2
                return target_gw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id=f"m10-{i}")

            with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
                outs10 = list(pool.map(_w10, range(10)))
            assert sum(1 for o in outs10 if o["ok"]) == 2
            assert sum(1 for o in outs10 if not o["ok"] and o["code"] == "RATE_LIMIT_EXCEEDED") == 8
            assert cnt["n"] == 2

            # Different tool (fs_read_file) on same server still has its own 2-call quota!
            b2 = threading.Barrier(2)
            def _w2(i: int):
                b2.wait()
                return gw1.execute_tool("fs_read_file", {"path": str(ws_dir / "alpha.txt")}, request_id=f"rf-{i}")
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                outs2 = list(pool.map(_w2, range(2)))
            assert sum(1 for o in outs2 if o["ok"]) == 2
            r3_rf = gw1.execute_tool("fs_read_file", {"path": str(ws_dir / "alpha.txt")}, request_id="rf-3")
            assert not r3_rf["ok"] and r3_rf["code"] == "RATE_LIMIT_EXCEEDED"

            # Window expiry: backdate fs_list_dir rows > 65s ago -> new calls succeed
            with core_schema.get_conn(cdb) as c:
                c.execute("UPDATE agent_tool_executions SET created_at='2020-01-01T00:00:00+00:00' WHERE tool_name='fs_list_dir'")
                c.commit()
            r_after_exp = gw1.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="after-exp")
            assert r_after_exp["ok"], f"Call after window expiry should succeed: {r_after_exp}"

        check("qa_g2_002_10_concurrent_cross_instance_scope_and_expiry", t_g2_002_concurrency_matrix_2_10_cross_instance_and_scope)

        def t_g2_002_failure_timeout_cancel_and_audit_fail_closed():
            fdb = tmp_path / "rl_lifecycle.db"
            freg = PluginRegistry(db_path=fdb)
            assert freg.install_plugin("studio-filesystem", approved_roots=[str(ws_dir)])["ok"]
            freg.set_enabled("studio-filesystem", True)
            freg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
            fhub = MCPHub(db_path=fdb)
            fhub.set_policy("studio-filesystem", "tool", "fs_list_dir", "allow", max_calls_per_min=3)

            # 1. Pre-execution cancel does NOT consume rate limit and never runs handler
            called = {"n": 0}
            def _exc_handler(a):
                called["n"] += 1
                raise RuntimeError("boom")

            fgw = ToolGateway(db_path=fdb, allow_custom_handlers=True, custom_handlers={"fs_list_dir": _exc_handler})
            ev_pre = threading.Event()
            ev_pre.set()
            r_pre_can = fgw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="lc-pre-can", cancel_event=ev_pre)
            assert not r_pre_can["ok"] and r_pre_can["code"] == "CANCELLED" and called["n"] == 0

            # 2. Handler exception consumes slot (slot 1/3) and finalizes to 'error'
            r_err = fgw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="lc-err")
            assert not r_err["ok"] and r_err["code"] == "EXECUTION_EXCEPTION" and called["n"] == 1

            # 3. Handler timeout consumes slot (slot 2/3) and finalizes to 'timeout'
            fgw.custom_handlers["fs_list_dir"] = lambda a: (time.sleep(0.35), {"ok": True})[1]
            r_to = fgw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="lc-to", timeout_s=0.05)
            assert not r_to["ok"] and r_to["code"] == "TIMEOUT"

            # 4. In-flight cancel consumes slot (slot 3/3) and finalizes to 'cancelled' (CANCELLED_IN_FLIGHT)
            ev_mid = threading.Event()
            def _cancel_mid(a):
                ev_mid.set()
                return {"ok": True}
            fgw.custom_handlers["fs_list_dir"] = _cancel_mid
            r_mid = fgw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="lc-mid", cancel_event=ev_mid)
            assert not r_mid["ok"] and r_mid["code"] == "CANCELLED_IN_FLIGHT"

            # 5. Now all 3 slots are consumed (error + timeout + cancelled_in_flight) -> 4th call must be RATE_LIMIT_EXCEEDED
            r_4th = fgw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="lc-4th")
            assert not r_4th["ok"] and r_4th["code"] == "RATE_LIMIT_EXCEEDED", f"Expected RATE_LIMIT_EXCEEDED after error+timeout+in_flight_cancel, got {r_4th}"

            # 6. Reservation failure fails closed with ZERO handler execution
            ran = {"n": 0}
            bad_gw = ToolGateway(db_path=fdb, allow_custom_handlers=True, custom_handlers={"fs_list_dir": lambda a: (ran.__setitem__("n", ran["n"] + 1), {"ok": True})[1]})
            bad_gw._reserve_native_execution = lambda **kw: {"ok": False, "code": "AUDIT_WRITE_FAILURE", "error": "simulated_readonly_db", "audit_recorded": False, "audit_error": "simulated_readonly_db"}  # type: ignore[assignment]
            r_resv_fail = bad_gw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="lc-resv-fail")
            assert not r_resv_fail["ok"] and r_resv_fail["code"] == "AUDIT_WRITE_FAILURE" and ran["n"] == 0, f"Handler ran despite reservation failure: {r_resv_fail}, ran={ran}"

            # Verify no stuck 'executing' rows remain
            with core_schema.get_conn(fdb) as c:
                stuck = c.execute("SELECT COUNT(*) FROM agent_tool_executions WHERE status='executing'").fetchone()[0]
            assert stuck == 0, f"Found {stuck} stuck executing rows"

        check("qa_g2_002_failure_timeout_cancel_and_audit_reservation_fail_closed", t_g2_002_failure_timeout_cancel_and_audit_fail_closed)

        # =====================================================================
        # PART 3: QA-G2-003 — VERSION METADATA SOURCE OF TRUTH
        # =====================================================================
        def t_g2_003_version_source_of_truth_and_preservation():
            plist_path = STUDIO_ROOT / "native" / "AIStudio" / "Packaging" / "Info.plist"
            plist = plistlib.loads(plist_path.read_bytes())
            assert plist["CFBundleShortVersionString"] == "1.7.0", f"Expected 1.7.0, got {plist['CFBundleShortVersionString']}"
            assert int(plist["CFBundleVersion"]) >= 2, f"Expected monotonic CFBundleVersion >= 2, got {plist['CFBundleVersion']}"

            build_sh = (STUDIO_ROOT / "native" / "AIStudio" / "Packaging" / "build_app.sh").read_text(encoding="utf-8")
            assert "CFBundleShortVersionString" in build_sh and "Packaging/Info.plist" in build_sh

            for rel in (
                "native/AIStudio/Sources/AIStudio/DesignSystem/VisualsAndBots.swift",
                "native/AIStudio/Sources/AIStudio/App/ContentView.swift",
                "native/AIStudio/Sources/AIStudio/Core/ColabMCPClient.swift",
                "native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift",
                "integrations/observability/telemetry.py",
                "integrations/mcp/candidate/studio_mcp.py",
            ):
                txt = (STUDIO_ROOT / rel).read_text(encoding="utf-8")
                assert "1.5.35" not in txt and "1.5.20" not in txt, f"Stale version string found in {rel}"
                assert "1.7.0" in txt, f"Expected 1.7.0 in {rel}"

            # If historical Phase F.2 candidate binary is still present, verify it was not mutated;
            # otherwise verify the active 1.7.0 candidate bundle metadata & executable.
            if PHASE_F2_APP_BIN.is_file():
                assert _sha256(PHASE_F2_APP_BIN) == PHASE_F2_EXPECTED_SHA256, "Phase F.2 candidate binary was mutated!"
            else:
                active_app = STUDIO_ROOT / "native" / "AIStudio" / "build" / "AI Studio.app"
                if not active_app.exists():
                    active_app = STUDIO_ROOT / "native" / "AIStudio" / "build" / "AI Studio 1.7.0.app"
                active_bin = active_app / "Contents" / "MacOS" / "AIStudio"
                active_plist = active_app / "Contents" / "Info.plist"
                assert active_bin.is_file() and active_plist.is_file(), f"Active candidate binary/plist missing at {active_app}"
                ap = plistlib.loads(active_plist.read_bytes())
                assert ap["CFBundleShortVersionString"] == "1.7.0", f"Bundle version mismatch: {ap['CFBundleShortVersionString']}"
                assert int(ap["CFBundleVersion"]) >= 2, f"Bundle build number mismatch: {ap['CFBundleVersion']}"

        check("qa_g2_003_version_source_of_truth_and_phase_f2_preservation", t_g2_003_version_source_of_truth_and_preservation)

        # =====================================================================
        # PART 4: G2-SEC-001 & G2-MCP-001/CAT-001 — CUSTOM HANDLER GUARD & CATALOGUE
        # =====================================================================
        def t_g2_sec_001_custom_handler_guard_and_catalogue_counts():
            # 1. Production default rejects custom_handlers without explicit allow_custom_handlers=True
            rejected = False
            try:
                ToolGateway(db_path=db_path, custom_handlers={"fs_list_dir": lambda a: {"ok": True}})
            except ValueError:
                rejected = True
            assert rejected, "ToolGateway allowed custom_handlers without allow_custom_handlers=True"

            # 2. Custom handler returning {} (missing 'ok') fails closed on both native and MCP paths
            sec_gw = ToolGateway(
                db_path=db_path,
                allow_custom_handlers=True,
                custom_handlers={
                    "fs_list_dir": lambda a: {},
                    "mcp__mcp-local-studio__ping": lambda a: {},
                },
            )
            r_nat = sec_gw.execute_tool("fs_list_dir", {"path": str(ws_dir)}, request_id="sec001-nat")
            assert not r_nat["ok"] and r_nat["code"] == "INVALID_HANDLER_RESPONSE", f"Native missing ok did not fail closed: {r_nat}"
            r_mcp = sec_gw.execute_tool("mcp__mcp-local-studio__ping", {"msg": "x"}, request_id="sec001-mcp")
            assert not r_mcp["ok"] and r_mcp["code"] == "INVALID_HANDLER_RESPONSE", f"MCP missing ok did not fail closed: {r_mcp}"

            # 3. Catalogue metadata distinguishes 36 defined vs 17 exposed tools (G2-MCP-001 / G2-CAT-001)
            cat = json.loads((STUDIO_ROOT / "integrations" / "plugins" / "catalogue.json").read_text(encoding="utf-8"))
            las = next(p for p in cat["plugins"] if p["id"] == "local-ai-studio")
            assert las["defined_tools_count"] == 36 and las["default_exposed_tools_count"] == 17 and las["scope_filtered"] is True

        check("g2_sec_001_custom_handler_fail_closed_and_catalogue_counts", t_g2_sec_001_custom_handler_guard_and_catalogue_counts)

        def t_parallel_and_duckduckgo_web_search_mcp_support():
            cat = json.loads((STUDIO_ROOT / "integrations" / "plugins" / "catalogue.json").read_text(encoding="utf-8"))
            by_id = {p["id"]: p for p in cat["plugins"]}
            assert "parallel-search" in by_id and by_id["parallel-search"]["endpoint_url"] == "https://search.parallel.ai/mcp"
            assert by_id["parallel-search"]["transport"] == "streamable_http"
            assert "duckduckgo-mcp" in by_id and by_id["duckduckgo-mcp"]["command"] == ["uvx", "duckduckgo-mcp-server"]
            assert "brave-search-official" not in by_id

            # Installing parallel-search syncs Streamable HTTP server into MCPHub
            inst_p = reg.install_plugin("parallel-search", enable=True, sync_mcp=True)
            assert inst_p["ok"] and inst_p["mcp_sync"]["transport"] == "streamable_http"
            srv_p = hub.get_server("parallel-search")
            assert srv_p["transport"] == "streamable_http" and srv_p["endpoint_url"] == "https://search.parallel.ai/mcp"

            # Native app config registers both parallel-search (remote) and duckduckgo-mcp (stdio)
            stdio_cfg = json.loads((STUDIO_ROOT / "candidate" / "config" / "mcp_servers.json").read_text(encoding="utf-8"))
            remote_cfg = json.loads((STUDIO_ROOT / "candidate" / "config" / "mcp_remote_servers.json").read_text(encoding="utf-8"))
            assert any(s["name"] == "duckduckgo-mcp" and s["args"] == ["duckduckgo-mcp-server"] for s in stdio_cfg)
            assert any(s["name"] == "parallel-search" and s["endpointURL"] == "https://search.parallel.ai/mcp" for s in remote_cfg)

        check("parallel_and_duckduckgo_web_search_mcp_support", t_parallel_and_duckduckgo_web_search_mcp_support)

    print(f"\nPhase G.3 Suite Summary: {passed} passed, {failed} failed (total {passed + failed})")
    print(f"METRICS: {json.dumps(metrics)}")
    return {"passed": passed, "failed": failed, "results": results, "metrics": metrics}


if __name__ == "__main__":
    summary = run_all_tests()
    sys.exit(0 if summary["failed"] == 0 else 1)
