#!/usr/bin/env python3
"""Automated verification for AI Studio 1.5.35 Kaggle GPU T4 x2 Pipeline."""
from __future__ import annotations

import ast
import json
import sys
import tempfile
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

from integrations.training.kaggle_gpu import (
    HERETIC_9B_LINEAGE,
    HERETIC_9B_REPO,
    KaggleGPURunner,
    is_feasibility_passed,
    normalize_kaggle_status,
    record_feasibility_passed_model,
    validate_hf_model_spec,
)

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
        raise AssertionError(f"Failed: {name} {detail}")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="aistudio-kaggle-test-") as tmpdir:
        db = Path(tmpdir) / "test.db"
        runner = KaggleGPURunner(db_path=db)

        # 1. Status normalization including HTTP 404 (draft/never-run notebooks)
        check("1. Status normalization (COMPLETE/RUNNING/QUEUED/FAILED/CANCELLED/404)",
              normalize_kaggle_status("complete") == "COMPLETE"
              and normalize_kaggle_status("running") == "RUNNING"
              and normalize_kaggle_status("queued") == "QUEUED"
              and normalize_kaggle_status("error") == "FAILED"
              and normalize_kaggle_status("cancelAcknowledged") == "CANCELLED"
              and normalize_kaggle_status("404 Not Found") == "NOT_FOUND_OR_NEVER_RUN")

        # 2. Retired P100 hard block
        try:
            runner.submit_job("gpu_smoke", accelerator="NvidiaTeslaP100", authorized_gpu=True)
            p100_blocked = False
        except ValueError:
            p100_blocked = True
        check("2. Retired NvidiaTeslaP100 rejected", p100_blocked)

        # 3. GPU authorization gate
        try:
            runner.submit_job("gpu_smoke", accelerator="NvidiaTeslaT4", authorized_gpu=False)
            auth_blocked = False
        except PermissionError:
            auth_blocked = True
        check("3. GPU submission blocked without explicit owner authorization", auth_blocked)

        # 4. Generated GPU T4 x2 smoke & Unsloth smoke scripts are valid Python & enforce safeguards
        g_script = runner._gpu_smoke_script("job1", "chal1", "exp1")
        ast.parse(g_script)
        check("4. GPU T4 x2 smoke script valid Python with mem_get_info & per-device sync",
              "mem_get_info" in g_script and "torch.cuda.synchronize" in g_script and "unified_memory_assumed" in g_script)

        u_script = runner._unsloth_smoke_script("job2", "chal2", "exp2")
        ast.parse(u_script)
        check("5. Unsloth smoke script valid Python with single-GPU pin, FP16, no BF16, adamw_8bit",
              'CUDA_VISIBLE_DEVICES"] = "0"' in u_script and "fp16=True" in u_script and "bf16=False" in u_script and 'optim="adamw_8bit"' in u_script)

        # 6. Import actual downloaded real T4 x2 evidence (`aistudio-qwen35feasibility-363d141f/result.json` or legacy `aistudiogpureal2/result.json`)
        real_res = STUDIO_ROOT / "candidate" / "kaggle" / "outputs" / "aistudio-qwen35feasibility-363d141f" / "result.json"
        real_ref = "abhijeetmiskin1/aistudio-qwen35feasibility-363d141f"
        if not real_res.is_file():
            real_res = STUDIO_ROOT / "candidate" / "kaggle" / "outputs" / "aistudiogpureal2" / "result.json"
            real_ref = "abhijeetmiskin1/aistudiogpureal2"
        check(f"6a. Real {real_res.parent.name}/result.json exists", real_res.is_file())
        imp = runner.import_local_result(real_res, real_ref)
        check(f"6b. Real {real_res.parent.name} imported into canonical schema with integrity ok",
              imp["ok"] and imp["db_integrity"] == "ok" and len(imp["sha256"]) == 64, f"run={imp['run_id']}")

        # 7. Non-finite FP16 GradScaler metrics (NaN/Inf) are skipped safely without tripping SQLite NOT NULL
        tel_tmp = Path(tmpdir) / "nan_telemetry"
        tel_tmp.mkdir()
        (tel_tmp / "studio_run_manifest.json").write_text(json.dumps({
            "experiment_name": "kaggle-t4-gpu",
            "backend": "kaggle_unsloth",
            "base_model_id": "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit",
            "status": "completed",
            "config": {"fp16": True, "bf16": False, "optim": "adamw_8bit"},
        }), encoding="utf-8")
        (tel_tmp / "studio_metrics.jsonl").write_text(
            '{"step": 1, "epoch": 0.25, "loss": 4.10, "grad_norm": NaN, "peak_vram_gb": 0.503}\n'
            '{"step": 2, "epoch": 0.50, "loss": 3.84, "grad_norm": Infinity, "peak_vram_gb": 0.547}\n',
            encoding="utf-8",
        )
        nan_run = runner.store.ingest_kaggle_telemetry(tel_tmp, kaggle_kernel_ref="owner/nan-test")
        check("7. Non-finite FP16 metrics (NaN/Inf) skipped safely & kaggle_kernel_ref persisted",
              nan_run["status"] == "completed"
              and nan_run["kaggle_kernel_ref"] == "owner/nan-test"
              and nan_run["ingested_metrics"] == 4
              and nan_run["skipped_nonfinite_metrics"] == 2,
              f"ingested={nan_run['ingested_metrics']}, skipped={nan_run['skipped_nonfinite_metrics']}")

        # 8. Dataset Lab -> Kaggle Unsloth SFT row loading + provenance script embedding
        from integrations.datasets.dataset_lab import DatasetLab
        lab = DatasetLab(db_path=db)
        sft_file = Path(tmpdir) / "custom_sft.jsonl"
        sft_file.write_text(
            '{"instruction": "What is WAL?", "output": "Write-Ahead Logging"}\n'
            '{"messages": [{"role": "user", "content": "Hi"}, {"role": "assistant", "content": "Hello"}]}\n',
            encoding="utf-8",
        )
        ds = lab.import_local(sft_file, name="custom-sft")
        loaded = runner._load_dataset_rows(ds["dataset_id"])
        check("8a. Dataset Lab SFT rows verified & normalized",
              loaded["ok"] and len(loaded["rows"]) == 2 and loaded["dataset_sha256"] == ds["content_sha256"])
        custom_script = runner._unsloth_smoke_script(
            "job3", "chal3", "exp3",
            dataset_id=ds["dataset_id"],
            dataset_sha256=ds["content_sha256"],
            custom_rows=loaded["rows"],
        )
        ast.parse(custom_script)
        check("8b. Custom Dataset Lab rows & SHA-256 embedded into valid Unsloth script",
              ds["dataset_id"] in custom_script and ds["content_sha256"] in custom_script and "Write-Ahead Logging" in custom_script)

        # 9. Tampered Dataset Lab file blocked before Kaggle push
        sft_file.write_text(sft_file.read_text(encoding="utf-8") + " ", encoding="utf-8")
        blocked = runner.submit_job("unsloth_smoke", accelerator="NvidiaTeslaT4", authorized_gpu=True, dataset_id=ds["dataset_id"])
        check("9. Tampered Dataset Lab file blocked pre-push with DATASET_CHECKSUM_MISMATCH",
              not blocked["ok"] and blocked.get("code") == "DATASET_CHECKSUM_MISMATCH")

        # 10. Heretic 9B exact repository, lineage, and no silent fallback/substitution
        heretic_spec = validate_hf_model_spec(HERETIC_9B_REPO)
        check("10. Heretic 9B preset resolves exact repo, qwen35 arch, FP16 cast, lineage, and requires probe",
              heretic_spec["ok"]
              and heretic_spec["repo"] == HERETIC_9B_REPO
              and "qwen35" in heretic_spec["architecture"]
              and "FP16" in heretic_spec["precision"]
              and HERETIC_9B_LINEAGE in heretic_spec["lineage"]
              and "NOT DDP" in heretic_spec["sharding_mode"]
              and heretic_spec["requires_feasibility_probe"] is True)

        # 11. Custom HF model entry accepted verbatim without fallback to Unsloth preset
        custom_spec = validate_hf_model_spec("my-org/custom-qwen35-heretic-v2")
        check("11. Custom HF model ID accepted verbatim and requires feasibility probe",
              custom_spec["ok"]
              and custom_spec["repo"] == "my-org/custom-qwen35-heretic-v2"
              and custom_spec["requires_feasibility_probe"] is True
              and not custom_spec["is_unsloth_preset"])

        # 12. Invalid repository & GGUF-only repository rejected with explicit error (zero silent fallback)
        bad_local = validate_hf_model_spec("/Users/abhijeetmiskin/.lmstudio/models/mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF")
        bad_fmt = validate_hf_model_spec("not a valid repo id")
        bad_gguf = validate_hf_model_spec("mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF")
        check("12. Invalid local path, malformed repo, and GGUF-only repo rejected without fallback",
              not bad_local["ok"] and bad_local["code"] == "INVALID_HF_MODEL"
              and not bad_fmt["ok"] and bad_fmt["code"] == "INVALID_HF_MODEL"
              and not bad_gguf["ok"] and bad_gguf["code"] == "GGUF_OR_MLX_ONLY_REPO")

        # 13. GPU feasibility gating blocks full training until exact checkpoint passes probe
        unprobed_repo = "my-org/unprobed-qwen35-gate-test"
        gate_res = runner.submit_job(
            "unsloth_smoke",
            accelerator="NvidiaTeslaT4",
            authorized_gpu=True,
            base_model=unprobed_repo,
            params_b=9.0,
        )
        check("13a. Full training blocked with FEASIBILITY_PROBE_REQUIRED before 2x T4 probe passes",
              not gate_res["ok"] and gate_res.get("code") == "FEASIBILITY_PROBE_REQUIRED")
        tmp_reg = Path(tmpdir) / "feasibility_passed.json"
        check("13b. Isolated feasibility registry starts empty and records pass for exact repo",
              not is_feasibility_passed(HERETIC_9B_REPO, tmp_reg)
              and record_feasibility_passed_model(HERETIC_9B_REPO, {"job_id": "probe1"}, tmp_reg)["passed"] is True
              and is_feasibility_passed(HERETIC_9B_REPO, tmp_reg) is True
              and not is_feasibility_passed("Qwen/Qwen3.5-9B", tmp_reg))

        # 14. Feasibility & training scripts embed exact Heretic 9B repo + Safetensors/Arch/FP16/DDP-vs-sharding/Grad checks
        f_script = runner._qwen35_feasibility_script("job4", "chal4", "exp4", base_model=HERETIC_9B_REPO)
        ast.parse(f_script)
        check("14. Feasibility script uses exact Heretic 9B repo and checks Safetensors, transformers>=5.25, kernels, FP16, finite grads, sharding vs DDP",
              f"BASE_MODEL = {HERETIC_9B_REPO!r}" in f_script
              and "unsloth/Qwen3-8B-unsloth-bnb-4bit" not in f_script
              and "SAFETENSORS_MISSING" in f_script
              and "transformers>=5.25.0" in f_script
              and "causal_conv1d" in f_script
              and "bf16_to_fp16_cast_ok" in f_script
              and "FP16_OVERFLOW" in f_script
              and "FP16_GRAD_OVERFLOW" in f_script
              and "finite_gradients_ok" in f_script
              and '"is_ddp": False' in f_script
              and "parameter_sharded_device_map_balanced" in f_script)

        h_train_script = runner._unsloth_smoke_script("job5", "chal5", "exp5", base_model=HERETIC_9B_REPO)
        ast.parse(h_train_script)
        check("15. Training script preserves exact Heretic 9B repo without substituting Qwen3-8B or Qwen/Qwen3.5-9B",
              f"BASE_MODEL = {HERETIC_9B_REPO!r}" in h_train_script
              and "unsloth/Qwen3-8B-unsloth-bnb-4bit" not in h_train_script
              and "Qwen/Qwen3.5-9B" not in h_train_script)

    print(f"\nKAGGLE GPU PIPELINE VERIFICATION: {PASSED}/{TOTAL} checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
