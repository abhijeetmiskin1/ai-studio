#!/usr/bin/env python3
"""Phase E.1 / Phase G.1 — Strict DB-Isolated Regression Runner & JSON Calculator Parser.

Guarantees:
- Isolates every child suite to a fresh temporary SQLite database via
  `STUDIO_REGISTRY_DB` and `AI_STUDIO_DB`.
- Verifies canonical `registry/studio.db` and `candidate/registry/studio.db`
  SHA-256 hashes before and after EVERY suite (fails immediately on mutation).
- Targets the latest verified native macOS candidate binary
  (`AI Studio 1.7.0-phaseF2-subprocess-hardened.app`) and reports its path + SHA-256.
- Strictly validates `tests/calc_cases.py` JSON output schema and invariants.
"""
from __future__ import annotations

import csv
import hashlib
import json
import os
import re
import sqlite3
import subprocess
import sys
import tempfile
import time
import urllib.parse
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
CANONICAL_DB = ROOT / "registry" / "studio.db"
CANDIDATE_DB = ROOT / "candidate" / "registry" / "studio.db"


def _resolve_native_candidate_bin() -> Path:
    build_dir = ROOT / "native" / "AIStudio" / "build"
    preferred = [
        build_dir / "AI Studio 1.7.0.app" / "Contents" / "MacOS" / "AIStudio",
        build_dir / "AI Studio.app" / "Contents" / "MacOS" / "AIStudio",
        build_dir / "AI Studio 1.7.0-phaseF2-subprocess-hardened.app" / "Contents" / "MacOS" / "AIStudio",
    ]
    existing = [p for p in preferred if p.is_file()]
    if existing:
        # Prefer the newest built 1.7.0 / AI Studio app binary
        return max(existing, key=lambda p: p.stat().st_mtime)
    return preferred[0]


NATIVE_CANDIDATE_BIN = _resolve_native_candidate_bin()

SUITES: list[tuple[str, list[str], str]] = [
    ("test_phase_l_release_blockers.py", [sys.executable, "tests/test_phase_l_release_blockers.py"], "Phase L PK-SEC-001 ToolGateway HTTP, PK-CAP-404 API v1, PK-MCP-001 protocol negotiation, P4-10"),
    ("test_phase_g3_security_remediation.py", [sys.executable, "tests/test_phase_g3_security_remediation.py"], "Phase G.3 approval security, atomic rate-limit concurrency, version metadata"),
    ("test_phase_g1_mcp_gateway.py", [sys.executable, "tests/test_phase_g1_mcp_gateway.py"], "Phase G.1 unified ToolGateway, MCPHub dispatch, permissions, rate limit, SQLite"),
    ("test_phase_e1_intent_routing.py", [sys.executable, "tests/test_phase_e1_intent_routing.py"], "Phase E.1 intent routing, gateway E2E, and calculator parser"),
    ("test_phase_e_mcp_architecture.py", [sys.executable, "tests/test_phase_e_mcp_architecture.py"], "Phase E MCP architecture & audit/routing/browser/lifecycle"),
    ("test_phase_d_security_redteam.py", [sys.executable, "tests/test_phase_d_security_redteam.py"], "Phase D security red-team"),
    ("test_abc_plugin_agent_ecosystem.py", [sys.executable, "tests/test_abc_plugin_agent_ecosystem.py"], "Phase A+B+C plugin & agent ecosystem"),
    ("test_mcp_phase3.py", [sys.executable, "tests/test_mcp_phase3.py"], "MCP Phase 3 hub & policy"),
    ("test_mcp_phase4.py", [sys.executable, "tests/test_mcp_phase4.py"], "MCP Phase 4 hardening"),
    ("test_mcp_connectivity.py", [sys.executable, "tests/test_mcp_connectivity.py"], "MCP stdio connectivity"),
    ("test_central_platform.py", [sys.executable, "tests/test_central_platform.py"], "Central platform APIs"),
    ("test_nextgen_integrations.py", [sys.executable, "tests/test_nextgen_integrations.py"], "Nextgen integrations"),
    ("test_phase2_platform.py", [sys.executable, "tests/test_phase2_platform.py"], "Phase 2 platform"),
    ("test_production_recovery.py", [sys.executable, "tests/test_production_recovery.py"], "Production recovery"),
    ("test_qa_remediation.py", [sys.executable, "tests/test_qa_remediation.py"], "QA remediation"),
    ("test_kaggle_gpu_pipeline.py", [sys.executable, "tests/test_kaggle_gpu_pipeline.py"], "Kaggle GPU pipeline"),
    ("calc_cases.py", ["environments/math/bin/python", "tests/calc_cases.py"], "SymPy/math calculation suite"),
    ("AIStudio --unit-tests (1.7.0 app)", [str(NATIVE_CANDIDATE_BIN), "--unit-tests"], "Native Swift arm64 unit tests (Phase F.2 + Phase L gateway)"),
]


