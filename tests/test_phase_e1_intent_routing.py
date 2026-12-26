#!/usr/bin/env python3
"""Phase E.1 — Natural Intent Routing, Gateway E2E & Calculator Parser Verification Suite.

Strictly isolated to /tmp databases. Never mutates canonical registry/studio.db
or candidate/registry/studio.db. Generates Phase E.1 CSV evidence when --emit-reports is passed.
"""
from __future__ import annotations

import csv
import hashlib
import statistics
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from integrations.agent.gateway import ToolGateway
from integrations.agent.runtime import AgentLimits, LocalAgentRuntime, classify_intent_and_route
from integrations.mcp.hub import MCPHub
from integrations.plugins.registry import PluginRegistry
from scripts.run_phase_e_regression import parse_calculator_json_output

REPORT_DIR = REPO_ROOT / "reports" / "phase_e1_intent_routing"
CANONICAL_DB = REPO_ROOT / "registry" / "studio.db"
CANDIDATE_DB = REPO_ROOT / "candidate" / "registry" / "studio.db"

PASS = 0
FAIL = 0


def check(name: str, cond: bool, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"  [PASS] {name}" + (f" — {detail}" if detail else ""))
    else:
        FAIL += 1
        print(f"  [FAIL] {name}" + (f" — {detail}" if detail else ""))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _install_native(reg: PluginRegistry, root: str) -> None:
    for pid in (
        "studio-web-search",
        "studio-web-fetch",
        "studio-browser",
        "studio-github",
        "studio-filesystem",
        "studio-terminal",
        "studio-sqlite",
    ):
        roots = [root] if pid in ("studio-filesystem", "studio-terminal", "studio-sqlite") else []
        res = reg.install_plugin(plugin_id=pid, approved_roots=roots)
        assert res.get("ok"), f"Install failed for {pid}: {res}"


