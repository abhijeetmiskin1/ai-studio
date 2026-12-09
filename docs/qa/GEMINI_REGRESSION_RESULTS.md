# Gemini Post-QA Regression Results — AI Studio 1.5.35

- **Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`
- **Baseline HEAD:** `738b4c2022148ca92fd1e40c22c08185bf328cf9` (uncommitted remediation working tree; no commit/merge/push performed without owner approval)
- **Candidate Binary:** `native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio` (`arm64`, ad-hoc signed, `codesign --verify --deep --strict` PASS, SHA-256 `9355dd249f5af2dc3020a26a3ed389f1124de6978a90bcf84aed133c3116355b`)
- **Installed App (`/Users/abhijeetmiskin/Applications/AI Studio.app`):** Untouched

## Serial Automated Suite Execution Summary

| # | Suite | Command | Result | Checks | Canonical State Impact |
|---|---|---|---|---|---|
| 1 | Calculator Conformance | `environments/math/bin/python -I tests/calc_cases.py` | PASS | **41 / 41** | None (pure AST/SymPy) |
| 2 | Compute Scheduler | `python3 tests/compute_scheduler_test.py` | PASS | **31 / 31** (23 tests) | None (isolated temp DB) |
| 3 | Deep Regression | `python3 tests/deep_regression_test.py` | PASS | **16 / 16** | None (isolated) |
| 4 | Next-Gen Integrations | `python3 tests/test_nextgen_integrations.py` | PASS | **30 / 30** | None (isolated temp DB, temp evals, temp MLflow bundles) |
| 5 | Kaggle GPU Pipeline | `python3 tests/test_kaggle_gpu_pipeline.py` | PASS | **11 / 11** | None (isolated temp DB; 0 GPU jobs submitted) |
| 6 | Post-QA Remediation Suite | `python3 tests/test_qa_remediation.py` | PASS | **10 / 10** | None (asserted `reports/evals/`=12, `reports/mlflow_bundles/`=6 unchanged) |
| 7 | Native Swift Unit Tests | `.build/arm64-apple-macosx/release/AIStudio --unit-tests` | PASS | **12 / 12** | None (isolated temp dir; verified `0o700`/`0o600`, approval gate, `mcp__*` validate, chatty/split stdio client, port config, registry precedence, 32 workspaces) |

**Total Executed & Verified:** **151 / 151 checks passed** (0 failed, 0 errors).

## Phase 9 Safe Assessment of CAUTION Suites (`security_audit.py`, `bench_suite.py`)
- **`tests/security_audit.py`**: Inspected in full. Probes live Studio API (`127.0.0.1:17802`) for 401 auth, CSRF 403, Host 421, Origin 403, path traversal 400, symlink escape 404, SQLi/dotdot model 400, oversized body, invalid job params, and 8 concurrent `mode_set` jobs. Because the final two checks submit real jobs to the live Studio API (mutating live job history in `candidate/registry/studio.db`), it was **NOT** executed against live canonical state without an explicit owner maintenance window.
- **`tests/bench_suite.py`**: Inspected in full. Sends 18 held-out prompts to LM Studio (`127.0.0.1:1234/v1/chat/completions`) against an already-loaded model (`qwen3.8-9b-distill`). Per QA baseline, LM Studio currently has 0 loaded models, so execution is deferred until a model is loaded in an owner window.
- **`tests/acceptance_v3.sh` / `tests/acceptance_v4.sh`**: Preserved untouched (pre-existing uncommitted files in baseline) and NOT executed against canonical DB.
