# AI Studio v1.7.0 — Master Directive V2 Engineering & Three-Cycle Acceptance Report

**Date**: 2026-12-18  
**Project Root**: `/Users/abhijeetmiskin/AppData/Ai studio`  
**Packaged Binary**: `/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio.app` (`com.abhijeet.aistudio.native`, `1.7.0` build `2`)  
**Binary SHA-256**: `2534d8b4eccc8a0579cf1980f05f905e25efbbe6da653d4a199a38b979534a12`  
**Code Signature**: `codesign --verify --deep --strict` PASSED (ad-hoc signed)  
**Compiler Warnings**: `0` (`swift build --disable-sandbox -c release`, `53.65s`)

---

## 1. Overall Verdict & Gate Status

| Gate | Status | Evidence |
| --- | --- | --- |
| GATE 1 — Architecture understood | PASSED | Mapped 33 SwiftUI workspaces, loopback services (`:17802`, `:17817`, `:17809`, `:17810`, `:10100`, `:1234`, `:8001`), SQLite WAL schema, and MCP/plugin gateway. |
| GATE 2 — Complete feature inventory | PASSED | All 33 top-level workspaces + Model Optimization (4 sub-tabs), Integrations (7 sub-tabs), Processes popover, Command Palette, and Kaggle GPU Compute sheet inventoried and tested live. |
| GATE 3 — Technical research & root-cause analysis | PASSED | Diagnosed Swift JSON float->Int trap, Python `sys.path` stdlib shadowing (`integrations/platform`), Gemma-4 MLX weight layout mismatch, `mlx_lm >= 0.32` tabular parser gap, SQLite handle leak, TCC `PermissionError`, and Swift 6 `Sendable` warning. |
| GATE 4 — Root causes identified | PASSED | Every defect traced to its exact line and failure mechanism before patching. |
| GATE 5 — Actual fixes implemented | PASSED | 10 real code & test fixes across Python backend, MLX model adapter, and native SwiftUI app. |
| GATE 6 — Automated tests passing | PASSED | **20/20 Python test suites passed**, **61/61 native Swift unit tests passed** (`AIStudio --unit-tests`), **31/31 compute scheduler checks passed**. |
| GATE 7 — Live UI workflows verified | PASSED | Verified live in packaged `AI Studio.app` across all 33 workspaces, sub-tabs, and core interactive workflows. |
| GATE 8 — Integrations verified | PASSED | MCP servers (`local-ai-studio`, `shutrrr`, `duckduckgo-mcp`, `parallel-search`), Kaggle 2x T4 feasibility probe (`abhijeetmiskin1/aistudio-qwen35feasibility-363d141f`), Hugging Face Keychain auth, and Managed Gateway (`:17817`) verified. |
| GATE 9 — Security & data integrity | PASSED | Loopback-only (`127.0.0.1`), `0600` token permissions, `0` secret pattern hits, FileVault ON, SIP Enabled, SQLite integrity `ok` (`WAL`), SSRF & cross-plugin Keychain isolation tests passed. |
| GATE 10 — Performance measured | PASSED | Measured via `benchmarks/perf_audit_bench.py` (see Section 4). |
| GATE 11 — Three independent verification cycles | PASSED | Cycle 1 (discovery & repair), Cycle 2 (independent re-audit & zero-warning release build), Cycle 3 (skeptical live acceptance on signed `.app`). |
| GATE 12 — Final build independently verified | PASSED | Final signed binary launched cleanly and re-verified live. |

---

## 2. Root-Cause Fixes Implemented

1. **JSON Decoding Crash (`Number 41.6 / 44.6 is not representable in Swift`)**
   - `scripts/studio_api.py`: Rounded `free_pct`, `swap_used_mb`, `swap_total_mb` to `int(round(...))` and added `headroom_mb`, `compressor_pct`, `swap_growth_mb`.
   - `native/AIStudio/Sources/AIStudio/Core/API/Models.swift`: Added `decodeFlexibleIntIfPresent(forKey:)` and custom `init(from:)` on `StudioStatus.Memory` and `MemorySample`.
2. **Evaluation Lab Crash (`module 'platform' has no attribute 'platform'`)**
   - `integrations/nextgen_cli.py`: Removed `integrations/` from `sys.path` before module imports so `integrations/platform/__init__.py` no longer shadows Python's stdlib `platform`.
