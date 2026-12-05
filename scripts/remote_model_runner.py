#!/usr/bin/env python3
"""Remote model requirements estimator (metadata only, stdlib).

Estimates runtime memory for remote model candidates without downloading weights.
No network, no shell, no model execution.
"""
import argparse
import json
import re
import sys

MODEL_RE = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")
RUNTIMES = {"vllm", "llama_cpp", "transformers", "mlx", "unknown"}
QUANTS = {"Q4_K_M", "Q4_0", "Q8_0", "AWQ_INT4", "BF16", "FP16", "unknown"}


def estimate(model_id, quant, params_b, runtime, vram_mb):
    if not MODEL_RE.match(model_id):
        raise ValueError("invalid model id")
    if runtime not in RUNTIMES or quant not in QUANTS:
        raise ValueError("unsupported runtime or quantization")
    if params_b <= 0 or vram_mb <= 0:
        raise ValueError("memory values must be positive")
    bytes_per_param = {"Q4_K_M": 0.55, "Q4_0": 0.52, "Q8_0": 1.05,
                       "AWQ_INT4": 0.55, "BF16": 2.0, "FP16": 2.0,
                       "unknown": 1.0}[quant]
    weights_mb = params_b * 1024 * bytes_per_param
    overhead_mb = max(256, vram_mb * 0.12)
    total_mb = weights_mb + overhead_mb
    return {
        "ok": total_mb <= vram_mb,
        "model_id": model_id,
        "runtime": runtime,
        "quantization": quant,
        "parameters_b": params_b,
        "weights_mb": round(weights_mb, 1),
        "overhead_mb": round(overhead_mb, 1),
        "estimated_total_mb": round(total_mb, 1),
        "vram_mb": vram_mb,
        "fits": total_mb <= vram_mb,
        "source": "metadata-estimate-unverified",
    }


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--model", required=True)
    p.add_argument("--quant", default="Q4_K_M")
    p.add_argument("--params-b", type=float, required=True)
    p.add_argument("--runtime", default="vllm")
    p.add_argument("--vram-mb", type=int, required=True)
    args = p.parse_args()
    try:
        print(json.dumps(estimate(args.model, args.quant, args.params_b,
                                  args.runtime, args.vram_mb), indent=2))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1


if __name__ == "__main__":
    sys.exit(main())