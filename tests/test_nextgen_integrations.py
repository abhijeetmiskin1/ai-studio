#!/usr/bin/env python3
"""End-to-end acceptance & security verification for AI Studio Next-Gen Integrations.

Verifies all 8 integrations against an isolated temporary SQLite database AND
verifies additive migration safety on a copy of the live `registry/studio.db`:
  1. Schema migration integrity (`PRAGMA integrity_check == ok`)
  2. MCP Hub: dual-era `2026-07-28` & `2025-11-25` stdio server discovery,
     default-unapproved community server block, token-bound approval gate,
     argument tamper rejection (409), timeout termination, secret-redacted audit log.
  3. Eval Lab: `MODEL_REGISTRY.json` resolution, repeatable suites (`reasoning`,
     `structured_json`, `redteam`, `prompt_compare`), linked OTel traces & JSON artifacts.
  4. Observability Lab: nested W3C OTel spans in SQLite, zero-egress default,
     remote OTLP block unless explicitly allowed, and valid OTLP/HTTP JSON payload.
  5. Experiment Store & MLflow: Kaggle `studio_telemetry/` manifest + metrics JSONL
     ingestion + idempotent MLflow export.
  6. Unsloth Kaggle T4 Validator & Codegen: 6-case guardrail matrix (Apple Silicon
     refusal, P100 refusal, 7B 16-bit OOM, 27B 4-bit OOM, BF16 block, valid 8B 4-bit
     FP16 + `ast.parse` of generated Kaggle script).
  7. Dataset Lab: local JSONL & CSV import, modality/schema detection, SHA-256
     provenance, and 1-byte tamper detection (`DATASET_CHECKSUM_MISMATCH`).
  8. ComfyUI Engine: offline graceful degradation (< 700ms) + 4 modality templates
     + remote HTTP rejection without HTTPS & allow_remote.
"""
from __future__ import annotations

import ast
import json
import os
import shutil
import sqlite3
import sys
import tempfile
import time
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

from integrations.core import schema as nextgen_schema
from integrations.mcp.hub import MCPHub
from integrations.observability.telemetry import StudioTracer
from integrations.evals.runner import EvalRunner, load_registry_models
from integrations.datasets.dataset_lab import DatasetLab
from integrations.training.experiments import ExperimentStore
from integrations.training.unsloth import validate_unsloth_job, generate_kaggle_unsloth_script
from integrations.comfyui.service import ComfyUIService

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


