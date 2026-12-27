#!/usr/bin/env python3
"""Backend-owned, quantization-aware model memory estimation.

Single source of truth for scheduler admission, REST/MCP model loads, native
UI estimates and the deterministic router. The registry is authoritative for
weights, quantization, measured profiles and recommended context.

The estimate is conservative:
  weight_mb + runtime overhead + KV(context, parallel) + safety margin
with a verified profile override (for example Bonsai Q2_0 at 9000 MB). A
runtime estimate measured by the operator during verification is stored in the
profile and used when larger; this module never executes a shell or CLI.
"""
import argparse
import json
import math
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REGISTRY = os.path.join(ROOT, "reports", "MODEL_REGISTRY.json")

DEFAULT_OVERHEAD_MB = 1200
SAFETY_MARGIN_MB = 512
DEFAULT_CONTEXT = 16384
HEAVY_MODEL_MB = 4000


_REGISTRY_CACHE = {"mtime_ns": None, "data": {"models": []}, "by_id": {}}


def _load_registry():
    try:
        st = os.stat(REGISTRY)
        mtime_ns = st.st_mtime_ns
    except OSError:
        return {"models": []}, {}
    if _REGISTRY_CACHE["mtime_ns"] == mtime_ns:
        return _REGISTRY_CACHE["data"], _REGISTRY_CACHE["by_id"]
    try:
        with open(REGISTRY, "r", encoding="utf-8") as f:
            data = json.load(f)
        by_id = {m.get("id"): m for m in data.get("models", []) if m.get("id")}
        _REGISTRY_CACHE["mtime_ns"] = mtime_ns
        _REGISTRY_CACHE["data"] = data
        _REGISTRY_CACHE["by_id"] = by_id
        return data, by_id
    except Exception:
        return {"models": []}, {}


def _entry(model):
    _, by_id = _load_registry()
    return by_id.get(model)


def model_entry(model):
    """Public registry lookup used by the API for display only."""
    return _entry(model) or {}


def _quant_bits(quant):
    q = (quant or "").upper()
    if "TERNARY" in q or "TQ2" in q or "Q2_0" in q:
        return 2.0
    m = re.search(r"(?:Q|IQ)(\d+(?:\.\d+)?)", q)
    if m:
        return float(m.group(1))
    if "4BIT" in q or "4-BIT" in q:
        return 4.0
    if "8BIT" in q or "8-BIT" in q:
        return 8.0
    return 5.0


def _param_b(model, entry):
    text = " ".join(str(x) for x in (
        model, (entry or {}).get("source", ""), (entry or {}).get("id", "")))
    m = re.search(r"(\d+(?:\.\d+)?)\s*[bB](?:\b|-)", text)
    return float(m.group(1)) if m else None


def _kv_per_4k_mb(entry, param_b):
    profile = (entry or {}).get("resource_profile") or {}
    if "kv_mb_per_4k" in profile:
        return int(profile["kv_mb_per_4k"])
    p = param_b or 9.0
    if p <= 2.0:
        return 128
    if p <= 4.0:
        return 192
    if p <= 9.0:
        return 256
    if p <= 12.0:
        return 384
    return 512


def recommended_context_for_model(model, low_ram=False, power_profile="balanced"):
    """Hardware-aware adaptive context length by model size and power/RAM profile.

    Small models (<=4B) get generous context even in Low-RAM mode because their
    KV cache is tiny; large models (>12B) are capped to prevent 6-12 GB KV-cache
    spikes and swap thrashing on 24 GB unified memory.
    """
    entry = _entry(model) or {}
    p = _param_b(model, entry)
    profile = str(power_profile or "balanced").strip().lower()
    if p is None:
        size_bytes = entry.get("size_bytes") or 0
        if size_bytes and size_bytes <= 3_500_000_000:
            p = 3.0
        elif size_bytes and size_bytes <= 9_000_000_000:
            p = 9.0
        elif size_bytes and size_bytes > 12_000_000_000:
            p = 24.0
        else:
            p = 9.0

    if profile in ("ultra_low_ram", "min_ram"):
        if p <= 4.0:
            return 8192
        return 4096
    if profile == "eco":
        if p <= 4.0:
            return 16384
        return 8192
    if profile in ("speed", "max_speed"):
        if p <= 4.0:
            return 32768
        if p <= 12.0:
            return 16384
        return 12288
    if profile in ("quality", "results", "max_quality"):
        if p <= 4.0:
            return 65536
        if p <= 12.0:
            return 49152
        return 32768
    if low_ram or profile in ("balanced", "all_round"):
        if p <= 4.0:
            return 24576 if low_ram else 32768
        if p <= 12.0:
            return 16384 if low_ram else 32768
        return 16384 if low_ram else 32768
    # performance (2x context)
    if p <= 4.0:
        return 65536
    if p <= 12.0:
        return 49152
    return 32768


