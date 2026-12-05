#!/usr/bin/env python3
"""Deterministic capability router.

Pure function: no I/O, no model calls. The API imports `route()`; the CLI wraps
it. Rules are ordered; the first matching rule wins. The chosen model is
downgraded if its memory estimate does not fit current admission headroom.
"""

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

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from model_estimation import estimate_model

MARGIN = 512


def estimate(model, context=8192):
    return estimate_model(model, context, 1)["estimate_mb"]


def route(task_text, admission_mb=0, mode="balanced", override=None):
    """Return a routing decision with an explicit reason."""
    low = (task_text or "").lower()
    warning = ""
    if any(k in low for k in ("calculate", "compute", "arithmetic", "multiply", " sum ")) or \
       any(ch.isdigit() for ch in low) and any(op in low for op in ("+", "-", "*", "/")):
        warning = ("measured: all five local models failed 17*23+9 (answered 404/380); "
                   "use a deterministic calculator for exact arithmetic")

    if override:
        return {"model": override, "reason": "manual selection",
                "est_mb": estimate(override, 8192), "admission_mb": admission_mb,
                "fallback": False, "task": task_text}

    chosen, reason = DEFAULT, "default everyday model"
    for keywords, model, why in RULES:
        if any(k in low for k in keywords):
            chosen, reason = model, why
            break

    if any(k in low for k in ("code", "algorithm", "python", "swift", "sql")):
        context_hint = 8192
    elif any(k in low for k in ("document", "summarise", "summarize", "long")):
        context_hint = 8192
    else:
        context_hint = 4096

    est = estimate(chosen, context_hint)
    fallback = False
    if chosen != FALLBACK and admission_mb and (est + MARGIN) > admission_mb:
        reason = "%s does not fit (needs %dMB, admission %dMB); using %s" % (
            chosen, est, admission_mb, FALLBACK)
        chosen, est, fallback = FALLBACK, estimate(FALLBACK, context_hint), True

    return {"model": chosen, "reason": reason, "est_mb": est,
            "admission_mb": admission_mb, "fallback": fallback,
            "context": context_hint, "task": task_text, "mode": mode,
            "warning": warning}


if __name__ == "__main__":
    import json
    import sys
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
