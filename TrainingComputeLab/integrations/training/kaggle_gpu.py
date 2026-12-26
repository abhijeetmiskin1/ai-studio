#!/usr/bin/env python3
"""AI Studio Kaggle GPU T4 x2 Execution & Telemetry Bridge.

Reuses:
- Official Kaggle CLI 2.2.5 (`candidate/environments/kaggle/bin/kaggle`)
- Existing `integrations/training/unsloth.py` (T4 14.74 GB VRAM & FP16 guardrails)
- Existing `integrations/training/experiments.py` (`ExperimentStore` -> `registry/studio.db`)

Never duplicates databases, registries, or telemetry pipelines.
Never displays or logs Kaggle credentials.
Never uses retired NvidiaTeslaP100.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(STUDIO_ROOT))

from integrations.core import schema as nextgen_schema  # noqa: E402
from integrations.datasets.dataset_lab import DatasetLab  # noqa: E402
from integrations.training.experiments import ExperimentStore  # noqa: E402
from integrations.training.privacy import (
    audit_privacy,
    harden_local_privacy_permissions,
    redact_secrets,
    scan_script_for_public_uploads,
)  # noqa: E402
from integrations.training.unsloth import validate_unsloth_job  # noqa: E402

def _resolve_data_root() -> Path:
    env_root = os.environ.get("AI_STUDIO_ROOT", "").strip()
    if env_root:
        return Path(env_root).expanduser()
    cand = STUDIO_ROOT / "candidate"
    if cand.is_dir() and os.access(cand, os.W_OK):
        return cand
    dev_cand = Path.home() / "AppData" / "Ai studio" / "candidate"
    if dev_cand.is_dir() and os.access(dev_cand, os.W_OK):
        return dev_cand
    return Path.home() / "Library" / "Application Support" / "AI Studio"


DATA_ROOT = _resolve_data_root()
KAGGLE_CLI = DATA_ROOT / "environments" / "kaggle" / "bin" / "kaggle"
KAGGLE_WORK_ROOT = DATA_ROOT / "kaggle"


def _resolve_kaggle_cli() -> Path:
    candidates = [
        DATA_ROOT / "environments" / "kaggle" / "bin" / "kaggle",
        STUDIO_ROOT / "candidate" / "environments" / "kaggle" / "bin" / "kaggle",
        Path.home() / "AppData" / "Ai studio" / "candidate" / "environments" / "kaggle" / "bin" / "kaggle",
    ]
    for p in candidates:
        if p.is_file():
            return p
    try:
        uv_cli = Path(_real_home()) / ".local" / "bin" / "kaggle"
        if uv_cli.is_file():
            return uv_cli
    except OSError:
        pass
    return KAGGLE_CLI
ALLOWED_ACCELERATORS = ("none", "NvidiaTeslaT4", "TpuV5E8")
RETIRED_ACCELERATORS = ("NvidiaTeslaP100",)
HERETIC_9B_REPO = "nurdich/Qwen3.8-9B-Distill-uncensored-heretic"
HERETIC_9B_LINEAGE = "Qwen/Qwen3.5-9B"
HF_REPO_PATTERN = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*$")
FEASIBILITY_REGISTRY_PATH = KAGGLE_WORK_ROOT / "feasibility_passed.json"
GGUF_ONLY_PUBLISHERS = frozenset({
    "mradermacher",
    "bartowski",
    "thebloke",
    "lmstudio-community",
    "quantfactory",
    "ggml-org",
    "mlx-community",
})
UNSLOTH_4BIT_PRESETS = frozenset({
    "unsloth/gemma-4-E4B-it-unsloth-bnb-4bit",
    "unsloth/Qwen3.5-9B-unsloth-bnb-4bit",
    "unsloth/Qwen3-8B-unsloth-bnb-4bit",
    "unsloth/Qwen2.5-7B-Instruct-bnb-4bit",
    "unsloth/Qwen2.5-Coder-7B-Instruct-bnb-4bit",
    "unsloth/gemma-2-9b-it-bnb-4bit",
    "unsloth/Llama-3.1-8B-Instruct-bnb-4bit",
    "unsloth/Qwen2.5-3B-Instruct-bnb-4bit",
    "unsloth/Llama-3.2-1B-Instruct-bnb-4bit",
    "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit",
})
SECRET_PATTERNS = re.compile(r"(KAGGLE_KEY|KAGGLE_API_TOKEN|access_token|refresh_token|Bearer\s+\S+)", re.I)


def validate_hf_model_spec(base_model: str) -> dict:
    """Validate an exact Hugging Face model repo ID without any silent fallback or substitution."""
    bm = (base_model or "").strip()
    if not bm:
        return {
            "ok": False,
            "code": "INVALID_HF_MODEL",
            "error": "HF Model ID is empty. Enter an exact Hugging Face org/repo ID or choose a preset.",
        }
    if bm.startswith("/") or bm.startswith("~"):
        return {
            "ok": False,
            "code": "INVALID_HF_MODEL",
            "error": f"'{bm}' is a local Mac path, not a Hugging Face org/repo. Use an upstream Safetensors repo (e.g. {HERETIC_9B_REPO}) or an Unsloth preset.",
        }
    if not HF_REPO_PATTERN.match(bm):
        return {
            "ok": False,
            "code": "INVALID_HF_MODEL",
            "error": f"'{bm}' is not a valid Hugging Face 'org/repo' identifier.",
        }
    org = bm.split("/", 1)[0].lower()
    bm_low = bm.lower()
    if org in GGUF_ONLY_PUBLISHERS or bm_low.endswith(".gguf") or bm_low.endswith("-gguf") or "-mlx-" in bm_low:
        return {
            "ok": False,
            "code": "GGUF_OR_MLX_ONLY_REPO",
            "error": f"'{bm}' is a GGUF/MLX-only repository that Kaggle cannot fine-tune directly. Use the exact upstream Safetensors repo '{HERETIC_9B_REPO}' instead (never silently substituted).",
        }
    is_heretic = bm == HERETIC_9B_REPO or ("heretic" in bm_low and "qwen" in bm_low)
    is_unsloth = bm in UNSLOTH_4BIT_PRESETS or (org == "unsloth" and "4bit" in bm_low)
    if is_heretic:
        arch = "qwen35 (Gated DeltaNet + Attention, 9B)"
        precision = "BF16 Safetensors -> FP16 cast on T4 (SM 7.5, no native BF16)"
        lineage = f"{HERETIC_9B_LINEAGE} -> {bm}"
        sharding_mode = "2x T4 parameter-sharded (device_map=balanced, NOT DDP)"
        requires_probe = True
    elif is_unsloth:
        arch = "Unsloth 4-bit QLoRA (bnb-4bit)"
        precision = "4-bit NF4 weights + FP16 compute (T4 SM 7.5)"
        lineage = bm
        sharding_mode = "Single T4 GPU (CUDA_VISIBLE_DEVICES=0)"
        requires_probe = False
    else:
        arch = "Custom HF Safetensors (verified at probe time)"
        precision = "Safetensors -> FP16 on T4 (SM 7.5)"
        lineage = f"Custom HF checkpoint: {bm}"
        sharding_mode = "2x T4 parameter-sharded probe required before full training"
        requires_probe = True
    return {
        "ok": True,
        "repo": bm,
        "architecture": arch,
        "precision": precision,
        "lineage": lineage,
        "sharding_mode": sharding_mode,
        "safetensors_required": True,
        "is_heretic": is_heretic,
        "is_unsloth_preset": is_unsloth,
        "requires_feasibility_probe": requires_probe,
    }


def load_feasibility_passed_models(registry_path: Path | None = None) -> dict[str, dict]:
    p = registry_path or FEASIBILITY_REGISTRY_PATH
    if not p.is_file():
        return {}
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def record_feasibility_passed_model(base_model: str, details: dict, registry_path: Path | None = None) -> dict:
    p = registry_path or FEASIBILITY_REGISTRY_PATH
    p.parent.mkdir(parents=True, exist_ok=True)
    reg = load_feasibility_passed_models(p)
    entry = {
        "base_model": base_model,
        "passed": True,
        "recorded_at": _now_iso(),
        **details,
    }
    reg[base_model] = entry
    p.write_text(json.dumps(reg, indent=2), encoding="utf-8")
    return entry


def is_feasibility_passed(base_model: str, registry_path: Path | None = None) -> bool:
    reg = load_feasibility_passed_models(registry_path)
    entry = reg.get((base_model or "").strip())
    return bool(isinstance(entry, dict) and entry.get("passed") is True)


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _real_home() -> str:
    # Prefer the actual macOS user home where ~/.kaggle OAuth credentials live
    env_home = os.environ.get("KAGGLE_USER_HOME")
    if env_home:
        return env_home
    parts = STUDIO_ROOT.parts
    if len(parts) >= 3 and parts[1] == "Users":
        return f"/Users/{parts[2]}"
    return os.path.expanduser("~")


def _sanitize_output(text: str) -> str:
    lines = []
    for line in (text or "").splitlines():
        if SECRET_PATTERNS.search(line):
            lines.append("[REDACTED_CREDENTIAL_LINE]")
        else:
            lines.append(redact_secrets(line))
    return "\n".join(lines)


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def normalize_kaggle_status(raw: str) -> str:
    s = (raw or "").upper()
    if "404" in s or "NOT FOUND" in s:
        return "NOT_FOUND_OR_NEVER_RUN"
    if "COMPLETE" in s:
        return "COMPLETE"
    if "ERROR" in s or "FAIL" in s:
        return "FAILED"
    if "CANCEL" in s:
        return "CANCELLED"
    if "RUNNING" in s:
        return "RUNNING"
    if "QUEUED" in s or "PENDING" in s:
        return "QUEUED"
    if "TIMEOUT" in s:
        return "TIMED_OUT"
    return "UNKNOWN"


class KaggleGPURunner:
    def __init__(self, db_path: Path | str | None = None, cli_path: Path | None = None):
        self.db_path = db_path
        self.cli = cli_path or _resolve_kaggle_cli()
        self.store = ExperimentStore(db_path)

    def _run_cli(self, args: list[str], timeout_s: float = 120.0) -> tuple[int, str, str]:
        if not self.cli.is_file():
            raise FileNotFoundError(f"Kaggle CLI not found at {self.cli}")
        env = {
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
            "HOME": _real_home(),
            "LANG": "en_US.UTF-8",
        }
        proc = subprocess.run(
            [str(self.cli)] + args,
            capture_output=True,
            text=True,
            timeout=timeout_s,
            env=env,
        )
        return proc.returncode, _sanitize_output(proc.stdout), _sanitize_output(proc.stderr)

    # ------------------------------------------------------------------
    # 1 & 2. Detect CLI & Validate Account (never exposing credentials)
    # ------------------------------------------------------------------
    def check_auth(self) -> dict:
        if not self.cli.is_file():
            return {"ok": False, "cli_installed": False, "authenticated": False, "error": "Kaggle CLI missing"}
        rc_v, out_v, _ = self._run_cli(["--version"], timeout_s=15)
        version = out_v.strip() if rc_v == 0 else "unknown"
        try:
            rc, out, err = self._run_cli(["config", "view"], timeout_s=20)
        except Exception as exc:
            return {"ok": False, "cli_installed": True, "cli_version": version, "authenticated": False, "error": str(exc)}
        combined = f"{out}\n{err}".strip()
        if rc != 0 and "authentication required" in combined.lower():
            return {
                "ok": False,
                "cli_installed": True,
                "cli_version": version,
                "authenticated": False,
                "username": None,
                "quota": None,
                "error": "Kaggle authentication required. Click 'Login with Kaggle' (OAuth) or save your token to ~/.kaggle/access_token.",
            }
        m_user = re.search(r"-\s*username:\s*([A-Za-z0-9._-]+)", combined)
        username = m_user.group(1) if m_user else None

        # Probe quota to confirm OAuth/API token actually authenticates live
        quota_info: dict[str, Any] | None = None
        live_authed = False
        quota_err = None
        try:
            qrc, qout, qerr = self._run_cli(["quota"], timeout_s=25)
            if qrc == 0 and qout.strip():
                live_authed = True
                quota_info = {"raw": qout.strip()[:400]}
            else:
                raw_err = (qerr or qout).strip()
                if "authentication required" in raw_err.lower():
                    quota_err = "Kaggle authentication required. Click 'Login with Kaggle' (OAuth) or save your token to ~/.kaggle/access_token."
                else:
                    quota_err = raw_err[:300]
        except Exception as exc:
            quota_err = str(exc)[:300]

        return {
            "ok": live_authed,
            "cli_installed": True,
            "cli_version": version,
            "authenticated": live_authed,
            "username": username,
            "quota": quota_info,
            "error": None if live_authed else (quota_err or "Kaggle authentication not verified"),
        }

    # ------------------------------------------------------------------
    # 3 & 4. Build Reproducible GPU Smoke / Unsloth T4 x2 Kernels
    # ------------------------------------------------------------------
    @staticmethod
    def _gpu_smoke_script(job_id: str, challenge: str, experiment_name: str) -> str:
        return f'''#!/usr/bin/env python3
"""AI Studio Kaggle GPU T4 x2 Smoke & Hardware Verification Kernel."""
import hashlib
import json
import os
import platform
import time
from pathlib import Path
import torch

JOB_ID = {job_id!r}
CHALLENGE = {challenge!r}
EXPERIMENT = {experiment_name!r}
OUT = Path("/kaggle/working")
TEL = OUT / "studio_telemetry"
TEL.mkdir(parents=True, exist_ok=True)

assert torch.cuda.is_available(), "CUDA is unavailable on this Kaggle session"
device_count = torch.cuda.device_count()
devices = []
t0 = time.perf_counter()
for i in range(device_count):
    dev = torch.device(f"cuda:{{i}}")
    props = torch.cuda.get_device_properties(i)
    free_b, total_b = torch.cuda.mem_get_info(i)
    a = torch.ones((256, 256), dtype=torch.float16, device=dev)
    b = torch.ones((256, 256), dtype=torch.float16, device=dev)
    torch.cuda.synchronize(dev)
    t_dev = time.perf_counter()
    c = a @ b
    torch.cuda.synchronize(dev)
    dev_ms = round((time.perf_counter() - t_dev) * 1000, 3)
    ok_val = bool(c.is_cuda and torch.all(c == 256).item())
    assert ok_val, f"FP16 matmul verification failed on cuda:{{i}}"
    devices.append({{
        "index": i,
        "name": props.name,
        "compute_capability": f"{{props.major}}.{{props.minor}}",
        "total_memory_bytes": int(total_b),
        "free_memory_bytes": int(free_b),
        "total_memory_gb": round(total_b / (1024 ** 3), 2),
        "free_memory_gb": round(free_b / (1024 ** 3), 2),
        "matmul_ms": dev_ms,
        "fp16_matmul_verified": ok_val,
    }})

elapsed_ms = round((time.perf_counter() - t0) * 1000, 2)
peak_gb = round(torch.cuda.max_memory_allocated(0) / 1e9, 4)

result = {{
    "ok": True,
    "job_id": JOB_ID,
    "challenge": CHALLENGE,
    "workload": "gpu_smoke",
    "os": platform.platform(),
    "cuda_available": True,
    "torch_version": torch.__version__,
    "cuda_version": torch.version.cuda,
    "device_count": device_count,
    "devices": devices,
    "single_gpu_default": True,
    "unified_memory_assumed": False,
    "elapsed_ms": elapsed_ms,
}}
result_path = OUT / "result.json"
result_path.write_text(json.dumps(result, indent=2), encoding="utf-8")

metrics_path = TEL / "studio_metrics.jsonl"
metrics_path.write_text(
    json.dumps({{"step": 1, "epoch": 1.0, "gpu_matmul_ms": elapsed_ms, "peak_vram_gb": peak_gb}}) + "\\n",
    encoding="utf-8",
)

manifest = {{
    "experiment_name": EXPERIMENT,
    "backend": "kaggle_trl",
    "base_model_id": "cuda-fp16-smoke",
    "job_id": JOB_ID,
    "challenge": CHALLENGE,
    "status": "completed",
    "hardware": {{
        "cuda_available": True,
        "cuda_version": torch.version.cuda,
        "torch_version": torch.__version__,
        "device_count": device_count,
        "devices": devices,
    }},
    "config": {{
        "workload": "gpu_smoke",
        "accelerator": "NvidiaTeslaT4",
        "fp16": True,
        "bf16": False,
        "single_gpu_only": True,
    }},
    "checksums": {{
        "result.json": hashlib.sha256(result_path.read_bytes()).hexdigest(),
        "studio_telemetry/studio_metrics.jsonl": hashlib.sha256(metrics_path.read_bytes()).hexdigest(),
    }},
}}
(TEL / "studio_run_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
print("GPU_SMOKE_OK", device_count, devices[0]["name"])
'''

    @staticmethod
    def _normalize_sft_row(obj: dict) -> dict | None:
        if not isinstance(obj, dict):
            return None
        if isinstance(obj.get("text"), str) and obj["text"].strip():
            return {"text": obj["text"].strip()[:2000]}
        if "user" in obj and "assistant" in obj and str(obj.get("assistant") or "").strip():
            parts = []
            if obj.get("system") and str(obj["system"]).strip():
                parts.append(f"System: {str(obj['system']).strip()}")
            parts.append(f"User: {str(obj['user']).strip()}")
            parts.append(f"Assistant: {str(obj['assistant']).strip()}")
            return {"text": "\n".join(parts)[:2000]}
        if isinstance(obj.get("instruction"), str) and isinstance(obj.get("output"), str):
            inp = str(obj.get("input") or "").strip()
            prompt = f"{obj['instruction'].strip()}\n{inp}" if inp else obj["instruction"].strip()
            return {"text": f"User: {prompt}\nAssistant: {obj['output'].strip()}"[:2000]}
        if isinstance(obj.get("prompt"), str) and isinstance(obj.get("completion"), str):
            return {"text": f"User: {obj['prompt'].strip()}\nAssistant: {obj['completion'].strip()}"[:2000]}
        if isinstance(obj.get("question"), str) and isinstance(obj.get("answer"), str):
            return {"text": f"User: {obj['question'].strip()}\nAssistant: {obj['answer'].strip()}"[:2000]}
        if isinstance(obj.get("messages"), list):
            parts = []
            for m in obj["messages"]:
                if isinstance(m, dict) and m.get("content"):
                    role = str(m.get("role", "user")).capitalize()
                    parts.append(f"{role}: {str(m['content']).strip()}")
            if parts:
                return {"text": "\n".join(parts)[:2000]}
        if isinstance(obj.get("conversations"), list):
            parts = []
            for m in obj["conversations"]:
                if isinstance(m, dict):
                    txt = m.get("value") or m.get("content")
                    if txt:
                        role = str(m.get("from") or m.get("role") or "user").capitalize()
                        parts.append(f"{role}: {str(txt).strip()}")
            if parts:
                return {"text": "\n".join(parts)[:2000]}
        return None

    @staticmethod
    def _qwen35_feasibility_script(
        job_id: str,
        challenge: str,
        experiment_name: str,
        base_model: str = "nurdich/Qwen3.8-9B-Distill-uncensored-heretic",
        lora_r: int = 16,
        lora_alpha: int = 32,
        lora_dropout: float = 0.05,
        max_seq_length: int = 1024,
        seed: int = 42,
    ) -> str:
        return f'''#!/usr/bin/env python3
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

JOB_ID = {job_id!r}
CHALLENGE = {challenge!r}
EXPERIMENT = {experiment_name!r}
BASE_MODEL = {base_model!r}
LORA_R = {int(lora_r)}
LORA_ALPHA = {int(lora_alpha)}
LORA_DROPOUT = {float(lora_dropout)}
MAX_SEQ_LENGTH = {int(max_seq_length)}
SEED = {int(seed)}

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
    devices.append({{
        "index": i,
        "name": props.name,
        "compute_capability": f"{{props.major}}.{{props.minor}}",
        "bf16_supported": bool(props.major >= 8),
        "fp16_supported": bool(props.major >= 7),
        "total_memory_gb": round(total_b / (1024 ** 3), 2),
        "free_memory_gb": round(free_b / (1024 ** 3), 2),
    }})

print("STAGE: gpu_verified", f"count={{device_count}}", json.dumps(devices), flush=True)

import importlib
import importlib.metadata

def _pkg_ver(mod_name: str) -> str:
    try:
        return str(importlib.metadata.version(mod_name))
    except Exception:
        return "not_installed"

pkg_versions = {{
    "torch": torch.__version__,
    "cuda": str(torch.version.cuda),
    "transformers": _pkg_ver("transformers"),
    "peft": _pkg_ver("peft"),
    "accelerate": _pkg_ver("accelerate"),
    "bitsandbytes": _pkg_ver("bitsandbytes"),
    "unsloth": _pkg_ver("unsloth"),
}}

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

qwen35_kernels = {{
    "fla": _pkg_ver("fla"),
    "causal_conv1d": _pkg_ver("causal_conv1d"),
}}
pkg_versions.update(qwen35_kernels)

t0 = time.perf_counter()
feasibility = {{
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
    "per_gpu_peak_vram_gb": {{}},
    "model_arch": {{}},
}}

try:
    repo_files = HfApi().list_repo_files(BASE_MODEL)
    st_files = [f for f in repo_files if f.endswith(".safetensors")]
    if not st_files:
        raise RuntimeError(f"SAFETENSORS_MISSING: Repository '{{BASE_MODEL}}' has no .safetensors weight files.")
    feasibility["safetensors_verified"] = True
    feasibility["safetensors_count"] = len(st_files)

    cfg = AutoConfig.from_pretrained(BASE_MODEL, trust_remote_code=False)
    text_cfg = getattr(cfg, "text_config", cfg)
    feasibility["model_arch"] = {{
        "model_type": getattr(cfg, "model_type", None),
        "architectures": getattr(cfg, "architectures", None),
        "torch_dtype": str(getattr(cfg, "torch_dtype", getattr(text_cfg, "torch_dtype", None))),
        "num_hidden_layers": getattr(text_cfg, "num_hidden_layers", getattr(cfg, "num_hidden_layers", None)),
        "hidden_size": getattr(text_cfg, "hidden_size", getattr(cfg, "hidden_size", None)),
        "vocab_size": getattr(text_cfg, "vocab_size", getattr(cfg, "vocab_size", None)),
    }}
    tokenizer = AutoTokenizer.from_pretrained(BASE_MODEL, trust_remote_code=False)
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token

    max_mem = {{i: "13GiB" for i in range(device_count)}}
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
    sample_text = "User: Write a Python function to verify SHA-256 checksums.\\nAssistant: " + ("def sha256_file(p): return p\\n" * 64)
    enc = tokenizer(sample_text, return_tensors="pt", truncation=True, max_length=MAX_SEQ_LENGTH, padding="max_length")
    input_ids = enc["input_ids"].to(first_dev)
    attention_mask = enc["attention_mask"].to(first_dev)

    out = model(input_ids=input_ids, attention_mask=attention_mask, labels=input_ids)
    loss = out.loss
    if not torch.isfinite(loss).item():
        raise RuntimeError(f"FP16_OVERFLOW: Non-finite forward loss ({{loss.item()}}) when casting checkpoint to FP16 on T4.")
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
    print("STAGE: feasibility_done", f"loss={{feasibility['loss']}}", flush=True)
except Exception as exc:
    feasibility["blocker"] = f"{{type(exc).__name__}}: {{exc}}"
    feasibility["traceback"] = traceback.format_exc()[-4000:]
    print("STAGE: error", feasibility["blocker"], flush=True)

for i in range(device_count):
    feasibility["per_gpu_peak_vram_gb"][f"cuda:{{i}}"] = round(torch.cuda.max_memory_allocated(i) / (1024 ** 3), 3)

elapsed_s = round(time.perf_counter() - t0, 2)
result = {{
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
}}
result_path = OUT / "result.json"
result_path.write_text(json.dumps(result, indent=2), encoding="utf-8")

peak_gpu0 = feasibility["per_gpu_peak_vram_gb"].get("cuda:0", 0.0)
METRICS_FILE.write_text(
    json.dumps({{
        "step": 1,
        "epoch": 0.0,
        "loss": feasibility["loss"] if feasibility["loss"] is not None else 0.0,
        "peak_vram_gb": peak_gpu0,
    }}) + "\\n",
    encoding="utf-8",
)

manifest = {{
    "experiment_name": EXPERIMENT,
    "backend": "kaggle_qwen35_feasibility",
    "base_model_id": BASE_MODEL,
    "job_id": JOB_ID,
    "challenge": CHALLENGE,
    "status": "completed" if result["ok"] else "failed",
    "hardware": {{
        "cuda_available": True,
        "device_count": device_count,
        "devices": devices,
        "per_gpu_peak_vram_gb": feasibility["per_gpu_peak_vram_gb"],
    }},
    "config": {{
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
    }},
    "checksums": {{
        "result.json": hashlib.sha256(result_path.read_bytes()).hexdigest(),
        "studio_telemetry/studio_metrics.jsonl": hashlib.sha256(METRICS_FILE.read_bytes()).hexdigest(),
    }},
}}
(TEL / "studio_run_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
print("QWEN35_FEASIBILITY_OK" if result["ok"] else "QWEN35_FEASIBILITY_BLOCKED", json.dumps(feasibility["per_gpu_peak_vram_gb"]), flush=True)
'''

    def _load_local_path_rows(self, local_path: str | Path, max_rows: int = 2000) -> dict:
        """Recursively scan a local file or full folder of datasets, repair/normalize SFT rows, scan for secrets, and deduplicate."""
        root_p = Path(local_path).expanduser().resolve()
        if not root_p.exists():
            return {"ok": False, "code": "DATASET_NOT_FOUND", "error": f"Dataset path not found: {root_p}"}

        cap = 5000 if (not max_rows or int(max_rows) <= 0) else min(int(max_rows), 5000)
        allowed_exts = {".jsonl", ".ndjson", ".json", ".csv", ".tsv", ".parquet", ".txt", ".md"}
        secret_re = re.compile(r"(-----BEGIN [A-Z ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{36}|sk-[A-Za-z0-9]{32,})")
        src_files: list[Path] = []
        if root_p.is_file():
            src_files = [root_p]
        elif root_p.is_dir():
            for dirpath, dirnames, filenames in os.walk(root_p):
                dirnames[:] = [d for d in sorted(dirnames) if not d.startswith(".") and d != "__MACOSX"]
                for fn in sorted(filenames):
                    if fn.startswith("."):
                        continue
                    fp = Path(dirpath) / fn
                    if fp.suffix.lower() in allowed_exts:
                        src_files.append(fp)
                        if len(src_files) >= 1500:
                            break
                if len(src_files) >= 1500:
                    break
        if not src_files:
            return {
                "ok": False,
                "code": "EMPTY_SFT_ROWS",
                "error": f"No readable JSONL/JSON/CSV/TSV/Parquet/TXT files found in {root_p}",
            }

        rows: list[dict] = []
        seen: set[str] = set()
        files_used = 0
        rows_repaired = 0
        rows_skipped = 0
        rows_deduped = 0
        rows_redacted_secrets = 0

        def _push_row(raw_obj: dict | None, repaired: bool = False) -> None:
            nonlocal rows_repaired, rows_skipped, rows_deduped, rows_redacted_secrets
            if raw_obj is None:
                rows_skipped += 1
                return
            norm = self._normalize_sft_row(raw_obj)
            if not norm or not norm.get("text"):
                rows_skipped += 1
                return
            txt = norm["text"]
            if secret_re.search(txt):
                rows_redacted_secrets += 1
                rows_skipped += 1
                return
            if txt in seen:
                rows_deduped += 1
                return
            seen.add(txt)
            if repaired or "text" not in raw_obj:
                rows_repaired += 1
            rows.append(norm)

        import csv

        for p in src_files:
            before_count = len(rows)
            ext = p.suffix.lower().lstrip(".")
            try:
                if ext in ("jsonl", "ndjson"):
                    with p.open("r", encoding="utf-8", errors="replace") as f:
                        for line in f:
                            line = line.strip()
                            if not line:
                                continue
                            try:
                                obj = json.loads(line)
                                _push_row(obj if isinstance(obj, dict) else {"text": str(obj)}, repaired=not isinstance(obj, dict))
                            except Exception:
                                if len(line) >= 8:
                                    _push_row({"text": line}, repaired=True)
                                else:
                                    rows_skipped += 1
                            if len(rows) >= cap:
                                break
                elif ext == "json":
                    data = json.loads(p.read_text(encoding="utf-8", errors="replace"))
                    items = data if isinstance(data, list) else (data.get("data") or data.get("rows") or [data] if isinstance(data, dict) else [])
                    for item in items:
                        _push_row(item if isinstance(item, dict) else {"text": str(item)}, repaired=not isinstance(item, dict))
                        if len(rows) >= cap:
                            break
                elif ext in ("csv", "tsv"):
                    delim = "\t" if ext == "tsv" else ","
                    with p.open("r", encoding="utf-8", errors="replace", newline="") as f:
                        for rec in csv.DictReader(f, delimiter=delim):
                            _push_row(dict(rec), repaired=True)
                            if len(rows) >= cap:
                                break
                elif ext in ("txt", "md"):
                    with p.open("r", encoding="utf-8", errors="replace") as f:
                        for line in f:
                            s = line.strip()
                            if len(s) >= 12:
                                _push_row({"text": s}, repaired=True)
                            if len(rows) >= cap:
                                break
                elif ext == "parquet":
                    train_py = STUDIO_ROOT / "candidate" / "environments" / "training" / "bin" / "python"
                    if train_py.is_file():
                        need = max(1, cap - len(rows))
                        code = (
                            "import json, sys, pyarrow.parquet as pq; "
                            "t = pq.read_table(sys.argv[1]); "
                            "n = int(sys.argv[2]); "
                            "cols = t.column_names; "
                            "for i in range(min(n, t.num_rows)): "
                            "    print(json.dumps({c: t[c][i].as_py() for c in cols}, default=str))"
                        )
                        pr = subprocess.run([str(train_py), "-c", code, str(p), str(need)], capture_output=True, text=True, timeout=60)
                        if pr.returncode == 0:
                            for line in pr.stdout.splitlines():
                                try:
                                    _push_row(json.loads(line))
                                except Exception:
                                    rows_skipped += 1
                                if len(rows) >= cap:
                                    break
            except Exception:
                rows_skipped += 1
            if len(rows) > before_count:
                files_used += 1
            if len(rows) >= cap:
                break

        if not rows:
            return {
                "ok": False,
                "code": "EMPTY_SFT_ROWS",
                "error": "No valid SFT rows (text / system+user+assistant / instruction+output / prompt+completion / messages) found.",
            }
        ds_sha = hashlib.sha256(json.dumps(rows, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()
        return {
            "ok": True,
            "dataset_path": str(root_p),
            "dataset_sha256": ds_sha,
            "rows": rows,
            "stats": {
                "files_scanned": len(src_files),
                "files_used": files_used,
                "rows_loaded": len(rows),
                "rows_repaired": rows_repaired,
                "rows_deduped": rows_deduped,
                "rows_skipped": rows_skipped,
                "rows_redacted_secrets": rows_redacted_secrets,
            },
        }

    def _load_dataset_rows(self, dataset_id: str, max_rows: int = 2000) -> dict:
        """Verify Dataset Lab SHA-256 provenance and load normalized SFT rows before launch."""
        lab = DatasetLab(self.db_path)
        ver = lab.verify_integrity(dataset_id)
        if not ver.get("ok"):
            return {"ok": False, "code": ver.get("code", "DATASET_CHECKSUM_MISMATCH"), "error": ver.get("error")}
        ds = lab.get_dataset(dataset_id)
        local_root = ds.get("local_cache_path") or ds.get("source_uri")
        if not local_root or not Path(local_root).exists():
            return {
                "ok": False,
                "code": "DATASET_NOT_DOWNLOADED",
                "error": "Dataset is not downloaded locally on Mac yet. Click 'Download to Mac' in Dataset Lab first.",
            }
        loaded = self._load_local_path_rows(local_root, max_rows=max_rows)
        if not loaded.get("ok"):
            return loaded
        loaded["dataset_id"] = dataset_id
        loaded["dataset_sha256"] = ds["content_sha256"]
        return loaded

    @staticmethod
    def _unsloth_smoke_script(
        job_id: str,
        challenge: str,
        experiment_name: str,
        base_model: str = "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit",
        max_steps: int = 5,
        dataset_id: str | None = None,
        dataset_sha256: str | None = None,
        custom_rows: list[dict] | None = None,
        loops: int = 1,
        learning_rate: float = 5e-5,
        save_every: int = 50,
        batch_size: int = 1,
        grad_accum: int = 16,
        lora_r: int = 16,
        lora_alpha: int = 32,
        lora_dropout: float = 0.05,
        max_seq_length: int = 1024,
        lr_scheduler_type: str = "cosine",
        warmup_ratio: float = 0.05,
        seed: int = 42,
        dataset_source: str | None = None,
        dataset_stats: dict | None = None,
    ) -> str:
        default_rows = [
            {"text": "User: What is 2+2?\nAssistant: 4"},
            {"text": "User: Name the capital of France.\nAssistant: Paris"},
            {"text": "User: Define SQLite WAL mode.\nAssistant: Write-Ahead Logging enables concurrent reads."},
            {"text": "User: What is Python?\nAssistant: A high-level programming language."},
            {"text": "User: Convert 1 km to meters.\nAssistant: 1000 meters."},
            {"text": "User: What is H2O?\nAssistant: Water."},
            {"text": "User: Reverse the word cat.\nAssistant: tac"},
            {"text": "User: Is 7 prime?\nAssistant: Yes, 7 is prime."},
        ]
        rows_payload = custom_rows if custom_rows else default_rows
        import base64
        import zlib
        budget_b = 450_000
        embedded = list(rows_payload)
        raw_str = json.dumps(embedded, ensure_ascii=False)
        raw_bytes = raw_str.encode("utf-8")
        if len(raw_bytes) <= 120_000:
            rows_loader_expr = f"json.loads({raw_str!r})"
        else:
            comp_b64 = base64.b64encode(zlib.compress(raw_bytes, level=6)).decode("ascii")
            while len(comp_b64) > budget_b and len(embedded) > 50:
                embedded = embedded[: max(50, int(len(embedded) * 0.75))]
                raw_bytes = json.dumps(embedded, ensure_ascii=False).encode("utf-8")
                comp_b64 = base64.b64encode(zlib.compress(raw_bytes, level=6)).decode("ascii")
            rows_loader_expr = f"json.loads(zlib.decompress(base64.b64decode({comp_b64!r})).decode('utf-8'))"
        stats_merged = dict(dataset_stats or {})
        stats_merged["rows_embedded"] = len(embedded)
        stats_json = json.dumps(stats_merged, ensure_ascii=False)
        loops_n = max(1, min(int(loops), 20))
        steps_n = max(1, int(max_steps))
        lr_val = float(learning_rate)
        save_ev = max(5, int(save_every))
        bs_val = max(1, min(int(batch_size), 8))
        ga_val = max(1, min(int(grad_accum), 64))
        r_val = max(4, min(int(lora_r), 64))
        alpha_val = max(4, min(int(lora_alpha), 128))
        drop_val = max(0.0, min(float(lora_dropout), 0.5))
        seq_val = max(256, min(int(max_seq_length), 4096))
        sched_val = str(lr_scheduler_type or "cosine")
        warm_val = max(0.0, min(float(warmup_ratio), 0.5))
        seed_val = int(seed)
        use_unsloth_backend = (base_model in UNSLOTH_4BIT_PRESETS) or (base_model.lower().startswith("unsloth/") and "4bit" in base_model.lower())
        return f'''#!/usr/bin/env python3
"""AI Studio Kaggle GPU T4 x2 LoRA Training Kernel (Unsloth 4-bit or 2x T4 Parameter-Sharded QLoRA).

