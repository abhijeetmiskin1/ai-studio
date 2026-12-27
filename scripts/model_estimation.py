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
_DISK_SIZE_CACHE = {"at": 0.0, "by_key": {}, "entries": []}
_DISK_SIZE_TTL_SEC = 15.0
_LMS_META_CACHE = {"at": 0.0, "by_id": {}}
_LMS_META_TTL_SEC = 10.0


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


def _norm_model_key(text):
    return re.sub(r"[^a-z0-9]+", "", str(text or "").lower())


def _lmstudio_model_roots():
    roots = []
    env_dir = os.environ.get("LMSTUDIO_MODELS_DIR")
    if env_dir:
        roots.append(env_dir)
        return [r for r in roots if os.path.isdir(r)]
    home = os.path.expanduser("~")
    # Check LM Studio settings.json for custom downloadsFolder first
    for settings_path in (
        os.path.join(home, ".lmstudio", "settings.json"),
        os.path.join(home, ".cache", "lm-studio", "settings.json"),
    ):
        if os.path.isfile(settings_path):
            try:
                with open(settings_path, "r", encoding="utf-8") as f:
                    cfg = json.load(f)
                dl = cfg.get("downloadsFolder")
                if isinstance(dl, str) and dl.strip() and os.path.isdir(dl.strip()):
                    roots.append(dl.strip())
            except Exception:
                pass
    for cand in (
        os.path.join(home, ".lmstudio", "models"),
        os.path.join(home, ".cache", "lm-studio", "models"),
    ):
        if os.path.isdir(cand) and cand not in roots:
            roots.append(cand)
    return roots


def _discover_disk_size_bytes(model):
    """Return actual on-disk weight bytes from LM Studio model directories (TTL-cached).

    Checks ~/.lmstudio/settings.json downloadsFolder, ~/.lmstudio/models, and
    ~/.cache/lm-studio/models. Handles single-file GGUFs, multi-shard GGUFs,
    MLX safetensors directories, @quant suffixes, and prefix/fuzzy stem matches
    when LM Studio's model ID omits the GGUF quant suffix.
    """
    if not model:
        return None
    import time
    now = time.monotonic()
    by_key = _DISK_SIZE_CACHE["by_key"]
    entries = _DISK_SIZE_CACHE["entries"]
    if (now - _DISK_SIZE_CACHE["at"]) >= _DISK_SIZE_TTL_SEC:
        scanned = {}
        scanned_entries = []
        for lm_root in _lmstudio_model_roots():
            try:
                for root, dirs, files in os.walk(lm_root):
                    depth = root[len(lm_root):].count(os.sep)
                    if depth > 4:
                        dirs[:] = []
                        continue
                    dirs[:] = [d for d in dirs if not d.startswith(".")]
                    rel_dir = os.path.relpath(root, lm_root)
                    ggufs = [f for f in files if f.lower().endswith(".gguf") and not f.startswith(".")]
                    if ggufs:
                        groups = {}
                        for gf in ggufs:
                            stem = os.path.splitext(gf)[0]
                            base_stem = re.sub(r"-\d{5}-of-\d{5}$", "", stem, flags=re.IGNORECASE)
                            try:
                                sz = os.path.getsize(os.path.join(root, gf))
                            except OSError:
                                sz = 0
                            groups[base_stem] = groups.get(base_stem, 0) + sz
                        for base_stem, total_sz in groups.items():
                            if total_sz <= 0:
                                continue
                            rel_id = base_stem if rel_dir in (".", "") else f"{rel_dir}/{base_stem}"
                            norm_rel = _norm_model_key(rel_id)
                            norm_stem = _norm_model_key(base_stem)
                            scanned_entries.append((norm_rel, norm_stem, total_sz))
                            for k in (rel_id.lower(), base_stem.lower(), norm_rel, norm_stem):
                                if k:
                                    scanned[k] = total_sz
                            if rel_dir not in (".", ""):
                                norm_dir = _norm_model_key(rel_dir)
                                scanned_entries.append((norm_dir, norm_dir, total_sz))
                                scanned[rel_dir.lower()] = max(scanned.get(rel_dir.lower(), 0), total_sz)
                                scanned[norm_dir] = max(scanned.get(norm_dir, 0), total_sz)
                    elif "config.json" in files and any(f.endswith(".safetensors") for f in files) and rel_dir not in (".", ""):
                        total_sz = 0
                        for f in files:
                            if f.endswith(".safetensors") or f.endswith(".bin"):
                                try:
                                    total_sz += os.path.getsize(os.path.join(root, f))
                                except OSError:
                                    pass
                        if total_sz > 0:
                            tail = rel_dir.rsplit(os.sep, 1)[-1]
                            norm_rel = _norm_model_key(rel_dir)
                            norm_tail = _norm_model_key(tail)
                            scanned_entries.append((norm_rel, norm_tail, total_sz))
                            for k in (rel_dir.lower(), tail.lower(), norm_rel, norm_tail):
                                if k:
                                    scanned[k] = total_sz
                        dirs[:] = []
            except Exception:
                pass
        _DISK_SIZE_CACHE["at"] = now
        _DISK_SIZE_CACHE["by_key"] = scanned
        _DISK_SIZE_CACHE["entries"] = scanned_entries
        by_key = scanned
        entries = scanned_entries

    raw_low = str(model).strip().lower()
    base_low, _, quant_tag = raw_low.partition("@")
    tail = base_low.rsplit("/", 1)[-1]
    norm_full = _norm_model_key(base_low)
    norm_tail = _norm_model_key(tail)
    norm_quant = _norm_model_key(quant_tag)
    for cand in (raw_low, base_low, tail, _norm_model_key(raw_low), norm_full, norm_tail):
        if cand and cand in by_key:
            return int(by_key[cand])

    # Fuzzy/prefix fallback: e.g. LM Studio ID "muse-glimmer-1.5-30b" matching
    # on-disk file "unsloth/Muse-Glimmer-1.5-30B-GGUF/Muse-Glimmer-1.5-30B-UD-Q3_K_XL.gguf".
    if len(norm_tail) >= 6 and entries:
        matches = []
        for norm_rel, norm_stem, sz in entries:
            if norm_tail in norm_stem or norm_tail in norm_rel or (len(norm_stem) >= 6 and norm_stem in norm_tail):
                q_bonus = 1 if (norm_quant and (norm_quant in norm_stem or norm_quant in norm_rel)) else 0
                matches.append((q_bonus, -abs(len(norm_stem) - len(norm_tail)), sz))
        if matches:
            matches.sort(reverse=True)
            return int(matches[0][2])
    return None


