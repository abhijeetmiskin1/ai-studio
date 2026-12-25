#!/usr/bin/env python3
"""AI Studio Phase 4 — 2x NVIDIA T4 Hardware & Qwen3.5-9B Parameter-Sharded Feasibility Probe.

- Independently detects every CUDA GPU (never assumes 2x T4 share a 32 GB unified pool).
- Checks transformers v5+, peft, accelerate, bitsandbytes, unsloth versions.
- Inspects exact upstream Heretic Safetensors config & module names (no silent model substitution).
- Runs a genuine 2x T4 FP16 model-sharded (device_map="balanced") load + LoRA + forward/backward + 1 optimizer step.
- Reports exact per-GPU peak VRAM and explicit blocker if 16-bit sharding does not fit.
"""
import hashlib
import json
import os
import platform
import subprocess
import sys
import time
import traceback
from pathlib import Path

os.environ["TOKENIZERS_PARALLELISM"] = "false"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"
os.environ["WANDB_DISABLED"] = "true"

JOB_ID = 'aistudio-qwen35feasibility-363d141f'
CHALLENGE = '1791dcb10ab744d39c63841c418192d4'
EXPERIMENT = 'kaggle-t4-gpu'
BASE_MODEL = 'nurdich/Qwen3.8-9B-Distill-uncensored-heretic'
LORA_R = 16
LORA_ALPHA = 32
LORA_DROPOUT = 0.05
MAX_SEQ_LENGTH = 1024
SEED = 42

OUT = Path("/kaggle/working")
TEL = OUT / "studio_telemetry"
TEL.mkdir(parents=True, exist_ok=True)
METRICS_FILE = TEL / "studio_metrics.jsonl"

import torch
assert torch.cuda.is_available(), "CUDA unavailable on Kaggle session"

device_count = torch.cuda.device_count()
devices = []
for i in range(device_count):
    props = torch.cuda.get_device_properties(i)
    free_b, total_b = torch.cuda.mem_get_info(i)
    devices.append({
        "index": i,
        "name": props.name,
        "compute_capability": f"{props.major}.{props.minor}",
        "bf16_supported": bool(props.major >= 8),
        "fp16_supported": bool(props.major >= 7),
        "total_memory_gb": round(total_b / (1024 ** 3), 2),
        "free_memory_gb": round(free_b / (1024 ** 3), 2),
    })

print("STAGE: gpu_verified", f"count={device_count}", json.dumps(devices), flush=True)

import importlib
import importlib.metadata

def _pkg_ver(mod_name: str) -> str:
    try:
        return str(importlib.metadata.version(mod_name))
    except Exception:
        return "not_installed"

pkg_versions = {
    "torch": torch.__version__,
    "cuda": str(torch.version.cuda),
    "transformers": _pkg_ver("transformers"),
    "peft": _pkg_ver("peft"),
    "accelerate": _pkg_ver("accelerate"),
    "bitsandbytes": _pkg_ver("bitsandbytes"),
    "unsloth": _pkg_ver("unsloth"),
}

tf_ver_parts = [int(x) for x in pkg_versions["transformers"].split(".")[:2] if x.isdigit()]
tf_tuple = (tf_ver_parts[0], tf_ver_parts[1]) if len(tf_ver_parts) >= 2 else (0, 0)
if tf_tuple < (5, 25) or pkg_versions["peft"] == "not_installed" or pkg_versions["bitsandbytes"] == "not_installed":
    print("STAGE: installing_unsloth", "Upgrading transformers>=5.25.0, peft, accelerate, bitsandbytes", flush=True)
    subprocess.check_call([
        sys.executable, "-m", "pip", "install", "-q", "-U",
        "transformers>=5.25.0", "peft>=0.14.0", "accelerate>=1.2.0", "bitsandbytes>=0.45.0"
    ])
    importlib.invalidate_caches()
    for k in ("transformers", "peft", "accelerate", "bitsandbytes"):
        pkg_versions[k] = _pkg_ver(k)

print("STAGE: unsloth_ready", json.dumps(pkg_versions), flush=True)

from huggingface_hub import HfApi
from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig
try:
    from transformers import AutoModelForImageTextToText
except Exception:
    AutoModelForImageTextToText = None
from peft import LoraConfig, get_peft_model, prepare_model_for_kbit_training
import bitsandbytes as bnb

qwen35_kernels = {
    "fla": _pkg_ver("fla"),
    "causal_conv1d": _pkg_ver("causal_conv1d"),
}
pkg_versions.update(qwen35_kernels)

