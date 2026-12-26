#!/usr/bin/env python3
"""Repeatable AI Studio Performance & Efficiency Benchmark Suite (Section 25.12)."""
import hashlib
import json
import os
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "scripts"))
sys.path.insert(0, REPO)

import studio_api
import gateway
from integrations.platform import media_service

def stats(samples):
    s = sorted(samples)
    p95_idx = min(len(s) - 1, max(0, int(len(s) * 0.95) - 1))
    return {
        "runs": len(s),
        "p50_ms": round(statistics.median(s), 4),
        "p95_ms": round(s[p95_idx], 4),
        "min_ms": round(s[0], 4),
        "max_ms": round(s[-1], 4),
    }

def main():
    report = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}

    # 1. Gateway single-flight optimized_loaded_model_ids cached latency (100 runs)
    opt_info = [{"id": "local:lfm3-1.7b-q4_k_m", "loaded": True}, {"id": "local:qwen3.8-9b", "loaded": False}]
    gateway.optimized_loaded_model_ids(force=True, opt_info=opt_info)
    gw_samples = []
    for _ in range(100):
        t0 = time.perf_counter()
        res = gateway.optimized_loaded_model_ids(force=False)
        gw_samples.append((time.perf_counter() - t0) * 1000)
        assert res == ["local:lfm3-1.7b-q4_k_m"]
    report["gateway_opt_loaded_cache"] = stats(gw_samples)

    # 2. Studio API _magnitude_running TTL cache latency (100 runs)
    studio_api._PROBE_CACHE[("magnitude_running", studio_api.MAGNITUDE_PORT)] = (time.monotonic(), True)
    mag_samples = []
    for _ in range(100):
        t0 = time.perf_counter()
        assert studio_api._magnitude_running(force=False) is True
        mag_samples.append((time.perf_counter() - t0) * 1000)
    studio_api._invalidate_magnitude_caches()
    report["studio_api_magnitude_running_cache"] = stats(mag_samples)

    # 3. SQLite candidate/registry/studio.db query benchmark (50 runs)
    dbp = os.path.join(REPO, "candidate/registry/studio.db")
    con = sqlite3.connect(f"file:{dbp}?mode=ro", uri=True)
    db_recent, db_group = [], []
    for _ in range(50):
        t0 = time.perf_counter()
        con.execute("SELECT request_id, endpoint, status_code, exec_ms FROM request_logs ORDER BY started_at DESC LIMIT 50").fetchall()
        db_recent.append((time.perf_counter() - t0) * 1000)
        t0 = time.perf_counter()
        con.execute("SELECT endpoint, COUNT(*) FROM request_logs GROUP BY endpoint").fetchall()
        db_group.append((time.perf_counter() - t0) * 1000)
    db_size_mb = round(os.path.getsize(dbp) / (1024 * 1024), 2)
    con.close()
    report["sqlite_studio_db"] = {
        "size_mb": db_size_mb,
        "recent50": stats(db_recent),
        "group_by_endpoint": stats(db_group),
    }

    # 4. Media file processing benchmark (disposable 10 MB PNG-header fixture in /tmp)
    file_samples = []
    with tempfile.NamedTemporaryFile(prefix="aistudio_bench_", suffix=".png", delete=False) as tf:
        tf.write(b"\x89PNG\r\n\x1a\n" + os.urandom(10 * 1024 * 1024 - 8))
        tmp_path = tf.name
    try:
        for _ in range(5):
            t0 = time.perf_counter()
            from pathlib import Path as _P
            media_service.validate_magic_bytes(".png", b"\x89PNG\r\n\x1a\n" + b"\x00" * 16)
            digest = media_service.sha256_path(_P(tmp_path))
            file_samples.append((time.perf_counter() - t0) * 1000)
            assert len(digest) == 64
        report["media_10mb_validate_and_sha256"] = stats(file_samples)
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass

    # 5. Calculator 41-case deterministic suite (3 repeated runs)
    math_py = os.path.join(REPO, "environments/math/bin/python")
    if os.path.exists(math_py):
        calc_samples = []
        for _ in range(3):
            t0 = time.perf_counter()
            r = subprocess.run([math_py, os.path.join(REPO, "tests/calc_cases.py")], capture_output=True, text=True, timeout=20)
            calc_samples.append((time.perf_counter() - t0) * 1000)
            assert r.returncode == 0
        report["calc_41_cases_suite"] = stats(calc_samples)

    print(json.dumps(report, indent=2))

if __name__ == "__main__":
    main()