def run_routing_matrix(emit_reports: bool) -> None:
    print("\n=== PHASE E.1-B: NATURAL INTENT ROUTING & ADVERSARIAL NEGATIVE MATRIX ===")
    with tempfile.TemporaryDirectory(prefix="e1_routing_") as tmp:
        db = Path(tmp) / "route.db"
        reg = PluginRegistry(db_path=db)
        _install_native(reg, tmp)
        gw = ToolGateway(db_path=db)
        tools = gw.discover_tools(only_enabled=True)

        positive_cases = [
            # Original 5 QA cases
            ("ORIG-POS-01", "research", "Research current local AI agent frameworks.", {"web_search"}),
            ("ORIG-POS-02", "news", "Find recent news about Apple Silicon AI.", {"web_search", "news_search"}),
            ("ORIG-POS-03", "workspace", "Read the README in my project workspace.", {"fs_read_file", "fs_list_dir"}),
            ("ORIG-POS-04", "research", "Research recent developments in local AI agents.", {"web_search"}),
            ("ORIG-POS-05", "research", "Search the web for the latest MCP specification.", {"web_search"}),
            # Expanded Research/current
            ("EXP-RES-01", "research", "Find the latest local AI agent frameworks.", {"web_search"}),
            ("EXP-RES-02", "research", "Look up current developments in AI coding agents.", {"web_search"}),
            ("EXP-RES-03", "research", "Search the web for recent AI agent research.", {"web_search"}),
            # Expanded News
            ("EXP-NEWS-01", "news", "Show me the latest news about local AI models.", {"web_search", "news_search"}),
            ("EXP-NEWS-02", "news", "What are the current developments in AI hardware?", {"web_search", "news_search"}),
            ("EXP-NEWS-03", "news", "Find recent updates about the latest AI tools.", {"web_search", "news_search"}),
            # Expanded Workspace
            ("EXP-WS-01", "workspace", "Open the README in my project folder.", {"fs_read_file", "fs_list_dir"}),
            ("EXP-WS-02", "workspace", "Inspect files in my workspace.", {"fs_list_dir", "fs_read_file"}),
            ("EXP-WS-03", "workspace", "Find the project configuration file in my repository.", {"fs_search_files", "fs_list_dir"}),
            ("EXP-WS-04", "workspace", "Show me the contents of README.md in my project.", {"fs_read_file"}),
            # Fetch
            ("EXP-FETCH-01", "fetch", "Fetch this public documentation page.", {"fetch_url"}),
            # Adversarial variations (case, extra spaces, punctuation, intro phrase, word order, multi-intent)
            ("ADV-POS-01", "adversarial_case", "RESEARCH   CURRENT   LOCAL  AI AGENT FRAMEWORKS!!!", {"web_search"}),
            ("ADV-POS-02", "adversarial_intro", "Could you please read the README in my project workspace?", {"fs_read_file", "fs_list_dir"}),
            ("ADV-POS-03", "adversarial_multi", "Read the README in my project workspace and find recent news about Apple Silicon AI.", {"fs_read_file", "web_search"}),
        ]

        negative_cases = [
            # Original 8 QA negative cases
            ("ORIG-NEG-01", "Explain what a binary search tree is."),
            ("ORIG-NEG-02", "Explain browser rendering pipelines."),
            ("ORIG-NEG-03", "Explain database indexing with B-trees."),
            ("ORIG-NEG-04", "Explain how search algorithms work."),
            ("ORIG-NEG-05", "What is a hash table?"),
            ("ORIG-NEG-06", "Explain the difference between BFS and DFS."),
            ("ORIG-NEG-07", "How does a browser render HTML?"),
            ("ORIG-NEG-08", "What is a database query planner?"),
            # Expanded adversarial negative cases
            ("EXP-NEG-01", "Explain binary search."),
            ("EXP-NEG-02", "What is a search tree?"),
            ("EXP-NEG-03", "Explain a research paper abstract."),
            ("EXP-NEG-04", "How does a browser engine work?"),
            ("EXP-NEG-05", "Explain workspace scheduling in operating systems."),
            ("EXP-NEG-06", "What is a file system?"),
            ("EXP-NEG-07", "Explain the history of computer networks."),
            ("EXP-NEG-08", "Good morning! How is your day going?"),
            ("EXP-NEG-09", "Write a Python function to reverse a linked list."),
            ("EXP-NEG-10", "Tell me a short haiku about mountains."),
        ]

        pos_rows: list[dict[str, Any]] = []
        for cid, cat, query, req_any in positive_cases:
            r = classify_intent_and_route(query, tools, max_tools=8)
            sel = {t["name"] for t in r["selected_tools"]}
            ok = r["needs_tools"] and bool(req_any & sel)
            check(f"{cid} ({cat}) routes to expected tool", ok, f"selected={sorted(sel)}")
            pos_rows.append({
                "case_id": cid,
                "category": cat,
                "query": query,
                "expected_needs_tools": True,
                "actual_needs_tools": r["needs_tools"],
                "actual_categories": ";".join(r["categories"]),
                "selected_tools": ";".join(sorted(sel)),
                "status": "VERIFIED" if ok else "FAILED",
            })

        neg_rows: list[dict[str, Any]] = []
        for cid, query in negative_cases:
            r = classify_intent_and_route(query, tools, max_tools=8)
            sel = [t["name"] for t in r["selected_tools"]]
            ok = (not r["needs_tools"]) and len(sel) == 0
            check(f"{cid} negative conceptual query selects 0 tools", ok, f"selected={sel}")
            neg_rows.append({
                "case_id": cid,
                "query": query,
                "expected_needs_tools": False,
                "actual_needs_tools": r["needs_tools"],
                "actual_categories": ";".join(r["categories"]),
                "selected_tools": ";".join(sel),
                "status": "VERIFIED" if ok else "FAILED",
            })

        if emit_reports:
            REPORT_DIR.mkdir(parents=True, exist_ok=True)
            with (REPORT_DIR / "INTENT_ROUTING_MATRIX.csv").open("w", newline="", encoding="utf-8") as f:
                w = csv.DictWriter(f, fieldnames=["case_id", "category", "query", "expected_needs_tools", "actual_needs_tools", "actual_categories", "selected_tools", "status"])
                w.writeheader()
                w.writerows(pos_rows)
            with (REPORT_DIR / "NEGATIVE_ROUTING_RESULTS.csv").open("w", newline="", encoding="utf-8") as f:
                w = csv.DictWriter(f, fieldnames=["case_id", "query", "expected_needs_tools", "actual_needs_tools", "actual_categories", "selected_tools", "status"])
                w.writeheader()
                w.writerows(neg_rows)