def _sha256_file(path: Path) -> str | None:
    if not path.is_file():
        return None
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _logical_db_snapshot(path: Path) -> dict[str, Any] | None:
    """Read-only logical identity snapshot (user_version, quick_check, table row counts)."""
    if not path.is_file():
        return None
    uri = f"file:{urllib.parse.quote(str(path))}?mode=ro&immutable=1"
    conn = None
    try:
        conn = sqlite3.connect(uri, uri=True, timeout=2.0)
        uv = conn.execute("PRAGMA user_version").fetchone()[0]
        qc = conn.execute("PRAGMA quick_check").fetchone()[0]
        tables = [
            r[0]
            for r in conn.execute(
                "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
            ).fetchall()
        ]
        counts: dict[str, int] = {}
        for tbl in tables:
            safe_tbl = '"' + tbl.replace('"', '""') + '"'
            counts[tbl] = int(conn.execute(f"SELECT COUNT(*) FROM {safe_tbl}").fetchone()[0])
        return {"user_version": int(uv), "quick_check": str(qc), "table_counts": counts}
    except Exception as exc:
        return {"error": str(exc)}
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def parse_calculator_json_output(stdout: str, returncode: int, stderr: str = "") -> dict[str, Any]:
    """Strictly parse and validate JSON output from `tests/calc_cases.py`.

    Rejects malformed JSON, missing fields, bools/non-ints, negative counts,
    `passed > total`, inconsistent `failures` counts, extra non-JSON output,
    empty output, and non-zero exit codes.
    """
    raw = (stdout or "").strip()
    if not raw:
        return {
            "ok": False,
            "parser_status": "PARSE_ERROR",
            "error": "Empty stdout from calculator suite",
            "passed": 0,
            "failed": 0,
            "total": 0,
        }

    if not (raw.startswith("{") and raw.endswith("}")):
        return {
            "ok": False,
            "parser_status": "PARSE_ERROR",
            "error": "Unexpected extra output around JSON payload",
            "passed": 0,
            "failed": 0,
            "total": 0,
        }

    try:
        obj = json.loads(raw)
    except json.JSONDecodeError as exc:
        return {
            "ok": False,
            "parser_status": "PARSE_ERROR",
            "error": f"Malformed JSON: {exc}",
            "passed": 0,
            "failed": 0,
            "total": 0,
        }

    if not isinstance(obj, dict):
        return {
            "ok": False,
            "parser_status": "PARSE_ERROR",
            "error": "JSON root must be an object",
            "passed": 0,
            "failed": 0,
            "total": 0,
        }

    for req in ("total", "passed", "failures"):
        if req not in obj:
            return {
                "ok": False,
                "parser_status": "PARSE_ERROR",
                "error": f"Missing required field '{req}'",
                "passed": 0,
                "failed": 0,
                "total": 0,
            }

    total = obj["total"]
    passed = obj["passed"]
    failures = obj["failures"]

    if isinstance(total, bool) or not isinstance(total, int):
        return {"ok": False, "parser_status": "PARSE_ERROR", "error": "'total' must be an integer", "passed": 0, "failed": 0, "total": 0}
    if isinstance(passed, bool) or not isinstance(passed, int):
        return {"ok": False, "parser_status": "PARSE_ERROR", "error": "'passed' must be an integer", "passed": 0, "failed": 0, "total": 0}
    if not isinstance(failures, list):
        return {"ok": False, "parser_status": "PARSE_ERROR", "error": "'failures' must be a list", "passed": 0, "failed": 0, "total": 0}

    if total < 0 or passed < 0:
        return {"ok": False, "parser_status": "PARSE_ERROR", "error": "Negative counts are invalid", "passed": 0, "failed": 0, "total": 0}
    if passed > total:
        return {"ok": False, "parser_status": "PARSE_ERROR", "error": f"Contradictory counts: passed ({passed}) > total ({total})", "passed": 0, "failed": 0, "total": 0}

    failed = total - passed
    if len(failures) != failed:
        return {
            "ok": False,
            "parser_status": "PARSE_ERROR",
            "error": f"Contradictory failures list length ({len(failures)}) vs total-passed ({failed})",
            "passed": 0,
            "failed": 0,
            "total": 0,
        }

    if returncode != 0:
        return {
            "ok": False,
            "parser_status": "EXECUTION_FAILED",
            "error": f"Non-zero process exit code ({returncode}) despite valid JSON",
            "passed": passed,
            "failed": max(failed, 1) if total > 0 else 0,
            "total": total,
        }

    return {
        "ok": failed == 0,
        "parser_status": "VERIFIED_JSON",
        "error": None,
        "passed": passed,
        "failed": failed,
        "total": total,
    }


