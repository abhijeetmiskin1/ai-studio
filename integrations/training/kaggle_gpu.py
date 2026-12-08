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
from integrations.training.unsloth import validate_unsloth_job  # noqa: E402

KAGGLE_CLI = STUDIO_ROOT / "candidate" / "environments" / "kaggle" / "bin" / "kaggle"
KAGGLE_WORK_ROOT = STUDIO_ROOT / "candidate" / "kaggle"


def _resolve_kaggle_cli() -> Path:
    if KAGGLE_CLI.is_file():
        return KAGGLE_CLI
    try:
        uv_cli = Path(_real_home()) / ".local" / "bin" / "kaggle"
        if uv_cli.is_file():
            return uv_cli
    except OSError:
        pass
    return KAGGLE_CLI
ALLOWED_ACCELERATORS = ("none", "NvidiaTeslaT4", "TpuV5E8")
RETIRED_ACCELERATORS = ("NvidiaTeslaP100",)
SECRET_PATTERNS = re.compile(r"(KAGGLE_KEY|KAGGLE_API_TOKEN|access_token|refresh_token|Bearer\s+\S+)", re.I)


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
            lines.append(line)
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
                quota_err = (qerr or qout).strip()[:300]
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
        return None

    def _load_dataset_rows(self, dataset_id: str, max_rows: int = 200) -> dict:
        """Verify Dataset Lab SHA-256 provenance and load normalized SFT rows before launch."""
        lab = DatasetLab(self.db_path)
        ver = lab.verify_integrity(dataset_id)
        if not ver.get("ok"):
            return {"ok": False, "code": ver.get("code", "DATASET_CHECKSUM_MISMATCH"), "error": ver.get("error")}
        ds = lab.get_dataset(dataset_id)
        if ds.get("source_type") != "local_file":
            return {"ok": False, "code": "UNSUPPORTED_DATASET_SOURCE", "error": "Kaggle inline SFT currently supports local_file datasets."}
        p = Path(ds["source_uri"])
        ext = p.suffix.lower().lstrip(".")
        rows: list[dict] = []
        if ext in ("jsonl", "ndjson"):
            with p.open("r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    norm = self._normalize_sft_row(json.loads(line))
                    if norm:
                        rows.append(norm)
                    if len(rows) >= max_rows:
                        break
        elif ext == "json":
            data = json.loads(p.read_text(encoding="utf-8"))
            items = data if isinstance(data, list) else [data]
            for item in items:
                norm = self._normalize_sft_row(item)
                if norm:
                    rows.append(norm)
                if len(rows) >= max_rows:
                    break
        elif ext == "csv":
            import csv
            with p.open("r", encoding="utf-8", errors="replace", newline="") as f:
                for rec in csv.DictReader(f):
                    norm = self._normalize_sft_row(dict(rec))
                    if norm:
                        rows.append(norm)
                    if len(rows) >= max_rows:
                        break
        if not rows:
            return {"ok": False, "code": "EMPTY_SFT_ROWS", "error": "No valid SFT rows (text / instruction+output / prompt+completion / messages) found."}
        return {"ok": True, "dataset_id": dataset_id, "dataset_sha256": ds["content_sha256"], "rows": rows}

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
        rows_json = json.dumps(rows_payload, ensure_ascii=False)
        return f'''#!/usr/bin/env python3
"""AI Studio Kaggle GPU T4 x2 Unsloth QLoRA Training Kernel.

- Pins single GPU (`CUDA_VISIBLE_DEVICES=0`) — never assumes 2x T4 share one unified pool.
- Enforces CUDA SM >= 7.0, FP16 (not BF16), 4-bit QLoRA, adamw_8bit, Unsloth grad checkpointing.
- Supports either the built-in 8-row smoke dataset or a SHA-256 verified Dataset Lab SFT dataset.
- Writes verified `result.json` + `studio_telemetry/studio_run_manifest.json` + `studio_metrics.jsonl`.
"""
import hashlib
import inspect
import json
import os
import subprocess
import sys
import time
from pathlib import Path

# Pin single T4 explicitly; multi-GPU DDP is opt-in only.
os.environ["CUDA_VISIBLE_DEVICES"] = "0"
os.environ["TOKENIZERS_PARALLELISM"] = "false"

JOB_ID = {job_id!r}
CHALLENGE = {challenge!r}
EXPERIMENT = {experiment_name!r}
BASE_MODEL = {base_model!r}
MAX_STEPS = {int(max_steps)}
DATASET_ID = {dataset_id!r}
EXPECTED_DATASET_SHA256 = {dataset_sha256!r}

OUT = Path("/kaggle/working")
TEL = OUT / "studio_telemetry"
TEL.mkdir(parents=True, exist_ok=True)
METRICS_FILE = TEL / "studio_metrics.jsonl"

import torch
assert torch.cuda.is_available(), "CUDA GPU required for Unsloth"
props = torch.cuda.get_device_properties(0)
free_b, total_b = torch.cuda.mem_get_info(0)
assert props.major >= 7, f"Unsloth requires SM >= 7.0, found SM {{props.major}}.{{props.minor}}"
print("STAGE: gpu_verified", props.name, f"SM={{props.major}}.{{props.minor}}", flush=True)

# Install Apache-2.0 Unsloth Core if absent in the Kaggle container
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

t0 = time.perf_counter()
model, tokenizer = FastLanguageModel.from_pretrained(
    model_name=BASE_MODEL,
    max_seq_length=512,
    dtype=None,
    load_in_4bit=True,
)
model = FastLanguageModel.get_peft_model(
    model,
    r=8,
    target_modules=["q_proj", "k_proj", "v_proj", "o_proj"],
    lora_alpha=8,
    lora_dropout=0,
    bias="none",
    use_gradient_checkpointing="unsloth",
    random_state=3407,
)
print("STAGE: model_loaded", BASE_MODEL, flush=True)

rows = json.loads({rows_json!r})
ds_sha = EXPECTED_DATASET_SHA256 or hashlib.sha256(json.dumps(rows, sort_keys=True).encode("utf-8")).hexdigest()
ds = Dataset.from_list(rows)


class StudioCallback(TrainerCallback):
    def on_log(self, args, state, control, logs=None, **kwargs):
        if not logs:
            return
        rec = {{"step": int(state.global_step), "epoch": float(state.epoch or 0.0)}}
        for k, v in logs.items():
            if isinstance(v, (int, float)):
                rec[k] = float(v)
        rec["peak_vram_gb"] = round(torch.cuda.max_memory_allocated(0) / 1e9, 3)
        with METRICS_FILE.open("a", encoding="utf-8") as f:
            f.write(json.dumps(rec) + "\\n")


cfg_params = inspect.signature(SFTConfig.__init__).parameters
trainer_params = inspect.signature(SFTTrainer.__init__).parameters

cfg_kwargs = dict(
    per_device_train_batch_size=2,
    gradient_accumulation_steps=1,
    max_steps=MAX_STEPS,
    learning_rate=2e-4,
    fp16=True,
    bf16=False,
    optim="adamw_8bit",
    logging_steps=1,
    output_dir="/kaggle/working/unsloth_out",
    report_to="none",
)
if "dataset_text_field" in cfg_params:
    cfg_kwargs["dataset_text_field"] = "text"

trainer_kwargs = dict(
    model=model,
    train_dataset=ds,
    args=SFTConfig(**cfg_kwargs),
    callbacks=[StudioCallback()],
)
if "processing_class" in trainer_params:
    trainer_kwargs["processing_class"] = tokenizer
else:
    trainer_kwargs["tokenizer"] = tokenizer
if "dataset_text_field" in trainer_params and "dataset_text_field" not in cfg_kwargs:
    trainer_kwargs["dataset_text_field"] = "text"

trainer = SFTTrainer(**trainer_kwargs)
train_res = trainer.train()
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
    "train_loss": float(getattr(train_res, "training_loss", 0.0)),
    "global_step": int(getattr(train_res, "global_step", MAX_STEPS)),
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
    "dataset_sha256": ds_sha,
    "job_id": JOB_ID,
    "challenge": CHALLENGE,
    "status": "completed",
    "hardware": hw,
    "config": {{
        "workload": "unsloth_smoke",
        "accelerator": "NvidiaTeslaT4",
        "max_steps": MAX_STEPS,
        "load_in_4bit": True,
        "fp16": True,
        "bf16": False,
        "optim": "adamw_8bit",
        "lora_r": 8,
    }},
    "checksums": checksums,
}}
(TEL / "studio_run_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
print("UNSLOTH_SMOKE_OK", props.name, f"loss={{result['train_loss']:.4f}}", f"peak_vram={{peak_vram_gb}}GB", flush=True)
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
        idempotency_key: str | None = None,
    ) -> dict:
        if accelerator in RETIRED_ACCELERATORS:
            raise ValueError(f"Accelerator '{accelerator}' is retired by Kaggle. Use 'NvidiaTeslaT4' (GPU T4 x2).")
        if accelerator not in ALLOWED_ACCELERATORS:
            raise ValueError(f"Unsupported accelerator '{accelerator}'. Allowed: {ALLOWED_ACCELERATORS}")
        if accelerator != "none" and not authorized_gpu:
            raise PermissionError("GPU submission requires explicit owner authorization (authorized_gpu=True).")
        if workload not in ("gpu_smoke", "unsloth_smoke"):
            raise ValueError("workload must be 'gpu_smoke' or 'unsloth_smoke'")

        # Pre-launch Unsloth T4 validation + Dataset Lab SHA-256 tamper gate
        ds_rows: list[dict] | None = None
        ds_sha256: str | None = None
        if workload == "unsloth_smoke":
            val = validate_unsloth_job(
                target="kaggle_t4",
                params_b=params_b,
                load_in_4bit=True,
                bf16=False,
                fp16=True,
                max_seq_length=512,
                batch_size=2,
                lora_r=8,
                optim="adamw_8bit",
                grad_checkpointing="unsloth",
            )
            if not val.ok:
                return {"ok": False, "validation": val.to_dict(), "error": val.message}
            if dataset_id:
                loaded = self._load_dataset_rows(dataset_id)
                if not loaded.get("ok"):
                    return loaded
                ds_rows = loaded["rows"]
                ds_sha256 = loaded["dataset_sha256"]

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

        enable_internet = workload == "unsloth_smoke"
        script_text = (
            self._unsloth_smoke_script(
                job_id,
                challenge,
                experiment_name,
                base_model=base_model,
                max_steps=max_steps,
                dataset_id=dataset_id,
                dataset_sha256=ds_sha256,
                custom_rows=ds_rows,
            )
            if workload == "unsloth_smoke"
            else self._gpu_smoke_script(job_id, challenge, experiment_name)
        )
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
        if not result_obj.get("ok") or result_obj.get("job_id") != expected_job_id or result_obj.get("challenge") != expected_challenge:
            return {"ok": False, "error": "Downloaded result.json failed job_id/challenge verification", "result": result_obj}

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

        integrity = nextgen_schema.ensure_schema(self.db_path)
        return {
            "ok": True,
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
        return {"ok": rc == 0, "kernel": kernel_ref, "logs": (out or err)[:6000]}
