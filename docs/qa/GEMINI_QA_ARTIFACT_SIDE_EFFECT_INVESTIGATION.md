# Gemini QA Artifact Side-Effect Investigation (BUG-0002 & BUG-0011)

- **Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`
- **Baseline Commit:** `738b4c2022148ca92fd1e40c22c08185bf328cf9` (`main`)
- **Date:** 2026-12-09
- **Status:** Root-caused, fixed, and verified (zero canonical artifacts deleted)

## 1. Observed Side Effects During Independent QA
During Claude Code Desktop's read-only QA execution of the SAFE automated suite `tests/test_nextgen_integrations.py`, two shared directories inside the repository grew despite the test suite using a `tempfile.TemporaryDirectory` for its SQLite database:

1. **`reports/evals/`** grew from 8 baseline files to **12 files** (all 12 preserved untouched):
   - `eval-0fd08ce766.json` (`promptfoo` / `redteam` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=27`, `started_at=None`)
   - `eval-3476460b46.json` (`inspect_ai` / `structured_json` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=29`, `started_at=None`)
   - `eval-3c0ca2da27.json` (`inspect_ai` / `structured_json` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=29`, `started_at=None`)
   - `eval-413d857535.json` (`inspect_ai` / `structured_json` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=29`, `started_at=None`)
   - `eval-511dad657a.json` (`promptfoo` / `redteam` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=27`, `started_at=None`)
   - `eval-595f960a66.json` (`inspect_ai` / `structured_json` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=29`, `started_at=None`)
   - `eval-77e17879d8.json` (`inspect_ai` / `structured_json` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=29`, `started_at=None`)
   - `eval-7c923e19f2.json` (`inspect_ai` / `structured_json` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=29`, `started_at=None`)
   - `eval-a55feb5de7.json` (`promptfoo` / `redteam` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=27`, `started_at=None`)
   - `eval-c84ad59a21.json` (`promptfoo` / `redteam` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=27`, `started_at=None`)
   - `eval-cfbaebcdea.json` (`promptfoo` / `redteam` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=27`, `started_at=None`)
   - `eval-d06b516a2c.json` (`promptfoo` / `redteam` / `qwen3.8-9b-distill`, `p50=0.0ms`, `tok=27`, `started_at=None`)

2. **`reports/mlflow_bundles/`** also accumulated synthetic portable fallback bundles (6 files preserved untouched) because `ExperimentStore.export_to_mlflow()` hardcoded `STUDIO_ROOT / "reports" / "mlflow_bundles"`.

## 2. Verified Root Cause
- **`integrations/evals/runner.py`**: `EvalRunner.__init__(self, db_path=None)` had no `artifacts_dir` parameter and wrote unconditionally to module-level `EVAL_ARTIFACTS_DIR = STUDIO_ROOT / "reports" / "evals"`. Furthermore, `summary_payload` omitted `started_at`, `completed_at`, `is_mock`, and `execution_engine`.
- **`integrations/training/experiments.py`**: `ExperimentStore.__init__(self, db_path=None)` had no `bundles_dir` parameter and wrote portable fallback bundles unconditionally to `STUDIO_ROOT / "reports" / "mlflow_bundles"` without prominent fallback markers.
- **`tests/test_nextgen_integrations.py`**: Isolated `db_path` in `tempfile.TemporaryDirectory`, but had no way to isolate eval JSON artifacts or MLflow fallback bundles.

## 3. Remediation Applied
1. Added injectable `artifacts_dir: Path | str | None = None` to `EvalRunner.__init__()` (defaulting to `EVAL_ARTIFACTS_DIR` for production runs).
2. Added explicit honesty and provenance fields to every eval artifact JSON: `started_at`, `completed_at`, `is_mock`, and `execution_engine: "studio_native"`.
3. Added injectable `bundles_dir: Path | str | None = None` to `ExperimentStore.__init__()` and marked fallback bundles prominently (`export_kind: "fallback_portable_bundle"`, `is_fallback_bundle: True`, `mlflow_sdk_installed: False`, `warning: "FALLBACK PORTABLE BUNDLE..."`, filename `*.fallback.mlflow.json`).
4. Updated `tests/test_nextgen_integrations.py` and added `tests/test_qa_remediation.py` to pass isolated temp directories and assert zero file additions in `reports/evals/` and `reports/mlflow_bundles/`.

## 4. Verification
- Executed `tests/test_nextgen_integrations.py` (30/30 PASS) and `tests/test_qa_remediation.py` (10/10 PASS).
- Confirmed `reports/evals/` remains at **12 files** (0 added, 0 deleted) and `reports/mlflow_bundles/` remains at **6 files** (0 added, 0 deleted).
- Preserved all existing user/QA artifacts untouched per owner policy.