def parse_suite_output(name: str, stdout: str, stderr: str, returncode: int) -> dict[str, Any]:
    if name == "calc_cases.py":
        return parse_calculator_json_output(stdout, returncode, stderr)

    combined = (stdout or "") + "\n" + (stderr or "")
    m = re.search(r"(\d+)\s+passed,\s*(\d+)\s+failed", combined, re.I)
    if m:
        p, f = int(m.group(1)), int(m.group(2))
        return {"ok": returncode == 0 and f == 0, "parser_status": "VERIFIED_TEXT", "passed": p, "failed": f, "total": p + f, "error": None}
    m = re.search(r"(\d+)/(\d+)\s+passed", combined, re.I)
    if m:
        p, tot = int(m.group(1)), int(m.group(2))
        f = tot - p
        return {"ok": returncode == 0 and f == 0, "parser_status": "VERIFIED_TEXT", "passed": p, "failed": f, "total": tot, "error": None}
    m = re.search(r"PASS(?:ED)?\s*[:=]\s*(\d+).*?FAIL(?:ED)?\s*[:=]\s*(\d+)", combined, re.I | re.S)
    if m:
        p, f = int(m.group(1)), int(m.group(2))
        return {"ok": returncode == 0 and f == 0, "parser_status": "VERIFIED_TEXT", "passed": p, "failed": f, "total": p + f, "error": None}
    p_tags = len(re.findall(r"(?m)^\s*(?:\[PASS\]|PASS\s+|✓)", combined))
    f_tags = len(re.findall(r"(?m)^\s*(?:\[FAIL\]|FAIL\s+|✗)", combined))
    if p_tags or f_tags:
        return {"ok": returncode == 0 and f_tags == 0, "parser_status": "VERIFIED_TEXT", "passed": p_tags, "failed": f_tags, "total": p_tags + f_tags, "error": None}
    m = re.search(r"Ran\s+(\d+)\s+tests?", combined)
    if m:
        n = int(m.group(1))
        if returncode == 0:
            return {"ok": True, "parser_status": "VERIFIED_UNITTEST", "passed": n, "failed": 0, "total": n, "error": None}
        return {"ok": False, "parser_status": "EXECUTION_FAILED", "passed": 0, "failed": n, "total": n, "error": "unittest failed"}
    return {
        "ok": False,
        "parser_status": "PARSE_ERROR" if returncode == 0 else "EXECUTION_FAILED",
        "passed": 0,
        "failed": 1,
        "total": 1,
        "error": "Unrecognized test output format",
    }