def estimate_model(
    model,
    context=DEFAULT_CONTEXT,
    parallel=1,
    flash_attention=False,
    low_ram=False,
    power_profile="balanced",
    kv_quant=None,
):
    entry = _entry(model) or {}
    profile = entry.get("resource_profile") or {}
    size_bytes = entry.get("size_bytes")
    param_b = _param_b(model, entry)
    weight_mb = int(math.ceil(size_bytes / 1_000_000)) if size_bytes else None

    # Verified/profile estimates are expressed at 4096 context, parallel 1.
    base = profile.get("verified_mb_4096_parallel1")
    if base is None:
        base = profile.get("conservative_mb_4096_parallel1")
    if base is None:
        measured = profile.get("measured_rss_mb")
        if measured is None and isinstance(entry.get("measured"), dict):
            measured = entry["measured"].get("peak_rss_mb")
        if measured:
            base = int(math.ceil(float(measured) * 1.048576)) + 512
    if base is None and weight_mb:
        base = weight_mb + int(profile.get("overhead_mb", DEFAULT_OVERHEAD_MB))
    if base is None and param_b:
        base = int(param_b * 700)
    if base is None:
        # Conservative fallback for an unknown model: no silent low estimate.
        base = 12000

    kv = _kv_per_4k_mb(entry, param_b)
    prof_key = str(power_profile or "balanced").strip().lower()
    use_fa = bool(flash_attention or low_ram or prof_key in ("eco", "ultra_low_ram", "min_ram", "speed", "max_speed", "quality", "results", "max_quality", "all_round"))
    if kv_quant is None:
        if prof_key in ("ultra_low_ram", "min_ram", "eco"):
            kv_q = "q4_0"
        elif prof_key in ("quality", "results", "max_quality"):
            kv_q = "fp16"
        elif low_ram or prof_key in ("balanced", "all_round", "speed", "max_speed", "performance"):
            kv_q = "q8_0"
        else:
            kv_q = "fp16"
    else:
        kv_q = str(kv_quant).strip().lower()
    if kv_q not in ("fp16", "q8_0", "q4_0"):
        kv_q = "fp16"

    ctx = max(512, int(context or recommended_context_for_model(model, low_ram=low_ram, power_profile=prof_key)))
    par = max(1, int(parallel or 1))
    if prof_key in ("ultra_low_ram", "min_ram"):
        ctx = min(ctx, recommended_context_for_model(model, low_ram=True, power_profile=prof_key))
        par = 1
    elif low_ram or prof_key == "eco":
        adaptive_cap = recommended_context_for_model(model, low_ram=True, power_profile=prof_key)
        ctx = min(ctx, adaptive_cap if prof_key == "eco" else max(16384, adaptive_cap))
        par = 1

    # KV-cache quantization + Flash Attention enables 2x context in less RAM:
    # q8_0 cuts KV cache ~50% (2x ctx == 1x FP16 KV RAM); q4_0 cuts ~70%.
    kv_scale = 0.30 if kv_q == "q4_0" else (0.50 if kv_q == "q8_0" else 1.0)
    fa_scale = 0.85 if use_fa else 1.0
    effective_kv = max(32, int(math.ceil(kv * kv_scale * fa_scale)))
    extra_kv = int(math.ceil(effective_kv * ((ctx / 4096.0) - 1.0) * par))
    if extra_kv < 0:
        extra_kv = 0
    parallel_kv = int(math.ceil(effective_kv * (par - 1)))
    scratch_discount = 512 if prof_key in ("ultra_low_ram", "min_ram") else (384 if prof_key == "eco" else (288 if low_ram else (128 if use_fa else 0)))
    estimate = max(512, int(base + extra_kv + parallel_kv - scratch_discount))

    # Baseline unoptimized FP16 KV estimate at max(32K, ctx) for honest savings.
    baseline_ctx = max(32768, ctx)
    baseline_extra_kv = int(math.ceil(kv * ((baseline_ctx / 4096.0) - 1.0)))
    baseline_32k_mb = int(base + baseline_extra_kv)

    runtime_mb = profile.get("runtime_estimate_mb")
    if runtime_mb and not low_ram and prof_key != "eco" and int(runtime_mb) > estimate:
        estimate = int(runtime_mb)
        source = "runtime-estimate-profile"
    elif profile.get("verified_mb_4096_parallel1"):
        source = "verified-profile"
    elif weight_mb:
        source = "weights+overhead"
    else:
        source = "conservative-fallback"

    return {
        "model": model,
        "estimate_mb": int(estimate),
        "admission_need_mb": int(estimate) + SAFETY_MARGIN_MB,
        "baseline_32k_mb": baseline_32k_mb,
        "estimated_savings_mb": max(0, baseline_32k_mb - int(estimate)),
        "recommended_context": recommended_context_for_model(model, low_ram=low_ram, power_profile=prof_key),
        "context": ctx,
        "parallel": par,
        "flash_attention": use_fa,
        "kv_quant": kv_q,
        "low_ram": bool(low_ram),
        "power_profile": prof_key,
        "weight_mb": weight_mb,
        "quant_bits": _quant_bits(entry.get("quant")),
        "kv_mb_per_4k": effective_kv,
        "runtime_estimate_mb": int(runtime_mb) if runtime_mb else None,
        "source": source,
        "heavy_threshold_mb": HEAVY_MODEL_MB,
        "safety_margin_mb": SAFETY_MARGIN_MB,
    }


