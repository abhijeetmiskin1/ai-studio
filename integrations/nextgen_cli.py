#!/usr/bin/env python3
"""Unified JSON CLI bridge for AI Studio Next-Gen Integration Labs.

Called by the native SwiftUI app (NextGenClient.swift) and automated tests.
Zero external dependencies; talks directly to the canonical `registry/studio.db`.
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

_SCRIPT_DIR = os.path.realpath(str(Path(__file__).resolve().parent))
STUDIO_ROOT = Path(__file__).resolve().parent.parent
# Remove integrations/ from sys.path so integrations/platform never shadows stdlib platform
sys.path = [p for p in sys.path if os.path.realpath(p or ".") != _SCRIPT_DIR]
if str(STUDIO_ROOT) not in sys.path:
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
    argv = list(sys.argv[1:])
    db_path: str | None = None
    while len(argv) >= 2 and argv[0] in ("--db", "--db-path"):
        db_path = argv[1]
        argv = argv[2:]
    if db_path:
        os.environ["STUDIO_REGISTRY_DB"] = db_path
        os.environ["AI_STUDIO_DB"] = db_path
    else:
        db_path = os.environ.get("STUDIO_REGISTRY_DB") or os.environ.get("AI_STUDIO_DB")

    if not argv:
        _out({"ok": False, "error": "usage: nextgen_cli.py [--db <path>] <command> [json_arg]"})
        return 2
    cmd = argv[0]
    payload = json.loads(argv[1]) if len(argv) > 1 else {}

    if cmd == "schema-init":
        _out(nextgen_schema.ensure_schema(db_path))
        return 0

    if cmd == "mcp-summary":
        hub = MCPHub(db_path=db_path)
        _out({"servers": hub.list_servers(), "capabilities": hub.list_capabilities(), "audit": hub.list_audit(limit=30)})
        return 0

    if cmd == "mcp-sync":
        hub = MCPHub(db_path=db_path)
        _out(hub.sync_server(payload["server_id"]))
        return 0

    if cmd == "mcp-approve":
        hub = MCPHub(db_path=db_path)
        _out(hub.approve_server(payload["server_id"], bool(payload.get("approved", True))))
        return 0

    if cmd == "mcp-seed":
        hub = MCPHub(db_path=db_path)
        servers = hub.seed_local_servers(approve_all=bool(payload.get("approve_all", True)))
        _out({"ok": True, "db": str(nextgen_schema.resolve_db_path(db_path)), "seeded": len(servers), "servers": servers})
        return 0

    if cmd == "mcp-sync-all":
        hub = MCPHub(db_path=db_path)
        results = [hub.sync_server(s["id"]) for s in hub.list_servers() if s.get("approved")]
        _out({"ok": True, "db": str(nextgen_schema.resolve_db_path(db_path)), "synced": len(results), "results": results})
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

    if cmd == "dataset-download":
        lab = DatasetLab()
        _out(lab.download_dataset(payload["source"], name=payload.get("name"), dest_root=payload.get("dest_root")))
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
            loops=int(payload.get("loops", 1)),
            learning_rate=float(payload.get("learning_rate", 5e-5)),
            save_every=int(payload.get("save_every", 50)),
            batch_size=int(payload.get("batch_size", 1)),
            grad_accum=int(payload.get("grad_accum", 16)),
            lora_r=int(payload.get("lora_r", 16)),
            lora_alpha=int(payload["lora_alpha"]) if payload.get("lora_alpha") is not None else None,
            lora_dropout=float(payload.get("lora_dropout", 0.05)),
            max_seq_length=int(payload.get("max_seq_length", 1024)),
            lr_scheduler_type=str(payload.get("lr_scheduler_type", "cosine")),
            warmup_ratio=float(payload.get("warmup_ratio", 0.05)),
            seed=int(payload.get("seed", 42)),
            max_rows=int(payload.get("max_rows", 2000)),
            dataset_id=payload.get("dataset_id") or None,
            dataset_path=payload.get("dataset_path") or None,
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

    if cmd == "kaggle-privacy-audit":
        from integrations.training.privacy import audit_privacy
        _out(audit_privacy(
            dataset_path=payload.get("dataset_path") or None,
            check_live_anonymous_http=bool(payload.get("check_live_anonymous_http", False)),
        ))
        return 0

    if cmd == "kaggle-privacy-harden":
        from integrations.training.privacy import audit_privacy, harden_local_privacy_permissions, record_original_model_backup_manifest
        harden_res = harden_local_privacy_permissions()
        backup_res = record_original_model_backup_manifest()
        audit_res = audit_privacy(
            dataset_path=payload.get("dataset_path") or None,
            check_live_anonymous_http=bool(payload.get("check_live_anonymous_http", False)),
        )
        _out({"ok": True, "hardened": harden_res, "backup": backup_res, "audit": audit_res})
        return 0

    if cmd == "kaggle-privacy-backup":
        from integrations.training.privacy import record_original_model_backup_manifest, verify_original_model_intact
        _out({
            "backup": record_original_model_backup_manifest(),
            "verification": verify_original_model_intact(),
        })
        return 0

    # --- Phase A/B/C: Plugin Ecosystem, Keychain & Unified Agent Runtime ---
    if cmd == "plugins-summary":
        from integrations.plugins.registry import PluginRegistry, PERMISSION_CATEGORIES
        from integrations.plugins.keychain import CredentialVault
        from integrations.agent.gateway import ToolGateway
        reg = PluginRegistry(db_path=db_path)
        gw = ToolGateway(db_path=db_path)
        vault = CredentialVault(db_path=db_path)
        _out({
            "ok": True,
            "catalogue": reg.list_catalogue(),
            "installed": reg.list_installed(),
            "permission_categories": list(PERMISSION_CATEGORIES),
            "credentials": vault.list_credentials(),
            "tools": gw.discover_tools(only_enabled=False),
            "activity": gw.list_activity(limit=30),
            "install_history": reg.list_install_history(limit=20),
        })
        return 0

    if cmd == "plugin-install":
        from integrations.plugins.registry import PluginRegistry
        reg = PluginRegistry(db_path=db_path)
        _out(reg.install_plugin(
            plugin_id=payload.get("plugin_id"),
            manifest=payload.get("manifest"),
            approved_roots=payload.get("approved_roots"),
            enable=bool(payload.get("enable", True)),
        ))
        return 0

    if cmd == "plugin-uninstall":
        from integrations.plugins.registry import PluginRegistry
        reg = PluginRegistry(db_path=db_path)
        _out(reg.uninstall_plugin(payload["plugin_id"]))
        return 0

    if cmd == "plugin-rollback":
        from integrations.plugins.registry import PluginRegistry
        reg = PluginRegistry(db_path=db_path)
        _out(reg.rollback_plugin(payload["plugin_id"]))
        return 0

    if cmd == "plugin-enable":
        from integrations.plugins.registry import PluginRegistry
        reg = PluginRegistry(db_path=db_path)
        _out(reg.set_enabled(payload["plugin_id"], bool(payload.get("enabled", True))))
        return 0

    if cmd == "plugin-permission-set":
        from integrations.plugins.registry import PluginRegistry
        reg = PluginRegistry(db_path=db_path)
        _out(reg.set_permission(
            plugin_id=payload["plugin_id"],
            category=payload["category"],
            decision=payload["decision"],
            conversation_id=str(payload.get("conversation_id") or ""),
            updated_by="owner",
        ))
        return 0

    if cmd == "plugin-validate-manifest":
        from integrations.plugins.registry import validate_manifest
        _out(validate_manifest(payload.get("manifest") or payload))
        return 0

    if cmd == "agent-tools":
        from integrations.agent.gateway import ToolGateway
        gw = ToolGateway(db_path=db_path)
        _out({"ok": True, "tools": gw.discover_tools(only_enabled=bool(payload.get("only_enabled", True)))})
        return 0

    if cmd == "agent-activity":
        from integrations.agent.gateway import ToolGateway
        gw = ToolGateway(db_path=db_path)
        _out({"ok": True, "activity": gw.list_activity(limit=int(payload.get("limit", 50)))})
        return 0

    if cmd == "agent-route":
        from integrations.agent.gateway import ToolGateway
        from integrations.agent.runtime import classify_intent_and_route, resolve_model_capabilities
        gw = ToolGateway(db_path=db_path)
        caps = resolve_model_capabilities(str(payload.get("model_id") or "qwen2.5-coder"))
        tools = gw.discover_tools(only_enabled=bool(payload.get("only_enabled", False)))
        route = classify_intent_and_route(str(payload.get("query") or ""), tools, max_tools=int(caps["max_tools"]))
        _out({"ok": True, "model_capabilities": caps, "routing": route})
        return 0

    if cmd == "credentials-list":
        from integrations.plugins.keychain import CredentialVault
        vault = CredentialVault(db_path=db_path)
        _out({"ok": True, "credentials": vault.list_credentials(plugin_id=payload.get("plugin_id"))})
        return 0

    _out({"ok": False, "error": f"unknown command: {cmd}"})
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
