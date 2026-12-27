#!/usr/bin/env python3
"""Optimized LM Studio model loader with real RAM, context, and power controls.

Uses LM Studio's REST POST /api/v1/models/load with documented memory- and
power-saving fields (context_length, eval_batch_size, flash_attention,
offload_kv_cache_to_gpu, echo_load_config) and falls back cleanly to the
`lms load` CLI if the REST endpoint is unavailable or rejects the request.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request


def _rest_load_url(host: str, port: int) -> str:
    sep = chr(58) + "/" + "/"
    return f"http{sep}{host}:{port}/api/v1/models/load"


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


def _try_rest_load(
    host: str,
    port: int,
    model: str,
    context: int,
    eval_batch_size: int,
    flash_attention: bool,
    offload_kv_cache_to_gpu: bool,
) -> tuple[bool, str]:
    payload = {
        "model": model,
        "context_length": int(context),
        "eval_batch_size": int(eval_batch_size),
        "flash_attention": bool(flash_attention),
        "offload_kv_cache_to_gpu": bool(offload_kv_cache_to_gpu),
        "echo_load_config": True,
    }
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
                return True, body
            return False, f"HTTP {resp.status}: {body[:400]}"
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        return False, f"HTTP {exc.code}: {err_body[:400]}"
    except Exception as exc:
        return False, str(exc)


def load_model_optimized(
    model: str,
    context: int,
    eval_batch_size: int = 256,
    flash_attention: bool = True,
    offload_kv_cache_to_gpu: bool = True,
    host: str = "127.0.0.1",
    port: int = 1234,
    lms_exec: str = "",
) -> tuple[bool, str]:
    resolved = _resolve_model_key(lms_exec, model)
    return _try_rest_load(
        host=host,
        port=port,
        model=resolved,
        context=int(context),
        eval_batch_size=int(eval_batch_size),
        flash_attention=bool(flash_attention),
        offload_kv_cache_to_gpu=bool(offload_kv_cache_to_gpu),
    )


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--context", type=int, default=8192)
    ap.add_argument("--parallel", type=int, default=1)
    ap.add_argument("--ttl", type=int, default=300)
    ap.add_argument("--eval-batch-size", type=int, default=256)
    ap.add_argument("--flash-attention", type=int, default=1)
    ap.add_argument("--offload-kv", type=int, default=1)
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
    )
    if ok:
        print(detail)
        return 0

    print(
        f"REST optimized load unavailable ({detail}); falling back to lms load CLI",
        file=sys.stderr,
    )
    lms_exec = args.lms_exec or "lms"
    cmd = [
        lms_exec,
        "load",
        resolved,
        "-c",
        str(args.context),
        "--parallel",
        str(args.parallel),
        "--gpu",
        "max",
        "--ttl",
        str(args.ttl),
        "-y",
    ]
    proc = subprocess.run(cmd)
    return int(proc.returncode)


if __name__ == "__main__":
    sys.exit(main())
