# AI Studio — Automated Test Report (shell run)
Repo: /Users/abhijeetmiskin/AppData/Ai studio
Ran: 2026-12-08 23:11:58 IST

=== calc_cases ===
- Command (cwd=/Users/abhijeetmiskin/AppData/Ai studio): ./environments/math/bin/python -I tests/calc_cases.py
- Start: 2026-12-08 23:11:58 IST
- End: 2026-12-08 23:11:59 IST
- Exit code: 0
- Log: automated-tests/logs/calc_cases.log

=== compute_scheduler_test ===
- Command (cwd=/Users/abhijeetmiskin/AppData/Ai studio): python3 -I tests/compute_scheduler_test.py
- Start: 2026-12-08 23:11:59 IST
- End: 2026-12-08 23:11:59 IST
- Exit code: 0
- Log: automated-tests/logs/compute_scheduler_test.log

=== deep_regression_test ===
- Command (cwd=/Users/abhijeetmiskin/AppData/Ai studio): python3 -I tests/deep_regression_test.py
- Start: 2026-12-08 23:11:59 IST
- End: 2026-12-08 23:11:59 IST
- Exit code: 0
- Log: automated-tests/logs/deep_regression_test.log

=== test_nextgen_integrations ===
- Command (cwd=/Users/abhijeetmiskin/AppData/Ai studio): python3 -I tests/test_nextgen_integrations.py
- Start: 2026-12-08 23:11:59 IST
- End: 2026-12-08 23:12:00 IST
- Exit code: 0
- Log: automated-tests/logs/test_nextgen_integrations.log

=== test_kaggle_gpu_pipeline ===
- Command (cwd=/Users/abhijeetmiskin/AppData/Ai studio): python3 -I tests/test_kaggle_gpu_pipeline.py
- Start: 2026-12-08 23:12:00 IST
- End: 2026-12-08 23:12:00 IST
- Exit code: 0
- Log: automated-tests/logs/test_kaggle_gpu_pipeline.log


## Detailed results (QA lead execution, 2026-12-08 23:11-23:12 IST)

All five runs exit code 0 AND internally report full pass counts (exit code alone was NOT treated as pass):

1. calc_cases — `./environments/math/bin/python -I tests/calc_cases.py` (cwd repo root)
   Result JSON: total 41, passed 41, failures []. Log: logs/calc_cases.log
2. compute_scheduler_test — `python3 -I tests/compute_scheduler_test.py`
   Result: "OK: 31 checks across 23 tests". Log: logs/compute_scheduler_test.log
3. deep_regression_test — `python3 -I tests/deep_regression_test.py`
   Result: "REGRESSION: 16/16 checks passed". Log: logs/deep_regression_test.log
4. test_nextgen_integrations — `python3 -I tests/test_nextgen_integrations.py`
   Result: "NEXT-GEN INTEGRATIONS ACCEPTANCE: 30/30 checks passed".
   Sub-checks cover: live DB copy migration (37 tables), gated MCP hub approval flow
   (2a-2i incl. mutated-arg 409, audit redaction, stdio timeout kill), shared registry
   (16 models), eval mock suites, observability zero-egress + remote-block, Kaggle
   telemetry ingest, idempotent MLflow export fallback, Unsloth guards (6a-6f),
   Dataset Lab import + 1-byte tamper block, ComfyUI offline detection (13.3 ms),
   4 templates seeded, remote URL rejected. Log: logs/test_nextgen_integrations.log
   SIDE EFFECT (predicted by QA-D, observed): test wrote NEW mock eval artifacts into
   shared reports/evals/ (dir went from 10 files pre-run to 12 post-run:
   eval-413d857535.json, eval-c84ad59a21.json newest). This is the app's own test
   behavior against a pre-existing untracked dir; recorded as defect evidence (BUG: test
   pollutes shared artifact dir), NOT reverted by QA (read-only mode).
5. test_kaggle_gpu_pipeline — `python3 -I tests/test_kaggle_gpu_pipeline.py`
   Result: "KAGGLE GPU PIPELINE VERIFICATION: 11/11 checks passed".
   Sub-checks: status normalization, P100 retired rejection, GPU auth gate, T4x2 smoke
   script validity, Unsloth smoke script validity, REAL aistudiogpureal2/result.json
   exists + imported into canonical schema (run=run-7a4f05d271), NaN/Inf metric skip
   (ingested=4 skipped=2), Dataset Lab SFT rows, custom rows + SHA-256 embedded in
   valid Unsloth script, tampered file blocked (DATASET_CHECKSUM_MISMATCH).
   Log: logs/test_kaggle_gpu_pipeline.log

Totals across executed suites: 129 checks reported, 129 passed, 0 failed (41+31+16+30+11).

## NOT run (with reasons — QA-D classification adopted)
- tests/security_audit.py — CAUTION: live-server hostile-input audit against
  127.0.0.1:17802; mutates live job table and creates traversal probe files.
  Deferred to owner-approved window or isolated copy of the service.
- tests/bench_suite.py — CAUTION: requires a loaded model in LM Studio; would load
  models / alter resident state. Not run in read-only mode.
- tests/acceptance_api.py — DO NOT RUN: submits real jobs, 2 image generations +
  1024x1024 cancellable generation, unloads models; GPU-heavy and state-mutating.
- tests/acceptance_v3.sh — DO NOT RUN: ai-studio stop/start, canonical-DB lease writes
  via studio_db.py, hf cache prune/verify, backup tarball.
- tests/acceptance_v4.sh — DO NOT RUN: writes canonical DB directly
  (INSERT OR REPLACE / DELETE gw_lock), lms unload --all, 12B vision load, music gen.
- tests/acceptance_artifacts.sh — BROKEN: hardcodes S="${HOME}/AI-Studio" (line 4)
  vs actual ~/AppData/Ai studio; would false-FAIL everywhere. Recorded as defect.
- tests/codegen_lru_tests.py — not standalone-runnable (NameError alone); only
  meaningful inside the codegen sandbox driven by acceptance_v4.sh (not run).
- tests/run_benchmarks.sh — not run (same live-model mutation concerns as bench_suite).

## Swift/native tests
native/AIStudio/Package.swift declares a single executableTarget, NO .testTarget,
NO Tests/ directory: there are zero native unit tests to run. Verified by package
inspection (QA-A). xcodebuild is unavailable on this machine (Command Line Tools only).
