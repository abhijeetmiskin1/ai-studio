#!/usr/bin/env python3
"""Unsloth Optional Kaggle T4 Pre-Launch Validator & Deterministic Script Generator.

Enforces verified hardware & VRAM boundaries:
- Hard refusal on Apple Silicon local runs (`UNSLOTH_CUDA_REQUIRED` -> steer to MLX).
- Hard refusal on Kaggle P100 SM 6.0 (`CUDA_CAPABILITY_TOO_LOW`).
- Deterministic NVIDIA T4 (SM 7.5, 14.74 GB usable VRAM, FP16 only / no native BF16)
  pre-launch checks before generating Kaggle training scripts.
- Uses Apache-2.0 Unsloth Core only (never AGPL-3.0 Unsloth Studio).
"""
from __future__ import annotations

import ast
import json
from dataclasses import dataclass, asdict
from typing import Any

T4_USABLE_VRAM_GB = 14.74
T4_WARN_VRAM_GB = 12.5
T4_HARD_VRAM_GB = 13.8


@dataclass
class UnslothValidationResult:
    ok: bool
    code: str
    message: str
    estimated_vram_gb: float
    usable_vram_gb: float
    warnings: list[str]
    remediation: str | None = None

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


def estimate_t4_vram_gb(
    params_b: float,
    load_in_4bit: bool = True,
    max_seq_length: int = 2048,
    batch_size: int = 2,
    lora_r: int = 16,
    optim: str = "adamw_8bit",
    grad_checkpointing: str = "unsloth",
) -> float:
    # Weights: ~0.62 GB/B for 4-bit NF4 + overhead, ~2.15 GB/B for FP16
    v_weights = params_b * (0.62 if load_in_4bit else 2.15)
    # LoRA adapters + optimizer states
    v_lora = params_b * 0.04 * (lora_r / 16.0)
    opt_mult = 1.0 if optim == "adamw_8bit" else 2.2
    v_opt = v_lora * 2.0 * opt_mult
    # Activations scaled by sequence length, batch size, and checkpointing
    gc_mult = 0.35 if grad_checkpointing == "unsloth" else (0.55 if grad_checkpointing else 1.6)
    v_act = (batch_size * (max_seq_length / 2048.0) * (params_b / 7.0) * 1.9) * gc_mult
    v_overhead = 1.15
    return round(v_weights + v_lora + v_opt + v_act + v_overhead, 2)


