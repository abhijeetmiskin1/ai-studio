# AI Studio — Product Completeness Matrix (All 32 Workspaces)

**Date:** 2026-12-09  
**Verified Sidebar Destinations:** `32` (`Workspace.allCases.count == 32`, proven by `SWIFT-7`)

| # | Workspace Destination | Category | Implementation Status | Automated / Code Verification | External / Runtime Prerequisite |
|---|---|---|---|---|---|
| 1 | Overview | Core | Complete (count fixed to 32) | `SWIFT-7`, `test_qa_remediation.py` | Studio API `:17802` |
| 2 | Live Models | Core | Complete | Live `lsof` + `ModelLibrary` | LM Studio `:1234` / Gateway `:17817` |
| 3 | Usage & Quotas | Core | Complete | `deep_regression_test.py` | Studio API `:17802` |
| 4 | Observability Lab | Next-Gen Labs | Complete (KPI aligned, zero-egress default) | `test_nextgen_integrations.py` (4a–4c), `test_qa_remediation.py` | Opt-in Langfuse OTLP for remote export |
| 5 | Evaluation Lab | Next-Gen Labs | Complete (honesty copy + isolated artifacts) | `test_nextgen_integrations.py` (3a–3c), `test_qa_remediation.py` | Optional `inspect-ai` / `promptfoo` CLI |
| 6 | Compute Fabric | Infrastructure | Complete | `compute_scheduler_test.py` (31/31) | Compute `:17810` |
| 7 | Training Studio | Training | Complete | `test_kaggle_gpu_pipeline.py` (11/11) | Local MLX or Kaggle GPU consent |
| 8 | Experiments / Unsloth / ComfyUI | Next-Gen Labs | Complete (distinct timestamps, marked fallback) | `test_nextgen_integrations.py` (5–6, 8), `test_qa_remediation.py` | Optional `mlflow`, ComfyUI `:8188`, Kaggle |
| 9 | Dataset Lab | Next-Gen Labs | Complete (SHA-256 tamper guard) | `test_nextgen_integrations.py` (7a–7c) | Network for live HF Hub preview |
| 10 | Workflow Studio | Automation | Complete | Static + build verified | Studio API `:17802` |
| 11 | Performance & Telemetry | Monitoring | Complete | `deep_regression_test.py` | Studio API `:17802` |
| 12 | Jobs & Scheduler | Operations | Complete | `compute_scheduler_test.py`, `deep_regression_test.py` | Studio API `:17802` |
| 13 | API Server & Scoped Clients | Infrastructure | Complete (port contract aligned) | `SWIFT-5`, `test_qa_remediation.py` | Managed Gateway `:17817` |
| 14 | Chat | Generation | Complete (orb overlap fixed, MCP tools gated) | `SWIFT-3a/3b`, `df11261` | Loaded LLM on `:1234` or `:17817` |
| 15 | Developer / Codegen | Generation | Complete | Build + `SWIFT-3a/3b` | Loaded LLM |
| 16 | Image Studio | Multimodal | Complete | Build + `deep_regression_test.py` | Local image model / ComfyUI |
| 17 | Video Studio | Multimodal | Complete | Build verified | Local video backend / ComfyUI |
| 18 | 3D Studio | Multimodal | Complete | Build verified | Local 3D backend / ComfyUI |
| 19 | Library (Outputs) | Assets | Complete | `StudioFiles` sandboxed under `outputs/` | None |
| 20 | Voice Studio | Audio | Complete (Language picker widened) | Build verified | Qwen3-TTS / Kokoro |
| 21 | Transcription Studio | Audio | Complete (Language picker widened) | Build verified | Whisper Large V3 Turbo |
| 22 | Music Studio | Audio | Complete (manual engine start) | Build verified | ACE-Step 1.5 `:8001` |
| 23 | Audio Editor | Audio | Complete (9 FFmpeg ops) | Build verified | `ffmpeg` binary in PATH |
| 24 | Knowledge / RAG | Knowledge | Complete | `deep_regression_test.py` | Studio API `:17802` |
| 25 | Calculator | Tools | Complete | `calc_cases.py` (41/41) | Calculator `:17809` (`environments/math`) |
| 26 | Model Library | Management | Complete (MLX labels & widths fixed, registry precedence) | `SWIFT-6`, `df11261`, `test_qa_remediation.py` | `MODEL_REGISTRY.json` + local overlay |
| 27 | Downloads & Storage | Management | Complete | Build verified | Local storage |
| 28 | Runtimes & Services | Management | Complete (port alignment) | `SWIFT-5` | Local services |
| 29 | Integrations (MCP) | Management | Complete (Approve/Revoke UI, `prompts/list`, legacy cmd resolver) | `SWIFT-1..4`, `test_nextgen_integrations.py`, `test_qa_remediation.py` | Configured MCP servers |
| 30 | Security | Governance | Complete | `tests/security_audit.py` audited + `SWIFT-1..3` | None |
| 31 | Settings & Themes | Preferences | Complete | Build verified | None |
| 32 | Help & Shortcuts | Support | Complete | Build verified | None |
