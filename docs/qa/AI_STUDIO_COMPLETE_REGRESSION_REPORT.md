# AI Studio — Complete Regression Report

**Date:** 2026-12-09  
**Candidate Binary:** `native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio`  
**Binary SHA-256:** `06db22c420252eb0aa06fcaf1c170e6a862d8d1def8502ab53a4bf2cf92bbc3f`  
**Total Automated Checks:** **155 / 155 PASSED (100%)**

---

## 1. Suite-by-Suite Execution Results

| # | Suite | Command / Environment | Checks Passed | Status | Raw Log |
|---|---|---|---|---|---|
| 1 | Calculator Engine | `./environments/math/bin/python3 tests/calc_cases.py` | **41 / 41** | PASS | `logs/01_calc_cases.log` |
| 2 | Compute Scheduler | `python3 tests/compute_scheduler_test.py` | **31 / 31** (23 tests) | PASS | `logs/02_compute_scheduler_test.log` |
| 3 | Deep Regression | `python3 tests/deep_regression_test.py` | **16 / 16** | PASS | `logs/03_deep_regression_test.log` |
| 4 | Next-Gen Integrations | `python3 tests/test_nextgen_integrations.py` | **30 / 30** | PASS | `logs/04_test_nextgen_integrations.log` |
| 5 | Kaggle GPU Pipeline | `python3 tests/test_kaggle_gpu_pipeline.py` | **11 / 11** | PASS | `logs/05_test_kaggle_gpu_pipeline.log` |
| 6 | Post-QA Remediation & MCP Completion | `python3 tests/test_qa_remediation.py` | **13 / 13** | PASS | `logs/06_test_qa_remediation.log` |
| 7 | Native Swift Unit Tests | `AIStudio --unit-tests` | **13 / 13** | PASS | `logs/07_native_swift_unit_tests.log` |
| **Total** | **All 7 Suites** | **Isolated Temp DBs & Dirs** | **155 / 155** | **PASS** | `docs/release/AI_STUDIO_COMPLETE_ENGINEERING_ACCEPTANCE_20261209/logs/` |

---

## 2. Canonical State & Zero-Pollution Verification

Captured immediately after running all 7 suites (`logs/08_canonical_integrity_check.log`):
- `registry/studio.db`: `PRAGMA integrity_check == ok`, 36 tables, untouched (`user_version == 0` in untouched live DB; canonical SQL & `ensure_schema()` migrate isolated copies cleanly to `user_version == 15`).
- `reports/evals/`: **12** files (unchanged; 0 test artifacts leaked).
- `reports/mlflow_bundles/`: **6** files (unchanged; 0 test artifacts leaked).
- `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/`: **100% untouched read-only**.

---

## 3. All 18 Original QA Bugs (`BUG-0001`..`BUG-0018`) + Post-Audit Fixes

All 18 original bugs from Claude's independent QA package are resolved and regression-tested (`d4eb343`, `3afc817`, `df11261`, and current working tree), plus 6 additional visual & MCP completion improvements (`WorkspaceHeroHeader`, `FloatingAssistant`, `ModelLibraryView`, `VoiceAndAudioViews`, `ObservabilityLabView`, `MCPHub prompts/list`, `MCPStdioClient.resolveExecutablePath`).
