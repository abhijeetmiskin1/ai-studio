#!/usr/bin/env python3
"""Capability-aware scheduler v4 for AI Studio Compute Fabric.

Pure, explainable routing over declared execution targets. No I/O, no shell.
A target is only READY when the request fits and the resource is actually
available; authentication, a queued job, or a requested GPU is not capacity.
"""
import re

TARGETS = {
    "LOCAL_MLX": {"kind": "local", "formats": {"safetensors"}, "interactive": True},
    "LOCAL_GGUF": {"kind": "local", "formats": {"gguf"}, "interactive": True},
    "LOCAL_LM_STUDIO": {"kind": "local", "formats": {"gguf", "safetensors"}, "interactive": True},
    "KAGGLE_BATCH_CPU": {"kind": "remote_batch", "formats": {"safetensors"}, "interactive": False},
    "KAGGLE_BATCH_GPU": {"kind": "remote_batch", "formats": {"safetensors"}, "interactive": False},
    "COLAB_BROWSER_CPU": {"kind": "remote_interactive", "formats": {"safetensors"}, "interactive": True},
    "COLAB_BROWSER_GPU": {"kind": "remote_interactive", "formats": {"safetensors"}, "interactive": True},
    "COLAB_CLI_CPU": {"kind": "remote_batch", "formats": {"safetensors"}, "interactive": False},
    "COLAB_CLI_GPU": {"kind": "remote_batch", "formats": {"safetensors"}, "interactive": False},
    "MODELSCOPE_MANUAL": {"kind": "manual", "formats": {"safetensors"}, "interactive": False},
    "AUTHORIZED_HOSTED_API": {"kind": "hosted_api", "formats": {"safetensors"}, "interactive": True},
}

SAFE_ID = re.compile(r"^[A-Za-z0-9._/-]{1,120}$")


def decide(request, facts):
    """Return an explainable decision. Never allocates or submits."""
    reasons = []
    model = str(request.get("model") or "")
    fmt = str(request.get("format") or "safetensors")
    weight_mb = float(request.get("weight_mb") or 0)
    vram_mb = float(request.get("vram_mb") or 0)
    privacy = str(request.get("privacy") or "local")
    policy = str(request.get("policy") or "local_only")
    interactive = bool(request.get("interactive"))
    authorized = bool(request.get("authorized"))
    quota_ok = bool(request.get("quota_ok"))

    if not SAFE_ID.match(model):
        return {"state": "BLOCKED", "target": None, "reasons": ["invalid model reference"]}
    if weight_mb <= 0:
        return {"state": "BLOCKED", "target": None, "reasons": ["missing weight estimate"]}
    if privacy == "local" and policy not in {"local_only", "prefer_local", "auto"}:
        reasons.append("privacy policy forbids remote execution")

    candidates = []
    for name, spec in TARGETS.items():
        if fmt not in spec["formats"]:
            continue
        if interactive and not spec["interactive"]:
            continue
        available = bool(facts.get(name))
        if not available:
            continue
        if spec["kind"].startswith("remote") and privacy != "external-approved":
            continue
        if spec["kind"] == "hosted_api" and not authorized:
            continue
        if name.endswith("GPU") and (not quota_ok or vram_mb <= 0):
            continue
        if vram_mb > 0 and weight_mb > vram_mb and spec["kind"] != "manual":
            continue
        candidates.append(name)

    if not candidates:
        return {"state": "BLOCKED", "target": None,
                "reasons": reasons or ["no available target for this workload"]}

    order = ["LOCAL_MLX", "LOCAL_GGUF", "LOCAL_LM_STUDIO", "COLAB_BROWSER_CPU",
             "COLAB_BROWSER_GPU", "COLAB_CLI_CPU", "COLAB_CLI_GPU",
             "KAGGLE_BATCH_CPU", "KAGGLE_BATCH_GPU", "MODELSCOPE_MANUAL",
             "AUTHORIZED_HOSTED_API"]
    target = next(t for t in order if t in candidates)
    return {
        "state": "READY",
        "target": target,
        "candidates": candidates,
        "reasons": reasons or ["selected first available compatible target"],
        "explain": "fmt=%s weight_mb=%.1f vram_mb=%.1f privacy=%s policy=%s interactive=%s"
                   % (fmt, weight_mb, vram_mb, privacy, policy, interactive),
    }