#!/usr/bin/env python3
"""Local Apple Silicon MLX LoRA training runner + dataset folder repair utility.

Features:
- Accepts a single dataset file OR an entire folder of multiple datasets (recursive).
- Repairs & normalizes JSONL, NDJSON, JSON, CSV, TSV, Parquet, TXT, and MD files
  (fixes malformed lines, strips BOM/nulls, deduplicates, normalizes chat/SFT schemas).
- Supports multi-loop training (--loops N) with automatic adapter resume across loops.
- Streams complete live status, metrics, output paths, success/failure info, and full
  logs to candidate/logs/training_progress.json and candidate/logs/training_live.log.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import random
import re
import signal
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent


def _resolve_data_root() -> Path:
    env_root = os.environ.get("AI_STUDIO_ROOT", "").strip()
    if env_root:
        return Path(env_root).expanduser()
    cand = STUDIO_ROOT / "candidate"
    if cand.is_dir():
        return cand
    return STUDIO_ROOT


def _resolve_train_python(data_root: Path) -> Path:
    env_py = os.environ.get("AI_STUDIO_TRAIN_PYTHON", "").strip()
    if env_py:
        p = Path(env_py).expanduser()
        if p.is_file():
            return p
    candidates = [
        data_root / "environments" / "training" / "bin" / "python",
        STUDIO_ROOT / "candidate" / "environments" / "training" / "bin" / "python",
        Path.home() / "AppData" / "Ai studio" / "candidate" / "environments" / "training" / "bin" / "python",
    ]
    for p in candidates:
        if p.is_file():
            return p
    return Path(sys.executable)


DATA_ROOT = _resolve_data_root()
PROGRESS_FILE = DATA_ROOT / "logs" / "training_progress.json"
LOG_FILE = DATA_ROOT / "logs" / "training_live.log"
TRAIN_PY = _resolve_train_python(DATA_ROOT)

HERETIC_9B_REPO = "nurdich/Qwen3.8-9B-Distill-uncensored-heretic"
HERETIC_9B_MLX_CACHE = (
    DATA_ROOT / "training" / "mlx_models" / "Qwen3.8-9B-Distill-uncensored-heretic-4bit"
)

_ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
_ITER_RE = re.compile(
    r"Iter\s+(\d+):\s+Train loss\s+([0-9.eE+-]+).*?It/sec\s+([0-9.eE+-]+).*?Tokens/sec\s+([0-9.eE+-]+).*?Peak mem\s+([0-9.eE+-]+)",
    re.IGNORECASE,
)
# mlx_lm >= 0.32 tabular output: "  15   2.329 ▼   1,387   12.4k"
_ITER_TABLE_RE = re.compile(
    r"^\s*(\d+)\s+([0-9]+(?:\.[0-9]+)?)\s*[▼▲\-]?\s+([0-9,]+(?:\.[0-9]+)?)\s+([0-9.,]+[kKmM]?)\s*$"
)
_VAL_RE = re.compile(r"Iter\s+(\d+):\s+Val loss\s+([0-9.eE+-]+)", re.IGNORECASE)
_VAL_TABLE_RE = re.compile(r"^\s*(\d+)\s+val\s+([0-9]+(?:\.[0-9]+)?)\b", re.IGNORECASE)
_PEAK_MEM_RE = re.compile(r"Peak\s+mem(?:ory)?[:\s]+([0-9]+(?:\.[0-9]+)?)\s*GB", re.IGNORECASE)
_SECRET_PATTERNS = [
    re.compile(r"\bhf_[A-Za-z0-9]{16,}\b"),
    re.compile(r"\bKGAT_[A-Za-z0-9_-]{16,}\b"),
    re.compile(r"Bearer\s+[A-Za-z0-9._~+/=-]{8,}", re.IGNORECASE),
    re.compile(r"\bsk-[A-Za-z0-9_-]{16,}\b"),
    re.compile(r"\bghp_[A-Za-z0-9]{20,}\b"),
]
_SUPPORTED_EXTS = {".jsonl", ".ndjson", ".csv", ".tsv", ".json", ".parquet", ".txt", ".md"}
_SKIP_DIR_NAMES = {".git", "__pycache__", "_prepared_data", "adapters", "node_modules", ".venv"}


def _redact_secrets(text: str) -> str:
    out = text
    for pat in _SECRET_PATTERNS:
        out = pat.sub("[REDACTED]", out)
    return out


def _harden_dir(path: Path) -> None:
    try:
        path.mkdir(parents=True, exist_ok=True)
        os.chmod(path, 0o700)
    except OSError:
        pass


def _slug(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", name.lower())


def _resolve_local_mlx_dir(raw: str) -> Path | None:
    """Resolve a bare LM Studio / display model ID to a local MLX directory containing config.json."""
    leaf = raw.strip().rstrip("/").split("/")[-1]
    if not leaf:
        return None
    target_slug = _slug(leaf)
    home = Path.home()
    search_roots = [
        STUDIO_ROOT / "ExternalModels" / "LLM",
        home / ".lmstudio" / "models",
        home / ".cache" / "lm-studio" / "models",
        STUDIO_ROOT / "staging",
    ]
    for root in search_roots:
        if not root.is_dir():
            continue
        for dirpath, dirs, files in os.walk(root):
            depth = len(Path(dirpath).relative_to(root).parts)
            if depth > 4:
                dirs[:] = []
                continue
            if "config.json" in files and depth > 0:
                p = Path(dirpath)
                if p.name.lower() == leaf.lower() or _slug(p.name) == target_slug:
                    return p.resolve()
                dirs[:] = []
    return None


def _iter_stream_lines(stream: Any):
    """Yield lines split on both \r and \n so tqdm progress bars update continuously."""
    buf: list[str] = []
    while True:
        ch = stream.read(1)
        if not ch:
            if buf:
                yield "".join(buf)
            break
        if ch in ("\r", "\n"):
            if buf:
                yield "".join(buf)
                buf.clear()
        else:
            buf.append(ch)


def resolve_mlx_trainable_model(model_str: str, mlx_cache_dir: Path | None = None) -> dict[str, Any]:
    """Resolve a user-selected model path, bare LM Studio ID, or HF repo ID for Apple Silicon MLX LoRA.

    Maps the user's exact Heretic 9B GGUF or upstream Safetensors repo to a private
    local 4-bit MLX checkpoint (never modifying the original GGUF file).
    """
    raw = model_str.strip()
    cache_dest = mlx_cache_dir or HERETIC_9B_MLX_CACHE
    model_path = Path(raw).expanduser()
    try:
        is_gguf_dir = (
            model_path.is_dir()
            and not (model_path / "config.json").is_file()
            and any(model_path.glob("*.gguf"))
        )
    except OSError:
        is_gguf_dir = raw.lower().rstrip("/").endswith("-gguf")
    is_gguf = raw.lower().endswith(".gguf") or is_gguf_dir

    norm = raw.lower()
    is_heretic_9b = (
        "qwen3.8-9b-distill-uncensored-heretic" in norm
        or norm == HERETIC_9B_REPO.lower()
    )

    if is_heretic_9b:
        ready = (cache_dest / "config.json").is_file()
        return {
            "trainable": True,
            "needs_convert": not ready,
            "source_repo": HERETIC_9B_REPO,
            "target_model": str(cache_dest),
            "mapped_from_gguf": is_gguf,
            "lineage": f"Qwen/Qwen3.5-9B -> {HERETIC_9B_REPO} -> local 4-bit MLX",
        }

    if is_gguf:
        return {
            "trainable": False,
            "needs_convert": False,
            "source_repo": raw,
            "target_model": raw,
            "mapped_from_gguf": True,
            "error": (
                "GGUF models are inference-only and cannot be fine-tuned directly with MLX LoRA. "
                "Pick a green-bordered MLX model folder (with config.json), "
                f"{HERETIC_9B_REPO} (auto-converts to private 4-bit MLX), or an mlx-community Hugging Face repo."
            ),
        }

    if not model_path.exists():
        local_match = _resolve_local_mlx_dir(raw)
        if local_match is not None:
            return {
                "trainable": True,
                "needs_convert": False,
                "source_repo": raw,
                "target_model": str(local_match),
                "mapped_from_gguf": False,
            }

    return {
        "trainable": True,
        "needs_convert": False,
        "source_repo": raw,
        "target_model": raw,
        "mapped_from_gguf": False,
    }


def _detect_metal_gpu(env: dict[str, str]) -> str:
    try:
        pr = subprocess.run(
            [
                str(TRAIN_PY),
                "-c",
                "import mlx.core as mx; print(f'{mx.default_device()} | metal={mx.metal.is_available()}')",
            ],
            capture_output=True,
            text=True,
            timeout=15,
            env=env,
        )
        if pr.returncode == 0 and pr.stdout.strip():
            return f"Apple Silicon Metal GPU ({pr.stdout.strip()})"
    except Exception:
        pass
    return "Apple Silicon Metal GPU (MLX)"


def _sample_rss_gb(pid: int | None) -> float | None:
    if not pid or pid <= 0:
        return None
    try:
        pr = subprocess.run(["ps", "-o", "rss=", "-p", str(pid)], capture_output=True, text=True, timeout=2)
        if pr.returncode == 0 and pr.stdout.strip():
            kb = int(pr.stdout.strip().split()[0])
            if kb > 0:
                return round(kb / (1024.0 * 1024.0), 2)
    except Exception:
        pass
    return None


def build_lora_command(
    train_py: Path,
    model: str,
    data_dir: Path,
    adapter_dir: Path,
    iters: int,
    batch_size: int,
    lr: float,
    lora_layers: int,
    save_every: int,
    seed: int,
    fine_tune_type: str = "lora",
    max_seq_length: int = 1024,
    grad_accumulation_steps: int = 1,
    resume_adapter_file: Path | None = None,
) -> list[str]:
    ft = fine_tune_type if fine_tune_type in ("lora", "dora", "full") else "lora"
    cmd = [
        str(train_py), "-m", "mlx_lm", "lora",
        "--model", model,
        "--train",
        "--fine-tune-type", ft,
        "--grad-checkpoint",
        "--data", str(data_dir),
        "--adapter-path", str(adapter_dir),
        "--iters", str(iters),
        "--batch-size", str(max(1, batch_size)),
        "--learning-rate", str(lr),
        "--num-layers", str(lora_layers),
        "--max-seq-length", str(max(64, max_seq_length)),
        "--grad-accumulation-steps", str(max(1, grad_accumulation_steps)),
        "--steps-per-report", "1",
        "--steps-per-eval", str(max(10, iters // 5)),
        "--save-every", str(max(10, min(save_every, iters))),
        "--seed", str(seed),
    ]
    if resume_adapter_file is not None and resume_adapter_file.is_file():
        cmd.extend(["--resume-adapter-file", str(resume_adapter_file)])
    return cmd


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _write_progress(state: dict[str, Any]) -> None:
    try:
        PROGRESS_FILE.parent.mkdir(parents=True, exist_ok=True)
        out = dict(state)
        out["updated_at"] = _now_iso()
        tmp = PROGRESS_FILE.with_suffix(".tmp")
        tmp.write_text(json.dumps(out, indent=2), encoding="utf-8")
        tmp.replace(PROGRESS_FILE)
    except Exception:
        pass


def _clean_text(val: Any) -> str:
    if val is None:
        return ""
    s = str(val).replace("\x00", "").strip()
    return s


def _to_mlx_record(obj: dict[str, Any]) -> tuple[dict[str, Any] | None, bool]:
    """Convert any common SFT/chat/text dict into MLX-LM format. Returns (record, was_repaired)."""
    repaired = False
    if isinstance(obj.get("messages"), list) and obj["messages"]:
        clean_msgs = []
        for m in obj["messages"]:
            if not isinstance(m, dict):
                repaired = True
                continue
            content = _clean_text(m.get("content") or m.get("value") or m.get("text"))
            if not content:
                repaired = True
                continue
            raw_role = str(m.get("role") or m.get("from") or "user").strip().lower()
            if raw_role in ("gpt", "assistant", "bot", "model", "ai"):
                role = "assistant"
            elif raw_role == "system":
                role = "system"
            else:
                role = "user"
            if role != m.get("role") or "content" not in m:
                repaired = True
            clean_msgs.append({"role": role, "content": content})
        if clean_msgs:
            return {"messages": clean_msgs}, repaired
        return None, True

    pairs = [
        ("user", "assistant"),
        ("instruction", "output"),
        ("prompt", "completion"),
        ("prompt", "response"),
        ("question", "answer"),
        ("query", "response"),
        ("input", "output"),
        ("title", "body"),
    ]
    for k_in, k_out in pairs:
        if k_in in obj and k_out in obj:
            u = _clean_text(obj.get(k_in))
            a = _clean_text(obj.get(k_out))
            if k_in == "instruction" and _clean_text(obj.get("input")):
                u = f"{u}\n\n{_clean_text(obj.get('input'))}"
            if u and a:
                msgs = []
                sys_txt = _clean_text(obj.get("system"))
                if sys_txt:
                    msgs.append({"role": "system", "content": sys_txt})
                msgs.append({"role": "user", "content": u})
                msgs.append({"role": "assistant", "content": a})
                return {"messages": msgs}, True

    if isinstance(obj.get("conversations"), list) and obj["conversations"]:
        msgs = []
        for m in obj["conversations"]:
            if isinstance(m, dict):
                txt = _clean_text(m.get("value") or m.get("content") or m.get("text"))
                if txt:
                    raw_role = str(m.get("from") or m.get("role") or "user").strip().lower()
                    role = "assistant" if raw_role in ("gpt", "assistant", "bot", "model", "ai") else ("system" if raw_role == "system" else "user")
                    msgs.append({"role": role, "content": txt})
        if msgs:
            return {"messages": msgs}, True

    for text_key in ("text", "content", "body", "explanation", "markdown", "document"):
        if text_key in obj:
            txt = _clean_text(obj.get(text_key))
            if len(txt) >= 8:
                return {"text": txt}, (text_key != "text")

    # Last-resort repair: combine non-empty string values
    joined = "\n".join(f"{k}: {_clean_text(v)}" for k, v in obj.items() if _clean_text(v))
    if len(joined) >= 16:
        return {"text": joined}, True
    return None, True


def _dir_size_bytes(path: Path) -> int:
    if not path.exists():
        return 0
    if path.is_file():
        return path.stat().st_size
    total = 0
    for root, _, files in os.walk(path):
        for fn in files:
            try:
                total += (Path(root) / fn).stat().st_size
            except OSError:
                pass
    return total


def _collect_dataset_files(dataset_path: Path) -> list[Path]:
    if dataset_path.is_file():
        return [dataset_path]
    if not dataset_path.is_dir():
        return []
    found: list[Path] = []
    for root, dirs, files in os.walk(dataset_path):
        dirs[:] = [d for d in sorted(dirs) if not d.startswith(".") and d not in _SKIP_DIR_NAMES]
        for fn in sorted(files):
            if fn.startswith(".") or fn in ("dataset_info.json", "state.json", "README.md", "metadata.json"):
                continue
            p = Path(root) / fn
            if p.suffix.lower() in _SUPPORTED_EXTS and p.stat().st_size > 0:
                found.append(p)
    return found


def prepare_and_repair_datasets(
    dataset_path: Path,
    work_dir: Path,
    split_ratio: float,
    seed: int,
    max_rows: int,
    min_valid: int = 2,
) -> dict[str, Any]:
    work_dir.mkdir(parents=True, exist_ok=True)
    src_files = _collect_dataset_files(dataset_path)
    if not src_files:
        raise FileNotFoundError(f"No readable dataset files (.jsonl/.json/.csv/.tsv/.parquet/.txt/.md) found at {dataset_path}")

    records: list[dict[str, Any]] = []
    seen_hashes: set[str] = set()
    files_used = 0
    rows_repaired = 0
    rows_skipped = 0
    rows_deduped = 0

    def _add(obj: dict[str, Any]) -> bool:
        nonlocal rows_repaired, rows_skipped, rows_deduped
        rec, was_rep = _to_mlx_record(obj)
        if not rec:
            rows_skipped += 1
            return False
        canon = json.dumps(rec, sort_keys=True, ensure_ascii=False)
        h = hashlib.md5(canon.encode("utf-8", errors="replace")).hexdigest()
        if h in seen_hashes:
            rows_deduped += 1
            return False
        seen_hashes.add(h)
        if was_rep:
            rows_repaired += 1
        records.append(rec)
        return True

    for f in src_files:
        before = len(records)
        ext = f.suffix.lower()
        try:
            if ext in (".jsonl", ".ndjson"):
                with f.open("r", encoding="utf-8-sig", errors="replace") as fh:
                    for raw in fh:
                        line = raw.strip()
                        if not line:
                            continue
                        try:
                            obj = json.loads(line)
                        except Exception:
                            # Attempt trailing comma repair
                            try:
                                obj = json.loads(line.rstrip(","))
                                rows_repaired += 1
                            except Exception:
                                rows_skipped += 1
                                continue
                        if isinstance(obj, dict):
                            _add(obj)
                        else:
                            rows_skipped += 1
                        if max_rows > 0 and len(records) >= max_rows:
                            break
            elif ext in (".csv", ".tsv"):
                delim = "\t" if ext == ".tsv" else ","
                with f.open("r", encoding="utf-8-sig", errors="replace", newline="") as fh:
                    for row in csv.DictReader(fh, delimiter=delim):
                        _add(dict(row))
                        if max_rows > 0 and len(records) >= max_rows:
                            break
            elif ext == ".json":
                raw_txt = f.read_text(encoding="utf-8-sig", errors="replace").strip()
                data = json.loads(raw_txt)
                if isinstance(data, list):
                    for obj in data:
                        if isinstance(obj, dict):
                            _add(obj)
                        else:
                            rows_skipped += 1
                        if max_rows > 0 and len(records) >= max_rows:
                            break
                elif isinstance(data, dict):
                    for key in ("data", "rows", "examples", "items", "records", "train"):
                        if isinstance(data.get(key), list):
                            for obj in data[key]:
                                if isinstance(obj, dict):
                                    _add(obj)
                                if max_rows > 0 and len(records) >= max_rows:
                                    break
                            break
                    else:
                        _add(data)
            elif ext in (".txt", ".md"):
                text = f.read_text(encoding="utf-8-sig", errors="replace").strip()
                chunks = [c.strip() for c in re.split(r"\n\s*\n", text) if len(c.strip()) >= 20]
                for c in chunks:
                    _add({"text": c})
                    if max_rows > 0 and len(records) >= max_rows:
                        break
            elif ext == ".parquet" and TRAIN_PY.is_file():
                need = (max_rows - len(records)) if max_rows > 0 else 25000
                code = (
                    "import json, sys\n"
                    "try:\n"
                    "    import pyarrow.parquet as pq\n"
                    "    t = pq.read_table(sys.argv[1])\n"
                    "    n = int(sys.argv[2])\n"
                    "    cols = t.column_names\n"
                    "    for i in range(min(n, t.num_rows)):\n"
                    "        print(json.dumps({c: t[c][i].as_py() for c in cols}, default=str))\n"
                    "except Exception:\n"
                    "    import pandas as pd\n"
                    "    df = pd.read_parquet(sys.argv[1]).head(int(sys.argv[2]))\n"
                    "    for rec in df.to_dict(orient='records'):\n"
                    "        print(json.dumps(rec, default=str))\n"
                )
                pr = subprocess.run([str(TRAIN_PY), "-c", code, str(f), str(max(1, need))], capture_output=True, text=True, timeout=180)
                if pr.returncode == 0:
                    for line in pr.stdout.splitlines():
                        try:
                            obj = json.loads(line)
                        except Exception:
                            rows_skipped += 1
                            continue
                        if isinstance(obj, dict):
                            _add(obj)
                        if max_rows > 0 and len(records) >= max_rows:
                            break
        except Exception:
            rows_skipped += 1
        if len(records) > before:
            files_used += 1
        if max_rows > 0 and len(records) >= max_rows:
            break

    if len(records) < 4:
        raise ValueError(f"Only {len(records)} usable training records found across {len(src_files)} file(s) (need at least 4).")

    rng = random.Random(seed)
    rng.shuffle(records)
    target_valid = max(2, min(min_valid, len(records) // 2))
    n_train = max(2, min(len(records) - target_valid, int(len(records) * split_ratio)))
    train_recs = records[:n_train]
    valid_recs = records[n_train:]

    train_path = work_dir / "train.jsonl"
    valid_path = work_dir / "valid.jsonl"
    sha = hashlib.sha256()
    with train_path.open("w", encoding="utf-8") as fh:
        for r in train_recs:
            s = json.dumps(r, ensure_ascii=False) + "\n"
            fh.write(s)
            sha.update(s.encode("utf-8"))
    with valid_path.open("w", encoding="utf-8") as fh:
        for r in valid_recs:
            s = json.dumps(r, ensure_ascii=False) + "\n"
            fh.write(s)
            sha.update(s.encode("utf-8"))

    return {
        "ok": True,
        "files_scanned": len(src_files),
        "files_used": files_used,
        "rows_loaded": len(records),
        "rows_repaired": rows_repaired,
        "rows_skipped": rows_skipped,
        "rows_deduped": rows_deduped,
        "train_rows": len(train_recs),
        "valid_rows": len(valid_recs),
        "repaired_dir": str(work_dir),
        "train_path": str(train_path),
        "valid_path": str(valid_path),
        "sha256": sha.hexdigest(),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="")
    ap.add_argument("--dataset", required=True)
    ap.add_argument("--adapter-path", default="")
    ap.add_argument("--iters", type=int, default=100)
    ap.add_argument("--loops", type=int, default=1)
    ap.add_argument("--batch-size", type=int, default=1)
    ap.add_argument("--lr", type=float, default=1e-5)
    ap.add_argument("--lora-layers", type=int, default=8)
    ap.add_argument("--fine-tune-type", choices=["lora", "dora", "full"], default="lora")
    ap.add_argument("--max-seq-length", type=int, default=1024)
    ap.add_argument("--grad-accumulation-steps", type=int, default=1)
    ap.add_argument("--save-every", type=int, default=50)
    ap.add_argument("--split", type=float, default=0.9)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--max-rows", type=int, default=0)
    ap.add_argument("--repair-only", action="store_true")
    args = ap.parse_args()

    dataset_p = Path(args.dataset).expanduser().resolve()

    if args.repair_only:
        out_dir = Path(args.adapter_path).expanduser().resolve() if args.adapter_path else (DATA_ROOT / "training" / "repaired_datasets" / (dataset_p.name + "_repaired"))
        try:
            report = prepare_and_repair_datasets(dataset_p, out_dir, args.split, args.seed, args.max_rows, min_valid=max(2, args.batch_size))
            print(json.dumps(report, indent=2))
            return 0
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}, indent=2))
            return 1

    model_str = args.model.strip()
    adapter_p = Path(args.adapter_path).expanduser().resolve()
    _harden_dir(adapter_p)
    work_dir = adapter_p / "_prepared_data"
    loops = max(1, min(50, args.loops))
    total_steps = args.iters * loops

    child_env = dict(os.environ)
    child_env["HF_HUB_DISABLE_TELEMETRY"] = "1"
    child_env["WANDB_DISABLED"] = "true"
    child_env["DO_NOT_TRACK"] = "1"
    child_env["PYTHONUNBUFFERED"] = "1"
    child_env["TQDM_MININTERVAL"] = "1"
    # Note: HF_TOKEN (if passed from macOS Keychain by AI Studio) is inherited in child_env
    # for read-only Hub downloads and is NEVER written to CLI args or logs.

    started_iso = _now_iso()
    start_t = time.monotonic()
    state: dict[str, Any] = {
        "active": True,
        "success": False,
        "pid": os.getpid(),
        "status": "preparing",
        "stage": "Scanning, repairing & preparing dataset(s)…",
        "target": "This Mac (Apple Silicon Metal GPU · MLX)",
        "model": model_str,
        "dataset": str(dataset_p),
        "adapter_path": str(adapter_p),
        "log_file": str(LOG_FILE),
        "started_at": started_iso,
        "finished_at": None,
        "current_loop": 1,
        "total_loops": loops,
        "current_step": 0,
        "total_steps": total_steps,
        "remaining_steps": total_steps,
        "percent": 0.0,
        "initial_train_loss": None,
        "initial_val_loss": None,
        "train_loss": None,
        "val_loss": None,
        "best_val_loss": None,
        "it_per_sec": None,
        "tokens_per_sec": None,
        "peak_mem_gb": None,
        "elapsed_seconds": 0.0,
        "eta_seconds": None,
        "dataset_files_count": 0,
        "rows_repaired": 0,
        "rows_skipped": 0,
        "rows_deduped": 0,
        "train_rows": 0,
        "valid_rows": 0,
        "adapter_size_bytes": 0,
        "exit_code": None,
        "last_log": "Starting local MLX Metal GPU training runner…",
        "log_tail": [],
        "error": None,
    }
    _write_progress(state)

    if not TRAIN_PY.is_file():
        state.update({"active": False, "status": "failed", "finished_at": _now_iso(), "error": f"MLX training Python not found at {TRAIN_PY}"})
        _write_progress(state)
        return 1

    resolved = resolve_mlx_trainable_model(model_str)
    if not resolved.get("trainable"):
        state.update({
            "active": False,
            "status": "failed",
            "finished_at": _now_iso(),
            "error": resolved.get("error", "Model is not trainable with MLX LoRA."),
        })
        _write_progress(state)
        return 1

    effective_model = str(resolved["target_model"])
    gpu_banner = _detect_metal_gpu(child_env)
    state["target"] = f"This Mac ({gpu_banner})"
    _write_progress(state)

    try:
        rep = prepare_and_repair_datasets(dataset_p, work_dir, args.split, args.seed, args.max_rows, min_valid=max(2, args.batch_size))
        state.update({
            "dataset_files_count": rep["files_used"],
            "rows_repaired": rep["rows_repaired"],
            "rows_skipped": rep["rows_skipped"],
            "rows_deduped": rep["rows_deduped"],
            "train_rows": rep["train_rows"],
            "valid_rows": rep["valid_rows"],
            "status": "loading_model",
            "stage": f"Loading base model ({Path(effective_model).name})…",
            "last_log": f"Prepared {rep['train_rows']} train / {rep['valid_rows']} valid rows from {rep['files_used']} file(s) (repaired {rep['rows_repaired']}, deduped {rep['rows_deduped']}, skipped {rep['rows_skipped']})",
        })
        _write_progress(state)
    except Exception as exc:
        state.update({"active": False, "status": "failed", "finished_at": _now_iso(), "error": _redact_secrets(str(exc))})
        _write_progress(state)
        return 1

    LOG_FILE.parent.mkdir(parents=True, exist_ok=True)
    log_fh = LOG_FILE.open("w", encoding="utf-8")
    log_fh.write(f"=== AI Studio Local MLX Training Started {started_iso} ===\n")
    log_fh.write(f"Device: {gpu_banner}\n")
    log_fh.write(f"Requested Model: {model_str}\n")
    if effective_model != model_str:
        log_fh.write(f"Resolved Trainable MLX Model: {effective_model}\n")
        if resolved.get("lineage"):
            log_fh.write(f"Lineage: {resolved['lineage']}\n")
    log_fh.write(f"Hugging Face Auth: {'configured (Keychain HF_TOKEN)' if child_env.get('HF_TOKEN') else 'anonymous (public repos only)'}\n")
    log_fh.write(f"Dataset: {dataset_p} ({state['dataset_files_count']} files, {state['train_rows']} train / {state['valid_rows']} valid)\n")
    log_fh.write(f"Adapter Output: {adapter_p}\nLoops: {loops} x {args.iters} steps = {total_steps} total steps | LR: {args.lr} | Batch: {args.batch_size} | Layers: {args.lora_layers} | GradCheckpoint: on\n\n")
    log_fh.flush()

    stopped_by_user = False
    active_proc: subprocess.Popen[str] | None = None

    def _handle_stop(signum, frame):
        nonlocal stopped_by_user
        stopped_by_user = True
        if active_proc is not None:
            try:
                active_proc.terminate()
            except Exception:
                pass

    signal.signal(signal.SIGTERM, _handle_stop)
    signal.signal(signal.SIGINT, _handle_stop)

    tail: list[str] = []

    # One-time private 4-bit MLX conversion when training the exact Heretic 9B checkpoint locally on Apple Silicon.
    if resolved.get("needs_convert"):
        cache_dest = Path(effective_model)
        _harden_dir(cache_dest.parent)
        if cache_dest.exists() and not (cache_dest / "config.json").is_file():
            import shutil
            shutil.rmtree(cache_dest, ignore_errors=True)
        state["status"] = "converting_model"
        state["stage"] = f"Converting {resolved['source_repo']} -> private local 4-bit MLX (one-time)…"
        state["last_log"] = f"Converting {resolved['source_repo']} to 4-bit MLX at {cache_dest} (original GGUF untouched)…"
        _write_progress(state)
        log_fh.write(f"\n--- One-Time 4-bit MLX Conversion ({resolved['source_repo']} -> {cache_dest}) ---\n")
        log_fh.flush()

        conv_cmd = [
            str(TRAIN_PY), "-m", "mlx_lm", "convert",
            "--hf-path", str(resolved["source_repo"]),
            "--mlx-path", str(cache_dest),
            "-q",
            "--q-bits", "4",
        ]
        active_proc = subprocess.Popen(
            conv_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            env=child_env,
        )
        state["child_pid"] = active_proc.pid
        _write_progress(state)
        assert active_proc.stdout is not None
        for raw_line in _iter_stream_lines(active_proc.stdout):
            line = _ANSI_RE.sub("", _redact_secrets(raw_line)).strip()
            if not line:
                continue
            log_fh.write(line + "\n")
            log_fh.flush()
            tail.append(line)
            if len(tail) > 40:
                tail = tail[-40:]
            state["last_log"] = line
            state["log_tail"] = tail
            state["elapsed_seconds"] = round(time.monotonic() - start_t, 1)
            _write_progress(state)
        conv_rc = active_proc.wait()
        active_proc = None
        if conv_rc != 0 or stopped_by_user:
            log_fh.write(f"\n=== MLX Conversion Failed | exit_code={conv_rc} ===\n")
            log_fh.close()
            state.update({
                "active": False,
                "success": False,
                "status": "stopped" if stopped_by_user else "failed",
                "finished_at": _now_iso(),
                "exit_code": conv_rc,
                "error": "Stopped during 4-bit MLX conversion." if stopped_by_user else (tail[-1] if tail else f"mlx_lm convert exited with code {conv_rc}"),
            })
            _write_progress(state)
            return 0 if stopped_by_user else conv_rc
        _harden_dir(cache_dest)

    last_rc = 0
    for loop_idx in range(1, loops + 1):
        if stopped_by_user:
            break
        state["current_loop"] = loop_idx
        state["stage"] = f"Loop {loop_idx} / {loops} — launching MLX LoRA on Metal GPU…"
        _write_progress(state)

        log_fh.write(f"\n--- Loop {loop_idx} / {loops} ---\n")
        log_fh.flush()

        effective_batch_size = max(1, min(args.batch_size, int(rep["train_rows"]), int(rep["valid_rows"])))
        resume_file = adapter_p / "adapters.safetensors"
        cmd = build_lora_command(
            train_py=TRAIN_PY,
            model=effective_model,
            data_dir=work_dir,
            adapter_dir=adapter_p,
            iters=args.iters,
            batch_size=effective_batch_size,
            lr=args.lr,
            lora_layers=args.lora_layers,
            save_every=args.save_every,
            seed=args.seed + loop_idx - 1,
            fine_tune_type=args.fine_tune_type,
            max_seq_length=args.max_seq_length,
            grad_accumulation_steps=args.grad_accumulation_steps,
            resume_adapter_file=resume_file if loop_idx > 1 else None,
        )

        active_proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            env=child_env,
        )
        state["child_pid"] = active_proc.pid
        _write_progress(state)

        assert active_proc.stdout is not None
        step_start_t = time.monotonic()
        for raw_line in _iter_stream_lines(active_proc.stdout):
            line = _ANSI_RE.sub("", _redact_secrets(raw_line)).rstrip()
            if not line.strip():
                continue
            log_fh.write(line + "\n")
            log_fh.flush()
            tail.append(line)
            if len(tail) > 40:
                tail = tail[-40:]
            state["last_log"] = line
            state["log_tail"] = tail
            state["elapsed_seconds"] = round(time.monotonic() - start_t, 1)

            m = _ITER_RE.search(line)
            mt = None if m else _ITER_TABLE_RE.match(line)
            if m:
                loop_step = int(m.group(1))
                global_step = ((loop_idx - 1) * args.iters) + loop_step
                loss = float(m.group(2))
                it_s = float(m.group(3))
                tok_s = float(m.group(4))
                mem = float(m.group(5))
                rem = max(0, total_steps - global_step)
                pct = min(100.0, (global_step / max(1, total_steps)) * 100.0)
                eta = (rem / it_s) if it_s > 0 else None
                state.update({
                    "status": "training",
                    "stage": f"Loop {loop_idx}/{loops} · Step {global_step} / {total_steps}",
                    "current_step": global_step,
                    "remaining_steps": rem,
                    "percent": round(pct, 1),
                    "train_loss": round(loss, 4),
                    "initial_train_loss": state["initial_train_loss"] if state["initial_train_loss"] is not None else round(loss, 4),
                    "it_per_sec": round(it_s, 3),
                    "tokens_per_sec": round(tok_s, 1),
                    "peak_mem_gb": round(mem, 2),
                    "eta_seconds": round(eta, 1) if eta is not None else None,
                })
            elif mt:
                loop_step = int(mt.group(1))
                global_step = ((loop_idx - 1) * args.iters) + loop_step
                loss = float(mt.group(2))
                tok_s = float(mt.group(3).replace(",", ""))
                dt_loop = max(0.01, time.monotonic() - step_start_t)
                it_s = loop_step / dt_loop
                rem = max(0, total_steps - global_step)
                pct = min(100.0, (global_step / max(1, total_steps)) * 100.0)
                eta = (rem / it_s) if it_s > 0 else None
                rss_gb = _sample_rss_gb(active_proc.pid)
                prev_peak = state.get("peak_mem_gb")
                peak_mem = max(prev_peak, rss_gb) if (prev_peak is not None and rss_gb is not None) else (rss_gb if rss_gb is not None else prev_peak)
                state.update({
                    "status": "training",
                    "stage": f"Loop {loop_idx}/{loops} · Step {global_step} / {total_steps}",
                    "current_step": global_step,
                    "remaining_steps": rem,
                    "percent": round(pct, 1),
                    "train_loss": round(loss, 4),
                    "initial_train_loss": state["initial_train_loss"] if state["initial_train_loss"] is not None else round(loss, 4),
                    "it_per_sec": round(it_s, 3),
                    "tokens_per_sec": round(tok_s, 1),
                    "peak_mem_gb": peak_mem,
                    "eta_seconds": round(eta, 1) if eta is not None else None,
                })
            else:
                mv = _VAL_RE.search(line) or _VAL_TABLE_RE.match(line)
                if mv:
                    vloss = round(float(mv.group(2)), 4)
                    if state["initial_val_loss"] is None:
                        state["initial_val_loss"] = vloss
                    state["val_loss"] = vloss
                    if state["best_val_loss"] is None or vloss < state["best_val_loss"]:
                        state["best_val_loss"] = vloss
                mp = _PEAK_MEM_RE.search(line)
                if mp:
                    state["peak_mem_gb"] = round(float(mp.group(1)), 2)
            _write_progress(state)

        last_rc = active_proc.wait()
        active_proc = None
        if last_rc != 0 or stopped_by_user:
            break

    log_fh.write(f"\n=== Training Finished {_now_iso()} | exit_code={last_rc} | stopped={stopped_by_user} ===\n")
    log_fh.close()

    state["elapsed_seconds"] = round(time.monotonic() - start_t, 1)
    state["finished_at"] = _now_iso()
    state["exit_code"] = last_rc
    state["adapter_size_bytes"] = _dir_size_bytes(adapter_p)
    state["active"] = False
    if stopped_by_user:
        state["success"] = False
        state["status"] = "stopped"
        state["stage"] = f"Stopped at Loop {state['current_loop']}/{loops} · Step {state['current_step']} / {total_steps}"
    elif last_rc == 0:
        state["success"] = True
        state["status"] = "completed"
        state["stage"] = f"SUCCESS — Completed {loops} loop(s), {total_steps} / {total_steps} steps"
        state["current_step"] = total_steps
        state["remaining_steps"] = 0
        state["percent"] = 100.0
        state["eta_seconds"] = 0.0
    else:
        state["success"] = False
        state["status"] = "failed"
        state["stage"] = f"Failed in Loop {state['current_loop']}/{loops} (exit {last_rc})"
        state["error"] = tail[-1] if tail else f"mlx_lm exited with code {last_rc}"
    _write_progress(state)
    return 0 if last_rc == 0 else last_rc


if __name__ == "__main__":
    raise SystemExit(main())
