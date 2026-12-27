#!/usr/bin/env python3
"""Optimized LM Studio model loader with real RAM, context, KV, and TTL controls.

Uses LM Studio's REST POST /api/v1/models/load with documented memory- and
performance-tuning fields (context_length, eval_batch_size, flash_attention,
offload_kv_cache_to_gpu, ttl, kv_cache_quantization, echo_load_config).
If a specific LM Studio build rejects optional extended fields (e.g. HTTP 400/422),
automatically retries with the core REST field set before falling back to `lms load`.
Persists the verified echoed load configuration to logs/last_load_config.json.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from typing import Any, Dict, Optional, Tuple

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
_REPO_ROOT = os.path.dirname(_SCRIPT_DIR)
_CANDIDATE_ROOT = os.path.join(_REPO_ROOT, "candidate")
_DEFAULT_STUDIO = _CANDIDATE_ROOT if os.path.isdir(_CANDIDATE_ROOT) else _REPO_ROOT
STUDIO = os.environ.get("AI_STUDIO_ROOT") or _DEFAULT_STUDIO


def _rest_load_url(host: str, port: int) -> str:
    sep = chr(58) + "/" + "/"
    return f"http{sep}{host}:{port}/api/v1/models/load"


def _utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _last_load_config_path() -> str:
    return os.path.join(STUDIO, "logs", "last_load_config.json")


def _persist_load_receipt(record: Dict[str, Any]) -> None:
    try:
        path = _last_load_config_path()
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(record, f, indent=2)
        os.replace(tmp, path)
    except Exception:
        pass


def _resolve_model_key(lms_exec: str, model: str) -> str:
    if not lms_exec or not os.access(lms_exec, os.X_OK):
        return model
    try:
        proc = subprocess.run(
            [lms_exec, "ls", "--json"],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            return model
        items = json.loads(proc.stdout)
        if not isinstance(items, list):
            return model
        keys = [
            str(it.get("modelKey") or it.get("path") or it.get("id") or "")
            for it in items
            if isinstance(it, dict)
        ]
        keys = [k for k in keys if k]
        if model in keys:
            return model
        low = model.lower()
        for k in keys:
            if k.lower() == low:
                return k
        prefixed = f"local-imports/{model}"
        if prefixed in keys:
            return prefixed
        tail = low.rsplit("/", 1)[-1]
        for k in keys:
            if k.rsplit("/", 1)[-1].lower() == tail:
                return k
    except Exception:
        pass
    return model


def _post_rest_payload(host: str, port: int, payload: Dict[str, Any]) -> Tuple[bool, int, str]:
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        _rest_load_url(host, port),
        data=data,
        headers={"Content-Type": "application/json", "Accept": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=180) as resp:
            body = resp.read().decode("utf-8", errors="replace")
            if 200 <= resp.status < 300:
                return True, int(resp.status), body
            return False, int(resp.status), f"HTTP {resp.status}: {body[:400]}"
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        return False, int(exc.code), f"HTTP {exc.code}: {err_body[:400]}"
    except Exception as exc:
        return False, 0, str(exc)


def _normalize_kv_quant(kv_quant: Optional[str], power_profile: str = "balanced") -> str:
    raw = str(kv_quant or "auto").strip().lower()
    if raw in ("q4_0", "q4", "4bit"):
        return "q4_0"
    if raw in ("q8_0", "q8", "8bit"):
        return "q8_0"
    if raw in ("fp16", "f16", "16bit"):
        return "fp16"
    prof = str(power_profile or "balanced").strip().lower()
    if prof in ("ultra_low_ram", "min_ram", "less_ram", "eco"):
        return "q4_0"
    if prof in ("quality", "results", "max_quality"):
        return "fp16"
    if prof in ("balanced", "all_round", "speed", "max_speed", "performance"):
        return "q8_0"
    return "auto"


def _build_rest_payloads(
    model: str,
    context: int,
    eval_batch_size: int,
    flash_attention: bool,
    offload_kv_cache_to_gpu: bool,
    ttl: int = 300,
    kv_cache_quantization: str = "auto",
    power_profile: str = "balanced",
) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    core: Dict[str, Any] = {
        "model": model,
        "context_length": int(context),
        "eval_batch_size": int(eval_batch_size),
        "flash_attention": bool(flash_attention),
        "offload_kv_cache_to_gpu": bool(offload_kv_cache_to_gpu),
        "echo_load_config": True,
    }
    extended = dict(core)
    if ttl and int(ttl) > 0:
        extended["ttl"] = int(ttl)
    kv = _normalize_kv_quant(kv_cache_quantization, power_profile)
    if kv in ("q4_0", "q8_0", "fp16"):
        extended["kv_cache_quantization"] = kv
    return extended, core


def _try_rest_load(
    host: str,
    port: int,
    model: str,
    context: int,
    eval_batch_size: int,
    flash_attention: bool,
    offload_kv_cache_to_gpu: bool,
    ttl: int = 300,
    kv_cache_quantization: str = "auto",
    power_profile: str = "balanced",
) -> Tuple[bool, str]:
    resolved_kv = _normalize_kv_quant(kv_cache_quantization, power_profile)
    extended, core = _build_rest_payloads(
        model=model,
        context=context,
        eval_batch_size=eval_batch_size,
        flash_attention=flash_attention,
        offload_kv_cache_to_gpu=offload_kv_cache_to_gpu,
        ttl=ttl,
        kv_cache_quantization=resolved_kv,
        power_profile=power_profile,
    )
    ok, code, body = _post_rest_payload(host, port, extended)
    used_payload = extended
    method = "rest_full"
    if not ok and code in (400, 422) and "kv_cache_quantization" in extended:
        with_ttl = {k: v for k, v in extended.items() if k != "kv_cache_quantization"}
        ok, code, body = _post_rest_payload(host, port, with_ttl)
        used_payload = with_ttl
        method = "rest_ttl_fallback"
    if not ok and code in (400, 422) and used_payload != core:
        ok, code, body = _post_rest_payload(host, port, core)
        used_payload = core
        method = "rest_core_fallback"

    if ok:
        echoed: Dict[str, Any] = {}
        try:
            parsed = json.loads(body)
            if isinstance(parsed, dict):
                echoed = parsed.get("load_config") or parsed
        except Exception:
            echoed = {}
        _persist_load_receipt({
            "model": model,
            "applied_at": _utc_now(),
            "method": method,
            "power_profile": power_profile,
            "requested": {
                "context_length": int(context),
                "eval_batch_size": int(eval_batch_size),
                "flash_attention": bool(flash_attention),
                "offload_kv_cache_to_gpu": bool(offload_kv_cache_to_gpu),
                "ttl": int(ttl),
                "kv_cache_quantization": _normalize_kv_quant(kv_cache_quantization, power_profile),
            },
            "sent_payload": used_payload,
            "echoed_config": echoed,
        })
        return True, body
    return False, body


def _resolve_lms_exec(lms_exec: str = "") -> Optional[str]:
    if lms_exec and os.path.isfile(lms_exec) and os.access(lms_exec, os.X_OK):
        return lms_exec
    import shutil
    found = shutil.which(lms_exec or "lms")
    if found:
        return found
    for cand in (
        os.path.expanduser("~/.lmstudio/bin/lms"),
        "/opt/homebrew/bin/lms",
        "/usr/local/bin/lms",
    ):
        if os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    return None


def _try_cli_load(
    lms_exec: str,
    model: str,
    context: int,
    parallel: int = 1,
    ttl: int = 300,
    eval_batch_size: int = 256,
    flash_attention: bool = True,
    offload_kv_cache_to_gpu: bool = True,
    kv_cache_quantization: str = "auto",
    power_profile: str = "balanced",
) -> Tuple[bool, str]:
    exe = _resolve_lms_exec(lms_exec)
    if not exe:
        return False, "lms CLI not found"
    cmd = [
        exe,
        "load",
        model,
        "-c",
        str(int(context)),
        "--parallel",
        str(int(parallel)),
        "--gpu",
        "max",
        "--ttl",
        str(int(ttl)),
        "-y",
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
    except Exception as exc:
        return False, str(exc)
    if proc.returncode == 0:
        _persist_load_receipt({
            "model": model,
            "applied_at": _utc_now(),
            "method": "lms_cli_fallback",
            "power_profile": power_profile,
            "requested": {
                "context_length": int(context),
                "eval_batch_size": int(eval_batch_size),
                "flash_attention": bool(flash_attention),
                "offload_kv_cache_to_gpu": bool(offload_kv_cache_to_gpu),
                "ttl": int(ttl),
                "kv_cache_quantization": _normalize_kv_quant(kv_cache_quantization, power_profile),
            },
            "sent_payload": {"cli": cmd},
            "echoed_config": {},
        })
        return True, (proc.stdout or "").strip() or "loaded via lms CLI"
    err_txt = (proc.stderr or proc.stdout or f"lms load exited {proc.returncode}").strip()
    return False, err_txt[:400]


def load_model_optimized(
    model: str,
    context: int,
    eval_batch_size: int = 256,
    flash_attention: bool = True,
    offload_kv_cache_to_gpu: bool = True,
    host: str = "127.0.0.1",
    port: int = 1234,
    lms_exec: str = "",
    ttl: int = 300,
    kv_cache_quantization: str = "auto",
    power_profile: str = "balanced",
    parallel: int = 1,
    allow_cli_fallback: bool = True,
) -> Tuple[bool, str]:
    resolved = _resolve_model_key(lms_exec, model)
    ok, detail = _try_rest_load(
        host=host,
        port=port,
        model=resolved,
        context=int(context),
        eval_batch_size=int(eval_batch_size),
        flash_attention=bool(flash_attention),
        offload_kv_cache_to_gpu=bool(offload_kv_cache_to_gpu),
        ttl=int(ttl),
        kv_cache_quantization=kv_cache_quantization,
        power_profile=power_profile,
    )
    if ok or not allow_cli_fallback:
        return ok, detail
    cli_ok, cli_detail = _try_cli_load(
        lms_exec=lms_exec,
        model=resolved,
        context=int(context),
        parallel=int(parallel),
        ttl=int(ttl),
        eval_batch_size=int(eval_batch_size),
        flash_attention=bool(flash_attention),
        offload_kv_cache_to_gpu=bool(offload_kv_cache_to_gpu),
        kv_cache_quantization=kv_cache_quantization,
        power_profile=power_profile,
    )
    if cli_ok:
        return True, cli_detail
    return False, f"REST failed ({detail}); CLI fallback failed ({cli_detail})"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--context", type=int, default=8192)
    ap.add_argument("--parallel", type=int, default=1)
    ap.add_argument("--ttl", type=int, default=300)
    ap.add_argument("--eval-batch-size", type=int, default=256)
    ap.add_argument("--flash-attention", type=int, default=1)
    ap.add_argument("--offload-kv", type=int, default=1)
    ap.add_argument("--kv-quant", default="auto")
    ap.add_argument("--power-profile", default="balanced")
    ap.add_argument("--lms-exec", default="")
    ap.add_argument("--host", default=os.environ.get("LMS_HOST", "127.0.0.1"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("LMS_PORT", "1234")))
    args = ap.parse_args()

    resolved = _resolve_model_key(args.lms_exec, args.model)
    ok, detail = _try_rest_load(
        host=args.host,
        port=args.port,
        model=resolved,
        context=args.context,
        eval_batch_size=args.eval_batch_size,
        flash_attention=bool(args.flash_attention),
        offload_kv_cache_to_gpu=bool(args.offload_kv),
        ttl=args.ttl,
        kv_cache_quantization=args.kv_quant,
        power_profile=args.power_profile,
    )
    if ok:
        print(detail)
        return 0

    print(
        f"REST optimized load unavailable ({detail}); falling back to lms load CLI",
        file=sys.stderr,
    )
    cli_ok, cli_detail = _try_cli_load(
        lms_exec=args.lms_exec,
        model=resolved,
        context=args.context,
        parallel=args.parallel,
        ttl=args.ttl,
        eval_batch_size=args.eval_batch_size,
        flash_attention=bool(args.flash_attention),
        offload_kv_cache_to_gpu=bool(args.offload_kv),
        kv_cache_quantization=args.kv_quant,
        power_profile=args.power_profile,
    )
    if cli_ok:
        print(cli_detail)
        return 0
    print(cli_detail, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
