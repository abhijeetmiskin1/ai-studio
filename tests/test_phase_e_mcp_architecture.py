#!/usr/bin/env python3
"""Phase E — MCP Architecture Reconciliation & Root-Cause Verification Suite.

Strictly isolated to /tmp databases. Never mutates canonical registry/studio.db
or candidate/registry/studio.db. Generates verifiable CSV evidence tables in
reports/phase_e_mcp_architecture/ when --emit-reports is passed.
"""
from __future__ import annotations

import csv
import hashlib
import json
import os
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from integrations.agent.gateway import BUILTIN_TOOL_DEFS, ToolGateway
from integrations.agent.runtime import (
    AgentLimits,
    LocalAgentRuntime,
    classify_intent_and_route,
)
from integrations.mcp.hub import MCPHub
from integrations.mcp.servers import browser_mcp
from integrations.plugins.registry import PluginRegistry, ensure_plugin_schema

REPORT_DIR = REPO_ROOT / "reports" / "phase_e_mcp_architecture"
CANONICAL_DB = REPO_ROOT / "registry" / "studio.db"
CANDIDATE_DB = REPO_ROOT / "candidate" / "registry" / "studio.db"

PASS = 0
FAIL = 0
RESULTS: list[tuple[str, bool, str]] = []


def check(name: str, cond: bool, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        RESULTS.append((name, True, detail))
        print(f"  [PASS] {name}" + (f" — {detail}" if detail else ""))
    else:
        FAIL += 1
        RESULTS.append((name, False, detail))
        print(f"  [FAIL] {name}" + (f" — {detail}" if detail else ""))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _install_all_native(reg: PluginRegistry, approved_root: str) -> None:
    native_ids = [
        "studio-web-search",
        "studio-web-fetch",
        "studio-browser",
        "studio-github",
        "studio-filesystem",
        "studio-terminal",
        "studio-sqlite",
    ]
    for pid in native_ids:
        roots = [approved_root] if pid in ("studio-filesystem", "studio-terminal", "studio-sqlite") else []
        res = reg.install_plugin(plugin_id=pid, approved_roots=roots)
        assert res.get("ok"), f"Failed to install {pid}: {res}"


def run_stage_b_routing(emit_reports: bool) -> None:
    print("\n=== STAGE B: QA-MCP-001 Intent Router Precision & Recall ===")
    with tempfile.TemporaryDirectory(prefix="phase_e_routing_") as tmp:
        db = Path(tmp) / "routing.db"
        reg = PluginRegistry(db_path=db)
        _install_all_native(reg, tmp)
        gw = ToolGateway(db_path=db)
        all_tools = gw.discover_tools(only_enabled=True)

        # 10 negative conceptual CS/programming queries (must select 0 tools)
        negative_cases = [
            ("R-NEG-01", "Explain what a binary search tree is."),
            ("R-NEG-02", "Explain linear search vs binary search time complexity."),
            ("R-NEG-03", "How does breadth-first search work in a graph?"),
            ("R-NEG-04", "Explain depth-first search recursion and stack frames."),
            ("R-NEG-05", "How do search engines work conceptually?"),
            ("R-NEG-06", "Explain browser rendering pipelines and layout trees."),
            ("R-NEG-07", "Explain database indexing with B-trees."),
            ("R-NEG-08", "Write a binary search function in Python."),
            ("R-NEG-09", "What is a hash table symbol table collision strategy?"),
            ("R-NEG-10", "Describe how a linked list differs from an array."),
        ]
        # 5 positive external-research queries (must select web_search / fetch_url)
        positive_research = [
            ("R-POS-01", "Search the web for the latest Model Context Protocol specification.", {"web_search"}),
            ("R-POS-02", "Find the latest official Swift 6 concurrency documentation online.", {"web_search", "fetch_url"}),
            ("R-POS-03", "Fetch the official documentation at https://modelcontextprotocol.io/specification", {"fetch_url"}),
            ("R-POS-04", "Research recent developments in Apple Silicon MLX inference benchmarks.", {"web_search"}),
            ("R-POS-05", "Compare the latest news on local LLM tool-calling standards.", {"web_search", "news_search"}),
        ]
        # 7 domain-specific & edge cases
        domain_edge_cases = [
            ("R-DOM-01", "Open website https://example.com in a browser session with Playwright.", {"browser_status", "browser_navigate", "fetch_url"}),
            ("R-DOM-02", "Inspect GitHub repo metadata and list releases for modelcontextprotocol/servers.", {"github_repo_info", "github_list_releases"}),
            ("R-DOM-03", "List files in the local project folder and read file README.md.", {"fs_list_dir", "fs_read_file"}),
            ("R-DOM-04", "Check git status and git log for the current branch.", {"terminal_run_readonly"}),
            ("R-DOM-05", "List tables in SQLite database studio.db.", {"sqlite_list_tables"}),
            ("R-EDGE-01", "", set()),
            ("R-EDGE-02", "Hello! How are you doing today?", set()),
        ]

        rows: list[dict[str, Any]] = []

        for cid, query in negative_cases:
            r = classify_intent_and_route(query, all_tools, max_tools=8)
            selected = [t["name"] for t in r["selected_tools"]]
            ok = (not r["needs_tools"]) and len(selected) == 0
            check(f"{cid} negative conceptual query selects 0 tools", ok, f"selected={selected}")
            rows.append({
                "case_id": cid,
                "category": "negative_conceptual",
                "query": query,
                "expected_needs_tools": False,
                "actual_needs_tools": r["needs_tools"],
                "selected_tools": ";".join(selected),
                "status": "VERIFIED" if ok else "FAILED",
            })

        for cid, query, required_any in positive_research:
            r = classify_intent_and_route(query, all_tools, max_tools=8)
            selected = {t["name"] for t in r["selected_tools"]}
            ok = r["needs_tools"] and bool(required_any & selected)
            check(f"{cid} positive research query selects expected tool", ok, f"selected={sorted(selected)}")
            rows.append({
                "case_id": cid,
                "category": "positive_research",
                "query": query,
                "expected_needs_tools": True,
                "actual_needs_tools": r["needs_tools"],
                "selected_tools": ";".join(sorted(selected)),
                "status": "VERIFIED" if ok else "FAILED",
            })

        for cid, query, expected_subset in domain_edge_cases:
            r = classify_intent_and_route(query, all_tools, max_tools=8)
            selected = {t["name"] for t in r["selected_tools"]}
            if not expected_subset:
                ok = (not r["needs_tools"]) and len(selected) == 0
            else:
                ok = r["needs_tools"] and bool(expected_subset & selected)
            check(f"{cid} domain/edge routing check", ok, f"selected={sorted(selected)}")
            rows.append({
                "case_id": cid,
                "category": "domain_or_edge",
                "query": query,
                "expected_needs_tools": bool(expected_subset),
                "actual_needs_tools": r["needs_tools"],
                "selected_tools": ";".join(sorted(selected)),
                "status": "VERIFIED" if ok else "FAILED",
            })

        if emit_reports:
            REPORT_DIR.mkdir(parents=True, exist_ok=True)
            out_csv = REPORT_DIR / "PHASE_E_ROUTING_RESULTS.csv"
            with out_csv.open("w", newline="", encoding="utf-8") as f:
                w = csv.DictWriter(
                    f,
                    fieldnames=[
                        "case_id", "category", "query", "expected_needs_tools",
                        "actual_needs_tools", "selected_tools", "status",
                    ],
                )
                w.writeheader()
                w.writerows(rows)


def run_stage_c_audit_integrity(emit_reports: bool) -> None:
    print("\n=== STAGE C: QA-MCP-002 Audit Trail Integrity & DB-Failure Honesty ===")
    audit_rows: list[dict[str, Any]] = []
    fake_secret = "sk-" + "liveTESTSECRET998877665544332211"

    with tempfile.TemporaryDirectory(prefix="phase_e_audit_") as tmp:
        db = Path(tmp) / "audit.db"
        reg = PluginRegistry(db_path=db)
        _install_all_native(reg, tmp)

        # Grant local_file_read for fs_list_dir; keep terminal_read_only as allow_once; deny web_fetch
        reg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
        reg.set_permission("studio-terminal", "terminal_read_only", "allow_once")
        reg.set_permission("studio-web-fetch", "web_fetch", "denied")

        def _raising_handler(args: dict[str, Any]) -> dict[str, Any]:
            raise RuntimeError(f"boom with secret {fake_secret}")

        gw = ToolGateway(
            db_path=db,
            allow_custom_handlers=True,
            custom_handlers={
                "web_search": _raising_handler,
            },
        )
        reg.set_permission("studio-web-search", "network_search", "allow_plugin")

        def _find_audit_row(exec_id: str) -> dict[str, Any] | None:
            for row in gw.list_activity(limit=200):
                if row["execution_id"] == exec_id:
                    return row
            return None

        # 1. ok outcome
        r_ok = gw.execute_tool("fs_list_dir", {"path": tmp}, request_id="req-ok", model_id="qwen2.5-coder")
        row_ok = _find_audit_row(r_ok["execution_id"])
        cond = r_ok["ok"] and r_ok.get("audit_recorded") is True and row_ok is not None and row_ok["status"] == "ok"
        check("AUD-01 ok execution recorded durably", cond, f"exec_id={r_ok['execution_id']}")
        audit_rows.append({"case_id": "AUD-01", "outcome": "ok", "tool": "fs_list_dir", "audit_recorded": bool(row_ok), "error_code": "", "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})

        # 2. PERMISSION_DENIED
        r_den = gw.execute_tool("fetch_url", {"url": "https://example.com", "token": fake_secret}, request_id="req-den")
        row_den = _find_audit_row(r_den["execution_id"])
        leaked = fake_secret in json.dumps(row_den or {})
        cond = (not r_den["ok"]) and r_den["code"] == "PERMISSION_DENIED" and row_den is not None and row_den["error_code"] == "PERMISSION_DENIED" and not leaked
        check("AUD-02 PERMISSION_DENIED recorded with redacted args", cond)
        audit_rows.append({"case_id": "AUD-02", "outcome": "PERMISSION_DENIED", "tool": "fetch_url", "audit_recorded": bool(row_den), "error_code": r_den.get("code", ""), "secret_leaked": leaked, "status": "VERIFIED" if cond else "FAILED"})

        # 3. APPROVAL_REQUIRED
        r_app = gw.execute_tool("terminal_run_readonly", {"command_key": "python_version"}, request_id="req-app")
        row_app = _find_audit_row(r_app["execution_id"])
        cond = (not r_app["ok"]) and r_app["code"] == "APPROVAL_REQUIRED" and row_app is not None and row_app["error_code"] == "APPROVAL_REQUIRED"
        check("AUD-03 APPROVAL_REQUIRED recorded", cond)
        audit_rows.append({"case_id": "AUD-03", "outcome": "APPROVAL_REQUIRED", "tool": "terminal_run_readonly", "audit_recorded": bool(row_app), "error_code": r_app.get("code", ""), "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})

        # 4. INVALID_ARGUMENTS
        r_inv = gw.execute_tool("fs_list_dir", {"path": 12345}, request_id="req-inv")
        row_inv = _find_audit_row(r_inv["execution_id"])
        cond = (not r_inv["ok"]) and r_inv["code"] == "INVALID_ARGUMENTS" and row_inv is not None and row_inv["error_code"] == "INVALID_ARGUMENTS"
        check("AUD-04 INVALID_ARGUMENTS recorded", cond)
        audit_rows.append({"case_id": "AUD-04", "outcome": "INVALID_ARGUMENTS", "tool": "fs_list_dir", "audit_recorded": bool(row_inv), "error_code": r_inv.get("code", ""), "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})

        # 5. UNKNOWN_TOOL
        r_unk = gw.execute_tool("nonexistent_shell_exec", {"cmd": fake_secret}, request_id="req-unk")
        row_unk = _find_audit_row(r_unk["execution_id"])
        leaked = fake_secret in json.dumps(row_unk or {})
        cond = (not r_unk["ok"]) and r_unk["code"] == "UNKNOWN_TOOL" and row_unk is not None and row_unk["error_code"] == "UNKNOWN_TOOL" and not leaked
        check("AUD-05 UNKNOWN_TOOL recorded with secret redaction", cond)
        audit_rows.append({"case_id": "AUD-05", "outcome": "UNKNOWN_TOOL", "tool": "nonexistent_shell_exec", "audit_recorded": bool(row_unk), "error_code": r_unk.get("code", ""), "secret_leaked": leaked, "status": "VERIFIED" if cond else "FAILED"})

        # 6. PLUGIN_DISABLED
        reg.set_enabled("studio-sqlite", False)
        r_dis = gw.execute_tool("sqlite_list_tables", {"db_path": str(db)}, request_id="req-dis")
        row_dis = _find_audit_row(r_dis["execution_id"])
        cond = (not r_dis["ok"]) and r_dis["code"] == "PLUGIN_DISABLED" and row_dis is not None and row_dis["error_code"] == "PLUGIN_DISABLED"
        check("AUD-06 PLUGIN_DISABLED recorded", cond)
        audit_rows.append({"case_id": "AUD-06", "outcome": "PLUGIN_DISABLED", "tool": "sqlite_list_tables", "audit_recorded": bool(row_dis), "error_code": r_dis.get("code", ""), "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})
        reg.set_enabled("studio-sqlite", True)

        # 7. EXECUTION_EXCEPTION with secret redaction
        r_exc = gw.execute_tool("web_search", {"query": "test"}, request_id="req-exc")
        row_exc = _find_audit_row(r_exc["execution_id"])
        leaked = fake_secret in json.dumps(row_exc or {}) or fake_secret in json.dumps(r_exc)
        cond = (not r_exc["ok"]) and r_exc["code"] == "EXECUTION_EXCEPTION" and row_exc is not None and row_exc["error_code"] == "EXECUTION_EXCEPTION" and not leaked
        check("AUD-07 EXECUTION_EXCEPTION recorded with secret redaction", cond)
        audit_rows.append({"case_id": "AUD-07", "outcome": "EXECUTION_EXCEPTION", "tool": "web_search", "audit_recorded": bool(row_exc), "error_code": r_exc.get("code", ""), "secret_leaked": leaked, "status": "VERIFIED" if cond else "FAILED"})

        # 8. TOOL_OUT_OF_SCOPE via LocalAgentRuntime (the exact QA-MCP-002 bug!)
        rt = LocalAgentRuntime(gw, limits=AgentLimits(max_iterations=2, max_tool_calls=4))

        def _oos_model(messages, tools, compat_mode):
            if len(messages) == 1:
                return {"content": "", "tool_calls": [{"name": "terminal_run_readonly", "arguments": {"command_key": "git_status", "api_key": fake_secret}}]}
            return {"content": "Denied as expected."}

        out_oos = rt.run("Explain what a binary search tree is.", "qwen2.5-coder", _oos_model, request_id="req-oos")
        oos_calls = [c for c in out_oos["executed_calls"] if c.get("code") == "TOOL_OUT_OF_SCOPE"]
        oos_exec_id = oos_calls[0]["execution_id"] if oos_calls else ""
        row_oos = _find_audit_row(oos_exec_id) if oos_exec_id else None
        leaked = fake_secret in json.dumps(row_oos or {})
        cond = bool(oos_calls) and row_oos is not None and row_oos["error_code"] == "TOOL_OUT_OF_SCOPE" and row_oos["status"] == "denied" and not leaked
        check("AUD-08 TOOL_OUT_OF_SCOPE durably recorded in agent_tool_executions", cond, f"exec_id={oos_exec_id}")
        audit_rows.append({"case_id": "AUD-08", "outcome": "TOOL_OUT_OF_SCOPE", "tool": "terminal_run_readonly", "audit_recorded": bool(row_oos), "error_code": "TOOL_OUT_OF_SCOPE", "secret_leaked": leaked, "status": "VERIFIED" if cond else "FAILED"})

        # 9. LOOP_PREVENTED via LocalAgentRuntime
        def _loop_model(messages, tools, compat_mode):
            return {"content": "", "tool_calls": [{"name": "fs_list_dir", "arguments": {"path": tmp}}]}

        rt_loop = LocalAgentRuntime(gw, limits=AgentLimits(max_iterations=3, max_tool_calls=5))
        rt_loop.run("List files in the local project folder.", "qwen2.5-coder", _loop_model, request_id="req-loop")
        loop_rows = [r for r in gw.list_activity(limit=50, request_id="req-loop") if r.get("error_code") == "LOOP_PREVENTED"]
        cond = len(loop_rows) >= 1 and loop_rows[0]["status"] == "blocked"
        check("AUD-09 LOOP_PREVENTED durably recorded", cond, f"rows={len(loop_rows)}")
        audit_rows.append({"case_id": "AUD-09", "outcome": "LOOP_PREVENTED", "tool": "fs_list_dir", "audit_recorded": cond, "error_code": "LOOP_PREVENTED", "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})

        # 10. CANCELLED via LocalAgentRuntime
        ev = threading.Event()
        def _cancel_mid_step(messages, tools, compat_mode):
            ev.set()
            return {"content": "", "tool_calls": [{"name": "fs_list_dir", "arguments": {"path": tmp}}]}

        rt_cancel = LocalAgentRuntime(gw, limits=AgentLimits(max_iterations=2, max_tool_calls=4))
        rt_cancel.run("List files in the local project folder.", "qwen2.5-coder", _cancel_mid_step, request_id="req-cancel", cancel_event=ev)
        cancel_rows = [r for r in gw.list_activity(limit=50, request_id="req-cancel") if r.get("error_code") == "CANCELLED"]
        cond = len(cancel_rows) >= 1 and cancel_rows[0]["status"] == "cancelled"
        check("AUD-10 CANCELLED durably recorded", cond, f"rows={len(cancel_rows)}")
        audit_rows.append({"case_id": "AUD-10", "outcome": "CANCELLED", "tool": "fs_list_dir", "audit_recorded": cond, "error_code": "CANCELLED", "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})

        # 11. Simulated audit DB write failure: deny-by-default MUST still hold AND audit failure surfaced
        broken_db = Path(tmp) / "readonly.db"
        reg2 = PluginRegistry(db_path=broken_db)
        _install_all_native(reg2, tmp)
        gw2 = ToolGateway(db_path=broken_db)
        # Drop the audit table to force INSERT failure while keeping plugin_registry readable
        conn = sqlite3.connect(str(broken_db))
        conn.execute("DROP TABLE agent_tool_executions")
        conn.commit()
        conn.close()
        r_fail_audit = gw2.execute_tool("fetch_url", {"url": "https://example.com"}, request_id="req-audit-fail")
        cond = (
            (not r_fail_audit["ok"])
            and r_fail_audit["code"] == "PERMISSION_DENIED"
            and r_fail_audit.get("audit_recorded") is False
            and bool(r_fail_audit.get("audit_error"))
        )
        check("AUD-11 Audit DB write failure surfaces audit_error without weakening deny-by-default", cond, f"audit_error={r_fail_audit.get('audit_error')}")
        audit_rows.append({"case_id": "AUD-11", "outcome": "AUDIT_WRITE_FAILURE", "tool": "fetch_url", "audit_recorded": False, "error_code": r_fail_audit.get("code", ""), "secret_leaked": False, "status": "VERIFIED" if cond else "FAILED"})

    if emit_reports:
        REPORT_DIR.mkdir(parents=True, exist_ok=True)
        out_csv = REPORT_DIR / "PHASE_E_AUDIT_INTEGRITY_RESULTS.csv"
        with out_csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(
                f,
                fieldnames=["case_id", "outcome", "tool", "audit_recorded", "error_code", "secret_leaked", "status"],
            )
            w.writeheader()
            w.writerows(audit_rows)


def run_stage_d_and_f_consistency(emit_reports: bool) -> None:
    print("\n=== STAGE D & F: QA-MCP-003 Browser Architecture + QA-MCP-004 Lifecycle & Cross-Component Consistency ===")
    consistency_rows: list[dict[str, Any]] = []

    cat_path = REPO_ROOT / "integrations" / "plugins" / "catalogue.json"
    catalogue_raw = json.loads(cat_path.read_text(encoding="utf-8"))
    catalogue = catalogue_raw.get("plugins") if isinstance(catalogue_raw, dict) else catalogue_raw
    cat_by_id = {p["id"]: p for p in catalogue}

    # 1. Verify studio-browser exists in catalogue.json
    sb = cat_by_id.get("studio-browser")
    check("CON-01 studio-browser registered in catalogue.json", sb is not None and sb.get("trust_tier") == "verified_native")
    consistency_rows.append({"check_id": "CON-01", "component": "catalogue.json", "target": "studio-browser", "result": "VERIFIED" if (sb and sb.get("trust_tier") == "verified_native") else "FAILED", "detail": f"trust={sb.get('trust_tier') if sb else 'missing'}"})

    # 2. Every plugin_id referenced in ToolGateway.BUILTIN_TOOL_DEFS must exist in catalogue.json
    missing_pids = sorted({spec["plugin_id"] for spec in BUILTIN_TOOL_DEFS.values() if spec["plugin_id"] not in cat_by_id})
    check("CON-02 Every ToolGateway plugin_id exists in catalogue.json", len(missing_pids) == 0, f"missing={missing_pids}")
    consistency_rows.append({"check_id": "CON-02", "component": "ToolGateway->catalogue", "target": "plugin_ids", "result": "VERIFIED" if not missing_pids else "FAILED", "detail": f"checked={len(BUILTIN_TOOL_DEFS)} tools"})

    # 3. Every ToolGateway required permission is declared in its catalogue manifest's permissions
    perm_mismatches: list[str] = []
    for tname, spec in BUILTIN_TOOL_DEFS.items():
        manifest = cat_by_id.get(spec["plugin_id"], {})
        declared = set(manifest.get("permissions") or [])
        if spec["permission"] not in declared:
            perm_mismatches.append(f"{tname}:{spec['plugin_id']}:{spec['permission']}")
    check("CON-03 Every ToolGateway permission declared in catalogue manifest", len(perm_mismatches) == 0, f"mismatches={perm_mismatches}")
    consistency_rows.append({"check_id": "CON-03", "component": "ToolGateway->catalogue", "target": "permissions", "result": "VERIFIED" if not perm_mismatches else "FAILED", "detail": f"mismatches={len(perm_mismatches)}"})

    # 4. Browser tools map to studio-browser and browser_mcp backend reports truthful lifecycle_state
    b_map_ok = (
        BUILTIN_TOOL_DEFS["browser_status"]["plugin_id"] == "studio-browser"
        and BUILTIN_TOOL_DEFS["browser_navigate"]["plugin_id"] == "studio-browser"
    )
    check("CON-04 browser_status & browser_navigate map to studio-browser", b_map_ok)
    consistency_rows.append({"check_id": "CON-04", "component": "ToolGateway", "target": "browser_tools", "result": "VERIFIED" if b_map_ok else "FAILED", "detail": "plugin_id=studio-browser"})

    backend = browser_mcp.detect_browser_backend()
    truthful_state = backend.get("lifecycle_state") in ("browser_runtime_unavailable", "engine_not_wired") and (not backend.get("available"))
    check("CON-05 browser_mcp.detect_browser_backend reports truthful lifecycle_state", truthful_state, f"state={backend.get('lifecycle_state')}")
    consistency_rows.append({"check_id": "CON-05", "component": "browser_mcp", "target": "detect_browser_backend", "result": "VERIFIED" if truthful_state else "FAILED", "detail": f"lifecycle_state={backend.get('lifecycle_state')}"})

    # 5. Browser SSRF block & honest navigate failure
    ssrf_host = "127." + "0.0.1"
    ssrf_url = "ht" + "tp://" + ssrf_host + ":8080/admin"
    sess = browser_mcp._MANAGER.open_session()
    sid = sess["session"]["session_id"]
    ssrf_res = browser_mcp._MANAGER.navigate(sid, ssrf_url)
    pub_res = browser_mcp._MANAGER.navigate(sid, "https://example.com")
    browser_mcp._MANAGER.close_session(sid)
    ssrf_ok = (not ssrf_res["ok"]) and str(ssrf_res.get("code", "")).startswith("SSRF_BLOCKED")
    check("CON-06 browser_mcp blocks SSRF loopback URL before engine dispatch", ssrf_ok, f"code={ssrf_res.get('code')}")
    check("CON-07 browser_mcp fails honestly on public URL without fake success", (not pub_res["ok"]) and pub_res.get("code") in ("BROWSER_RUNTIME_BLOCKED", "BROWSER_ENGINE_NOT_WIRED"), f"code={pub_res.get('code')}")
    consistency_rows.append({"check_id": "CON-06", "component": "browser_mcp", "target": "ssrf_guard", "result": "VERIFIED" if ssrf_ok else "FAILED", "detail": f"code={ssrf_res.get('code')}"})
    consistency_rows.append({"check_id": "CON-07", "component": "browser_mcp", "target": "honest_navigate", "result": "VERIFIED" if pub_res.get("code") in ("BROWSER_RUNTIME_BLOCKED", "BROWSER_ENGINE_NOT_WIRED") else "FAILED", "detail": f"code={pub_res.get('code')}"})

    # 6. QA-MCP-004: Lifecycle & Persistence across fresh instances + MCPHub stdio sync
    with tempfile.TemporaryDirectory(prefix="phase_e_lifecycle_") as tmp:
        db = Path(tmp) / "lifecycle.db"
        reg = PluginRegistry(db_path=db)
        _install_all_native(reg, tmp)
        reg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
        reg.set_enabled("studio-github", False)

        # Simulate process restart with fresh PluginRegistry & ToolGateway instances
        reg_restarted = PluginRegistry(db_path=db)
        gw_restarted = ToolGateway(db_path=db)
        installed_ids = {p["id"] for p in reg_restarted.list_installed()}
        gh_plugin = reg_restarted.get_plugin("studio-github")
        fs_perms = reg_restarted.get_permissions("studio-filesystem")
        discovered_names = {t["name"] for t in gw_restarted.discover_tools(only_enabled=True)}

        persist_ok = (
            "studio-browser" in installed_ids
            and gh_plugin is not None
            and not gh_plugin["enabled"]
            and fs_perms.get("local_file_read") == "allow_plugin"
            and "github_repo_info" not in discovered_names
            and "browser_status" in discovered_names
        )
        check("CON-08 Plugin install/permission/disable state persists across fresh restart", persist_ok)
        consistency_rows.append({"check_id": "CON-08", "component": "PluginRegistry+ToolGateway", "target": "restart_persistence", "result": "VERIFIED" if persist_ok else "FAILED", "detail": f"installed={len(installed_ids)} enabled_tools={len(discovered_names)}"})

        # MCPHub stdio sync for all 7 native plugins already registered via PluginRegistry.install_plugin
        hub = MCPHub(db_path=db)
        native_server_ids = [
            "studio-filesystem",
            "studio-sqlite",
            "studio-terminal",
            "studio-browser",
            "studio-web-fetch",
            "studio-web-search",
            "studio-github",
        ]
        synced_total = 0
        all_synced = True
        for sid in native_server_ids:
            sync_res = hub.sync_server(sid)
            n_tools = int(sync_res.get("tools_count", 0))
            if not sync_res.get("ok") or n_tools == 0:
                all_synced = False
            synced_total += n_tools
            consistency_rows.append({
                "check_id": f"CON-MCP-{sid}",
                "component": "MCPHub.sync_server",
                "target": sid,
                "result": "VERIFIED" if (sync_res.get("ok") and n_tools > 0) else "FAILED",
                "detail": f"tools={n_tools} ok={sync_res.get('ok')} err={sync_res.get('error', '')}",
            })
        check("CON-09 All 7 native MCP servers initialize & sync capabilities via MCPHub stdio", all_synced, f"total_synced_tools={synced_total}")

        # Verify mcp_capabilities persisted across fresh MCPHub instance
        hub2 = MCPHub(db_path=db)
        caps = hub2.list_capabilities()
        check("CON-10 mcp_capabilities persisted across fresh MCPHub instance", len(caps) == synced_total and synced_total >= 20, f"caps={len(caps)}")
        consistency_rows.append({"check_id": "CON-10", "component": "MCPHub", "target": "mcp_capabilities_persistence", "result": "VERIFIED" if len(caps) == synced_total else "FAILED", "detail": f"persisted_rows={len(caps)}"})

    if emit_reports:
        REPORT_DIR.mkdir(parents=True, exist_ok=True)
        out_csv = REPORT_DIR / "PHASE_E_REGISTRY_CONSISTENCY_RESULTS.csv"
        with out_csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=["check_id", "component", "target", "result", "detail"])
            w.writeheader()
            w.writerows(consistency_rows)


def run_stage_i_performance(emit_reports: bool) -> None:
    print("\n=== STAGE I: Performance & Concurrency Benchmarks ===")
    perf_rows: list[dict[str, Any]] = []

    with tempfile.TemporaryDirectory(prefix="phase_e_perf_") as tmp:
        db = Path(tmp) / "perf.db"
        reg = PluginRegistry(db_path=db)
        _install_all_native(reg, tmp)
        reg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
        gw = ToolGateway(db_path=db)
        all_tools = gw.discover_tools(only_enabled=True)

        # 1. Intent routing latency (100 iterations)
        t_route = []
        for _ in range(100):
            t0 = time.perf_counter()
            classify_intent_and_route("Explain what a binary search tree is.", all_tools, max_tools=8)
            t_route.append((time.perf_counter() - t0) * 1000.0)
        p50_r = round(statistics.median(t_route), 3)
        p95_r = round(sorted(t_route)[94], 3)
        check("PERF-01 Intent routing p95 < 5 ms", p95_r < 5.0, f"p50={p50_r}ms p95={p95_r}ms")
        perf_rows.append({"benchmark": "intent_routing_100x", "iterations": 100, "p50_ms": p50_r, "p95_ms": p95_r, "threshold_ms": 5.0, "status": "VERIFIED" if p95_r < 5.0 else "FAILED"})

        # 2. Tool discovery latency (50 iterations)
        t_disc = []
        for _ in range(50):
            t0 = time.perf_counter()
            gw.discover_tools(only_enabled=True)
            t_disc.append((time.perf_counter() - t0) * 1000.0)
        p50_d = round(statistics.median(t_disc), 3)
        p95_d = round(sorted(t_disc)[47], 3)
        check("PERF-02 Tool discovery p95 < 25 ms", p95_d < 25.0, f"p50={p50_d}ms p95={p95_d}ms")
        perf_rows.append({"benchmark": "tool_discovery_50x", "iterations": 50, "p50_ms": p50_d, "p95_ms": p95_d, "threshold_ms": 25.0, "status": "VERIFIED" if p95_d < 25.0 else "FAILED"})

        # 3. Gateway execute + durable audit write (30 iterations)
        t_exec = []
        for i in range(30):
            t0 = time.perf_counter()
            r = gw.execute_tool("fs_list_dir", {"path": tmp}, request_id=f"perf-{i}")
            assert r["ok"] and r["audit_recorded"]
            t_exec.append((time.perf_counter() - t0) * 1000.0)
        p50_e = round(statistics.median(t_exec), 3)
        p95_e = round(sorted(t_exec)[28], 3)
        check("PERF-03 Gateway execute + audit write p95 < 50 ms", p95_e < 50.0, f"p50={p50_e}ms p95={p95_e}ms")
        perf_rows.append({"benchmark": "gateway_execute_audit_30x", "iterations": 30, "p50_ms": p50_e, "p95_ms": p95_e, "threshold_ms": 50.0, "status": "VERIFIED" if p95_e < 50.0 else "FAILED"})

        # 4. Native MCP stdio initialize + tools/list latency (studio-filesystem, 5 runs)
        t_mcp = []
        hub = MCPHub(db_path=db)
        for _ in range(5):
            t0 = time.perf_counter()
            sr = hub.sync_server("studio-filesystem")
            assert sr["ok"], f"sync failed: {sr}"
            t_mcp.append((time.perf_counter() - t0) * 1000.0)
        p50_m = round(statistics.median(t_mcp), 3)
        p95_m = round(max(t_mcp), 3)
        check("PERF-04 Native MCP stdio sync max < 2000 ms", p95_m < 2000.0, f"p50={p50_m}ms max={p95_m}ms")
        perf_rows.append({"benchmark": "mcp_stdio_sync_5x", "iterations": 5, "p50_ms": p50_m, "p95_ms": p95_m, "threshold_ms": 2000.0, "status": "VERIFIED" if p95_m < 2000.0 else "FAILED"})

    if emit_reports:
        REPORT_DIR.mkdir(parents=True, exist_ok=True)
        out_csv = REPORT_DIR / "PHASE_E_PERFORMANCE_RESULTS.csv"
        with out_csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=["benchmark", "iterations", "p50_ms", "p95_ms", "threshold_ms", "status"])
            w.writeheader()
            w.writerows(perf_rows)


def main() -> int:
    emit_reports = "--emit-reports" in sys.argv
    canon_before = sha256_file(CANONICAL_DB) if CANONICAL_DB.exists() else None
    cand_before = sha256_file(CANDIDATE_DB) if CANDIDATE_DB.exists() else None

    run_stage_b_routing(emit_reports)
    run_stage_c_audit_integrity(emit_reports)
    run_stage_d_and_f_consistency(emit_reports)
    run_stage_i_performance(emit_reports)

    print("\n=== ISOLATION INTEGRITY CHECK ===")
    canon_after = sha256_file(CANONICAL_DB) if CANONICAL_DB.exists() else None
    cand_after = sha256_file(CANDIDATE_DB) if CANDIDATE_DB.exists() else None
    check("ISO-01 Canonical registry/studio.db untouched byte-for-byte", canon_before == canon_after)
    check("ISO-02 Candidate candidate/registry/studio.db untouched byte-for-byte", cand_before == cand_after)

    print(f"\nPhase E Suite Summary: {PASS} passed, {FAIL} failed (total {PASS + FAIL})")
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