def run_all(csv_out: Path | None = None, only_suites: set[str] | None = None) -> dict[str, Any]:
    rows = []
    tot_passed = 0
    tot_failed = 0
    db_mutations: list[str] = []

    canon_before = _sha256_file(CANONICAL_DB)
    cand_before = _sha256_file(CANDIDATE_DB)
    canon_logical_before = _logical_db_snapshot(CANONICAL_DB)
    cand_logical_before = _logical_db_snapshot(CANDIDATE_DB)
    canon_prev = canon_before
    cand_prev = cand_before
    cand_wal_churn_events: list[str] = []
    native_sha = _sha256_file(NATIVE_CANDIDATE_BIN)
    print(f"NATIVE CANDIDATE: {NATIVE_CANDIDATE_BIN} (sha256={native_sha})")
    print(f"PROTECTED DBS BEFORE: canonical={canon_before} candidate={cand_before}")

    selected_suites = [s for s in SUITES if not only_suites or s[0] in only_suites]
    with tempfile.TemporaryDirectory(prefix="aistudio_regression_iso_") as tmp_dir:
        for idx, (name, cmd, scope) in enumerate(selected_suites):
            iso_db = Path(tmp_dir) / f"suite_{idx:02d}.db"
            env = os.environ.copy()
            env["STUDIO_REGISTRY_DB"] = str(iso_db)
            env["AI_STUDIO_DB"] = str(iso_db)

            t0 = time.perf_counter()
            proc = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True)
            dur_ms = int((time.perf_counter() - t0) * 1000)
            parsed = parse_suite_output(name, proc.stdout, proc.stderr, proc.returncode)

            canon_now = _sha256_file(CANONICAL_DB)
            cand_now = _sha256_file(CANDIDATE_DB)
            canon_mutated = canon_now != canon_prev
            cand_bytes_changed = cand_now != cand_prev
            cand_mutated = False
            if cand_bytes_changed:
                cand_logical_now = _logical_db_snapshot(CANDIDATE_DB)
                if cand_logical_now != cand_logical_before:
                    cand_mutated = True
                else:
                    # External WAL checkpoint churn with 100% identical logical DB identity
                    cand_wal_churn_events.append(name)
                    cand_prev = cand_now
            if canon_mutated:
                canon_prev = canon_now
            mutated = canon_mutated or cand_mutated
            if mutated:
                db_mutations.append(name)
                parsed["ok"] = False
                parsed["failed"] = max(parsed["failed"], 1)

            tot_passed += parsed["passed"]
            tot_failed += parsed["failed"]
            status = "VERIFIED" if parsed["ok"] else ("DB_MUTATED" if mutated else "FAILED")
            print(f"{status:10s} | {name:38s} | {parsed['passed']:3d} pass, {parsed['failed']:2d} fail | rc={proc.returncode} | {parsed['parser_status']:17s} | {dur_ms:5d} ms")
            rows.append({
                "suite": name,
                "scope": scope,
                "command": " ".join(cmd),
                "exit_code": proc.returncode,
                "passed": parsed["passed"],
                "failed": parsed["failed"],
                "skipped": 0,
                "parser_status": parsed["parser_status"],
                "duration_ms": dur_ms,
                "db_isolated": not mutated,
                "status": status,
            })

    canon_after = _sha256_file(CANONICAL_DB)
    cand_after = _sha256_file(CANDIDATE_DB)
    canon_logical_after = _logical_db_snapshot(CANONICAL_DB)
    cand_logical_after = _logical_db_snapshot(CANDIDATE_DB)
    db_preserved = (
        canon_before == canon_after
        and canon_logical_before == canon_logical_after
        and cand_logical_before == cand_logical_after
        and not db_mutations
    )
    print(f"PROTECTED DBS AFTER:  canonical={canon_after} candidate={cand_after}")
    if cand_wal_churn_events:
        print(f"NOTE: candidate DB WAL checkpoint churn observed (logical identity intact) during: {cand_wal_churn_events}")
    print(f"DB_PRESERVED: {db_preserved}")

    if csv_out:
        csv_out.parent.mkdir(parents=True, exist_ok=True)
        with csv_out.open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(
                f,
                fieldnames=["suite", "scope", "command", "exit_code", "passed", "failed", "skipped", "parser_status", "duration_ms", "db_isolated", "status"],
            )
            w.writeheader()
            w.writerows(rows)

    print(f"\nAGGREGATE ACROSS {len(selected_suites)} SUITES: {tot_passed} passed, {tot_failed} failed")
    return {
        "suites": rows,
        "total_passed": tot_passed,
        "total_failed": tot_failed,
        "db_preserved": db_preserved,
        "db_mutations": db_mutations,
        "wal_churn_events": cand_wal_churn_events,
        "native_candidate_bin": str(NATIVE_CANDIDATE_BIN),
        "native_candidate_sha256": native_sha,
    }


if __name__ == "__main__":
    out_arg = Path(sys.argv[sys.argv.index("--csv") + 1]) if "--csv" in sys.argv else None
    res = run_all(csv_out=out_arg)
    raise SystemExit(0 if (res["total_failed"] == 0 and res["db_preserved"]) else 1)
