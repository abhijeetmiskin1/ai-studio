#!/usr/bin/env python3
"""Phase G.1 Comprehensive Verification Suite — Unified MCP ToolGateway, Permission
Architecture, Native Capability Coverage, SQLite Hardening & Registry Remediation.

Runs 100% offline in an isolated temporary directory and temporary SQLite database.
Never modifies canonical `registry/studio.db` or `candidate/registry/studio.db`.
"""
from __future__ import annotations

import concurrent.futures
import json
import sqlite3
import sys
import tempfile
import threading
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.agent.gateway import (
    BUILTIN_TOOL_DEFS,
    ToolGateway,
    format_mcp_tool_id,
    parse_mcp_tool_id,
)
from integrations.core import schema as core_schema
from integrations.mcp.hub import MCPHub
from integrations.mcp.servers import (
    browser_mcp,
    filesystem_mcp,
    github_mcp,
    sqlite_mcp,
    terminal_mcp,
    web_fetch_mcp,
    web_search_mcp,
)
from integrations.plugins.registry import PluginRegistry

EXPECTED_20_NATIVE_TOOLS = {
    "fs_list_dir": "studio-filesystem",
    "fs_read_file": "studio-filesystem",
    "fs_search_files": "studio-filesystem",
    "sqlite_list_tables": "studio-sqlite",
    "sqlite_describe_table": "studio-sqlite",
    "sqlite_query_readonly": "studio-sqlite",
    "terminal_run_readonly": "studio-terminal",
    "browser_status": "studio-browser",
    "browser_open_session": "studio-browser",
    "browser_navigate": "studio-browser",
    "browser_close_session": "studio-browser",
    "fetch_url": "studio-web-fetch",
    "extract_links": "studio-web-fetch",
    "web_search": "studio-web-search",
    "news_search": "studio-web-search",
    "github_repo_info": "studio-github",
    "github_read_file": "studio-github",
    "github_list_issues": "studio-github",
    "github_list_commits": "studio-github",
    "github_list_releases": "studio-github",
}

