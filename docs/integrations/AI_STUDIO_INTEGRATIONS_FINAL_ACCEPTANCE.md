# AI Studio — Integrations Final Acceptance Report

**Date:** 2026-12-09  
**Verdict:** **PASS WITH EXPLICIT OPTIONAL/EXTERNAL BOUNDARIES**

---

## 1. Acceptance Summary

All 15 AI Studio integrations have been audited at the code, schema, port-contract, security-boundary, and automated-test levels:

- **Core Local Services (`:17802`, `:17809`, `:17810`, `studio.db`):** Live, aligned to `StudioPortConfig.swift` and `scripts/ai-studio-candidate`, and verified by `calc_cases.py` (`41/41`), `compute_scheduler_test.py` (`31/31`), and `deep_regression_test.py` (`16/16`).
- **MCP Integration (Swift + Python):** Complete across `stdio` and `streamable_http` transports, dual-era handshake (`2026-07-28` / `2025-11-25`), `tools/list` + `resources/list` + `prompts/list` discovery, explicit user approval (`IntegrationsView` Approve/Revoke UI + 60s `args_sha256`-bound token gate), command-injection protection, legacy bare-executable resolution, and redacted audit logging.
- **Next-Gen Labs (Eval, Observability, Dataset, Kaggle/Unsloth, MLflow, ComfyUI):** All 30/30 checks in `test_nextgen_integrations.py`, 11/11 checks in `test_kaggle_gpu_pipeline.py`, and 13/13 checks in `test_qa_remediation.py` pass with zero pollution of canonical `registry/studio.db`, `reports/evals/` (12 files), or `reports/mlflow_bundles/` (6 files).

## 2. Explicit Optional / External Boundaries (Not Fabricated as Live)

- **Optional CLIs/SDKs not installed in default environment:** `inspect_ai`, `promptfoo`, `npx`, `mlflow`, `opentelemetry`, `langfuse`, `unsloth`, `kaggle`, `ffmpeg`, `ollama`. AI Studio degrades honestly with explicit badges/fallback warnings (`is_mock`, `is_fallback_bundle`, `OFFLINE (OPTIONAL)`).
- **External / Paid Services:** Live Kaggle GPU submission is intentionally gated behind explicit owner authorization; live Hugging Face Hub inspection and live Langfuse remote OTLP export require owner opt-in and network access.
- **Standby Local Services:** Managed Gateway (`:17817`), ComfyUI (`:8188`), and ACE-Step Music (`:8001`) are optional/on-demand and were not started automatically.
