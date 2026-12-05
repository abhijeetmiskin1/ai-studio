#!/usr/bin/env python3
"""AI Studio 1.5 acceptance groups (local/static, no process execution).

Covers runner v2, Colab browser MCP provenance, isolation fixes and release
identity. Real external acceptance is reported separately.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.expanduser("~/AppData/Ai studio")
S = os.path.join(ROOT, "scripts")
N = os.path.join(ROOT, "native/AIStudio/Sources/AIStudio")
results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def main():
    runner = os.path.join(S, "remote_model_runner_v2.py")
    check("runner v2 present", os.path.isfile(runner))
    src = read(runner)
    for token in ("PREPARED", "AUTHORIZED", "SUBMITTED", "EXECUTED", "VERIFIED",
                  "kv_cache_mb", "sharding_required", "manifest.json"):
        check("runner v2 has %s" % token, token in src)

    mcp = glob.glob(os.path.join(
        ROOT, "candidate/environments/mcp/colab-mcp/lib/python3.15/site-packages/colab_mcp-*.dist-info"))
    check("colab mcp installed", bool(mcp))
    mcp_src = read(os.path.join(
        ROOT, "candidate/environments/mcp/colab-mcp/lib/python3.15/site-packages/colab_mcp/session.py"))
    check("mcp pairing tool", "open_colab_browser_connection" in mcp_src)
    check("mcp dynamic tool list", "send_tool_list_changed" in mcp_src)
    check("mcp 60s pairing window", "UI_CONNECTION_TIMEOUT = 60.0" in mcp_src)

    check("gateway honors AI_STUDIO_ROOT", "AI_STUDIO_ROOT" in read(os.path.join(S, "gateway.py")))
    check("load honors parallel", '"parallel": int(body.get("parallel", 1))' in read(os.path.join(S, "studio_api.py")))
    check("calc port candidate-aware", "AI_STUDIO_CALC_PORT" in read(os.path.join(S, "job-worker")))
    sm = read(os.path.join(N, "Core/Services/ServiceManager.swift"))
    check("health checks worker", 'obj["worker"] as? Bool' in sm)

    mcp_client = read(os.path.join(N, "Core/ColabMCPClient.swift"))
    check("native mcp client", "ColabMCPClient" in mcp_client and "tools/list" in mcp_client)
    check("mcp token not logged", "mcpProxyToken" not in mcp_client)
    view = read(os.path.join(N, "Features/ColabComputeView.swift"))
    check("native browser workflow", "Browser Notebook (MCP)" in view and "Pair Existing Notebook" in view)

    plist = read(os.path.join(ROOT, "native/AIStudio/Packaging/Info.plist"))
    check("candidate 1.5.x", re.search(r"<string>1\.5\.\d+</string>", plist) is not None)

    sched_src = read(os.path.join(S, "compute_scheduler_v4.py"))
    for target in ("LOCAL_MLX", "LOCAL_GGUF", "LOCAL_LM_STUDIO", "KAGGLE_BATCH_CPU",
                   "KAGGLE_BATCH_GPU", "COLAB_BROWSER_CPU", "COLAB_BROWSER_GPU",
                   "COLAB_CLI_CPU", "COLAB_CLI_GPU", "MODELSCOPE_MANUAL",
                   "AUTHORIZED_HOSTED_API"):
        check("scheduler target %s" % target, target in sched_src)
    fabric = read(os.path.join(S, "compute_fabric.py"))
    check("fabric imports scheduler", "compute_scheduler_v4" in fabric)
    check("fabric dry-run route", "/api/compute/dry-run" in fabric)
    check("fabric idempotency", "idempotency_key" in fabric)
    check("fabric atomic result", "BEGIN IMMEDIATE" in fabric)
    check("fabric reservation expiry", "state='expired'" in fabric)

    worker = read(os.path.join(S, "job-worker"))
    check("training execution path", "mlx_lm.lora" in worker and "RESULT_KIND=\"training\"" in worker)
    check("training API route", "/api/training" in read(os.path.join(S, "studio_api.py")))
    check("training fixture generator", os.path.isfile(os.path.join(S, "make_training_fixture.py")))

    passed = sum(1 for _, ok, _ in results if ok)
    for name, ok, detail in results:
        print(("PASS " if ok else "FAIL ") + name + ((" :: " + detail) if detail else ""))
    print("\n%d/%d checks passed" % (passed, len(results)))
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())