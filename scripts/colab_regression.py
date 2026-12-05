#!/usr/bin/env python3
"""Dedicated regression tests for the Colab provider adapter and the
Kaggle version binding. Stdlib only, no network, no credentials, and no
process execution: versions are read from installed package metadata.

These are local/static checks (PASS_LOCAL). Real external acceptance is
recorded separately from actual provider runs.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.expanduser("~/AppData/Ai studio")
COLAB = os.path.join(ROOT, "candidate/environments/colab/bin/colab")
KAGGLE = os.path.join(ROOT, "candidate/environments/kaggle/bin/kaggle")
CONFIG = os.path.expanduser("~/.config/colab-cli")
SWIFT = os.path.join(ROOT, "native/AIStudio/Sources/AIStudio/Core/ColabClient.swift")

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))


def dist_version(pattern):
    hits = glob.glob(pattern)
    if not hits:
        return ""
    m = re.search(r"-(\d+\.\d+(?:\.\d+)?)\.dist-info$", hits[0])
    return m.group(1) if m else ""


def main():
    check("colab cli present", os.path.isfile(COLAB))
    check("kaggle cli present", os.path.isfile(KAGGLE))

    colab_ver = dist_version(os.path.join(
        ROOT, "candidate/environments/colab/lib/python3.12/site-packages/google_colab_cli-*.dist-info"))
    check("colab version 0.8.0", colab_ver == "0.8.0", colab_ver)

    kaggle_ver = dist_version(os.path.join(
        ROOT, "candidate/environments/kaggle/lib/python3.11/site-packages/kaggle-*.dist-info"))
    if not kaggle_ver:
        kaggle_ver = dist_version(os.path.join(
            ROOT, "candidate/environments/kaggle/lib/python*/site-packages/kaggle-*.dist-info"))
    check("kaggle version 2.2.5", kaggle_ver == "2.2.5", kaggle_ver)

    lock = os.path.join(ROOT, "candidate/environments/colab/requirements.lock")
    with open(lock) as f:
        lines = [l for l in f if l.strip()]
    check("colab lock 57 pins", len(lines) == 57, str(len(lines)))

    dir_mode = os.stat(CONFIG).st_mode & 0o777
    check("colab config dir 0700", dir_mode == 0o700, oct(dir_mode))
    for name in ("colab.log", "settings.json"):
        p = os.path.join(CONFIG, name)
        if os.path.exists(p):
            mode = os.stat(p).st_mode & 0o777
            check("colab %s 0600" % name, mode == 0o600, oct(mode))

    log = os.path.join(CONFIG, "colab.log")
    if os.path.exists(log):
        text = open(log, errors="replace").read()
        leaks = re.findall(
            r"(?i)(authorization code|access_token|refresh_token|client_secret|authorization:|cookie)",
            text)
        check("colab log no secret patterns", not leaks, str(len(leaks)))
    else:
        check("colab log no secret patterns", True, "absent")

    src = open(SWIFT).read()
    check("swift allowlist cpu/t4", 'let accelerators = ["cpu", "T4"]' in src)
    premium = [a for a in ("L4", "G4", "H100", "A100", "V5E1", "V6E1") if a in src]
    check("swift rejects premium accelerators", not premium, ",".join(premium))
    check("swift zero-spend guard", "authorizationConsumed" in src)
    check("swift no pay command", '"pay"' not in src)
    check("swift no drivemount", "drivemount" not in src)
    check("swift stdin null device", "FileHandle.nullDevice" in src)
    check("swift marker verification",
          "ColabClientError.unverifiedResult" in src and "__AISTUDIO_COLAB_RESULT__" in src)
    check("swift atomic authorization",
          "replaceItemAt" in src and "authorization.json.tmp" in src)
    check("swift owner-only login script", "0o700" in src)

    hist = json.load(open(os.path.join(ROOT, "candidate/kaggle/history.json")))
    gpu = [j for j in hist if j["job_id"] == "aistudiogpureal2"]
    check("kaggle gpu history complete", bool(gpu) and gpu[0]["last_status"] == "COMPLETE")

    res = json.load(open(os.path.join(
        ROOT, "candidate/kaggle/outputs/aistudiogpureal2/result.json")))
    check("kaggle gpu result cuda", res.get("cuda") is True)
    check("kaggle gpu result challenge",
          res.get("challenge") == "c8291fe277a7a2005ff55d8e5fe5ad60")
    check("kaggle gpu result job", res.get("job_id") == "aistudiogpureal2")
    check("kaggle gpu two t4",
          res.get("device_count") == 2
          and all(d["name"] == "Tesla T4" for d in res["devices"]))
    check("kaggle gpu numerical",
          bool(res["devices"]) and all(d["numerical_verification"] for d in res["devices"]))

    passed = sum(1 for _, ok, _ in results if ok)
    for name, ok, detail in results:
        print(("PASS " if ok else "FAIL ") + name + ((" :: " + detail) if detail else ""))
    print("\n%d/%d checks passed" % (passed, len(results)))
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())