- Uses single-GPU Unsloth for pre-quantized `unsloth/*-4bit` presets, or 2x T4 parameter-sharded (`device_map=balanced`) 4-bit NF4 QLoRA for exact Safetensors checkpoints (e.g. Heretic 9B).
- Enforces CUDA SM >= 7.0, FP16 (not BF16), adamw_8bit, gradient checkpointing, cosine scheduler, warmup, seed.
- Deterministic train/val/test split isolation (zero val/test leakage into training).
- Supports multi-loop training, full-folder / Dataset Lab SFT datasets, and structured error telemetry.
- Writes verified `result.json` + `studio_telemetry/studio_run_manifest.json` + `studio_metrics.jsonl`.
"""
import base64
import hashlib
import inspect
import json
import os
import random
import subprocess
import sys
import time
import traceback
import zlib
from pathlib import Path

USE_UNSLOTH = {use_unsloth_backend!r}
if USE_UNSLOTH:
    os.environ["CUDA_VISIBLE_DEVICES"] = "0"
os.environ["TOKENIZERS_PARALLELISM"] = "false"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"
os.environ["WANDB_DISABLED"] = "true"

JOB_ID = {job_id!r}
CHALLENGE = {challenge!r}
EXPERIMENT = {experiment_name!r}
BASE_MODEL = {base_model!r}
LOOPS = {loops_n}
STEPS_PER_LOOP = {steps_n}
TOTAL_STEPS = LOOPS * STEPS_PER_LOOP
LEARNING_RATE = {lr_val!r}
SAVE_EVERY = {save_ev}
BATCH_SIZE = {bs_val}
GRAD_ACCUM = {ga_val}
LORA_R = {r_val}
LORA_ALPHA = {alpha_val}
LORA_DROPOUT = {drop_val!r}
MAX_SEQ_LENGTH = {seq_val}
LR_SCHEDULER_TYPE = {sched_val!r}
WARMUP_RATIO = {warm_val!r}
SEED = {seed_val}
DATASET_ID = {dataset_id!r}
DATASET_SOURCE = {dataset_source!r}
EXPECTED_DATASET_SHA256 = {dataset_sha256!r}
DATASET_STATS = json.loads({stats_json!r})

OUT = Path("/kaggle/working")
TEL = OUT / "studio_telemetry"
TEL.mkdir(parents=True, exist_ok=True)
METRICS_FILE = TEL / "studio_metrics.jsonl"

try:
    import torch
    assert torch.cuda.is_available(), "CUDA GPU required for training"
    device_count = torch.cuda.device_count()
    props = torch.cuda.get_device_properties(0)
    free_b, total_b = torch.cuda.mem_get_info(0)
    assert props.major >= 7, f"Training requires SM >= 7.0, found SM {{props.major}}.{{props.minor}}"
    print("STAGE: gpu_verified", props.name, f"count={{device_count}}", f"SM={{props.major}}.{{props.minor}}", flush=True)

    t0 = time.perf_counter()
    if USE_UNSLOTH:
        try:
            import unsloth  # noqa: F401
        except ImportError:
            print("STAGE: installing_unsloth", flush=True)
            subprocess.check_call([sys.executable, "-m", "pip", "install", "-q", "unsloth"])
        print("STAGE: unsloth_ready", flush=True)
        from unsloth import FastLanguageModel  # noqa: E402
        from datasets import Dataset  # noqa: E402
        from transformers import TrainerCallback  # noqa: E402
        from trl import SFTConfig, SFTTrainer  # noqa: E402
        model, tokenizer = FastLanguageModel.from_pretrained(
            model_name=BASE_MODEL,
            max_seq_length=MAX_SEQ_LENGTH,
            dtype=None,
            load_in_4bit=True,
        )
        model = FastLanguageModel.get_peft_model(
            model,
            r=LORA_R,
            target_modules=["q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj"],
            lora_alpha=LORA_ALPHA,
            lora_dropout=LORA_DROPOUT,
            bias="none",
            use_gradient_checkpointing="unsloth",
            random_state=SEED,
        )
    else:
        print("STAGE: installing_unsloth", "Upgrading transformers>=5.25.0, peft, accelerate, bitsandbytes, trl, datasets", flush=True)
        subprocess.check_call([
            sys.executable, "-m", "pip", "install", "-q", "-U",
            "transformers>=5.25.0", "peft>=0.14.0", "accelerate>=1.2.0", "bitsandbytes>=0.45.0", "trl>=0.15.0", "datasets>=3.0.0"
        ])
        print("STAGE: unsloth_ready", flush=True)
        import bitsandbytes as bnb  # noqa: E402
        from datasets import Dataset  # noqa: E402
        from peft import LoraConfig, get_peft_model, prepare_model_for_kbit_training  # noqa: E402
        from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig, TrainerCallback  # noqa: E402
        try:
            from transformers import AutoModelForImageTextToText  # noqa: E402
        except Exception:
            AutoModelForImageTextToText = None
        from trl import SFTConfig, SFTTrainer  # noqa: E402
        cfg = AutoConfig.from_pretrained(BASE_MODEL, trust_remote_code=False)
        tokenizer = AutoTokenizer.from_pretrained(BASE_MODEL, trust_remote_code=False)
        if tokenizer.pad_token is None:
            tokenizer.pad_token = tokenizer.eos_token
        max_mem = {{i: "13GiB" for i in range(device_count)}}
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
        linear_types = (torch.nn.Linear, bnb.nn.Linear4bit)
        linear_names = set()
        for name, mod in model.named_modules():
            if isinstance(mod, linear_types):
                leaf = name.split(".")[-1]
                if leaf in ("q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj", "in_proj_qkv", "out_proj"):
                    linear_names.add(leaf)
        targets = sorted(linear_names) or ["q_proj", "k_proj", "v_proj", "o_proj"]
        model = get_peft_model(
            model,
            LoraConfig(
                r=LORA_R,
                lora_alpha=LORA_ALPHA,
                lora_dropout=LORA_DROPOUT,
                target_modules=targets,
                bias="none",
                task_type="CAUSAL_LM",
            ),
        )
    print("STAGE: model_loaded", BASE_MODEL, flush=True)

    rows = {rows_loader_expr}
    ds_sha = EXPECTED_DATASET_SHA256 or hashlib.sha256(json.dumps(rows, sort_keys=True).encode("utf-8")).hexdigest()
    rng = random.Random(SEED)
    shuffled = list(rows)
    rng.shuffle(shuffled)
    if len(shuffled) >= 20:
        n_val = max(1, int(len(shuffled) * 0.05))
        n_test = max(1, int(len(shuffled) * 0.05))
        test_rows = shuffled[:n_test]
        val_rows = shuffled[n_test:n_test + n_val]
        train_rows = shuffled[n_test + n_val:]
    else:
        train_rows, val_rows, test_rows = shuffled, [], []

    ds = Dataset.from_list(train_rows)
    eval_ds = Dataset.from_list(val_rows) if val_rows else None
    DATASET_STATS["train_rows"] = len(train_rows)
    DATASET_STATS["val_rows"] = len(val_rows)
    DATASET_STATS["test_rows"] = len(test_rows)
    print("STAGE: dataset_ready", f"train={{len(train_rows)}} val={{len(val_rows)}} test={{len(test_rows)}}", f"loops={{LOOPS}}", f"total_steps={{TOTAL_STEPS}}", flush=True)

    cfg_params = inspect.signature(SFTConfig.__init__).parameters
    trainer_params = inspect.signature(SFTTrainer.__init__).parameters

    last_loss = 0.0
    total_done = 0

    for loop_idx in range(1, LOOPS + 1):
        print(f"STAGE: loop_start {{loop_idx}}/{{LOOPS}}", flush=True)
        step_offset = (loop_idx - 1) * STEPS_PER_LOOP

        class StudioCallback(TrainerCallback):
            def on_log(self, args, state, control, logs=None, **kwargs):
                if not logs:
                    return
                global_step = step_offset + int(state.global_step)
                rec = {{"loop": loop_idx, "total_loops": LOOPS, "step": global_step, "epoch": float(state.epoch or 0.0)}}
                for k, v in logs.items():
                    if isinstance(v, (int, float)):
                        rec[k] = float(v)
                rec["peak_vram_gb"] = round(torch.cuda.max_memory_allocated(0) / 1e9, 3)
                with METRICS_FILE.open("a", encoding="utf-8") as f:
                    f.write(json.dumps(rec) + "\\n")
                loss_val = logs.get("loss")
                if isinstance(loss_val, (int, float)):
                    print(f"PROGRESS: loop={{loop_idx}}/{{LOOPS}} step={{global_step}}/{{TOTAL_STEPS}} 'loss': {{float(loss_val):.4f}}", flush=True)

        cfg_kwargs = dict(
            per_device_train_batch_size=BATCH_SIZE,
            gradient_accumulation_steps=GRAD_ACCUM,
            max_steps=STEPS_PER_LOOP,
            learning_rate=LEARNING_RATE,
            lr_scheduler_type=LR_SCHEDULER_TYPE,
            warmup_ratio=WARMUP_RATIO,
            seed=SEED,
            fp16=True,
            bf16=False,
            optim="adamw_8bit",
            logging_steps=1,
            save_strategy="steps",
            save_steps=SAVE_EVERY,
            output_dir=f"/kaggle/working/unsloth_out/loop_{{loop_idx}}",
            report_to="none",
            push_to_hub=False,
        )
        if "dataset_text_field" in cfg_params:
            cfg_kwargs["dataset_text_field"] = "text"

        trainer_kwargs = dict(
            model=model,
            train_dataset=ds,
            args=SFTConfig(**cfg_kwargs),
            callbacks=[StudioCallback()],
        )
        if eval_ds is not None:
            trainer_kwargs["eval_dataset"] = eval_ds
        if "processing_class" in trainer_params:
            trainer_kwargs["processing_class"] = tokenizer
        else:
            trainer_kwargs["tokenizer"] = tokenizer
        if "dataset_text_field" in trainer_params and "dataset_text_field" not in cfg_kwargs:
            trainer_kwargs["dataset_text_field"] = "text"

        trainer = SFTTrainer(**trainer_kwargs)
        train_res = trainer.train()
        last_loss = float(getattr(train_res, "training_loss", last_loss))
        total_done = step_offset + int(getattr(train_res, "global_step", STEPS_PER_LOOP))

        if LOOPS > 1:
            loop_adapter = TEL / f"adapter_loop_{{loop_idx}}"
            model.save_pretrained(str(loop_adapter))
        print(f"STAGE: loop_done {{loop_idx}}/{{LOOPS}} loss={{last_loss:.4f}}", flush=True)

    elapsed_s = round(time.perf_counter() - t0, 2)
    peak_vram_gb = round(torch.cuda.max_memory_allocated(0) / 1e9, 3)
    print("STAGE: training_done", f"elapsed_s={{elapsed_s}}", f"peak_vram_gb={{peak_vram_gb}}", flush=True)

    adapter_dir = TEL / "adapter"
    model.save_pretrained(str(adapter_dir))
    tokenizer.save_pretrained(str(adapter_dir))

    hw = {{
        "cuda_available": True,
        "torch_version": torch.__version__,
        "cuda_version": torch.version.cuda,
        "gpu_name": props.name,
        "compute_capability": f"{{props.major}}.{{props.minor}}",
        "total_memory_gb": round(total_b / (1024 ** 3), 2),
        "free_memory_gb": round(free_b / (1024 ** 3), 2),
        "peak_vram_gb": peak_vram_gb,
        "visible_gpu_count": torch.cuda.device_count(),
        "single_gpu_pinned": True,
    }}

    result = {{
        "ok": True,
        "job_id": JOB_ID,
        "challenge": CHALLENGE,
        "workload": "unsloth_smoke",
        "base_model_id": BASE_MODEL,
        "loops": LOOPS,
        "steps_per_loop": STEPS_PER_LOOP,
        "total_steps": TOTAL_STEPS,
        "train_loss": last_loss,
        "global_step": total_done,
        "dataset_rows": len(rows),
        "dataset_source": DATASET_SOURCE,
        "dataset_stats": DATASET_STATS,
        "elapsed_s": elapsed_s,
        "hardware": hw,
    }}
    result_path = OUT / "result.json"
    result_path.write_text(json.dumps(result, indent=2), encoding="utf-8")

    checksums = {{"result.json": hashlib.sha256(result_path.read_bytes()).hexdigest()}}
    if METRICS_FILE.is_file():
        checksums["studio_telemetry/studio_metrics.jsonl"] = hashlib.sha256(METRICS_FILE.read_bytes()).hexdigest()

    manifest = {{
        "experiment_name": EXPERIMENT,
        "backend": "kaggle_unsloth",
        "base_model_id": BASE_MODEL,
        "dataset_id": DATASET_ID,
        "dataset_source": DATASET_SOURCE,
        "dataset_sha256": ds_sha,
        "dataset_stats": DATASET_STATS,
        "job_id": JOB_ID,
        "challenge": CHALLENGE,
        "status": "completed",
        "hardware": hw,
        "config": {{
            "workload": "unsloth_smoke",
            "accelerator": "NvidiaTeslaT4",
            "loops": LOOPS,
            "max_steps": STEPS_PER_LOOP,
            "total_steps": TOTAL_STEPS,
            "learning_rate": LEARNING_RATE,
            "lr_scheduler_type": LR_SCHEDULER_TYPE,
            "warmup_ratio": WARMUP_RATIO,
            "seed": SEED,
            "save_every": SAVE_EVERY,
            "batch_size": BATCH_SIZE,
            "grad_accum": GRAD_ACCUM,
            "max_seq_length": MAX_SEQ_LENGTH,
            "load_in_4bit": True,
            "fp16": True,
            "bf16": False,
            "optim": "adamw_8bit",
            "lora_r": LORA_R,
            "lora_alpha": LORA_ALPHA,
            "lora_dropout": LORA_DROPOUT,
        }},
        "checksums": checksums,
    }}
    (TEL / "studio_run_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print("UNSLOTH_SMOKE_OK", props.name, f"loss={{result['train_loss']:.4f}}", f"peak_vram={{peak_vram_gb}}GB", flush=True)
except Exception as exc:
    tb = traceback.format_exc()
    print("STAGE: error", str(exc), flush=True)
    print(tb, flush=True)
    err_payload = {{
        "ok": False,
        "job_id": JOB_ID,
        "challenge": CHALLENGE,
        "workload": "unsloth_smoke",
        "base_model_id": BASE_MODEL,
        "error": str(exc),
        "traceback": tb[-6000:],
    }}
    (OUT / "result.json").write_text(json.dumps(err_payload, indent=2), encoding="utf-8")
    raise
'''

    # ------------------------------------------------------------------
    # 5 & 6. Submit with Duplicate Prevention & Version Parsing
    # ------------------------------------------------------------------
    def submit_job(
        self,
        workload: str,
        accelerator: str = "NvidiaTeslaT4",
        timeout: int = 600,
        authorized_gpu: bool = False,
        base_model: str = "unsloth/Qwen2.5-0.5B-Instruct-bnb-4bit",
        params_b: float = 0.5,
        max_steps: int = 5,
        experiment_name: str = "kaggle-t4-gpu",
        dataset_id: str | None = None,
        dataset_path: str | None = None,
        loops: int = 1,
        learning_rate: float = 2e-4,
        save_every: int = 50,
        batch_size: int = 2,
        grad_accum: int = 1,
        lora_r: int = 8,
        lora_alpha: int | None = None,
        lora_dropout: float = 0.0,
        max_seq_length: int = 1024,
        lr_scheduler_type: str = "cosine",
        warmup_ratio: float = 0.05,
        seed: int = 42,
        max_rows: int = 2000,
        idempotency_key: str | None = None,
    ) -> dict:
        if accelerator in RETIRED_ACCELERATORS:
            raise ValueError(f"Accelerator '{accelerator}' is retired by Kaggle. Use 'NvidiaTeslaT4' (GPU T4 x2).")
        if accelerator not in ALLOWED_ACCELERATORS:
            raise ValueError(f"Unsupported accelerator '{accelerator}'. Allowed: {ALLOWED_ACCELERATORS}")
        if accelerator != "none" and not authorized_gpu:
            raise PermissionError("GPU submission requires explicit owner authorization (authorized_gpu=True).")
        if workload not in ("gpu_smoke", "unsloth_smoke", "qwen35_feasibility"):
            raise ValueError("workload must be 'gpu_smoke', 'unsloth_smoke', or 'qwen35_feasibility'")

        # Pre-launch Unsloth T4 validation + Model Repo guard + Dataset Lab / Local Folder loader
        ds_rows: list[dict] | None = None
        ds_sha256: str | None = None
        ds_stats: dict | None = None
        ds_source: str | None = None
        loops_n = max(1, min(int(loops), 20))
        bs_val = max(1, min(int(batch_size), 8))
        ga_val = max(1, min(int(grad_accum), 64))
        r_val = max(4, min(int(lora_r), 64))
        alpha_val = int(lora_alpha) if lora_alpha is not None else (r_val * 2)
        drop_val = max(0.0, min(float(lora_dropout), 0.5))
        seq_val = max(256, min(int(max_seq_length), 4096))
        lr_val = float(learning_rate)
        save_ev = max(5, int(save_every))

        resolved_model_spec: dict | None = None
        if workload in ("unsloth_smoke", "qwen35_feasibility"):
            resolved_model_spec = validate_hf_model_spec(base_model)
            if not resolved_model_spec.get("ok"):
                return resolved_model_spec
            base_model = resolved_model_spec["repo"]
        if workload == "unsloth_smoke":
            if resolved_model_spec and resolved_model_spec.get("requires_feasibility_probe") and not is_feasibility_passed(base_model):
                return {
                    "ok": False,
                    "code": "FEASIBILITY_PROBE_REQUIRED",
                    "error": f"Checkpoint '{base_model}' has not passed the 2x T4 feasibility probe yet. Run '2x T4 Feasibility Probe' first to verify Safetensors, transformers>=5, FP16 cast, and finite LoRA gradients before full training.",
                    "resolved_model": resolved_model_spec,
                }
            val = validate_unsloth_job(
                target="kaggle_t4",
                params_b=params_b,
                load_in_4bit=True,
                bf16=False,
                fp16=True,
                max_seq_length=seq_val,
                batch_size=bs_val,
                lora_r=r_val,
                optim="adamw_8bit",
                grad_checkpointing="unsloth",
            )
            if not val.ok:
                return {"ok": False, "validation": val.to_dict(), "error": val.message}
            if dataset_id:
                loaded = self._load_dataset_rows(dataset_id, max_rows=max_rows)
                if not loaded.get("ok"):
                    return loaded
                ds_rows = loaded["rows"]
                ds_sha256 = loaded["dataset_sha256"]
                ds_stats = loaded.get("stats")
                ds_source = f"dataset_lab:{dataset_id}"
            elif dataset_path:
                loaded = self._load_local_path_rows(dataset_path, max_rows=max_rows)
                if not loaded.get("ok"):
                    return loaded
                ds_rows = loaded["rows"]
                ds_sha256 = loaded["dataset_sha256"]
                ds_stats = loaded.get("stats")
                ds_source = str(loaded.get("dataset_path") or dataset_path)

        # Prevent duplicate submissions when retrying with same idempotency_key
        idem_file = KAGGLE_WORK_ROOT / "idempotency.json"
        idem_map: dict[str, dict] = {}
        if idem_file.is_file():
            try:
                idem_map = json.loads(idem_file.read_text(encoding="utf-8"))
            except Exception:
                idem_map = {}
        if idempotency_key and idempotency_key in idem_map:
            prev = idem_map[idempotency_key]
            return {"ok": True, "deduplicated": True, **prev}

        auth = self.check_auth()
        if not auth.get("authenticated") or not auth.get("username"):
            return {"ok": False, "error": auth.get("error") or "Kaggle account is not authenticated"}

        username = auth["username"]
        job_id = f"aistudio-{workload.replace('_', '')}-{uuid.uuid4().hex[:8]}"
        challenge = uuid.uuid4().hex
        job_dir = KAGGLE_WORK_ROOT / "jobs" / job_id
        job_dir.mkdir(parents=True, exist_ok=True)

        enable_internet = workload in ("unsloth_smoke", "qwen35_feasibility")
        if workload == "unsloth_smoke":
            script_text = self._unsloth_smoke_script(
                job_id,
                challenge,
                experiment_name,
                base_model=base_model,
                max_steps=max_steps,
                dataset_id=dataset_id,
                dataset_sha256=ds_sha256,
                custom_rows=ds_rows,
                loops=loops_n,
                learning_rate=lr_val,
                save_every=save_ev,
                batch_size=bs_val,
                grad_accum=ga_val,
                lora_r=r_val,
                lora_alpha=alpha_val,
                lora_dropout=drop_val,
                max_seq_length=seq_val,
                lr_scheduler_type=lr_scheduler_type,
                warmup_ratio=warmup_ratio,
                seed=seed,
                dataset_source=ds_source,
                dataset_stats=ds_stats,
            )
        elif workload == "qwen35_feasibility":
            script_text = self._qwen35_feasibility_script(
                job_id,
                challenge,
                experiment_name,
                base_model=base_model,
                lora_r=r_val,
                lora_alpha=alpha_val,
                lora_dropout=drop_val,
                max_seq_length=seq_val,
                seed=seed,
            )
        else:
            script_text = self._gpu_smoke_script(job_id, challenge, experiment_name)
        upload_violations = scan_script_for_public_uploads(script_text)
        if upload_violations:
            return {
                "ok": False,
                "code": "PUBLIC_UPLOAD_BLOCKED",
                "error": f"Blocked script containing forbidden public upload pattern(s): {', '.join(upload_violations)}",
            }
        (job_dir / "run.py").write_text(script_text, encoding="utf-8")

        meta: dict[str, Any] = {
            "id": f"{username}/{job_id}",
            "title": job_id,
            "code_file": "run.py",
            "language": "python",
            "kernel_type": "script",
            "is_private": True,
            "enable_gpu": accelerator != "none",
            "enable_internet": enable_internet,
            "dataset_sources": [],
            "competition_sources": [],
            "kernel_sources": [],
            "model_sources": [],
        }
        if accelerator != "none":
            meta["machine_shape"] = accelerator
        (job_dir / "kernel-metadata.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
        harden_local_privacy_permissions(job_dir)

        cmd = ["kernels", "push", "-p", str(job_dir), "--timeout", str(max(60, min(int(timeout), 3600)))]
        if accelerator != "none":
            cmd += ["--accelerator", accelerator]
        rc, out, err = self._run_cli(cmd, timeout_s=180)
        if rc != 0:
            return {"ok": False, "error": (err or out or "kaggle kernels push failed")[:500]}

        m_ver = re.search(r"version\s+(\d+)", out, re.I)
        version = int(m_ver.group(1)) if m_ver else 1
        kernel_ref = f"{username}/{job_id}"
        record = {
            "job_id": job_id,
            "owner": username,
            "slug": job_id,
            "kernel": kernel_ref,
            "version": version,
            "challenge": challenge,
            "workload": workload,
            "accelerator": accelerator,
            "base_model": base_model,
            "loops": loops_n,
            "max_steps": int(max_steps),
            "total_steps": loops_n * int(max_steps),
            "dataset_source": ds_source,
            "dataset_stats": ds_stats,
            "output_dir": str(KAGGLE_WORK_ROOT / "outputs" / job_id),
            "status": "QUEUED",
            "push_output": out.strip()[:400],
            "submitted_at": _now_iso(),
        }
        if idempotency_key:
            idem_map[idempotency_key] = record
            idem_file.parent.mkdir(parents=True, exist_ok=True)
            idem_file.write_text(json.dumps(idem_map, indent=2), encoding="utf-8")
        return {"ok": True, **record}

    # ------------------------------------------------------------------
    # 7 & 8. Bounded Backoff Polling
    # ------------------------------------------------------------------
    def get_status(self, kernel_ref: str) -> dict:
        rc, out, err = self._run_cli(["kernels", "status", kernel_ref], timeout_s=45)
        raw = (out or err).strip()
        state = normalize_kaggle_status(raw) if rc == 0 else "FAILED"
        return {"ok": rc == 0, "kernel": kernel_ref, "status": state, "raw": raw[:400]}

    def poll_until_done(
        self,
        kernel_ref: str,
        max_wait_s: int = 600,
        initial_interval_s: float = 5.0,
        max_interval_s: float = 30.0,
        verbose: bool = False,
    ) -> dict:
        t0 = time.monotonic()
        delay = initial_interval_s
        history: list[dict] = []
        not_found_streak = 0
        while True:
            st = self.get_status(kernel_ref)
            history.append({"at": _now_iso(), "status": st["status"], "raw": st["raw"]})
            if verbose:
                print(f"[{_now_iso()}] poll #{len(history)}: {st['status']} — {st['raw']}", flush=True)
            if st["status"] == "NOT_FOUND_OR_NEVER_RUN":
                not_found_streak += 1
            else:
                not_found_streak = 0
            if st["status"] in ("COMPLETE", "FAILED", "CANCELLED") or not_found_streak >= 2:
                return {
                    "ok": st["status"] == "COMPLETE",
                    "kernel": kernel_ref,
                    "status": st["status"],
                    "elapsed_s": round(time.monotonic() - t0, 1),
                    "polls": len(history),
                    "history": history[-10:],
                }
            if (time.monotonic() - t0) >= max_wait_s:
                return {
                    "ok": False,
                    "kernel": kernel_ref,
                    "status": "TIMED_OUT",
                    "elapsed_s": round(time.monotonic() - t0, 1),
                    "polls": len(history),
                    "history": history[-10:],
                }
            time.sleep(delay)
            delay = min(max_interval_s, delay * 1.4)

    # ------------------------------------------------------------------
    # 9, 10, 11 & 12. Download, Verify Checksums & Import Telemetry to DB
    # ------------------------------------------------------------------
    def fetch_and_import(self, kernel_ref: str, expected_job_id: str, expected_challenge: str) -> dict:
        out_dir = KAGGLE_WORK_ROOT / "outputs" / expected_job_id
        if out_dir.exists():
            shutil.rmtree(out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)

        rc, out, err = self._run_cli(["kernels", "output", kernel_ref, "-p", str(out_dir), "--force"], timeout_s=300)
        if rc != 0:
            return {"ok": False, "error": f"kaggle kernels output failed: {(err or out)[:400]}"}

        files = [str(p.relative_to(out_dir)) for p in sorted(out_dir.rglob("*")) if p.is_file()]
        result_path = out_dir / "result.json"
        if not result_path.is_file():
            return {"ok": False, "error": "result.json missing from downloaded Kaggle outputs", "files": files}

        result_obj = json.loads(result_path.read_text(encoding="utf-8"))
        if result_obj.get("job_id") != expected_job_id or result_obj.get("challenge") != expected_challenge:
            return {"ok": False, "error": "Downloaded result.json failed job_id/challenge verification", "result": result_obj}
        if not result_obj.get("ok"):
            blocker = (result_obj.get("feasibility") or {}).get("blocker") or result_obj.get("error") or "Kaggle job reported ok=false"
            return {"ok": False, "error": f"Job did not succeed: {blocker}", "result": result_obj}

        # Verify manifest checksums & ingest into canonical registry/studio.db
        tel_dir = out_dir / "studio_telemetry"
        manifest_path = tel_dir / "studio_run_manifest.json"
        checksum_checks: dict[str, bool] = {}
        ingested_run = None
        if manifest_path.is_file():
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            for rel, expected_sha in (manifest.get("checksums") or {}).items():
                fp = out_dir / rel
                checksum_checks[rel] = fp.is_file() and (_sha256_file(fp) == expected_sha)
            if checksum_checks and not all(checksum_checks.values()):
                return {"ok": False, "error": "Artifact checksum verification failed", "checksums": checksum_checks}
            ingested_run = self.store.ingest_kaggle_telemetry(tel_dir, kaggle_kernel_ref=kernel_ref)
            self.store.register_artifact(ingested_run["run_id"], "result_json", result_path)
            adapter_dir = tel_dir / "adapter"
            if adapter_dir.is_dir():
                for ap in sorted(adapter_dir.rglob("*")):
                    if ap.is_file():
                        self.store.register_artifact(ingested_run["run_id"], "adapter_checkpoint", ap)

        feasibility_recorded = None
        if result_obj.get("workload") == "qwen35_feasibility" and result_obj.get("ok") is True:
            bm_passed = (result_obj.get("base_model_id") or "").strip()
            if bm_passed:
                feasibility_recorded = record_feasibility_passed_model(
                    bm_passed,
                    {
                        "job_id": expected_job_id,
                        "kernel": kernel_ref,
                        "per_gpu_peak_vram_gb": (result_obj.get("feasibility") or {}).get("per_gpu_peak_vram_gb"),
                        "loss": (result_obj.get("feasibility") or {}).get("loss"),
                    },
                )

        integrity = nextgen_schema.ensure_schema(self.db_path)
        return {
            "ok": True,
            "feasibility_recorded": feasibility_recorded,
            "kernel": kernel_ref,
            "output_dir": str(out_dir),
            "downloaded_files": files,
            "result": result_obj,
            "checksums_verified": checksum_checks,
            "telemetry_run_id": ingested_run["run_id"] if ingested_run else None,
            "ingested_metrics": ingested_run.get("ingested_metrics") if ingested_run else 0,
            "db_integrity": integrity["integrity"],
        }

    def import_local_result(self, result_path: str | Path, kernel_ref: str, experiment_name: str = "kaggle-t4-gpu") -> dict:
        """Import an existing verified Kaggle `result.json` (e.g. aistudiogpureal2) into canonical `registry/studio.db`."""
        p = Path(result_path).expanduser().resolve()
        if not p.is_file():
            raise FileNotFoundError(f"result.json not found: {p}")
        obj = json.loads(p.read_text(encoding="utf-8"))
        if not obj.get("ok"):
            return {"ok": False, "error": "result.json ok flag is not true"}
        run = self.store.create_run(
            experiment_name=experiment_name,
            backend="kaggle_trl",
            base_model_id=obj.get("base_model_id") or obj.get("schema") or "cuda-gpu-smoke",
            config={"workload": obj.get("workload", "gpu_smoke"), "accelerator": "NvidiaTeslaT4", "job_id": obj.get("job_id")},
            hardware={
                "cuda": obj.get("cuda", obj.get("cuda_available")),
                "device_count": obj.get("device_count"),
                "devices": obj.get("devices"),
                "torch_version": obj.get("torch_version"),
                "cuda_version": obj.get("cuda_version"),
                "platform": obj.get("platform"),
            },
            kaggle_kernel_ref=kernel_ref,
            status="running",
        )
        rid = run["run_id"]
        for dev in obj.get("devices") or []:
            idx = dev.get("index", 0)
            if "execution_seconds" in dev:
                self.store.log_metric(rid, int(idx) + 1, f"gpu{idx}_matmul_ms", round(float(dev["execution_seconds"]) * 1000, 3))
            if "vram_bytes" in dev:
                self.store.log_metric(rid, int(idx) + 1, f"gpu{idx}_vram_gb", round(float(dev["vram_bytes"]) / (1024 ** 3), 2))
        self.store.register_artifact(rid, "result_json", p)
        self.store.finish_run(rid, status="completed")
        integrity = nextgen_schema.ensure_schema(self.db_path)
        return {"ok": True, "run_id": rid, "kernel": kernel_ref, "db_integrity": integrity["integrity"], "sha256": _sha256_file(p)}

    def get_logs(self, kernel_ref: str) -> dict:
        rc, out, err = self._run_cli(["kernels", "logs", kernel_ref], timeout_s=60)
        combined = out if out.strip() else err
        if len(combined) > 32000:
            combined = "... [truncated earlier lines] ...\n" + combined[-32000:]
        return {"ok": rc == 0, "kernel": kernel_ref, "logs": combined}
