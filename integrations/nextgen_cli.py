#!/usr/bin/env python3
"""Unified JSON CLI bridge for AI Studio Next-Gen Integration Labs.

Called by the native SwiftUI app (NextGenClient.swift) and automated tests.
Zero external dependencies; talks directly to the canonical `registry/studio.db`.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

from integrations.core import schema as nextgen_schema  # noqa: E402
from integrations.mcp.hub import MCPHub  # noqa: E402
from integrations.observability.telemetry import StudioTracer  # noqa: E402
from integrations.datasets.dataset_lab import DatasetLab  # noqa: E402
from integrations.evals.runner import EvalRunner, detect_eval_backends, load_registry_models  # noqa: E402
from integrations.training.experiments import ExperimentStore  # noqa: E402
from integrations.training.unsloth import validate_unsloth_job, generate_kaggle_unsloth_script  # noqa: E402
from integrations.training.kaggle_gpu import KaggleGPURunner  # noqa: E402
from integrations.comfyui.service import ComfyUIService  # noqa: E402


def _out(obj):
    print(json.dumps(obj, indent=2, default=str))


def main() -> int:
    if len(sys.argv) < 2:
        _out({"ok": False, "error": "usage: nextgen_cli.py <command> [json_arg]"})
        return 2
    cmd = sys.argv[1]
    payload = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}

    if cmd == "schema-init":
        _out(nextgen_schema.ensure_schema())
        return 0

    if cmd == "mcp-summary":
        hub = MCPHub()
        _out({"servers": hub.list_servers(), "capabilities": hub.list_capabilities(), "audit": hub.list_audit(limit=30)})
        return 0

    if cmd == "mcp-sync":
        hub = MCPHub()
        _out(hub.sync_server(payload["server_id"]))
        return 0

    if cmd == "mcp-approve":
        hub = MCPHub()
        _out(hub.approve_server(payload["server_id"], bool(payload.get("approved", True))))
        return 0

    if cmd == "eval-summary":
        runner = EvalRunner()
        _out({"backends": detect_eval_backends(), "runs": runner.list_runs(limit=30), "models": [m.get("id") for m in load_registry_models() if isinstance(m, dict) and m.get("id")]})
        return 0

    if cmd == "eval-run":
        runner = EvalRunner()
        _out(
            runner.run_suite(
                suite_name=payload["suite"],
                model_id=payload["model_id"],
                endpoint_url=payload.get("endpoint_url") or "http://localhost:1234/v1",
                framework=payload.get("framework", "studio_native"),
                limit=payload.get("limit"),
            )
        )
        return 0

    if cmd == "eval-run-detail":
        runner = EvalRunner()
        _out(runner.get_run(payload["run_id"]))
        return 0

    if cmd == "obs-summary":
        tracer = StudioTracer()
        traces = tracer.list_traces(limit=30)
        _out({"status": tracer.status(), "traces": traces})
        return 0

    if cmd == "obs-trace":
        tracer = StudioTracer()
        _out(tracer.get_trace(payload["trace_id"]))
        return 0

    if cmd == "dataset-summary":
        lab = DatasetLab()
        _out({"datasets": lab.list_datasets()})
        return 0

    if cmd == "dataset-import-local":
        lab = DatasetLab()
        _out({"ok": True, "dataset": lab.import_local(payload["path"], name=payload.get("name"))})
        return 0

    if cmd == "dataset-inspect-hf":
        lab = DatasetLab()
        _out(lab.inspect_hf_dataset(payload["repo_id"], config=payload.get("config"), split=payload.get("split", "train")))
        return 0

    if cmd == "dataset-verify":
        lab = DatasetLab()
        _out(lab.verify_integrity(payload["dataset_id"]))
        return 0

    if cmd == "exp-summary":
        store = ExperimentStore()
        comfy = ComfyUIService()
        _out({
            "runs": store.list_runs(limit=30),
            "comfy_status": comfy.status(timeout_s=0.4),
            "comfy_templates": comfy.list_templates(check_live=False),
        })
        return 0

    if cmd == "exp-run":
        store = ExperimentStore()
        _out(store.get_run(payload["run_id"]))
        return 0

    if cmd == "exp-export-mlflow":
        store = ExperimentStore()
        _out(store.export_to_mlflow(payload["run_id"], tracking_uri=payload.get("tracking_uri")))
        return 0

    if cmd == "unsloth-validate":
        res = validate_unsloth_job(
            target=payload.get("target", "kaggle_t4"),
            params_b=float(payload.get("params_b", 8.0)),
            load_in_4bit=bool(payload.get("load_in_4bit", True)),
            bf16=bool(payload.get("bf16", False)),
            fp16=bool(payload.get("fp16", True)),
            max_seq_length=int(payload.get("max_seq_length", 2048)),
            batch_size=int(payload.get("batch_size", 2)),
            lora_r=int(payload.get("lora_r", 16)),
            optim=payload.get("optim", "adamw_8bit"),
            grad_checkpointing=payload.get("grad_checkpointing", "unsloth"),
        )
        _out(res.to_dict())
        return 0

    if cmd == "unsloth-codegen":
        _out(
            generate_kaggle_unsloth_script(
                base_model=payload.get("base_model", "unsloth/Meta-Llama-3.1-8B-Instruct-bnb-4bit"),
                dataset_uri=payload.get("dataset_uri", "train.jsonl"),
                dataset_sha256=payload.get("dataset_sha256", ""),
                params_b=float(payload.get("params_b", 8.0)),
                max_seq_length=int(payload.get("max_seq_length", 2048)),
                batch_size=int(payload.get("batch_size", 2)),
            )
        )
        return 0

    if cmd == "comfy-status":
        comfy = ComfyUIService()
        _out({"status": comfy.status(timeout_s=0.5), "templates": comfy.list_templates(check_live=False)})
        return 0

    if cmd == "comfy-free":
        comfy = ComfyUIService()
        _out(comfy.free_memory())
        return 0

    if cmd == "kaggle-auth":
        _out(KaggleGPURunner().check_auth())
        return 0

    if cmd == "kaggle-submit":
        runner = KaggleGPURunner()
        _out(runner.submit_job(
            workload=payload.get("workload", "gpu_smoke"),
            accelerator=payload.get("accelerator", "NvidiaTeslaT4"),
            timeout=int(payload.get("timeout", 600)),
            authorized_gpu=bool(payload.get("authorized_gpu", False)),
            base_model=payload.get("base_model", "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit"),
            params_b=float(payload.get("params_b", 0.5)),
            max_steps=int(payload.get("max_steps", 5)),
            dataset_id=payload.get("dataset_id") or None,
            idempotency_key=payload.get("idempotency_key"),
        ))
        return 0

    if cmd == "kaggle-status":
        _out(KaggleGPURunner().get_status(payload["kernel"]))
        return 0

    if cmd == "kaggle-fetch":
        _out(KaggleGPURunner().fetch_and_import(payload["kernel"], payload["job_id"], payload["challenge"]))
        return 0

    if cmd == "kaggle-logs":
        _out(KaggleGPURunner().get_logs(payload["kernel"]))
        return 0

    _out({"ok": False, "error": f"unknown command: {cmd}"})
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
