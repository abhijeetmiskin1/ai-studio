#!/usr/bin/env python3
"""Deterministic, resource-aware and resident-aware capability router.

Pure function: no I/O, no model calls. The API imports `route()`; the CLI wraps
it. Rules are ordered; the first matching rule wins. Respects explicit user
overrides, operating mode (eco/balanced/power/creative), current admission
headroom, and live installed/resident model inventory, returning a transparent
routing explanation and candidate breakdown.
"""
import os
import sys

RULES = [
    (("security", "vulnerab", "pentest", "exploit", "cve", "malware", "reverse engineer",
      "injection", "owasp", "defence", "defense", "threat model"),
     "mist-8b", "cybersecurity knowledge"),
    (("vision", "image understanding", "describe this image", "ocr", "screenshot"),
     "gemma-4-12b-it-heretic", "vision-capable"),
    (("prove", "formal proof", "deep reason", "architecture design", "trade-off analysis"),
     "qwen3.8-27b-mlx", "deep reasoning"),
    (("code", "python", "swift", "sql", "algorithm", "refactor", "debug", "concurrency",
      "network", "proxy"),
     "qwen3.8-9b-distill", "coding"),
]

DEFAULT = "qwen3.8-9b-distill"
FALLBACK = "qwen3.8-9b-distill"
ECO_LIGHTWEIGHT = ("lfm3-1.7b", "qwen3.8-9b-distill")

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from model_estimation import estimate_model

MARGIN = 512


def _profile_for_mode(mode="balanced"):
    m = (mode or "balanced").strip().lower()
    if m in ("ultra_low_ram", "min_ram", "less_ram"):
        return "ultra_low_ram", True, "q4_0"
    if m == "eco":
        return "eco", True, "q4_0"
    if m in ("power", "performance", "speed"):
        return "performance", False, "q8_0"
    if m == "quality":
        return "quality", False, "fp16"
    if m == "creative":
        return "balanced", False, "q8_0"
    return "balanced", True, "q8_0"


def estimate(model, context=8192, mode="balanced"):
    power_profile, low_ram, kv_quant = _profile_for_mode(mode)
    return estimate_model(
        model,
        context,
        1,
        flash_attention=True,
        low_ram=low_ram,
        power_profile=power_profile,
        kv_quant=kv_quant,
    )["estimate_mb"]


