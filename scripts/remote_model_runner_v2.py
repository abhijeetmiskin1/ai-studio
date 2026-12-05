#!/usr/bin/env python3
"""Remote model workload engine v2 (metadata only, stdlib).

Typed workload manifests without downloads, sockets or shell execution.

States are explicit: PREPARED -> AUTHORIZED -> SUBMITTED -> EXECUTED -> VERIFIED.
A generated manifest is PREPARED only; it is not successful inference.

Files live under candidate/outputs/remote and are addressed by validated
basename through directory listing, never by joining caller input.
"""
import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path

MODEL_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")
NAME_RE = re.compile(r"^[A-Za-z0-9._-]{1,120}$")
REMOTE_DIR = Path.home() / "AppData/Ai studio/candidate/outputs/remote"
MANIFEST = Path("manifest.json")
RUNTIMES = {
    "mlx": {"formats": {"safetensors", "gguf"}, "quant": {"Q4_K_M", "Q8_0", "BF16", "FP16"}},
    "llama_cpp": {"formats": {"gguf"}, "quant": {"Q4_K_M", "Q4_0", "Q8_0"}},
    "vllm": {"formats": {"safetensors"}, "quant": {"AWQ_INT4", "BF16", "FP16"}},
    "transformers": {"formats": {"safetensors"}, "quant": {"BF16", "FP16"}},
    "lm_studio": {"formats": {"gguf", "safetensors"}, "quant": {"Q4_K_M", "Q8_0", "BF16", "FP16"}},
}
QUANTS = {"Q4_K_M", "Q4_0", "Q8_0", "AWQ_INT4", "BF16", "FP16", "unknown"}
BYTES_PER_PARAM = {"Q4_K_M": 0.55, "Q4_0": 0.52, "Q8_0": 1.05,
                   "AWQ_INT4": 0.55, "BF16": 2.0, "FP16": 2.0, "unknown": 1.0}
KV_BYTES = {"fp16": 2.0, "bf16": 2.0, "q8": 1.0, "q4": 0.5}


def _require(condition, message):
    if not condition:
        raise ValueError(message)


def remote_file(name):
    _require(NAME_RE.match(name or ""), "invalid file name")
    for entry in os.scandir(str(REMOTE_DIR)):
        if entry.name == name and entry.is_file():
            return entry.path
    raise ValueError("file not found")


def estimate(model_id, quant, params_b, runtime, vram_mb,
             context=4096, layers=32, kv_precision="fp16",
             batch=1, devices=1, fmt="safetensors"):
    _require(MODEL_RE.match(model_id), "invalid model id")
    _require(runtime in RUNTIMES, "unsupported runtime")
    _require(quant in QUANTS, "unsupported quantization")
    _require(fmt in RUNTIMES[runtime]["formats"], "format not supported by runtime")
    _require(params_b > 0 and vram_mb > 0, "memory values must be positive")
    _require(context > 0 and layers > 0 and batch > 0 and devices > 0,
             "context/layers/batch/devices must be positive")
    _require(kv_precision in KV_BYTES, "unsupported kv precision")

    weights_mb = params_b * 1024 * BYTES_PER_PARAM[quant]
    kv_per_token_mb = layers * KV_BYTES[kv_precision] / 1024.0
    kv_cache_mb = kv_per_token_mb * context * batch
    overhead_mb = max(256.0, vram_mb * 0.12)
    per_device_mb = (weights_mb + kv_cache_mb + overhead_mb) / devices
    return {
        "schema": "ai-studio.remote-workload/2",
        "state": "PREPARED",
        "model_id": model_id,
        "runtime": runtime,
        "format": fmt,
        "quantization": quant,
        "parameters_b": params_b,
        "context": context,
        "layers": layers,
        "kv_precision": kv_precision,
        "batch": batch,
        "devices": devices,
        "weights_mb": round(weights_mb, 1),
        "kv_cache_mb": round(kv_cache_mb, 1),
        "overhead_mb": round(overhead_mb, 1),
        "per_device_mb": round(per_device_mb, 1),
        "vram_mb": vram_mb,
        "fits": per_device_mb <= vram_mb,
        "multi_gpu": devices > 1,
        "sharding_required": devices > 1,
        "source": "metadata-estimate-unverified",
    }


def manifest(model_id, quant, params_b, runtime, vram_mb, **kw):
    est = estimate(model_id, quant, params_b, runtime, vram_mb, **kw)
    est["workload"] = {
        "type": "text_generation",
        "interactive": kw.get("interactive", True),
        "max_tokens": kw.get("max_tokens", 256),
        "temperature": kw.get("temperature", 0.0),
    }
    est["privacy"] = kw.get("privacy", "local_only")
    est["authorization"] = {"required": True, "granted": False}
    return est


def verify_artifact(name):
    target = remote_file(name)
    h = hashlib.sha256()
    with open(target, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return {"ok": True, "file": name, "size": os.path.getsize(target),
            "sha256": h.hexdigest(), "state": "VERIFIED"}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--model", required=True)
    p.add_argument("--quant", default="Q4_K_M")
    p.add_argument("--params-b", type=float, required=True)
    p.add_argument("--runtime", default="vllm")
    p.add_argument("--vram-mb", type=int, required=True)
    p.add_argument("--context", type=int, default=4096)
    p.add_argument("--layers", type=int, default=32)
    p.add_argument("--kv-precision", default="fp16")
    p.add_argument("--batch", type=int, default=1)
    p.add_argument("--devices", type=int, default=1)
    p.add_argument("--format", dest="fmt", default="safetensors")
    p.add_argument("--manifest", action="store_true")
    p.add_argument("--verify", metavar="NAME")
    args = p.parse_args()
    try:
        if args.verify:
            print(json.dumps(verify_artifact(args.verify), indent=2))
            return 0
        result = manifest(args.model, args.quant, args.params_b, args.runtime,
                          args.vram_mb, context=args.context, layers=args.layers,
                          kv_precision=args.kv_precision, batch=args.batch,
                          devices=args.devices, fmt=args.fmt)
        if args.manifest:
            REMOTE_DIR.mkdir(parents=True, exist_ok=True)
            target = REMOTE_DIR / MANIFEST
            target.write_text(json.dumps(result, indent=2), encoding="utf-8")
        print(json.dumps(result, indent=2))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "state": "PREPARED", "error": str(exc)}))
        return 1


if __name__ == "__main__":
    sys.exit(main())