def _lms_live_model_meta(model):
    """Best-effort TTL-cached metadata (quantization) from local LM Studio API."""
    if not model or os.environ.get("AI_STUDIO_NO_LMS_PROBE") == "1":
        return {}
    import http.client
    import time
    now = time.monotonic()
    by_id = _LMS_META_CACHE["by_id"]
    if (now - _LMS_META_CACHE["at"]) >= _LMS_META_TTL_SEC:
        fetched = {}
        conn = None
        try:
            host = os.environ.get("LMS_HOST", "127.0.0.1")
            port = int(os.environ.get("LMS_PORT", "1234"))
            conn = http.client.HTTPConnection(host, port, timeout=0.4)
            conn.request("GET", "/api/v0/models")
            resp = conn.getresponse()
            if resp.status == 200:
                parsed = json.loads(resp.read().decode("utf-8", "replace"))
                for item in (parsed.get("data") or []):
                    if isinstance(item, dict) and item.get("id"):
                        mid = str(item["id"]).strip().lower()
                        fetched[mid] = item
                        fetched[mid.rsplit("/", 1)[-1]] = item
        except Exception:
            pass
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass
        _LMS_META_CACHE["at"] = now
        _LMS_META_CACHE["by_id"] = fetched
        by_id = fetched
    low = str(model).strip().lower()
    return by_id.get(low) or by_id.get(low.rsplit("/", 1)[-1]) or {}


def _entry(model):
    _, by_id = _load_registry()
    return by_id.get(model)


def model_entry(model):
    """Public registry lookup used by the API for display only."""
    return _entry(model) or {}