def route(
    task_text,
    admission_mb=0,
    mode="balanced",
    override=None,
    installed_models=None,
    resident_models=None,
    prefer_resident=True,
):
    """Return a transparent, resource-aware routing decision with explanation."""
    low = (task_text or "").lower()
    mode_norm = (mode or "balanced").lower()
    installed_set = set(installed_models) if installed_models is not None else None
    resident_set = set(resident_models) if resident_models is not None else set()

    warning = ""
    if any(k in low for k in ("calculate", "compute", "arithmetic", "multiply", " sum ")) or (
        any(ch.isdigit() for ch in low) and any(op in low for op in ("+", "-", "*", "/"))
    ):
        warning = (
            "measured: all five local models failed 17*23+9 (answered 404/380); "
            "use a deterministic calculator for exact arithmetic"
        )

    if override:
        ov_est = estimate(override, 8192, mode=mode_norm)
        return {
            "model": override,
            "reason": "manual selection",
            "explanation": f"Honoring explicit user override '{override}' (est {ov_est}MB, local-only).",
            "est_mb": ov_est,
            "admission_mb": admission_mb,
            "fallback": False,
            "resident_hit": override in resident_set,
            "privacy_boundary": "local_only",
            "candidates_considered": [{
                "model": override,
                "est_mb": ov_est,
                "fits_admission": (not admission_mb) or (ov_est + MARGIN <= admission_mb),
                "resident": override in resident_set,
                "installed": (installed_set is None) or (override in installed_set),
            }],
            "task": task_text,
            "mode": mode_norm,
            "warning": warning,
        }

    chosen, reason = DEFAULT, "default everyday model"
    matched_specialized = False
    for keywords, model, why in RULES:
        if any(k in low for k in keywords):
            chosen, reason = model, why
            matched_specialized = True
            break

    if any(k in low for k in ("code", "algorithm", "python", "swift", "sql")):
        context_hint = 8192
    elif any(k in low for k in ("document", "summarise", "summarize", "long")):
        context_hint = 8192
    else:
        context_hint = 4096

    candidate_pool = [chosen]
    if FALLBACK not in candidate_pool:
        candidate_pool.append(FALLBACK)
    for em in ECO_LIGHTWEIGHT:
        if em not in candidate_pool:
            candidate_pool.append(em)
    for rm in sorted(resident_set):
        if rm not in candidate_pool:
            candidate_pool.append(rm)

    candidates = []
    for m in candidate_pool:
        m_est = estimate(m, context_hint, mode=mode_norm)
        fits = (not admission_mb) or ((m_est + MARGIN) <= admission_mb) or (m in resident_set)
        candidates.append({
            "model": m,
            "est_mb": m_est,
            "fits_admission": fits,
            "resident": m in resident_set,
            "installed": (installed_set is None) or (m in installed_set),
        })

    est = estimate(chosen, context_hint, mode=mode_norm)
    fallback = False
    resident_hit = chosen in resident_set

    # If the matched model is not installed in the known live inventory, fall back gracefully
    if installed_set is not None and chosen not in installed_set:
        alt = next((c for c in candidates if c["installed"] and c["fits_admission"]), None)
        if alt:
            reason = f"{chosen} not installed locally; using available {alt['model']}"
            chosen, est, fallback = alt["model"], alt["est_mb"], True
            resident_hit = alt["resident"]

    # Resident reuse for non-specialized everyday prompts in eco/balanced mode avoids cold loads
    if (
        not matched_specialized
        and prefer_resident
        and not resident_hit
        and resident_set
        and mode_norm in ("eco", "balanced")
    ):
        res_cand = next((c for c in candidates if c["resident"] and c["installed"]), None)
        if res_cand:
            reason = f"reusing resident model {res_cand['model']} to avoid cold-load latency"
            chosen, est, resident_hit = res_cand["model"], res_cand["est_mb"], True

    # Admission headroom enforcement (resident models need no new model allocation)
    if not resident_hit and admission_mb and (est + MARGIN) > admission_mb:
        fitting = [c for c in candidates if c["model"] != chosen and c["installed"] and c["fits_admission"]]
        if fitting:
            # Prefer FALLBACK if it fits, otherwise pick the largest fitting candidate (best quality within budget)
            fb_fit = next((c for c in fitting if c["model"] == FALLBACK), None)
            best_fit = fb_fit or max(fitting, key=lambda c: c["est_mb"])
            reason = "%s does not fit (needs %dMB, admission %dMB); using %s" % (
                chosen, est, admission_mb, best_fit["model"]
            )
            chosen, est, fallback = best_fit["model"], best_fit["est_mb"], True
            resident_hit = best_fit["resident"]
        elif chosen != FALLBACK:
            reason = "%s does not fit (needs %dMB, admission %dMB); using %s" % (
                chosen, est, admission_mb, FALLBACK
            )
            chosen, est, fallback = FALLBACK, estimate(FALLBACK, context_hint, mode=mode_norm), True
            resident_hit = chosen in resident_set

    explanation = (
        f"Selected '{chosen}' ({reason}; est {est}MB, ctx {context_hint}, "
        f"mode={mode_norm}, resident={'yes' if resident_hit else 'no'}, local-only)."
    )

    return {
        "model": chosen,
        "reason": reason,
        "explanation": explanation,
        "est_mb": est,
        "admission_mb": admission_mb,
        "fallback": fallback,
        "resident_hit": resident_hit,
        "privacy_boundary": "local_only",
        "candidates_considered": candidates,
        "context": context_hint,
        "task": task_text,
        "mode": mode_norm,
        "warning": warning,
    }


if __name__ == "__main__":
    import json
    task = " ".join(sys.argv[1:]) or "hello"
    admission, mode = 0, "balanced"
    studio_root = os.environ.get(
        "AI_STUDIO_ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    )
    try:
        with open(os.path.join(studio_root, "logs", "memory.json"), "r", encoding="utf-8") as f:
            admission = int(json.load(f).get("admission_mb", 0) or 0)
    except Exception:
        pass
    try:
        with open(os.path.join(studio_root, "config", "studio.json"), "r", encoding="utf-8") as f:
            mode = json.load(f).get("mode", "balanced")
    except Exception:
        pass
    print(json.dumps(route(task, admission, mode), indent=2))
