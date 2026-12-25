# Baseline State Before Implementation

**Captured:** 2026-12-10  
**AI Studio Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Vantage Repository (Read-Only):** `/Users/abhijeetmiskin/AppData/Vantage`

## 1. Git Baseline (AI Studio)

- **Branch:** `main`
- **HEAD:** `df11261` (`Fix 3 UI defects caught in QA screenshot audit (hero blowout, Chat orb overlap, MLX runtime label)`)
- **Pre-existing working tree:** 28 modified tracked files and 28 untracked paths already present before recovery work; all pre-existing user changes were preserved untouched.

## 2. Historical Runtime & Log Evidence

- **Production transaction log (`logs/transaction.log`)**: Last recorded `studio-api` start on `:17801` was `2026-12-05 01:14:10`.
- **Production PID file (`logs/run/api.pid`)**: Contained stale PID `96428` (dated Dec 5).
- **Candidate transaction log (`candidate/logs/transaction.log`)**: Active through `2026-12-09 18:41:10`.
- **Candidate PID file (`candidate/logs/run/api.pid`)**: Contained PID `1166` (matching Vantage Gate 3 rerun evidence in `/Users/abhijeetmiskin/AppData/Vantage/docs/qa/owner-mac-acceptance-20261210-100836/gate3_rerun_20261210.txt`, which observed listeners on `:17802` PID `1166`, `:17809` PID `1102`, `:17810` PID `1239`, and nothing listening on `:17801`).

## 3. Baseline Automated Test Results (Pre-Fix)

- `python3 --version`: `Python 3.9.6` (`/Library/Developer/CommandLineTools/usr/bin/python3`)
- `bash -n scripts/ai-studio scripts/ai-studio-candidate scripts/studio-lib.sh scripts/job-worker`: `ALL_BASH_OK` (exit `0`)
- `python3 tests/test_central_platform.py`: **35 passed, 0 failed** (exit `0`, in-process HTTP/1.1 wire shim)
- `python3 tests/test_qa_remediation.py`: **13/13 checks passed** (exit `0`)

## 4. Production Routing & Model Inventory Baseline

From `config/studio.json` and `registry/MODEL_INVENTORY.json`:
- `routing.simple_local`: `qwen3.8-9b-distill` (GGUF Q4_K_M, 5.78 GB)
- `routing.image_understanding`: `gemma-4-12b-it-heretic` (GGUF Q4_K_M, 7.56 GB, `vision: true`)