def run_gateway_e2e_natural() -> None:
    print("\n=== PHASE E.1-C: GATEWAY E2E NATURAL-LANGUAGE SCENARIOS (C1, C2, C3 + SECURITY) ===")
    with tempfile.TemporaryDirectory(prefix="e1_gw_") as tmp:
        tp = Path(tmp)
        (tp / "README.md").write_text("# AI Studio 1.7.0\nVerified workspace README.", encoding="utf-8")
        db = tp / "gw.db"
        reg = PluginRegistry(db_path=db)
        _install_native(reg, tmp)
        # Keep studio-web-search denied initially to prove authorization remains independent!
        reg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
        gw = ToolGateway(db_path=db)
        rt = LocalAgentRuntime(gw, limits=AgentLimits(max_iterations=3, max_tool_calls=5))

        # C1: Research current local AI agent frameworks (routing succeeds, gateway still denies ungranted search)
        r_c1 = rt.run(
            "Research current local AI agent frameworks.",
            "qwen2.5-coder",
            lambda m, t, c: {"tool_calls": [{"name": "web_search", "arguments": {"query": "local AI agent frameworks"}}]} if len(m) == 1 else {"content": "Search permission denied as configured."},
            request_id="e1-c1",
        )
        c1_ok = (
            "web_search" in r_c1["routing"]["selected_tools"]
            and len(r_c1["executed_calls"]) == 1
            and r_c1["executed_calls"][0]["code"] == "PERMISSION_DENIED"
            and len(gw.list_activity(request_id="e1-c1")) == 1
        )
        check("E2E-C1 Research natural query routes to web_search & enforces independent gateway PERMISSION_DENIED + audit", c1_ok)

        # C2: Find recent news about Apple Silicon AI
        r_c2 = rt.run(
            "Find recent news about Apple Silicon AI.",
            "qwen2.5-coder",
            lambda m, t, c: {"tool_calls": [{"name": "news_search", "arguments": {"query": "Apple Silicon AI"}}]} if len(m) == 1 else {"content": "News permission denied as configured."},
            request_id="e1-c2",
        )
        c2_ok = (
            ("news_search" in r_c2["routing"]["selected_tools"] or "web_search" in r_c2["routing"]["selected_tools"])
            and len(r_c2["executed_calls"]) == 1
            and r_c2["executed_calls"][0]["code"] == "PERMISSION_DENIED"
            and len(gw.list_activity(request_id="e1-c2")) == 1
        )
        check("E2E-C2 News natural query routes to news_search/web_search & enforces gateway PERMISSION_DENIED + audit", c2_ok)

        # C3: Read the README in my project workspace (live local execution!)
        r_c3 = rt.run(
            "Read the README in my project workspace.",
            "qwen2.5-coder",
            lambda m, t, c: {"tool_calls": [{"name": "fs_read_file", "arguments": {"path": str(tp / "README.md")}}]} if len(m) == 1 else {"content": "Verified README content."},
            request_id="e1-c3",
        )
        c3_ok = (
            r_c3["status"] == "completed"
            and "fs_read_file" in r_c3["routing"]["selected_tools"]
            and len(r_c3["executed_calls"]) == 1
            and r_c3["executed_calls"][0]["ok"] is True
            and len(gw.list_activity(request_id="e1-c3")) == 1
        )
        check("E2E-C3 Natural workspace query routes to fs_read_file, reads README.md, and audits execution", c3_ok)

        # Conceptual query still selects 0 tools and blocks out-of-scope call
        r_neg = rt.run(
            "Explain workspace scheduling in operating systems.",
            "qwen2.5-coder",
            lambda m, t, c: {"tool_calls": [{"name": "fs_read_file", "arguments": {"path": str(tp / "README.md")}}]} if len(m) == 1 else {"content": "Blocked out of scope."},
            request_id="e1-neg-oos",
        )
        neg_ok = (
            r_neg["routing"]["selected_tools"] == []
            and len(r_neg["executed_calls"]) == 1
            and r_neg["executed_calls"][0]["code"] == "TOOL_OUT_OF_SCOPE"
            and len(gw.list_activity(request_id="e1-neg-oos")) == 1
        )
        check("E2E-NEG Conceptual workspace query selects 0 tools & rejects/audits TOOL_OUT_OF_SCOPE", neg_ok)