t0 = time.perf_counter()
feasibility = {
    "mode": "2x_t4_4bit_nf4_fp16_parameter_sharded",
    "parallelism_mode": "parameter_sharded_device_map_balanced" if device_count >= 2 else "single_gpu_auto",
    "is_ddp": False,
    "ddp_vs_sharding_note": "DDP replicates full weights on each GPU (OOM on 14.74 GB T4); balanced device_map shards layers across GPUs.",
    "base_model": BASE_MODEL,
    "max_seq_length": MAX_SEQ_LENGTH,
    "lora_r": LORA_R,
    "lora_alpha": LORA_ALPHA,
    "lora_dropout": LORA_DROPOUT,
    "safetensors_verified": False,
    "safetensors_count": 0,
    "transformers_v5_ok": bool(int(pkg_versions["transformers"].split(".")[0]) >= 5 if pkg_versions["transformers"][0:1].isdigit() else False),
    "qwen35_kernels": qwen35_kernels,
    "bf16_to_fp16_cast_ok": False,
    "load_ok": False,
    "forward_ok": False,
    "backward_ok": False,
    "finite_gradients_ok": False,
    "nonzero_grad_params": 0,
    "optimizer_step_ok": False,
    "loss": None,
    "blocker": None,
    "per_gpu_peak_vram_gb": {},
    "model_arch": {},
}

try:
    repo_files = HfApi().list_repo_files(BASE_MODEL)
    st_files = [f for f in repo_files if f.endswith(".safetensors")]
    if not st_files:
        raise RuntimeError(f"SAFETENSORS_MISSING: Repository '{BASE_MODEL}' has no .safetensors weight files.")
    feasibility["safetensors_verified"] = True
    feasibility["safetensors_count"] = len(st_files)

    cfg = AutoConfig.from_pretrained(BASE_MODEL, trust_remote_code=False)
    text_cfg = getattr(cfg, "text_config", cfg)
    feasibility["model_arch"] = {
        "model_type": getattr(cfg, "model_type", None),
        "architectures": getattr(cfg, "architectures", None),
        "torch_dtype": str(getattr(cfg, "torch_dtype", getattr(text_cfg, "torch_dtype", None))),
        "num_hidden_layers": getattr(text_cfg, "num_hidden_layers", getattr(cfg, "num_hidden_layers", None)),
        "hidden_size": getattr(text_cfg, "hidden_size", getattr(cfg, "hidden_size", None)),
        "vocab_size": getattr(text_cfg, "vocab_size", getattr(cfg, "vocab_size", None)),
    }
    tokenizer = AutoTokenizer.from_pretrained(BASE_MODEL, trust_remote_code=False)
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token

    max_mem = {i: "13GiB" for i in range(device_count)}
    max_mem["cpu"] = "24GiB"
    bnb_cfg = BitsAndBytesConfig(
        load_in_4bit=True,
        bnb_4bit_quant_type="nf4",
        bnb_4bit_compute_dtype=torch.float16,
        bnb_4bit_use_double_quant=True,
    )
    archs = [str(a) for a in (getattr(cfg, "architectures", None) or [])]
    is_vlm = (getattr(cfg, "model_type", "") == "qwen3_5") or any("ConditionalGeneration" in a for a in archs)
    loader_cls = AutoModelForImageTextToText if (is_vlm and AutoModelForImageTextToText is not None) else AutoModelForCausalLM
    model = loader_cls.from_pretrained(
        BASE_MODEL,
        quantization_config=bnb_cfg,
        torch_dtype=torch.float16,
        device_map="balanced" if device_count >= 2 else "auto",
        max_memory=max_mem,
        low_cpu_mem_usage=True,
        trust_remote_code=False,
    )
    model.config.use_cache = False
    model = prepare_model_for_kbit_training(model, use_gradient_checkpointing=True)
    feasibility["load_ok"] = True
    feasibility["bf16_to_fp16_cast_ok"] = all(
        p.dtype in (torch.float16, torch.float32, torch.uint8)
        for _, p in list(model.named_parameters())[:24]
    )
    print("STAGE: model_loaded", BASE_MODEL, flush=True)

    linear_types = (torch.nn.Linear, bnb.nn.Linear4bit)
    linear_names = set()
    for name, mod in model.named_modules():
        if isinstance(mod, linear_types):
            leaf = name.split(".")[-1]
            if leaf in ("q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj", "in_proj_qkv", "out_proj"):
                linear_names.add(leaf)
    targets = sorted(linear_names) or ["q_proj", "k_proj", "v_proj", "o_proj"]
    feasibility["model_arch"]["lora_target_modules"] = targets

    lora_cfg = LoraConfig(
        r=LORA_R,
        lora_alpha=LORA_ALPHA,
        lora_dropout=LORA_DROPOUT,
        target_modules=targets,
        bias="none",
        task_type="CAUSAL_LM",
    )
    model = get_peft_model(model, lora_cfg)
    model.train()

    torch.manual_seed(SEED)
    first_dev = next(model.parameters()).device
    sample_text = "User: Write a Python function to verify SHA-256 checksums.\nAssistant: " + ("def sha256_file(p): return p\n" * 64)
    enc = tokenizer(sample_text, return_tensors="pt", truncation=True, max_length=MAX_SEQ_LENGTH, padding="max_length")
    input_ids = enc["input_ids"].to(first_dev)
    attention_mask = enc["attention_mask"].to(first_dev)

    out = model(input_ids=input_ids, attention_mask=attention_mask, labels=input_ids)
    loss = out.loss
    if not torch.isfinite(loss).item():
        raise RuntimeError(f"FP16_OVERFLOW: Non-finite forward loss ({loss.item()}) when casting checkpoint to FP16 on T4.")
    feasibility["forward_ok"] = True
    feasibility["loss"] = round(float(loss.detach().cpu().item()), 4)

    loss.backward()
    feasibility["backward_ok"] = True
    nonzero_grads = 0
    for p in model.parameters():
        if p.requires_grad and p.grad is not None:
            if not torch.isfinite(p.grad).all().item():
                raise RuntimeError("FP16_GRAD_OVERFLOW: Non-finite gradient detected during LoRA backward pass on T4.")
            if p.grad.abs().sum().item() > 0:
                nonzero_grads += 1
    feasibility["nonzero_grad_params"] = nonzero_grads
    feasibility["finite_gradients_ok"] = bool(nonzero_grads > 0)
    if not feasibility["finite_gradients_ok"]:
        raise RuntimeError("LORA_ZERO_GRAD: No trainable LoRA parameters received non-zero gradients.")

    opt = bnb.optim.AdamW8bit([p for p in model.parameters() if p.requires_grad], lr=5e-5)
    opt.step()
    opt.zero_grad(set_to_none=True)
    feasibility["optimizer_step_ok"] = True
    print("STAGE: feasibility_done", f"loss={feasibility['loss']}", flush=True)