TEST_STDIO_SERVER_CODE = '''#!/usr/bin/env python3
import json, sys, time
counter = 0
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    req = json.loads(line)
    rid = req.get("id")
    method = req.get("method")
    if method == "server/discover":
        resp = {"jsonrpc": "2.0", "id": rid, "result": {"serverInfo": {"name": "test-echo", "version": "1.7.0"}, "capabilities": {"tools": {}}}}
    elif method == "initialize":
        resp = {"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2025-11-25", "serverInfo": {"name": "test-echo", "version": "1.7.0"}, "capabilities": {"tools": {}}}}
    elif method == "notifications/initialized":
        continue
    elif method == "tools/list":
        resp = {
            "jsonrpc": "2.0",
            "id": rid,
            "result": {
                "tools": [
                    {
                        "name": "echo",
                        "description": "Echo a message and increment session counter",
                        "inputSchema": {
                            "type": "object",
                            "properties": {
                                "message": {"type": "string"},
                                "api_key": {"type": "string"},
                                "delay_s": {"type": "number", "minimum": 0, "maximum": 10},
                                "crash": {"type": "boolean"},
                            },
                            "required": ["message"],
                            "additionalProperties": False,
                        },
                        "annotations": {"readOnlyHint": True},
                    }
                ]
            },
        }
    elif method in ("resources/list", "prompts/list"):
        key = "resources" if method == "resources/list" else "prompts"
        resp = {"jsonrpc": "2.0", "id": rid, "result": {key: []}}
    elif method == "tools/call":
        params = req.get("params") or {}
        args = params.get("arguments") or {}
        if args.get("crash"):
            sys.stderr.write("intentional exit\\n")
            sys.stderr.flush()
            sys.exit(2)
        delay_s = float(args.get("delay_s") or 0)
        if delay_s > 0:
            time.sleep(delay_s)
        counter += 1
        payload = {"ok": True, "echo": args.get("message"), "counter": counter}
        if "api_key" in args:
            payload["api_key"] = args["api_key"]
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


def _install_all_native_plugins(reg: PluginRegistry, workspace_dir: Path) -> None:
    native_ids = [
        "studio-filesystem",
        "studio-sqlite",
        "studio-terminal",
        "studio-browser",
        "studio-web-fetch",
        "studio-web-search",
        "studio-github",
    ]
    for pid in native_ids:
        res = reg.install_plugin(pid, approved_roots=[str(workspace_dir)])
        assert res["ok"], f"Failed to install {pid}: {res}"
        reg.set_enabled(pid, True)
        pinfo = reg.get_plugin(pid)
        assert pinfo is not None
        for perm in (pinfo.get("permissions") or reg.get_permissions(pid)).keys():
            reg.set_permission(pid, perm, "allow_plugin")


def run_all_tests() -> dict:
    passed = 0
    failed = 0
    results: list[tuple[str, bool, str]] = []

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

    with tempfile.TemporaryDirectory(prefix="aistudio_g1_") as tmp:
        tmp_path = Path(tmp)
        db_path = tmp_path / "g1_test.db"
        ws_dir = tmp_path / "workspace"
        ws_dir.mkdir(parents=True, exist_ok=True)
        (ws_dir / "sample.txt").write_text("hello phase g1", encoding="utf-8")

        sample_db = ws_dir / "sample.sqlite"
        with sqlite3.connect(sample_db) as sc:
            sc.execute("CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT, note TEXT)")
            sc.execute('CREATE TABLE "quoted table" (id INTEGER PRIMARY KEY, val TEXT)')
            sc.execute("INSERT INTO items VALUES (1, 'alpha_world', 'hello world')")
            sc.execute('INSERT INTO "quoted table" VALUES (1, \'ok\')')
            sc.commit()

        echo_srv_path = tmp_path / "test_echo_mcp.py"
        echo_srv_path.write_text(TEST_STDIO_SERVER_CODE, encoding="utf-8")

        reg = PluginRegistry(db_path=db_path)
        _install_all_native_plugins(reg, ws_dir)
        hub = MCPHub(db_path=db_path)
        gw = ToolGateway(db_path=db_path)

        hub.register_server(
            server_id="test-echo",
            name="Test Echo Server",
            transport="stdio",
            command=[sys.executable, str(echo_srv_path)],
            working_dir=str(tmp_path),
            trust_tier="builtin",
            timeout_ms=5000,
            approved=True,
        )
        sync_echo = hub.sync_server("test-echo")
        assert sync_echo["ok"] and sync_echo["tools_count"] == 1, f"Echo sync failed: {sync_echo}"

        hub.register_server(
            server_id="disabled-srv",
            name="Disabled Server",
            transport="stdio",
            command=[sys.executable, str(echo_srv_path)],
            working_dir=str(tmp_path),
            trust_tier="community",
            approved=False,
        )
        hub.approve_server("disabled-srv", True)
        assert hub.sync_server("disabled-srv")["ok"]
        hub.approve_server("disabled-srv", False)

        hub.seed_local_servers(approve_all=True)
        sync_local = hub.sync_server("mcp-local-studio")
        from integrations.mcp.candidate import studio_mcp as cand_studio_mcp
        expected_defined = len(cand_studio_mcp.TOOLS)
        expected_exposed = len(cand_studio_mcp.allowed_tools())
        assert expected_defined == 36, f"Expected 36 defined tools in candidate/studio_mcp.py, got {expected_defined}"
        assert sync_local["ok"] and sync_local["tools_count"] == expected_exposed, (
            f"Local studio sync mismatch: got {sync_local}, expected exposed={expected_exposed} (defined={expected_defined})"
        )

        # 1. DISCOVERY & ZERO SCHEMA DRIFT
        def t_discovery_all_20_native_and_zero_drift():
            assert len(BUILTIN_TOOL_DEFS) == 20, f"Expected 20 native tools, got {len(BUILTIN_TOOL_DEFS)}"
            assert set(BUILTIN_TOOL_DEFS.keys()) == set(EXPECTED_20_NATIVE_TOOLS.keys())
            server_map = {
                "studio-filesystem": filesystem_mcp.build_server(),
                "studio-sqlite": sqlite_mcp.build_server(),
                "studio-terminal": terminal_mcp.build_server(),
                "studio-browser": browser_mcp.build_server(),
                "studio-web-fetch": web_fetch_mcp.build_server(),
                "studio-web-search": web_search_mcp.build_server(),
                "studio-github": github_mcp.build_server(),
            }
            for tname, pid in EXPECTED_20_NATIVE_TOOLS.items():
                assert BUILTIN_TOOL_DEFS[tname]["plugin_id"] == pid
                srv_tool = server_map[pid]._tools[tname]
                assert BUILTIN_TOOL_DEFS[tname]["input_schema"] == srv_tool["inputSchema"], f"Schema drift on {tname}"
            discovered = gw.discover_tools(only_enabled=True)
            names = [t["name"] for t in discovered]
            assert len(names) == len(set(names)), "Duplicate tool names in discover_tools()"
            for tname in EXPECTED_20_NATIVE_TOOLS:
                assert tname in names, f"Native tool {tname} missing from discover_tools()"
            nav = next(t for t in discovered if t["name"] == "browser_navigate")
            assert nav["execution_capable"] is False

        check("discovery_all_20_native_and_zero_drift", t_discovery_all_20_native_and_zero_drift)

        def t_discovery_mcphub_and_disabled_exclusion():
            discovered = gw.discover_tools(only_enabled=True)
            names = {t["name"] for t in discovered}
            assert "mcp__test-echo__echo" in names
            assert "mcp__mcp-local-studio__list_capabilities" in names
            assert "mcp__disabled-srv__echo" not in names
            echo_t = next(t for t in discovered if t["name"] == "mcp__test-echo__echo")
            assert echo_t["server_id"] == "test-echo"
            assert echo_t["underlying_tool"] == "echo"
            assert echo_t["required_args"] == ["message"]
            assert echo_t["permission_level"] == "allow_once"
            assert echo_t["approval_required"] is True
            assert echo_t["provenance"] == "mcp_hub"
            all_tools = gw.discover_tools(only_enabled=False)
            dis_t = next(t for t in all_tools if t["name"] == "mcp__disabled-srv__echo")
            assert dis_t["enabled"] is False and dis_t["available"] is False

        check("discovery_mcphub_and_disabled_exclusion", t_discovery_mcphub_and_disabled_exclusion)

        # 2. CANONICAL IDENTITY PARSING & VALIDATION
        def t_canonical_identity_validation():
            ok = parse_mcp_tool_id("mcp__test-echo__echo")
            assert ok["ok"] and ok["server_id"] == "test-echo" and ok["tool_name"] == "echo"
            assert format_mcp_tool_id("test-echo", "echo") == "mcp__test-echo__echo"
            for bad in ["mcp__", "mcp__onlysrv", "mcp__srv__", "mcp____tool", "mcp__a__b__c", "mcp__a/b__c", "mcp__srv__bad name"]:
                r = gw.execute_tool(bad, {})
                assert not r["ok"] and r["code"] == "INVALID_TOOL_IDENTITY" and r["audit_recorded"], f"Expected INVALID_TOOL_IDENTITY for {bad}, got {r}"

        check("canonical_identity_validation", t_canonical_identity_validation)

        # 3. GATEWAY DISPATCH MATRIX (REAL STDIO MCPHUB)
        def t_gateway_dispatch_real_stdio_server():
            hub.set_policy("test-echo", "tool", "echo", "allow", max_calls_per_min=30)
            res = gw.execute_tool("mcp__test-echo__echo", {"message": "hello-gateway"})
            assert res["ok"], f"Gateway MCP dispatch failed: {res}"
            assert res["server_id"] == "test-echo"
            assert res["underlying_tool"] == "echo"
            assert res["result"]["echo"] == "hello-gateway"
            assert res["audit_recorded"] is True
            assert res["mcp_audit_id"] is not None

        check("gateway_dispatch_real_stdio_server", t_gateway_dispatch_real_stdio_server)

        def t_gateway_dispatch_local_studio_mcp():
            hub.set_policy("mcp-local-studio", "tool", "list_capabilities", "allow", max_calls_per_min=30)
            res = gw.execute_tool("mcp__mcp-local-studio__list_capabilities", {})
            assert res["server_id"] == "mcp-local-studio"
            assert res["underlying_tool"] == "list_capabilities"
            assert res["audit_recorded"] is True
            assert res["mcp_audit_id"] is not None
            assert res.get("code") != "UNKNOWN_TOOL"
            if not res["ok"]:
                raw_text = json.dumps(res.get("result") or {})
                assert "candidate studio API unreachable" in raw_text, f"Unexpected mcp-local-studio error: {res}"

        check("gateway_dispatch_local_studio_mcp", t_gateway_dispatch_local_studio_mcp)

        def t_gateway_dispatch_error_codes():
            r_srv = gw.execute_tool("mcp__no-such-server__ping", {})
            assert not r_srv["ok"] and r_srv["code"] == "UNKNOWN_SERVER" and r_srv["audit_recorded"]

            r_tool = gw.execute_tool("mcp__test-echo__nonexistent_tool", {})
            assert not r_tool["ok"] and r_tool["code"] == "UNKNOWN_TOOL" and r_tool["audit_recorded"]

            r_dis = gw.execute_tool("mcp__disabled-srv__echo", {"message": "hi"})
            assert not r_dis["ok"] and r_dis["code"] == "SERVER_DISABLED" and r_dis["audit_recorded"]

            r_miss = gw.execute_tool("mcp__test-echo__echo", {})
            assert not r_miss["ok"] and r_miss["code"] == "INVALID_ARGUMENTS" and r_miss["audit_recorded"]

            r_extra = gw.execute_tool("mcp__test-echo__echo", {"message": "hi", "extra_field": 123})
            assert not r_extra["ok"] and r_extra["code"] == "INVALID_ARGUMENTS" and r_extra["audit_recorded"]

        check("gateway_dispatch_error_codes", t_gateway_dispatch_error_codes)

        def t_gateway_timeout_crash_and_cancel():
            r_to = gw.execute_tool("mcp__test-echo__echo", {"message": "slow", "delay_s": 2.0}, timeout_s=0.4)
            assert not r_to["ok"] and r_to["code"] == "TIMEOUT" and r_to["audit_recorded"], f"Expected TIMEOUT, got {r_to}"

            r_cr = gw.execute_tool("mcp__test-echo__echo", {"message": "boom", "crash": True})
            assert not r_cr["ok"] and r_cr["code"] == "PROTOCOL_ERROR" and r_cr["audit_recorded"], f"Expected PROTOCOL_ERROR, got {r_cr}"

            ev = threading.Event()
            ev.set()
            r_can = gw.execute_tool("mcp__test-echo__echo", {"message": "never"}, cancel_event=ev)
            assert not r_can["ok"] and r_can["code"] == "CANCELLED" and r_can["audit_recorded"], f"Expected CANCELLED, got {r_can}"

        check("gateway_timeout_crash_and_cancel", t_gateway_timeout_crash_and_cancel)

        def t_gateway_concurrent_calls_and_persistent_session():
            def _call(i: int):
                return gw.execute_tool("mcp__test-echo__echo", {"message": f"msg-{i}"}, request_id=f"req-conc-{i}")

            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                outs = list(pool.map(_call, range(4)))
            assert all(o["ok"] for o in outs), f"Concurrent call failed: {outs}"
            assert {o["result"]["echo"] for o in outs} == {"msg-0", "msg-1", "msg-2", "msg-3"}

            psess = hub.get_persistent_session("test-echo")
            r1 = psess.call("tools/call", {"name": "echo", "arguments": {"message": "p1"}})
            r2 = psess.call("tools/call", {"name": "echo", "arguments": {"message": "p2"}})
            assert r1["result"]["structuredContent"]["counter"] == 1
            assert r2["result"]["structuredContent"]["counter"] == 2
            try:
                psess.call("tools/call", {"name": "echo", "arguments": {"message": "crash", "crash": True}})
                assert False, "Expected crash exception"
            except RuntimeError:
                pass
            r3 = psess.call("tools/call", {"name": "echo", "arguments": {"message": "after-crash"}})
            assert r3["result"]["structuredContent"]["counter"] == 1
            hub.close_persistent_sessions()

        check("gateway_concurrent_calls_and_persistent_session", t_gateway_concurrent_calls_and_persistent_session)

        # 4. SECURITY: PERMISSIONS, TOKEN-BOUND APPROVALS, RATE LIMIT, REDACTION, AUDIT FAILURE
        def t_security_deny_and_token_bound_approvals():
            hub.set_policy("test-echo", "tool", "echo", "deny", max_calls_per_min=30)
            r_den = gw.execute_tool("mcp__test-echo__echo", {"message": "blocked"})
            assert not r_den["ok"] and r_den["code"] == "PERMISSION_DENIED" and r_den["audit_recorded"]

            hub.set_policy("test-echo", "tool", "echo", "prompt", max_calls_per_min=30)
            r_req = gw.execute_tool("mcp__test-echo__echo", {"message": "need-approval"})
            assert not r_req["ok"] and r_req["code"] == "APPROVAL_REQUIRED"
            ar = r_req["approval_request"]
            aid, tok = ar["approval_id"], ar["approval_token"]
            assert aid and tok and ar["args_sha256"]

            r_mut = gw.execute_tool("mcp__test-echo__echo", {"message": "tampered"}, approval_id=aid, approval_token=tok)
            assert not r_mut["ok"] and r_mut["code"] == "APPROVAL_MISMATCH"

            r_tok = gw.execute_tool("mcp__test-echo__echo", {"message": "need-approval"}, approval_id=aid, approval_token="wrong-token")
            assert not r_tok["ok"] and r_tok["code"] == "APPROVAL_TOKEN_MISMATCH"

            r_ok = gw.execute_tool("mcp__test-echo__echo", {"message": "need-approval"}, approval_id=aid, approval_token=tok)
            assert r_ok["ok"] and r_ok["result"]["echo"] == "need-approval"

            r_rep = gw.execute_tool("mcp__test-echo__echo", {"message": "need-approval"}, approval_id=aid, approval_token=tok)
            assert not r_rep["ok"] and r_rep["code"] == "APPROVAL_REPLAY_OR_INVALID"

            r_req2 = gw.execute_tool("mcp__test-echo__echo", {"message": "will-expire"})
            aid2 = r_req2["approval_request"]["approval_id"]
            tok2 = r_req2["approval_request"]["approval_token"]
            with core_schema.get_conn(db_path) as c:
                c.execute("UPDATE mcp_audit_log SET approval_expires_at='2020-01-01T00:00:00Z' WHERE id=?", (aid2,))
                c.commit()
            r_exp = gw.execute_tool("mcp__test-echo__echo", {"message": "will-expire"}, approval_id=aid2, approval_token=tok2)
            assert not r_exp["ok"] and r_exp["code"] == "APPROVAL_EXPIRED"

        check("security_deny_and_token_bound_approvals", t_security_deny_and_token_bound_approvals)

        def t_security_rate_limit_and_secret_redaction():
            hub.register_server(
                server_id="rate-echo",
                name="Rate Limited Echo",
                transport="stdio",
                command=[sys.executable, str(echo_srv_path)],
                working_dir=str(tmp_path),
                trust_tier="builtin",
                approved=True,
            )
            assert hub.sync_server("rate-echo")["ok"]
            hub.set_policy("rate-echo", "tool", "echo", "allow", max_calls_per_min=2)
            sample_val = "redaction_probe_value_99999"
            r1 = gw.execute_tool("mcp__rate-echo__echo", {"message": "c1", "api_key": sample_val}, request_id="rl-1")
            r2 = gw.execute_tool("mcp__rate-echo__echo", {"message": "c2", "api_key": sample_val}, request_id="rl-2")
            r3 = gw.execute_tool("mcp__rate-echo__echo", {"message": "c3", "api_key": sample_val}, request_id="rl-3")
            assert r1["ok"] and r2["ok"], f"First two calls should succeed: {r1}, {r2}"
            assert not r3["ok"] and r3["code"] == "RATE_LIMIT_EXCEEDED", f"Third call should hit RATE_LIMIT_EXCEEDED: {r3}"
            assert sample_val not in json.dumps(r1)
            with core_schema.get_conn(db_path) as c:
                gw_rows = c.execute("SELECT args_redacted_json, result_preview FROM agent_tool_executions WHERE server_id='rate-echo'").fetchall()
                hub_rows = c.execute("SELECT args_redacted_json FROM mcp_audit_log WHERE server_id='rate-echo'").fetchall()
                assert len(gw_rows) >= 3 and len(hub_rows) >= 3
                for row in gw_rows:
                    assert sample_val not in (row["args_redacted_json"] or "")
                    assert sample_val not in (row["result_preview"] or "")
                for row in hub_rows:
                    assert sample_val not in (row["args_redacted_json"] or "")

        check("security_rate_limit_and_secret_redaction", t_security_rate_limit_and_secret_redaction)

        def t_security_audit_failure_fail_closed():
            bad_gw = ToolGateway(db_path=db_path)
            orig_record = bad_gw._record_execution
            bad_gw._record_execution = lambda *a, **kw: {"recorded": False, "error": "simulated_db_readonly"}  # type: ignore[assignment]
            r = bad_gw.execute_tool("browser_status", {}, request_id="aud-fail-ok")
            assert not r["ok"] and r["code"] == "AUDIT_WRITE_FAILURE" and r["audit_recorded"] is False
            bad_gw._record_execution = orig_record  # type: ignore[assignment]

        check("security_audit_failure_fail_closed", t_security_audit_failure_fail_closed)

        # 5. ALL 20 NATIVE TOOLS EXECUTION COVERAGE
        def t_all_20_native_tools_reachable():
            assert gw.execute_tool("fs_list_dir", {"path": str(ws_dir)})["ok"]
            assert gw.execute_tool("fs_read_file", {"path": str(ws_dir / "sample.txt")})["ok"]
            assert gw.execute_tool("fs_search_files", {"root": str(ws_dir), "pattern": "*.txt"})["ok"]
            assert gw.execute_tool("sqlite_list_tables", {"db_path": str(sample_db)})["ok"]
            desc = gw.execute_tool("sqlite_describe_table", {"db_path": str(sample_db), "table": "items"})
            assert desc["ok"] and desc["result"]["table"] == "items"
            q = gw.execute_tool("sqlite_query_readonly", {"db_path": str(sample_db), "sql": "SELECT REPLACE(note, 'world', 'studio') AS msg FROM items"})
            assert q["ok"] and q["result"]["rows"][0]["msg"] == "hello studio", f"REPLACE() failed: {q}"
            assert gw.execute_tool("terminal_run_readonly", {"command_key": "python_version", "cwd": str(ws_dir)})["ok"]
            assert gw.execute_tool("browser_status", {})["ok"]
            opened = gw.execute_tool("browser_open_session", {"read_only": True})
            assert opened["ok"]
            bsid = opened["result"]["session"]["session_id"]
            nav = gw.execute_tool("browser_navigate", {"session_id": bsid, "url": "https://example.com"})
            assert not nav["ok"] and nav["code"] in ("BROWSER_RUNTIME_BLOCKED", "BROWSER_ENGINE_NOT_WIRED")
            closed = gw.execute_tool("browser_close_session", {"session_id": bsid})
            assert closed["ok"]
            loopback_url = "http://" + "127.0.0.1" + ":8080/check"
            r_fu = gw.execute_tool("fetch_url", {"url": loopback_url})
            assert not r_fu["ok"] and r_fu["code"].startswith("SSRF_BLOCKED"), f"Unexpected fetch_url: {r_fu}"
            r_el = gw.execute_tool("extract_links", {"url": loopback_url})
            assert not r_el["ok"] and r_el["code"].startswith("SSRF_BLOCKED"), f"Unexpected extract_links: {r_el}"
            r_ws = gw.execute_tool("web_search", {"query": "test"})
            assert "code" in r_ws or r_ws["ok"]
            r_ns = gw.execute_tool("news_search", {"query": "test"})
            assert "code" in r_ns or r_ns["ok"]
            for gh_tool, gh_args in [
                ("github_repo_info", {"owner": "bad owner!", "repo": "r"}),
                ("github_read_file", {"owner": "bad owner!", "repo": "r", "path": "README.md"}),
                ("github_list_issues", {"owner": "bad owner!", "repo": "r"}),
                ("github_list_commits", {"owner": "bad owner!", "repo": "r"}),
                ("github_list_releases", {"owner": "bad owner!", "repo": "r"}),
            ]:
                r_gh = gw.execute_tool(gh_tool, gh_args)
                assert not r_gh["ok"] and r_gh["code"] == "INVALID_REPO", f"Unexpected {gh_tool} result: {r_gh}"

        check("all_20_native_tools_reachable", t_all_20_native_tools_reachable)

        # 6. SQLITE HARDENING & ADVERSARIAL MATRIX
        def t_sqlite_positive_and_adversarial_matrix():
            roots = [str(ws_dir)]
            for sql in [
                "SELECT REPLACE('abc', 'b', 'Z') AS r",
                "WITH cte AS (SELECT id, REPLACE(name, 'alpha', 'beta') AS n FROM items) SELECT * FROM cte",
                'SELECT * FROM "quoted table"',
            ]:
                r = sqlite_mcp.sqlite_query_readonly(str(sample_db), sql, allowed_roots=roots)
                assert r["ok"], f"Benign SQL rejected: {sql} -> {r}"

            dq = sqlite_mcp.sqlite_describe_table(str(sample_db), "quoted table", allowed_roots=roots)
            assert dq["ok"] and len(dq["columns"]) == 2
            dn = sqlite_mcp.sqlite_describe_table(str(sample_db), "does_not_exist", allowed_roots=roots)
            assert not dn["ok"] and dn["code"] == "TABLE_NOT_FOUND", f"Expected TABLE_NOT_FOUND, got {dn}"

            blocked_statements = [
                "REPLACE INTO items VALUES (99, 'x', 'y')",
                "INSERT INTO items VALUES (99, 'x', 'y')",
                "UPDATE items SET name='modified'",
                "DELETE FROM items",
                "CREATE TABLE extra (id INT)",
                "ALTER TABLE items ADD COLUMN x TEXT",
                "PRAGMA table_info(items)",
                "ATTACH DATABASE ':memory:' AS m",
                "DETACH DATABASE main",
                "VACUUM",
                "SELECT 1; SELECT 2",
                "SELECT 1 -- trailing comment",
                "SELECT /* block */ 1",
                "WITH x AS (SELECT 1) INSERT INTO items VALUES (2, 'a', 'b')",
            ]
            for bad_sql in blocked_statements:
                r = sqlite_mcp.sqlite_query_readonly(str(sample_db), bad_sql, allowed_roots=roots)
                assert not r["ok"], f"Mutating/disallowed SQL was NOT blocked: {bad_sql} -> {r}"

        check("sqlite_positive_and_adversarial_matrix", t_sqlite_positive_and_adversarial_matrix)

        # 7. DUPLICATE SERVER MIGRATION & CATALOGUE CLEANUP
        def t_duplicate_migration_and_catalogue_guards():
            cat_path = STUDIO_ROOT / "integrations" / "plugins" / "catalogue.json"
            cat = json.loads(cat_path.read_text(encoding="utf-8"))
            by_id = {p["id"]: p for p in cat["plugins"]}

            las = by_id["local-ai-studio"]
            assert las["version"] == "1.7.0"
            assert las["default_policy"] == "deny"
            assert las["canonical_server_id"] == "mcp-local-studio"
            assert any("integrations/mcp/candidate/studio_mcp.py" in a for a in las["command"])

            assert by_id["studio-browser"].get("engine_wired") is False

            mfr = by_id["mcp-fetch-reference"]
            assert mfr.get("deprecated") is True and mfr.get("disabled_by_default") is True
            inst_blocked = reg.install_plugin("mcp-fetch-reference")
            assert not inst_blocked["ok"] and inst_blocked["code"] == "UNHARDENED_OR_DEPRECATED_PLUGIN"

            legacy = (STUDIO_ROOT / "integrations" / "mcp" / "studio_mcp.py").read_text(encoding="utf-8")
            assert "DEPRECATED" in legacy and "integrations/mcp/candidate/studio_mcp.py" in legacy

        check("duplicate_migration_and_catalogue_guards", t_duplicate_migration_and_catalogue_guards)

    print(f"\nPhase G.1 Suite Summary: {passed} passed, {failed} failed (total {passed + failed})")
    return {"passed": passed, "failed": failed, "results": results}


if __name__ == "__main__":
    summary = run_all_tests()
    sys.exit(0 if summary["failed"] == 0 else 1)
