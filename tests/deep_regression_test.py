#!/usr/bin/env python3
"""Focused regression tests for Capability 04 fixes and optimizations."""
import json
import math
import os
import sqlite3
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import model_estimation
import rag
import router as studio_router

CHECKS = []


def check(name, cond, detail=""):
    CHECKS.append((name, bool(cond), detail))
    if not cond:
        print(f"FAIL {name}: {detail}")


def test_model_estimation_cache():
    r1 = model_estimation.estimate_model("qwen3.8-9b-distill", 8192, 1)
    r2 = model_estimation.estimate_model("qwen3.8-9b-distill", 8192, 1)
    check("model_estimation consistent", r1 == r2 and r1["estimate_mb"] > 0)
    check("model_estimation cache populated", model_estimation._REGISTRY_CACHE["mtime_ns"] is not None)


def test_rag_binary_and_legacy_unpack():
    vec = [math.sin(i * 0.1) for i in range(768)]
    bin_blob = rag.pack(vec)
    check("rag binary blob compact (<4KB)", len(bin_blob) == 4 + 768 * 4, f"len={len(bin_blob)}")
    unpacked = rag.unpack(bin_blob)
    sim_bin = rag.cosine(vec, unpacked)
    check("rag binary cosine ~1.0", abs(sim_bin - 1.0) < 1e-6, f"sim={sim_bin}")

    legacy_blob = json.dumps(vec, separators=(",", ":")).encode()
    unpacked_legacy = rag.unpack(legacy_blob)
    sim_leg = rag.cosine(vec, unpacked_legacy)
    check("rag legacy JSON unpack compatible", abs(sim_leg - 1.0) < 1e-6, f"sim={sim_leg}")


def test_rag_sensitive_path_protection():
    for bad in (
        os.path.join(ROOT, "config", "api_token"),
        os.path.join(ROOT, "registry", "studio.db"),
        os.path.join(ROOT, "candidate", "config", "api_token"),
    ):
        blocked = False
        try:
            rag.safe_path(bad)
        except SystemExit:
            blocked = True
        check(f"rag denies {os.path.relpath(bad, ROOT)}", blocked)


def test_studio_db_job_next_more_than_3_caps():
    with tempfile.TemporaryDirectory() as td:
        db_path = os.path.join(td, "test.db")
        con = sqlite3.connect(db_path)
        con.execute(
            "CREATE TABLE jobs(id TEXT PRIMARY KEY, created_at TEXT, updated_at TEXT, "
            "capability TEXT, state TEXT, model TEXT, owner TEXT, payload_b64 TEXT, "
            "est_memory_mb INTEGER, client TEXT, next_attempt_at TEXT)"
        )
        con.execute(
            "INSERT INTO jobs VALUES('j4','2026-01-01T00:00:00Z','2026-01-01T00:00:00Z',"
            "'training','QUEUED','m','studio','{}',512,'c',NULL)"
        )
        con.commit()
        con.close()
        env = dict(os.environ, AI_STUDIO_DB=db_path, AI_STUDIO_CAP_FILTER="chat,image,tts,training")
        res = subprocess.run(
            [sys.executable, os.path.join(ROOT, "scripts", "studio_db.py"), "job-next"],
            env=env, capture_output=True, text=True, check=True
        )
        check("studio_db job-next handles >3 caps", res.stdout.strip() == "j4", f"got={res.stdout.strip()!r}")


def test_router_works():
    d = studio_router.route("debug python sql algorithm", admission_mb=12000, mode="balanced")
    check("router coding decision", d["model"] == "qwen3.8-9b-distill", str(d))


def test_static_security_invariants():
    api_src = open(os.path.join(ROOT, "scripts", "studio_api.py"), encoding="utf-8").read()
    gw_src = open(os.path.join(ROOT, "scripts", "gateway.py"), encoding="utf-8").read()
    cf_src = open(os.path.join(ROOT, "scripts", "compute_fabric.py"), encoding="utf-8").read()
    check("studio_api uses model_usage table", "FROM model_usage WHERE model=?" in api_src)
    check("studio_api probes dynamic CALC_PORT/GATEWAY_PORT", "probe(CALC_PORT" in api_src and "probe(GATEWAY_PORT" in api_src)
    check("studio_api export only in POST (single occurrence)", api_src.count('endswith("/export")') == 1)
    check("gateway enforces chat:execute scope", 'self.authed("chat:execute")' in gw_src)
    check("gateway records non-200 upstream error", 'upstream HTTP %d:' in gw_src)
    check("compute_fabric enforces host_ok/origin_ok", "def host_ok" in cf_src and "def origin_ok" in cf_src)


def main():
    test_model_estimation_cache()
    test_rag_binary_and_legacy_unpack()
    test_rag_sensitive_path_protection()
    test_studio_db_job_next_more_than_3_caps()
    test_router_works()
    test_static_security_invariants()
    passed = sum(1 for _, ok, _ in CHECKS if ok)
    print(f"REGRESSION: {passed}/{len(CHECKS)} checks passed")
    return 0 if passed == len(CHECKS) else 1


if __name__ == "__main__":
    sys.exit(main())