FIXED = {
    "vision": 8500,
    "image": 5000,
    "image_edit": 5000,
    "tts": 3000,
    "stt": 2500,
    "rag_query": 1500,
    "rag_ingest": 1500,
    "music": 9000,
    "wan_video": 9000,
    "fastmetal_video": 10000,
    "ltx_video": 10000,
    "training": 512,
    "audio_op": 500,
    "mode_set": 10,
    "model_unload": 10,
}


def estimate_capability(capability, model="", payload=None):
    payload = payload or {}
    # PrismML PTQ1_0 is a ~1.1-bit ternary quant: bit-per-weight estimation
    # assumes 2 bits and returns ~20 GB for a 6 GB file. Measure it honestly.
    if model and "ptq1" in model.lower():
        return 9000
    if capability in ("model_load", "chat", "benchmark", "codegen", "vision", "rag_answer") and model:
        # chat/benchmark do not apply a payload context at runtime; use the
        # conservative default so a client cannot lower the estimate.
        if capability in ("chat", "benchmark"):
            ctx, par, fa, lr, pp, kv_q = DEFAULT_CONTEXT, 1, False, False, "balanced", None
        else:
            lr = bool(payload.get("low_ram", False))
            pp = str(payload.get("power_profile") or "balanced")
            fa = bool(payload.get("flash_attention", lr or pp == "eco"))
            ctx = payload.get("context") or recommended_context_for_model(model, low_ram=lr, power_profile=pp)
            par = payload.get("parallel") or 1
            raw_kv = str(payload.get("kv_cache_quantization") or "").strip().lower()
            kv_q = raw_kv if raw_kv in ("fp16", "q8_0", "q4_0") else None
        return estimate_model(model, ctx, par, flash_attention=fa, low_ram=lr, power_profile=pp, kv_quant=kv_q)["estimate_mb"]
    return int(FIXED.get(capability, 1000))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--context", type=int, default=0)
    ap.add_argument("--parallel", type=int, default=1)
    ap.add_argument("--flash-attention", action="store_true")
    ap.add_argument("--low-ram", action="store_true")
    ap.add_argument("--power-profile", default="balanced")
    ap.add_argument("--kv-quant", default=None)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    if "ptq1" in a.model.lower():
        print(9000)
        return 0
    r = estimate_model(
        a.model,
        a.context,
        a.parallel,
        flash_attention=a.flash_attention,
        low_ram=a.low_ram,
        power_profile=a.power_profile,
        kv_quant=a.kv_quant,
    )
    if a.json:
        print(json.dumps(r, indent=2))
    else:
        print(r["estimate_mb"])
    return 0 if r["estimate_mb"] > 0 else 1


if __name__ == "__main__":
    sys.exit(main())