def _quant_bits(quant, model=""):
    q = f"{quant or ''} {model or ''}".upper()
    if "PTQ1" in q or "1.58" in q or "1BIT" in q:
        return 1.6
    if "TERNARY" in q or "TQ2" in q or "Q2_0" in q:
        return 2.0
    if "IQ2" in q:
        return 2.3
    if "Q2_K" in q or "Q2-K" in q:
        return 2.6
    if "IQ3_XXS" in q or "IQ3-XXS" in q:
        return 3.1
    if "IQ3_XS" in q or "IQ3-XS" in q:
        return 3.3
    if "IQ3" in q or "Q3_K_S" in q or "Q3-K-S" in q:
        return 3.4
    if "Q3_K_M" in q or "Q3-K-M" in q:
        return 3.6
    if "Q3_K_XL" in q or "Q3-K-XL" in q or "Q3_K_L" in q or "Q3-K-L" in q:
        return 3.7
    if "IQ4_XS" in q or "IQ4-XS" in q:
        return 4.25
    if "Q4_0" in q or "Q4-0" in q or "IQ4" in q:
        return 4.4
    if "Q4_K" in q or "Q4-K" in q or "4BIT" in q or "4-BIT" in q or "MXFP4" in q:
        return 4.6
    if "Q5_K" in q or "Q5-K" in q or "Q5_0" in q:
        return 5.6
    if "Q6_K" in q or "Q6-K" in q:
        return 6.6
    if "Q8_0" in q or "Q8-0" in q or "8BIT" in q or "8-BIT" in q:
        return 8.5
    if "FP16" in q or "BF16" in q or "F16" in q:
        return 16.0
    m = re.search(r"(?:Q|IQ)(\d+(?:\.\d+)?)", q)
    if m:
        return float(m.group(1)) + 0.5
    return 4.6


def _param_b(model, entry):
    text = " ".join(str(x) for x in (
        model, (entry or {}).get("source", ""), (entry or {}).get("id", "")))
    m = re.search(r"(\d+(?:\.\d+)?)\s*[bB](?:\b|[-_])", text)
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


def _profile_overhead_mb(prof_key, profile=None):
    if isinstance(profile, dict) and "overhead_mb" in profile:
        base_ov = int(profile["overhead_mb"])
        if prof_key in ("ultra_low_ram", "min_ram"):
            return max(384, min(base_ov, 512))
        if prof_key == "eco":
            return max(448, min(base_ov, 640))
        if prof_key in ("balanced", "all_round"):
            return max(512, min(base_ov, 896))
        return base_ov
    if prof_key in ("ultra_low_ram", "min_ram"):
        return 448
    if prof_key == "eco":
        return 576
    if prof_key in ("balanced", "all_round"):
        return 768
    return DEFAULT_OVERHEAD_MB