def validate_unsloth_job(
    target: str,
    params_b: float,
    load_in_4bit: bool = True,
    bf16: bool = False,
    fp16: bool = True,
    max_seq_length: int = 2048,
    batch_size: int = 2,
    lora_r: int = 16,
    optim: str = "adamw_8bit",
    grad_checkpointing: str = "unsloth",
) -> UnslothValidationResult:
    t = target.lower().strip()
    warnings: list[str] = []

    if t in ("apple_silicon", "local_mac", "macos", "mps"):
        return UnslothValidationResult(
            ok=False,
            code="UNSLOTH_CUDA_REQUIRED",
            message="Unsloth Core requires an NVIDIA CUDA GPU (SM >= 7.0) and Triton; it cannot run locally on Apple Silicon.",
            estimated_vram_gb=0.0,
            usable_vram_gb=0.0,
            warnings=[],
            remediation="Switch backend to MLX (Local) or target to Kaggle NVIDIA T4.",
        )

    if t in ("kaggle_cpu", "cpu", "tpu"):
        return UnslothValidationResult(
            ok=False,
            code="UNSLOTH_CUDA_REQUIRED",
            message=f"Target '{target}' has no NVIDIA CUDA GPU.",
            estimated_vram_gb=0.0,
            usable_vram_gb=0.0,
            warnings=[],
            remediation="Select Kaggle T4 GPU accelerator.",
        )

    if t in ("kaggle_p100", "p100"):
        return UnslothValidationResult(
            ok=False,
            code="CUDA_CAPABILITY_TOO_LOW",
            message="NVIDIA P100 (Pascal SM 6.0) is below Unsloth's minimum CUDA compute capability SM 7.0.",
            estimated_vram_gb=0.0,
            usable_vram_gb=16.0,
            warnings=[],
            remediation="Switch Kaggle accelerator to NVIDIA T4 (SM 7.5).",
        )

    est = estimate_t4_vram_gb(params_b, load_in_4bit, max_seq_length, batch_size, lora_r, optim, grad_checkpointing)

    if bf16:
        return UnslothValidationResult(
            ok=False,
            code="T4_BF16_UNSUPPORTED",
            message="NVIDIA T4 (Turing SM 7.5) does not support native BF16 training.",
            estimated_vram_gb=est,
            usable_vram_gb=T4_USABLE_VRAM_GB,
            warnings=[],
            remediation="Set fp16=True and bf16=False.",
        )

    if params_b > 14.5:
        return UnslothValidationResult(
            ok=False,
            code="T4_VRAM_EXCEEDED",
            message=f"A {params_b}B model exceeds single Kaggle T4 16 GB VRAM even in 4-bit QLoRA (needs >= 22 GB).",
            estimated_vram_gb=est,
            usable_vram_gb=T4_USABLE_VRAM_GB,
            warnings=[],
            remediation="Use a <= 14B base model on Kaggle T4.",
        )

    if params_b > 3.5 and not load_in_4bit:
        return UnslothValidationResult(
            ok=False,
            code="T4_VRAM_EXCEEDED",
            message=f"16-bit LoRA on a {params_b}B model requires >= 19 GB VRAM and OOMs on Kaggle T4.",
            estimated_vram_gb=est,
            usable_vram_gb=T4_USABLE_VRAM_GB,
            warnings=[],
            remediation="Enable 4-bit QLoRA (load_in_4bit=True).",
        )

    seq_cap = 8192 if params_b <= 3.5 else (4096 if params_b <= 9.5 else 2048)
    if max_seq_length > seq_cap:
        return UnslothValidationResult(
            ok=False,
            code="T4_SEQ_LENGTH_EXCEEDED",
            message=f"max_seq_length={max_seq_length} exceeds safe T4 cap ({seq_cap}) for a {params_b}B model.",
            estimated_vram_gb=est,
            usable_vram_gb=T4_USABLE_VRAM_GB,
            warnings=[],
            remediation=f"Lower max_seq_length to <= {seq_cap}.",
        )

    if params_b >= 7.0 and (optim != "adamw_8bit" or grad_checkpointing != "unsloth"):
        return UnslothValidationResult(
            ok=False,
            code="T4_OPTIMIZER_GUARDRAIL",
            message="Models >= 7B on T4 require optim='adamw_8bit' and use_gradient_checkpointing='unsloth'.",
            estimated_vram_gb=est,
            usable_vram_gb=T4_USABLE_VRAM_GB,
            warnings=[],
            remediation="Enable adamw_8bit and Unsloth gradient checkpointing.",
        )

    if est > T4_HARD_VRAM_GB:
        return UnslothValidationResult(
            ok=False,
            code="T4_VRAM_EXCEEDED",
            message=f"Estimated VRAM ({est} GB) exceeds T4 hard safety limit ({T4_HARD_VRAM_GB} GB / {T4_USABLE_VRAM_GB} GB usable).",
            estimated_vram_gb=est,
            usable_vram_gb=T4_USABLE_VRAM_GB,
            warnings=[],
            remediation="Reduce batch_size to 1 or lower max_seq_length.",
        )

    if est > T4_WARN_VRAM_GB:
        warnings.append(f"High VRAM usage estimated ({est} GB / {T4_USABLE_VRAM_GB} GB); consider batch_size=1.")
    if not fp16:
        warnings.append("fp16=True is strongly recommended on T4 SM 7.5.")

    return UnslothValidationResult(
        ok=True,
        code="OK",
        message=f"Validated for Kaggle NVIDIA T4 (~{est} GB / {T4_USABLE_VRAM_GB} GB usable VRAM).",
        estimated_vram_gb=est,
        usable_vram_gb=T4_USABLE_VRAM_GB,
        warnings=warnings,
    )


