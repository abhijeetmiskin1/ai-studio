# Automated Test Results (Post-Fix)

**Executed:** 2026-12-10  
**Environment:** Gemini sandbox (`Python 3.9.6`, macOS bash)  
**Result:** **76/76 automated checks PASSED, 0 FAILED**

## 1. Syntax Verification

- `bash -n scripts/ai-studio scripts/ai-studio-candidate scripts/studio-lib.sh scripts/job-worker` -> **`ALL_BASH_OK`** (exit `0`)
- `python3 -m py_compile scripts/studio_api.py tests/test_production_recovery.py` -> **`ALL_PY_OK`** (exit `0`)

## 2. New Production Recovery Regression Suite (`tests/test_production_recovery.py`)

**Result:** **28 passed, 0 failed** (exit `0`)

- `[1]` Dynamic root resolution & production/candidate port separation: **4/4 PASS**
- `[2]` Launcher lifecycle guards (port conflict refusal, duplicate start idempotency, stale/recycled PID stop safety, calc/gateway env propagation): **5/5 PASS**
- `[3]` `studio-lib.sh` `lock_acquire` / `lock_release` isolated DB propagation: **1/1 PASS**
- `[4]` `studio_api.py` Vantage Gate 3 contracts (in-process HTTP/1.1 wire shim — `/healthz`, `401` auth guard, `/api/status`, `/api/capabilities`, `/api/models`, default chat/vision routing, `status == state` on `/api/jobs/{id}` and `/wait`, `image_b64` + `mime_type` positive & negative validation, `/api/job-output/{id}` `ok: true` + `choices`): **15/15 PASS**
- `[5]` `job-worker` vision `image_b64` routing, path confinement preservation (`rc=22` on `/etc/passwd`), and `{ok: true}` envelope + request-file cleanup: **3/3 PASS**

## 3. Existing Central Platform Suite (`tests/test_central_platform.py`)

**Result:** **35 passed, 0 failed** (exit `0`, in-process HTTP/1.1 wire shim)
- All v1 model routing, pairing, RBAC/scope enforcement, asset upload/streaming (`HTTP 206`), token rotation/revocation, rate limiting (`429`), latency benchmarks (`P95 /healthz=1.14ms`, `P95 /api/v1/models=5.38ms`), and `StudioClient` checks passed.

## 4. Existing QA Remediation Suite (`tests/test_qa_remediation.py`)

**Result:** **13/13 checks passed** (exit `0`)
- Confirmed zero regressions in `BUG-0007` candidate port defaults (`17802/17817/17809/17810`), schema canonicalization (`40 tables, user_version=16`), registries, MCPHub, and zero shared-report pollution.