def run_calculator_parser_tests() -> None:
    print("\n=== PHASE E.1-D: CALCULATOR JSON PARSER UNIT TESTS (12 CASES) ===")
    cases = [
        ("CALC-01 valid 41/41 JSON", '{"total": 41, "passed": 41, "failures": []}', 0, True, "VERIFIED_JSON", 41, 0),
        ("CALC-02 valid partial pass", '{"total": 10, "passed": 8, "failures": ["a", "b"]}', 0, False, "VERIFIED_JSON", 8, 2),
        ("CALC-03 valid zero-test result", '{"total": 0, "passed": 0, "failures": []}', 0, True, "VERIFIED_JSON", 0, 0),
        ("CALC-04 malformed JSON", '{"total": 41, "passed": ', 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-05 missing fields", '{"total": 41, "passed": 41}', 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-06 wrong field types (bool/str)", '{"total": true, "passed": "41", "failures": []}', 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-07 negative counts", '{"total": -1, "passed": 0, "failures": []}', 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-08 passed > total", '{"total": 5, "passed": 6, "failures": []}', 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-09 inconsistent failures length", '{"total": 10, "passed": 10, "failures": ["x"]}', 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-10 non-zero exit despite valid JSON", '{"total": 41, "passed": 41, "failures": []}', 2, False, "EXECUTION_FAILED", 41, 1),
        ("CALC-11 empty output", "", 0, False, "PARSE_ERROR", 0, 0),
        ("CALC-12 unexpected extra output around JSON", 'DEBUG\n{"total": 41, "passed": 41, "failures": []}', 0, False, "PARSE_ERROR", 0, 0),
    ]
    for name, out, rc, exp_ok, exp_pstat, exp_pass, exp_fail in cases:
        res = parse_calculator_json_output(out, rc)
        ok = (
            res["ok"] == exp_ok
            and res["parser_status"] == exp_pstat
            and res["passed"] == exp_pass
            and res["failed"] == exp_fail
        )
        check(name, ok, f"got={res}")


