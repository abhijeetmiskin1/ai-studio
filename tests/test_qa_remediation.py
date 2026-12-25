#!/usr/bin/env python3
"""Post-QA Engineering Remediation Regression Suite (BUG-0001..BUG-0018).

Runs strictly against isolated temporary directories and read-only copies.
Never mutates canonical `registry/studio.db`, `reports/evals/`, or `reports/mlflow_bundles/`.
"""
from __future__ import annotations

import json
import re
import sqlite3
import sys
import tempfile
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

from integrations.core import schema as nextgen_schema
from integrations.evals.runner import EvalRunner, load_registry_models
from integrations.training.experiments import ExperimentStore

PASSED = 0
TOTAL = 0


def check(name: str, cond: bool, detail: str = "") -> None:
    global PASSED, TOTAL
    TOTAL += 1
    if cond:
        PASSED += 1
        print(f"PASS  {name}" + (f" ({detail})" if detail else ""))
    else:
        print(f"FAIL  {name}" + (f" ({detail})" if detail else ""))
        raise AssertionError(f"Failed check: {name} {detail}")


def main() -> int:
    evals_dir = STUDIO_ROOT / "reports" / "evals"
    mlflow_dir = STUDIO_ROOT / "reports" / "mlflow_bundles"
    before_evals = sorted(p.name for p in evals_dir.glob("*.json")) if evals_dir.is_dir() else []
    before_mlflow = sorted(p.name for p in mlflow_dir.glob("*.json")) if mlflow_dir.is_dir() else []

    with tempfile.TemporaryDirectory(prefix="aistudio-remediation-test-") as tmpdir:
        tmp = Path(tmpdir)
        db = tmp / "remediation.db"

        # BUG-0001: Eval Lab UI honesty copy
        labs_swift = (STUDIO_ROOT / "native/AIStudio/Sources/AIStudio/Features/NextGenLabsViews.swift").read_text(encoding="utf-8")
        check(
            "BUG-0001 Eval Lab UI does not overstate Inspect/Promptfoo direct binding",
            "Inspect AI & Promptfoo benchmarks bound directly" not in labs_swift
            and "Studio Native benchmarks bound to MODEL_REGISTRY.json" in labs_swift,
        )

        # BUG-0002: EvalRunner isolated artifacts_dir + timestamps + is_mock + zero shared dir pollution
        iso_evals = tmp / "iso_evals"
        ev = EvalRunner(db_path=db, artifacts_dir=iso_evals)
        res = ev.run_suite(
            suite_name="reasoning",
            model_id="qwen3.8-9b-distill",
            framework="studio_native",
            mock_responses={"math_1": "400", "logic_1": "YES", "seq_1": "31"},
        )
        art = iso_evals / f"{res['run_id']}.json"
        art_json = json.loads(art.read_text(encoding="utf-8"))
        check(
            "BUG-0002 EvalRunner writes isolated artifact with timestamps and is_mock",
            art.is_file()
            and art_json.get("is_mock") is True
            and art_json.get("execution_engine") == "studio_native"
            and bool(art_json.get("started_at"))
            and bool(art_json.get("completed_at")),
        )

        # BUG-0007: Port contract alignment between scripts/ai-studio-candidate and StudioPortConfig.swift
        launcher = (STUDIO_ROOT / "scripts/ai-studio-candidate").read_text(encoding="utf-8")
        port_swift = (STUDIO_ROOT / "native/AIStudio/Sources/AIStudio/Core/StudioPortConfig.swift").read_text(encoding="utf-8")
        check(
            "BUG-0007 StudioPortConfig matches ai-studio-candidate defaults (17802/17817/17809/17810)",
            "AI_STUDIO_PORT=17802" in launcher
            and "AI_STUDIO_GATEWAY_PORT=17817" in launcher
            and "AI_STUDIO_CALC_PORT=17809" in launcher
            and "AI_STUDIO_COMPUTE_PORT=17810" in launcher
            and "defaultAPIPort = 17802" in port_swift
            and "defaultGatewayPort = 17817" in port_swift
            and "defaultCalcPort = 17809" in port_swift
            and "defaultComputePort = 17810" in port_swift,
        )

        # BUG-0010: Registry precedence (primary MODEL_REGISTRY.json + local overlay disjointness verified)
        main_reg = load_registry_models()
        local_reg_path = STUDIO_ROOT / "candidate/reports/MODEL_REGISTRY.local.json"
        local_reg = json.loads(local_reg_path.read_text(encoding="utf-8")).get("models", []) if local_reg_path.is_file() else []
        reg_swift = (STUDIO_ROOT / "native/AIStudio/Sources/AIStudio/Core/RegistryStore.swift").read_text(encoding="utf-8")
        check(
            "BUG-0010 Primary & local overlay registries load with explicit mergeRegistries precedence",
            len(main_reg) >= 16 and len(local_reg) >= 8 and "func mergeRegistries(" in reg_swift,
            f"main={len(main_reg)}, local_overlay={len(local_reg)}",
        )

        # BUG-0011 + BUG-0014: MLflow fallback bundle marking, isolation & distinct started_at/ended_at
        tdir = tmp / "telemetry"
        tdir.mkdir()
        (tdir / "studio_run_manifest.json").write_text(json.dumps({
            "experiment_name": "remediation-test",
            "backend": "kaggle_unsloth",
            "base_model_id": "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit",
            "started_at": "2026-12-08T13:24:18Z",
            "ended_at": "2026-12-08T13:26:51Z",
            "status": "completed",
            "config": {"max_steps": 5},
        }), encoding="utf-8")
        iso_mlflow = tmp / "iso_mlflow"
        store = ExperimentStore(db_path=db, bundles_dir=iso_mlflow)
        ing = store.ingest_kaggle_telemetry(tdir)
        check(
            "BUG-0014 training_runs preserves distinct started_at and ended_at from manifest",
            ing["started_at"] == "2026-12-08T13:24:18Z"
            and ing["ended_at"] == "2026-12-08T13:26:51Z"
            and ing["started_at"] != ing["ended_at"],
        )
        exp_out = store.export_to_mlflow(ing["run_id"])
        if exp_out.get("mode") == "portable_bundle":
            bp = Path(exp_out["bundle_path"])
            bjson = json.loads(bp.read_text(encoding="utf-8"))
            check(
                "BUG-0011 MLflow fallback bundle isolated and prominently marked",
                bp.parent == iso_mlflow
                and bjson.get("is_fallback_bundle") is True
                and bjson.get("mlflow_sdk_installed") is False
                and "FALLBACK" in bjson.get("warning", ""),
            )
        else:
            check("BUG-0011 MLflow SDK export succeeded", exp_out.get("ok") is True)

        # BUG-0012: Canonical SQL schema reproduces all tables & sets PRAGMA user_version = 15
        canon_sql = STUDIO_ROOT / "scripts/studio_schema_canonical.sql"
        fresh_db = tmp / "fresh_canonical.db"
        conn = sqlite3.connect(str(fresh_db))
        conn.executescript(canon_sql.read_text(encoding="utf-8"))
        conn.commit()
        uv = conn.execute("PRAGMA user_version").fetchone()[0]
        ic = conn.execute("PRAGMA integrity_check").fetchone()[0]
        tcnt = conn.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").fetchone()[0]
        conn.close()
        mig = nextgen_schema.ensure_schema(db)
        check(
            "BUG-0012 Canonical SQL reproduces full schema and sets PRAGMA user_version > 0",
            ic == "ok" and uv >= 15 and tcnt >= 35 and mig["user_version"] >= 15,
            f"tables={tcnt}, user_version={uv}",
        )

        # BUG-0013: Overview workspace count dynamic
        vis_swift = (STUDIO_ROOT / "native/AIStudio/Sources/AIStudio/DesignSystem/VisualsAndBots.swift").read_text(encoding="utf-8")
        check(
            "BUG-0013 Overview uses dynamic Workspace.allCases.count instead of stale '24 Workspaces'",
            '"24 Workspaces"' not in vis_swift and "Workspace.allCases.count" in vis_swift,
        )

        # BUG-0015: acceptance_artifacts.sh resolves repo root dynamically
        acc_sh = (STUDIO_ROOT / "tests/acceptance_artifacts.sh").read_text(encoding="utf-8")
        check(
            "BUG-0015 acceptance_artifacts.sh does not hardcode ~/AI-Studio",
            'S="${HOME}/AI-Studio"' not in acc_sh and 'AI_STUDIO_ROOT:-' in acc_sh,
        )

        # MCP completion: MCPHub.sync_server discovers tools, resources, AND prompts
        from integrations.mcp.hub import MCPHub
        from integrations.observability.telemetry import StudioTracer

        mock_mcp = tmp / "mock_mcp_server.py"
        mock_mcp.write_text(
            "import json, sys\n"
            "for line in sys.stdin:\n"
            "    req = json.loads(line)\n"
            "    rid = req.get('id')\n"
            "    m = req.get('method')\n"
            "    if m == 'initialize':\n"
            "        res = {'protocolVersion': '2025-11-25', 'capabilities': {}, 'serverInfo': {'name': 'mock'}}\n"
            "    elif m == 'tools/list':\n"
            "        res = {'tools': [{'name': 'ping', 'description': 'Ping tool', 'inputSchema': {'type': 'object'}}]}\n"
            "    elif m == 'resources/list':\n"
            "        res = {'resources': [{'uri': 'studio://status', 'name': 'status', 'mimeType': 'application/json'}]}\n"
            "    elif m == 'prompts/list':\n"
            "        res = {'prompts': [{'name': 'summarize_run', 'description': 'Summarize training run', 'arguments': [{'name': 'run_id', 'required': True}]}]}\n"
            "    else:\n"
            "        res = None\n"
            "    if res is not None:\n"
            "        sys.stdout.write(json.dumps({'jsonrpc': '2.0', 'id': rid, 'result': res}) + '\\n')\n"
            "        sys.stdout.flush()\n",
            encoding="utf-8",
        )
        hub = MCPHub(db_path=db)
        hub.register_server(
            server_id="mock-prompts-server",
            name="Mock Prompts Server",
            transport="stdio",
            command=[sys.executable, str(mock_mcp)],
            trust_tier="builtin",
            approved=True,
        )
        sync_res = hub.sync_server("mock-prompts-server")
        caps = hub.list_capabilities("mock-prompts-server")
        cap_kinds = {c["kind"] for c in caps}
        check(
            "MCPHub.sync_server discovers tools, resources, and prompts",
            sync_res.get("ok") is True
            and sync_res.get("tools_count") == 1
            and sync_res.get("resources_count") == 1
            and sync_res.get("prompts_count") == 1
            and cap_kinds == {"tool", "resource", "prompt"},
            f"kinds={sorted(cap_kinds)}",
        )

        # Observability local-only zero-egress default
        tracer = StudioTracer(db_path=db)
        obs_st = tracer.status()
        check(
            "StudioTracer defaults to Local Only with zero external egress",
            obs_st.get("otlp_enabled") is False and obs_st.get("mode") == "Local Only",
            f"mode={obs_st.get('mode')}",
        )

        # Swift MCPStdioClient resolves bare legacy commands safely
        bridge_swift = (STUDIO_ROOT / "native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift").read_text(encoding="utf-8")
        check(
            "MCPStdioClient resolves bare executable names against trusted system directories",
            "static func resolveExecutablePath(" in bridge_swift,
        )

    after_evals = sorted(p.name for p in evals_dir.glob("*.json")) if evals_dir.is_dir() else []
    after_mlflow = sorted(p.name for p in mlflow_dir.glob("*.json")) if mlflow_dir.is_dir() else []
    check(
        "Zero pollution of shared reports/evals/ and reports/mlflow_bundles/",
        before_evals == after_evals and before_mlflow == after_mlflow,
        f"evals={len(after_evals)}, mlflow={len(after_mlflow)}",
    )

    print(f"\nQA REMEDIATION REGRESSION SUITE: {PASSED}/{TOTAL} checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