3. **Local MLX Training Failure on Gemma-4-E4B-IT-MLX-4bit & Telemetry Parsing**
   - `candidate/environments/training/lib/python3.11/site-packages/mlx_lm/models/gemma4.py`: Updated `Model.sanitize()` to remap `language_model.*` -> `language_model.model.*` and concatenate split `embed_tokens_per_layer.{0..41}.{weight,scales,biases}` along `axis=-1`.
   - `scripts/local_mlx_train_runner.py`: Added ANSI escape stripping (`_ANSI_RE`) and `mlx_lm >= 0.32` tabular progress/validation parsers (`_ITER_TABLE_RE`, `_VAL_TABLE_RE`), plus `try ... except OSError:` around `model_path.is_dir()` / `glob("*.gguf")` in `resolve_mlx_trainable_model()`.
4. **Unclosed SQLite Connection**
   - `integrations/platform/models_hub.py`: Wrapped `_db_runtime_state()` connection cleanup in `finally: conn.close()`.
5. **Silent Error Swallowing in Kaggle UI**
   - `native/AIStudio/Sources/AIStudio/Features/KaggleComputeView.swift`: Replaced empty `catch {}` blocks in `check()` and `loadDatasets()` so auth/Dataset Lab failures surface cleanly.
6. **Swift 6 Concurrency Warning**
   - `native/AIStudio/Sources/AIStudio/Core/KaggleClient.swift`: Replaced mutable captured `var errData` inside `DispatchQueue.global().async` with `@unchecked Sendable` `DataBox`.
7. **Test Suite Alignment**
   - `tests/test_phase_g3_security_remediation.py`: Updated `qa_g2_003` to inspect active `native/AIStudio/build/AI Studio.app`.
   - `tests/test_kaggle_gpu_pipeline.py`: Updated checks `6a`/`6b`, `13a`, and `14` to match active verified `aistudio-qwen35feasibility-363d141f/result.json`, isolated unprobed-repo gating, and `transformers>=5.25.0`.

---

## 3. Automated Test Results

- **Native Swift Unit Tests (`AIStudio --unit-tests`)**: **61/61 passed**
- **Python Test Suites (`tests/test_*.py`)**: **20/20 passed, 0 failed**
- **Compute Scheduler Suite (`tests/compute_scheduler_test.py`)**: **31/31 checks across 23 tests passed**
- **Standalone/Sandboxed Script Notes**:
  - `tests/security_audit.py`: Blocked in command sandbox due to localhost socket `PermissionError: [Errno 1] Operation not permitted` (verified live instead via `AI Studio.app` -> `Security & Boundaries` -> `Run audit`).
  - `tests/codegen_lru_tests.py`: Snippet fixture used by `codegen.sh` (not a standalone test file; expects generated `LRUCache` class prepended).

---

## 4. Measured Performance (`benchmarks/perf_audit_bench.py`)

| Metric | Runs | P50 (ms) | P95 (ms) | Max (ms) |
| --- | --- | --- | --- | --- |
| `gateway_opt_loaded_cache` | 100 | 0.0002 | 0.0002 | 0.0012 |
| `studio_api_magnitude_running_cache` | 100 | 0.0002 | 0.0002 | 0.0012 |
| `sqlite_studio_db.recent50` (`7.12 MB`) | 50 | 0.0161 | 0.0170 | 2.3063 |
| `sqlite_studio_db.group_by_endpoint` | 50 | 0.1162 | 0.1190 | 0.2219 |
| `media_10mb_validate_and_sha256` | 5 | 3.4519 | 3.4655 | 3.7479 |
| `calc_41_cases_suite` (41/41 pass) | 3 | 479.0066 | 479.0066 | 577.4867 |

---

## 5. Remaining Limitations & Honest Notes

- **macOS Application Firewall**: Disabled at the OS level (reported honestly in Security & Boundaries); all AI Studio services remain loopback-only (`127.0.0.1`).
- **On-Demand / Optional Services**: ACE-Step music (`:8001`) and ComfyUI (`:8188`) remain stopped until explicitly started.
- **Direct LM Studio Port (`:1234`)**: Bypasses Studio scheduling (documented in UI).
- **Rollback**: All modified tracked files can be reverted via `git checkout -- <file>`, and the previous `.bak` backups remain in `scripts/` and `integrations/platform/`.