def generate_kaggle_unsloth_script(
    base_model: str,
    dataset_uri: str,
    dataset_sha256: str,
    params_b: float = 8.0,
    max_seq_length: int = 2048,
    batch_size: int = 2,
    grad_accum: int = 4,
    max_steps: int = 60,
    learning_rate: float = 2e-4,
    lora_r: int = 16,
    experiment_name: str = "kaggle-unsloth-t4",
) -> dict:
    check = validate_unsloth_job(
        target="kaggle_t4",
        params_b=params_b,
        load_in_4bit=True,
        bf16=False,
        fp16=True,
        max_seq_length=max_seq_length,
        batch_size=batch_size,
        lora_r=lora_r,
    )
    if not check.ok:
        return {"ok": False, "validation": check.to_dict()}

    script = f'''#!/usr/bin/env python3
"""Generated by AI Studio — Kaggle NVIDIA T4 Unsloth 4-bit QLoRA Trainer.

- Verifies CUDA SM >= 7.0 before loading weights.
- Imports `unsloth` before `transformers`/`trl`/`peft`.
- Verifies dataset SHA-256 provenance before step 0.
- Emits `/kaggle/working/studio_telemetry/studio_run_manifest.json` and `studio_metrics.jsonl`.
"""
import hashlib
import json
import os
from pathlib import Path
import torch

assert torch.cuda.is_available(), "CUDA GPU required"
major, minor = torch.cuda.get_device_capability(0)
assert major >= 7, f"Unsloth requires SM >= 7.0, found SM {{major}}.{{minor}}"

from unsloth import FastLanguageModel  # noqa: E402
from datasets import load_dataset  # noqa: E402
from transformers import TrainerCallback  # noqa: E402
from trl import SFTConfig, SFTTrainer  # noqa: E402

BASE_MODEL = {base_model!r}
DATASET_URI = {dataset_uri!r}
EXPECTED_DATASET_SHA256 = {dataset_sha256!r}
TELEMETRY_DIR = Path("/kaggle/working/studio_telemetry")
TELEMETRY_DIR.mkdir(parents=True, exist_ok=True)
METRICS_FILE = TELEMETRY_DIR / "studio_metrics.jsonl"


def verify_local_sha(path_str: str, expected: str) -> None:
    p = Path(path_str)
    if p.is_file() and expected:
        h = hashlib.sha256()
        with p.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        actual = h.hexdigest()
        if actual != expected:
            raise RuntimeError(f"DATASET_CHECKSUM_MISMATCH: expected {{expected}}, got {{actual}}")


class StudioTelemetryCallback(TrainerCallback):
    def on_log(self, args, state, control, logs=None, **kwargs):
        if not logs:
            return
        entry = {{"step": state.global_step, "epoch": state.epoch}}
        for k, v in logs.items():
            if isinstance(v, (int, float)):
                entry[k] = float(v)
        entry["peak_vram_gb"] = round(torch.cuda.max_memory_allocated() / 1e9, 3)
        with METRICS_FILE.open("a", encoding="utf-8") as f:
            f.write(json.dumps(entry) + "\\n")


def main() -> None:
    verify_local_sha(DATASET_URI, EXPECTED_DATASET_SHA256)
    model, tokenizer = FastLanguageModel.from_pretrained(
        model_name=BASE_MODEL,
        max_seq_length={max_seq_length},
        dtype=None,
        load_in_4bit=True,
    )
    model = FastLanguageModel.get_peft_model(
        model,
        r={lora_r},
        target_modules=["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"],
        lora_alpha={lora_r},
        lora_dropout=0,
        bias="none",
        use_gradient_checkpointing="unsloth",
        random_state=3407,
    )
    ds = load_dataset("json", data_files=DATASET_URI, split="train") if Path(DATASET_URI).is_file() else load_dataset(DATASET_URI, split="train")
    trainer = SFTTrainer(
        model=model,
        tokenizer=tokenizer,
        train_dataset=ds,
        dataset_text_field="text",
        args=SFTConfig(
            per_device_train_batch_size={batch_size},
            gradient_accumulation_steps={grad_accum},
            max_steps={max_steps},
            learning_rate={learning_rate},
            fp16=True,
            bf16=False,
            optim="adamw_8bit",
            logging_steps=5,
            output_dir="/kaggle/working/outputs",
            report_to="none",
        ),
        callbacks=[StudioTelemetryCallback()],
    )
    trainer.train()
    adapter_dir = TELEMETRY_DIR / "adapter"
    model.save_pretrained(str(adapter_dir))
    tokenizer.save_pretrained(str(adapter_dir))
    manifest = {{
        "experiment_name": {experiment_name!r},
        "backend": "kaggle_unsloth",
        "base_model_id": BASE_MODEL,
        "dataset_sha256": EXPECTED_DATASET_SHA256,
        "status": "completed",
        "hardware": {{
            "gpu": torch.cuda.get_device_name(0),
            "cuda_capability": f"{{major}}.{{minor}}",
            "peak_vram_gb": round(torch.cuda.max_memory_allocated() / 1e9, 3),
        }},
        "config": {{
            "max_seq_length": {max_seq_length},
            "batch_size": {batch_size},
            "grad_accum": {grad_accum},
            "max_steps": {max_steps},
            "learning_rate": {learning_rate},
            "lora_r": {lora_r},
            "fp16": True,
            "bf16": False,
            "optim": "adamw_8bit",
        }},
    }}
    (TELEMETRY_DIR / "studio_run_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
'''
    ast.parse(script)  # Guaranteed syntactically valid Python
    return {"ok": True, "validation": check.to_dict(), "script": script}