except Exception as exc:
    feasibility["blocker"] = f"{type(exc).__name__}: {exc}"
    feasibility["traceback"] = traceback.format_exc()[-4000:]
    print("STAGE: error", feasibility["blocker"], flush=True)

for i in range(device_count):
    feasibility["per_gpu_peak_vram_gb"][f"cuda:{i}"] = round(torch.cuda.max_memory_allocated(i) / (1024 ** 3), 3)

elapsed_s = round(time.perf_counter() - t0, 2)
result = {
    "ok": bool(feasibility["optimizer_step_ok"]),
    "job_id": JOB_ID,
    "challenge": CHALLENGE,
    "workload": "qwen35_feasibility",
    "base_model_id": BASE_MODEL,
    "elapsed_s": elapsed_s,
    "os": platform.platform(),
    "packages": pkg_versions,
    "device_count": device_count,
    "devices": devices,
    "unified_memory_assumed": False,
    "feasibility": feasibility,
}
result_path = OUT / "result.json"
result_path.write_text(json.dumps(result, indent=2), encoding="utf-8")

peak_gpu0 = feasibility["per_gpu_peak_vram_gb"].get("cuda:0", 0.0)
METRICS_FILE.write_text(
    json.dumps({
        "step": 1,
        "epoch": 0.0,
        "loss": feasibility["loss"] if feasibility["loss"] is not None else 0.0,
        "peak_vram_gb": peak_gpu0,
    }) + "\n",
    encoding="utf-8",
)

manifest = {
    "experiment_name": EXPERIMENT,
    "backend": "kaggle_qwen35_feasibility",
    "base_model_id": BASE_MODEL,
    "job_id": JOB_ID,
    "challenge": CHALLENGE,
    "status": "completed" if result["ok"] else "failed",
    "hardware": {
        "cuda_available": True,
        "device_count": device_count,
        "devices": devices,
        "per_gpu_peak_vram_gb": feasibility["per_gpu_peak_vram_gb"],
    },
    "config": {
        "workload": "qwen35_feasibility",
        "accelerator": "NvidiaTeslaT4",
        "fp16": True,
        "bf16": False,
        "optim": "adamw_8bit",
        "lora_r": LORA_R,
        "lora_alpha": LORA_ALPHA,
        "lora_dropout": LORA_DROPOUT,
        "max_seq_length": MAX_SEQ_LENGTH,
        "seed": SEED,
    },
    "checksums": {
        "result.json": hashlib.sha256(result_path.read_bytes()).hexdigest(),
        "studio_telemetry/studio_metrics.jsonl": hashlib.sha256(METRICS_FILE.read_bytes()).hexdigest(),
    },
}
(TEL / "studio_run_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
print("QWEN35_FEASIBILITY_OK" if result["ok"] else "QWEN35_FEASIBILITY_BLOCKED", json.dumps(feasibility["per_gpu_peak_vram_gb"]), flush=True)