def recommended_context_for_model(model, low_ram=False, power_profile="balanced", size_bytes=None):
    """Hardware-aware adaptive context length by model size and power/RAM profile.

    Small models (<=4B) get generous context even in Low-RAM mode because their
    KV cache is tiny; large models (>12B / >=12 GB) are capped to prevent 6-12 GB
    KV-cache spikes and swap thrashing on unified memory.
    """
    entry = _entry(model) or {}
    p = _param_b(model, entry)
    profile = str(power_profile or "balanced").strip().lower()
    sz = size_bytes or entry.get("size_bytes") or _discover_disk_size_bytes(model) or 0
    if p is None:
        if sz and sz <= 3_500_000_000:
            p = 3.0
        elif sz and sz <= 9_000_000_000:
            p = 9.0
        elif sz and sz > 12_000_000_000:
            p = 24.0
        else:
            p = 9.0
    is_very_large = (p >= 20.0) or (sz >= 12_000_000_000)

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
        if is_very_large and low_ram:
            return 12288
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
    size_bytes=None,
    quantization=None,
):
    entry = _entry(model) or {}
    profile = entry.get("resource_profile") or {}
    disk_bytes = None
    eff_size_bytes = size_bytes or entry.get("size_bytes")
    if not eff_size_bytes:
        disk_bytes = _discover_disk_size_bytes(model)
        eff_size_bytes = disk_bytes
    eff_quant = quantization or entry.get("quant")
    if not eff_size_bytes and not eff_quant:
        live_meta = _lms_live_model_meta(model)
        eff_quant = live_meta.get("quantization") or eff_quant
    param_b = _param_b(model, entry)
    q_bits = _quant_bits(eff_quant, model)
    # Use binary MiB (1024^2) so a 14.0 GB decimal file isn't inflated by +4.86%.
    weight_mb = int(math.ceil(eff_size_bytes / (1024 * 1024))) if eff_size_bytes else None

    prof_key = str(power_profile or "balanced").strip().lower()
    overhead_mb = _profile_overhead_mb(prof_key, profile)

    # Verified/profile estimates are expressed at 4096 context, parallel 1.
    used_verified_or_measured = False
    base = profile.get("verified_mb_4096_parallel1")
    if base is not None:
        used_verified_or_measured = True
    if base is None:
        base = profile.get("conservative_mb_4096_parallel1")
        if base is not None:
            used_verified_or_measured = True
    if base is None:
        measured = profile.get("measured_rss_mb")
        if measured is None and isinstance(entry.get("measured"), dict):
            measured = entry["measured"].get("peak_rss_mb")
        if measured:
            base = int(math.ceil(float(measured) * 1.048576)) + 512
            used_verified_or_measured = True
    if base is None and weight_mb:
        base = weight_mb + overhead_mb
    if base is None and param_b:
        # Quantization-aware weight estimate (MiB) + profile overhead instead of
        # flat param_b * 700 (which overstated 30B Q3/IQ3 models at 21+ GB).
        est_weight_mb = int(math.ceil((param_b * q_bits / 8.0) * 1024.0))
        base = est_weight_mb + overhead_mb
    if base is None:
        # Conservative fallback for an unknown model: no silent low estimate.
        base = 12000

    kv = _kv_per_4k_mb(entry, param_b)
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

    rec_ctx = recommended_context_for_model(model, low_ram=low_ram, power_profile=prof_key, size_bytes=eff_size_bytes)
    ctx = max(512, int(context or rec_ctx))
    par = max(1, int(parallel or 1))
    if prof_key in ("ultra_low_ram", "min_ram"):
        ctx = min(ctx, recommended_context_for_model(model, low_ram=True, power_profile=prof_key, size_bytes=eff_size_bytes))
        par = 1
    elif low_ram or prof_key == "eco":
        adaptive_cap = recommended_context_for_model(model, low_ram=True, power_profile=prof_key, size_bytes=eff_size_bytes)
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
    # Only apply scratch_discount to verified/measured baselines (which already include full FP16 overhead);
    # weight_mb + overhead_mb already uses profile-tuned overhead.
    scratch_discount = 0
    if used_verified_or_measured:
        scratch_discount = 512 if prof_key in ("ultra_low_ram", "min_ram") else (384 if prof_key == "eco" else (288 if low_ram else (128 if use_fa else 0)))
    estimate = max(512, int(base + extra_kv + parallel_kv - scratch_discount))

    # Baseline unoptimized FP16 KV estimate at max(32K, ctx) for honest savings.
    baseline_ctx = max(32768, ctx)
    baseline_extra_kv = int(math.ceil(kv * ((baseline_ctx / 4096.0) - 1.0)))
    baseline_base = int(base + (DEFAULT_OVERHEAD_MB - overhead_mb)) if not used_verified_or_measured else int(base)
    baseline_32k_mb = int(baseline_base + baseline_extra_kv)

    runtime_mb = profile.get("runtime_estimate_mb")
    if runtime_mb and not low_ram and prof_key != "eco" and int(runtime_mb) > estimate:
        estimate = int(runtime_mb)
        source = "runtime-estimate-profile"
    elif profile.get("verified_mb_4096_parallel1"):
        source = "verified-profile"
    elif disk_bytes or size_bytes:
        source = "disk-weights+overhead"
    elif weight_mb:
        source = "weights+overhead"
    elif param_b:
        source = "quant-aware-fallback"
    else:
        source = "conservative-fallback"

    return {
        "model": model,
        "estimate_mb": int(estimate),
        "admission_need_mb": int(estimate) + SAFETY_MARGIN_MB,
        "baseline_32k_mb": baseline_32k_mb,
        "estimated_savings_mb": max(0, baseline_32k_mb - int(estimate)),
        "recommended_context": rec_ctx,
        "context": ctx,
        "parallel": par,
        "flash_attention": use_fa,
        "kv_quant": kv_q,
        "low_ram": bool(low_ram),
        "power_profile": prof_key,
        "weight_mb": weight_mb,
        "quant_bits": q_bits,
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