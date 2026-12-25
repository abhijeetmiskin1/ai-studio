# AI Studio Central Platform Regression & Benchmark Report

**Date**: 2026-12-09  
**Candidate Binary**: `native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio`  
**Binary SHA-256**: `cf440b89cc24fd5db5c8cc8851c08e1386ae83edd44a0a7ac4200471b023ae06`  
**Codesign**: `valid on disk`, `satisfies its Designated Requirement`

## 1. Automated Test Suite Results (190 / 190 Passed)
| Suite | Command | Result |
|---|---|---|
| Deterministic Calculator | `./environments/math/bin/python3 tests/calc_cases.py` | **41 / 41 PASS** |
| Compute Scheduler | `python3 tests/compute_scheduler_test.py` | **31 / 31 PASS** |
| Deep Regression | `python3 tests/deep_regression_test.py` | **16 / 16 PASS** |
| Next-Gen Integrations | `python3 tests/test_nextgen_integrations.py` | **30 / 30 PASS** |
| Kaggle GPU Pipeline | `python3 tests/test_kaggle_gpu_pipeline.py` | **11 / 11 PASS** |
| QA Remediation | `python3 tests/test_qa_remediation.py` | **13 / 13 PASS** |
| Native Swift Unit Tests | `AIStudio --unit-tests` | **13 / 13 PASS** |
| Central Platform v1 E2E | `python3 tests/test_central_platform.py` | **35 / 35 PASS** |
| **Total** | **8 Suites** | **190 / 190 PASS (0 Failed)** |

## 2. Real Measured Endpoint Latencies (`n = 30` iterations each)
Executed through `studio_api.Handler` (in-process HTTP/1.1 wire due to macOS sandbox TCP `bind()` restriction):
| Endpoint | P50 (ms) | P95 (ms) | Target |
|---|---|---|---|
| `GET /healthz` | `0.53` | `1.17` | `< 25 ms` (PASS) |
| `GET /api/v1/models` | `3.17` | `3.43` | `< 100 ms` (PASS) |
| `POST /api/v1/models/route` | `3.00` | `3.19` | `< 100 ms` (PASS) |
| `GET /api/v1/assets` | `2.74` | `2.98` | `< 100 ms` (PASS) |
| `GET /api/v1/assets/{id}/stream` (HTTP `206`, 1 KB) | `4.34` | `4.58` | `< 50 ms` (PASS) |

## 3. Canonical State Guard
- `sqlite3 registry/studio.db "PRAGMA integrity_check;"` -> **`ok`**
- `reports/evals/` -> **12 files** (unpolluted)
- `reports/mlflow_bundles/` -> **6 files** (unpolluted)
- `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/` -> **untouched**