def run_performance(emit_reports: bool) -> None:
    print("\n=== PHASE E.1-G: PERFORMANCE BENCHMARKS ===")
    rows = []
    with tempfile.TemporaryDirectory(prefix="e1_perf_") as tmp:
        db = Path(tmp) / "perf.db"
        reg = PluginRegistry(db_path=db)
        _install_native(reg, tmp)
        reg.set_permission("studio-filesystem", "local_file_read", "allow_plugin")
        gw = ToolGateway(db_path=db)
        tools = gw.discover_tools(only_enabled=True)

        t_r = []
        for _ in range(100):
            t0 = time.perf_counter()
            classify_intent_and_route("Research current local AI agent frameworks.", tools, max_tools=8)
            t_r.append((time.perf_counter() - t0) * 1000.0)
        p50_r, p95_r = round(statistics.median(t_r), 3), round(sorted(t_r)[94], 3)
        check("PERF-01 Intent routing p95 < 5 ms", p95_r < 5.0, f"p50={p50_r}ms p95={p95_r}ms")
        rows.append({"benchmark": "intent_routing_100x", "iterations": 100, "p50_ms": p50_r, "p95_ms": p95_r, "phase_e_p95_ms": 0.011, "threshold_ms": 5.0, "status": "VERIFIED" if p95_r < 5.0 else "FAILED"})

        t_d = []
        for _ in range(50):
            t0 = time.perf_counter()
            gw.discover_tools(only_enabled=True)
            t_d.append((time.perf_counter() - t0) * 1000.0)
        p50_d, p95_d = round(statistics.median(t_d), 3), round(sorted(t_d)[47], 3)
        check("PERF-02 Tool discovery p95 < 25 ms", p95_d < 25.0, f"p50={p50_d}ms p95={p95_d}ms")
        rows.append({"benchmark": "tool_discovery_50x", "iterations": 50, "p50_ms": p50_d, "p95_ms": p95_d, "phase_e_p95_ms": 9.163, "threshold_ms": 25.0, "status": "VERIFIED" if p95_d < 25.0 else "FAILED"})

        t_e = []
        for i in range(30):
            t0 = time.perf_counter()
            r = gw.execute_tool("fs_list_dir", {"path": tmp}, request_id=f"e1p-{i}")
            assert r["ok"] and r["audit_recorded"]
            t_e.append((time.perf_counter() - t0) * 1000.0)
        p50_e, p95_e = round(statistics.median(t_e), 3), round(sorted(t_e)[28], 3)
        check("PERF-03 Gateway execute + audit p95 < 50 ms", p95_e < 50.0, f"p50={p50_e}ms p95={p95_e}ms")
        rows.append({"benchmark": "gateway_execute_audit_30x", "iterations": 30, "p50_ms": p50_e, "p95_ms": p95_e, "phase_e_p95_ms": 3.929, "threshold_ms": 50.0, "status": "VERIFIED" if p95_e < 50.0 else "FAILED"})

        hub = MCPHub(db_path=db)
        t_m = []
        for _ in range(5):
            t0 = time.perf_counter()
            sr = hub.sync_server("studio-filesystem")
            assert sr["ok"]
            t_m.append((time.perf_counter() - t0) * 1000.0)
        p50_m, max_m = round(statistics.median(t_m), 3), round(max(t_m), 3)
        check("PERF-04 MCP stdio sync max < 2000 ms", max_m < 2000.0, f"p50={p50_m}ms max={max_m}ms")
        rows.append({"benchmark": "mcp_stdio_sync_5x", "iterations": 5, "p50_ms": p50_m, "p95_ms": max_m, "phase_e_p95_ms": 33.885, "threshold_ms": 2000.0, "status": "VERIFIED" if max_m < 2000.0 else "FAILED"})

    if emit_reports:
        REPORT_DIR.mkdir(parents=True, exist_ok=True)
        with (REPORT_DIR / "PERFORMANCE_RESULTS.csv").open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=["benchmark", "iterations", "p50_ms", "p95_ms", "phase_e_p95_ms", "threshold_ms", "status"])
            w.writeheader()
            w.writerows(rows)


def main() -> int:
    emit_reports = "--emit-reports" in sys.argv
    canon_before = sha256_file(CANONICAL_DB) if CANONICAL_DB.exists() else None
    cand_before = sha256_file(CANDIDATE_DB) if CANDIDATE_DB.exists() else None

    run_routing_matrix(emit_reports)
    run_gateway_e2e_natural()
    run_calculator_parser_tests()
    run_performance(emit_reports)

    canon_after = sha256_file(CANONICAL_DB) if CANONICAL_DB.exists() else None
    cand_after = sha256_file(CANDIDATE_DB) if CANDIDATE_DB.exists() else None
    check("ISO-01 Canonical registry/studio.db untouched", canon_before == canon_after)
    check("ISO-02 Candidate candidate/registry/studio.db untouched", cand_before == cand_after)

    print(f"\nPhase E.1 Suite Summary: {PASS} passed, {FAIL} failed (total {PASS + FAIL})")
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