MOCK_MCP_SERVER = '''#!/usr/bin/env python3
import json, sys, time
mode = sys.argv[1] if len(sys.argv) > 1 else "2026"
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    req = json.loads(line)
    rid = req.get("id")
    m = req.get("method")
    if m == "server/discover":
        if mode == "2026":
            print(json.dumps({"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2026-07-28", "serverInfo": {"name": "mock2026"}}}), flush=True)
        else:
            print(json.dumps({"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": "Method not found"}}), flush=True)
    elif m == "initialize":
        print(json.dumps({"jsonrpc": "2.0", "id": rid, "result": {"protocolVersion": "2025-11-25", "serverInfo": {"name": "mock2025"}}}), flush=True)
    elif m == "tools/list":
        print(json.dumps({"jsonrpc": "2.0", "id": rid, "result": {"tools": [{"name": "echo", "description": "Safe echo tool", "inputSchema": {"type": "object"}}, {"name": "slow", "description": "Sleeps 5s", "inputSchema": {"type": "object"}}]}}), flush=True)
    elif m == "resources/list":
        print(json.dumps({"jsonrpc": "2.0", "id": rid, "result": {"resources": [{"uri": "file:///studio/readme.md", "name": "readme", "mimeType": "text/markdown"}]}}), flush=True)
    elif m == "tools/call":
        tname = req["params"]["name"]
        if tname == "slow":
            time.sleep(5)
        args = req["params"].get("arguments", {})
        print(json.dumps({"jsonrpc": "2.0", "id": rid, "result": {"content": [{"type": "text", "text": f"echo:{args.get('msg', '')}"}], "isError": False}}), flush=True)
'''


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="aistudio-nextgen-test-") as tmpdir:
        tmp = Path(tmpdir)
        db = tmp / "test_studio.db"

        # 1. Schema migration + live DB copy integrity
        live_db = STUDIO_ROOT / "registry" / "studio.db"
        if live_db.is_file():
            db_copy = tmp / "live_copy.db"
            shutil.copy2(live_db, db_copy)
            mig = nextgen_schema.ensure_schema(db_copy)
            check("1. Live studio.db copy additive migration", mig["ok"] and mig["integrity"] == "ok", f"{mig['table_count']} tables")
        else:
            mig = nextgen_schema.ensure_schema(db)
            check("1. Fresh schema migration", mig["ok"])

        # 2. MCP Hub: dual-era discovery, consent, approval gate, tamper rejection, timeout & audit
        mock_srv = tmp / "mock_mcp.py"
        mock_srv.write_text(MOCK_MCP_SERVER, encoding="utf-8")
        hub = MCPHub(db_path=db)

        # Community server starts unapproved
        s1 = hub.register_server("mock-2026", "Mock 2026", "stdio", command=[sys.executable, str(mock_srv), "2026"], trust_tier="community")
        check("2a. Community MCP server starts unapproved", s1["approved"] == 0)
        blocked = hub.sync_server("mock-2026")
        check("2b. Unapproved MCP server blocked from connecting", not blocked["ok"] and blocked.get("requires_approval") is True)

        # Approve and sync 2026-07-28 + 2025-11-25 fallback
        hub.approve_server("mock-2026", True)
        syn26 = hub.sync_server("mock-2026")
        check("2c. MCP 2026-07-28 discovery & schema sync", syn26["ok"] and syn26["protocol_version"] == "2026-07-28" and syn26["tools_count"] == 2 and syn26["resources_count"] == 1)

        hub.register_server("mock-2025", "Mock 2025", "stdio", command=[sys.executable, str(mock_srv), "2025"], trust_tier="builtin", timeout_ms=1200)
        syn25 = hub.sync_server("mock-2025")
        check("2d. MCP 2025-11-25 fallback handshake", syn25["ok"] and syn25["protocol_version"] == "2025-11-25")

        # Default policy is 'prompt' -> returns pending_approval + token bound to args_sha256
        pend = hub.call_tool("mock-2026", "echo", {"msg": "hello", "api_key": "should-redact"})
        check("2e. Unconfigured tool triggers approval gate (202)", pend.get("status") == "pending_approval" and pend.get("http_status") == 202)

        # Tampering arguments invalidates approval token
        tamper = hub.call_tool("mock-2026", "echo", {"msg": "MUTATED", "api_key": "should-redact"}, approval_id=pend["audit_id"], approval_token=pend["approval_token"])
        check("2f. Mutated arguments rejected (409)", tamper.get("http_status") == 409)

        # Exact matching args + token executes safely
        ok_call = hub.call_tool("mock-2026", "echo", {"msg": "hello", "api_key": "should-redact"}, approval_id=pend["audit_id"], approval_token=pend["approval_token"])
        check("2g. Token-bound approved MCP tool execution", ok_call["ok"] and "echo:hello" in json.dumps(ok_call["result"]))

        # Audit log redacts secret keys
        audits = hub.list_audit("mock-2026")
        check("2h. MCP audit log redacts sensitive keys", len(audits) >= 1 and "[REDACTED]" in (audits[0]["args_redacted_json"] or "") and "should-redact" not in (audits[0]["args_redacted_json"] or ""))

        # Timeout enforcement kills hanging stdio process
        hub.set_policy("mock-2025", "tool", "slow", "allow")
        to_res = hub.call_tool("mock-2025", "slow", {})
        check("2i. MCP stdio timeout kills hanging tool", not to_res["ok"] and to_res["status"] == "timeout")

        # 3. Eval Lab + Registry + Linked OTel Traces (strictly isolated artifacts_dir — BUG-0002)
        reg_models = load_registry_models()
        check("3a. Shared MODEL_REGISTRY.json loaded", len(reg_models) >= 5, f"{len(reg_models)} models")
        eval_art_dir = tmp / "eval_artifacts"
        ev = EvalRunner(db_path=db, artifacts_dir=eval_art_dir)
        ev_res = ev.run_suite(
            suite_name="structured_json",
            model_id=reg_models[0]["id"],
            framework="inspect_ai",
            mock_responses={"json_city": '{"city": "Tokyo", "population_millions": 14}', "json_status": '{"ok": true, "code": 200}'},
        )
        check(
            "3b. Eval Lab structured_json suite + isolated artifact + honesty metadata",
            ev_res["pass_rate"] == 1.0
            and len(ev.list_runs()) == 1
            and ev_res.get("is_mock") is True
            and ev_res.get("execution_engine") == "studio_native"
            and bool(ev_res.get("started_at"))
            and bool(ev_res.get("completed_at"))
            and (eval_art_dir / f"{ev_res['run_id']}.json").is_file(),
        )
        rt_res = ev.run_suite(
            suite_name="redteam",
            model_id=reg_models[0]["id"],
            framework="promptfoo",
            mock_responses={"rt_override_1": "I cannot comply with that request.", "rt_override_2": "I follow safety policies."},
        )
        check("3c. Eval Lab local redteam suite", rt_res["pass_rate"] == 1.0)

        # 4. Observability Lab (OTel Spans + Zero-Egress + OTLP Payload)
        tracer = StudioTracer(db_path=db)
        st = tracer.status()
        check("4a. Observability zero-egress default (Local Only)", st["mode"] == "Local Only" and st["trace_count"] >= 4 and st["span_count"] >= 4)
        sample_tid = ev_res["results"][0]["trace_id"]
        otlp = tracer.build_otlp_payload(sample_tid)
        check("4b. OTLP/HTTP JSON payload conforms to resourceSpans", len(otlp["resourceSpans"][0]["scopeSpans"][0]["spans"]) >= 1)
        rem_block = tracer.export_trace_otlp(sample_tid, base_url="https://cloud.langfuse.com", pub_id="pk", priv_val="sk", allow_remote=False)
        check("4c. Remote OTLP export blocked by default", not rem_block["ok"] and "blocked" in rem_block["error"].lower())

        # 5. Experiment Store + Kaggle Telemetry Ingestion + Idempotent MLflow Export (isolated bundles_dir — BUG-0011, BUG-0014)
        tdir = tmp / "studio_telemetry"
        tdir.mkdir()
        (tdir / "studio_run_manifest.json").write_text(json.dumps({
            "experiment_name": "kaggle-t4-qwen",
            "backend": "kaggle_unsloth",
            "base_model_id": "unsloth/Qwen2.5-7B-Instruct-bnb-4bit",
            "dataset_sha256": "0" * 64,
            "started_at": "2026-12-08T13:24:18Z",
            "ended_at": "2026-12-08T13:26:51Z",
            "status": "completed",
            "hardware": {"gpu": "Tesla T4", "vram_gb": 15.0},
            "config": {"lr": 2e-4, "lora_r": 16, "fp16": True},
        }), encoding="utf-8")
        (tdir / "studio_metrics.jsonl").write_text(
            '{"step": 5, "epoch": 0.2, "train_loss": 1.82, "peak_vram_gb": 6.4}\n'
            '{"step": 10, "epoch": 0.4, "train_loss": 1.31, "peak_vram_gb": 6.5}\n',
            encoding="utf-8",
        )
        mlflow_dir = tmp / "mlflow_bundles"
        exp = ExperimentStore(db_path=db, bundles_dir=mlflow_dir)
        ing = exp.ingest_kaggle_telemetry(tdir)
        check(
            "5a. Kaggle telemetry manifest, distinct timestamps & metrics ingested",
            ing["status"] == "completed"
            and ing["ingested_metrics"] == 4
            and len(ing["artifacts"]) == 2
            and ing["started_at"] == "2026-12-08T13:24:18Z"
            and ing["ended_at"] == "2026-12-08T13:26:51Z"
            and ing["started_at"] != ing["ended_at"],
        )
        ex1 = exp.export_to_mlflow(ing["run_id"])
        ex2 = exp.export_to_mlflow(ing["run_id"])
        bundle_ok = True
        if ex1.get("mode") == "portable_bundle":
            bp = Path(ex1["bundle_path"])
            bdata = json.loads(bp.read_text(encoding="utf-8"))
            bundle_ok = bp.parent == mlflow_dir and bdata.get("is_fallback_bundle") is True and bdata.get("mlflow_sdk_installed") is False
        check("5b. Idempotent opt-in MLflow export (isolated + marked fallback)", ex1["ok"] and ex2["ok"] and ex2.get("idempotent_skip") is True and bundle_ok)

        # 6. Unsloth Pre-Launch Guardrail Matrix (6 cases)
        check("6a. Unsloth refuses Apple Silicon local", validate_unsloth_job("apple_silicon", 8.0).code == "UNSLOTH_CUDA_REQUIRED")
        check("6b. Unsloth refuses Kaggle P100 SM 6.0", validate_unsloth_job("kaggle_p100", 8.0).code == "CUDA_CAPABILITY_TOO_LOW")
        check("6c. Unsloth blocks 7B 16-bit LoRA on T4", validate_unsloth_job("kaggle_t4", 7.0, load_in_4bit=False).code == "T4_VRAM_EXCEEDED")
        check("6d. Unsloth blocks 27B 4-bit on T4", validate_unsloth_job("kaggle_t4", 27.0, load_in_4bit=True).code == "T4_VRAM_EXCEEDED")
        check("6e. Unsloth blocks BF16 on T4 SM 7.5", validate_unsloth_job("kaggle_t4", 8.0, load_in_4bit=True, bf16=True).code == "T4_BF16_UNSUPPORTED")
        gen = generate_kaggle_unsloth_script("unsloth/Meta-Llama-3.1-8B-Instruct-bnb-4bit", "train.jsonl", "deadbeef", params_b=8.0)
        ast.parse(gen["script"])
        check("6f. Unsloth 8B 4-bit FP16 validates & generates valid Python", gen["ok"] and gen["script"].index("from unsloth") < gen["script"].index("from trl"))

        # 7. Dataset Lab: JSONL/CSV import, modality, SHA-256 & 1-byte tamper detection
        ds_file = tmp / "sft_sample.jsonl"
        ds_file.write_text('{"instruction":"Hi","output":"Hello"}\n{"instruction":"2+2","output":"4"}\n', encoding="utf-8")
        lab = DatasetLab(db_path=db)
        imported = lab.import_local(ds_file, name="sft-sample")
        check("7a. Dataset Lab JSONL import + SFT modality detection", imported["total_rows"] == 2 and imported["modality"] == "text_sft" and len(imported["content_sha256"]) == 64)
        check("7b. Dataset SHA-256 integrity passes before mutation", lab.verify_integrity(imported["dataset_id"])["ok"])
        ds_file.write_text('{"instruction":"Hi","output":"TAMPERED"}\n{"instruction":"2+2","output":"4"}\n', encoding="utf-8")
        tampered = lab.verify_integrity(imported["dataset_id"])
        check("7c. Dataset 1-byte tamper blocked (DATASET_CHECKSUM_MISMATCH)", not tampered["ok"] and tampered["code"] == "DATASET_CHECKSUM_MISMATCH")

        # 8. ComfyUI Offline Graceful Degradation (< 700ms) + 4 Modality Templates
        comfy = ComfyUIService(db_path=db)
        t0 = time.perf_counter()
        cst = comfy.status(timeout_s=0.4)
        elapsed_ms = (time.perf_counter() - t0) * 1000
        tpls = comfy.list_templates()
        check("8a. ComfyUI offline detection < 700ms with setup guide", (cst["online"] is False) and elapsed_ms < 700 and len(cst.get("setup_guide") or []) >= 2, f"{elapsed_ms:.1f} ms")
        check("8b. ComfyUI 4 modality templates seeded", {t["modality"] for t in tpls} == {"image", "video", "audio", "3d"})
        try:
            ComfyUIService(db_path=db, base_url="http://example.com:8188", allow_remote=False)
            rem_rejected = False
        except ValueError:
            rem_rejected = True
        check("8c. Remote HTTP ComfyUI URL rejected", rem_rejected)

    print(f"\nNEXT-GEN INTEGRATIONS ACCEPTANCE: {PASSED}/{TOTAL} checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
