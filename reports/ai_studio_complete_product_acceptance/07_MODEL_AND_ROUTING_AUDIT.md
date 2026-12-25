# Complete Product Acceptance — 07 Model & Routing Audit

Measured 2026-12-11. LM Studio server OFF all audit (`lms status` = OFF; nothing loaded). No model loads performed by QA (owner-gated; 27B models never loaded in QA). Raw: `raw_test_results/models_api_probe.txt`, `phaseE_models_jobs_rag_probe.txt`, `phaseG_backend_probe.txt`.

## Model catalog (via `lms ls` direct — 12 models, 88.71 GB)
| Model | Size | Type | Notes |
|---|---|---|---|
| gemma-4-12b-it-heretic | 7.56 GB | VLM | vision-capable |
| holo2-4b | 3.11 GB | VLM (qwen3_vl) | vision-capable |
| inkling-2-mini-uncensored | 13.34 GB | LLM | |
| lfm3-1.7b | 1.10 GB | LLM | **owner's UI-selected model (screenshot 000); completed a real chat+tool session today** |
| mist-8b | 4.80 GB | LLM | |
| qwen3.5-9b-heretic | 6.70 GB | VLM | vision-capable |
| qwen3.8-27b-darrellbest-heretic-mlx-g64-affine | 16.08 GB | VLM | never-load-in-QA class |
| qwen3.8-27b-mlx | 16.08 GB | VLM | never-load-in-QA class |
| qwen3.8-9b-distill | 5.78 GB | LLM | |
| qwen3.8-9b-distill-uncensored-heretic | 6.41 GB | LLM | |
| ternary-bonsai-2.5-27b | 7.67 GB | LLM | |
| text-embedding-nomic-embed-text-v1.5 | 84 MB | embedding | RAG/embeddings dependency |

## Inference verdicts
- **All 12 models: NOT VERIFIED — BLOCKED — ENVIRONMENT** (server OFF; QA did not start it — owner action). No inference, tool-calling, structured-output, vision, or embedding workload was executed this audit. Catalog presence ≠ capability (assignment rule).
- Owner-session evidence (screenshot 000 + candidate-DB job rows): lfm3-1.7b **did** run real chat today through the app (COMPLETED chat jobs 05:17Z, tool calls inside) — historical proof the path works when the owner starts the server; not a QA execution, recorded as such.
- API model surface: `get_model_status` PASS honest `models:[]` (server OFF correctly reported); CAP-404 cluster breaks `list_unified_models`, `model_detail`, `list_providers`, `route_model` (see 04) — so **model listing/routing through MCP is FAILED today** even though `lms ls` works directly.

## Routing
- `route_model` tool: dispatch proven, API path 404 (skew) → FAILED — PRODUCT DEFECT (CAP-404). No automatic-routing claim verified.
- Chat backend hard-wired to LM Studio `:1234` (`studio_api.py` CAP_NOTES) — no MLX/llama sidecar route for chat.
- Jobs ledger evidence (candidate DB, read-only): 106 jobs — chat 14, image 8, image_edit 1, vision 2, music 4, training 11, wan_video 10, model_load 16, model_unload 28, mode_set 8; states COMPLETED 74 / FAILED 14 / CANCELLED 16 / INTERRUPTED 2. Historical jobs prove these capabilities ran at some point; weights for image/tts/stt/music are NOT present under `candidate/` today (search found none) — current-environment execution of those capabilities is BLOCKED (weights absent) regardless of history. See 15/16.

## Capability presence (weights/runtimes, this audit)
| Capability | Runtime present | Weights present | Verdict |
|---|---|---|---|
| chat (LM :1234) | app+CLI installed, server OFF | 12 models in LM Studio | BLOCKED — ENVIRONMENT (owner starts server) |
| embeddings (nomic via :1234) | same | model present | BLOCKED — ENVIRONMENT |
| image (MFlux z-image) | env dirs exist (candidate/environments/*) | none found | BLOCKED — ENVIRONMENT (weights absent) |
| image_edit (flux2-klein) | env dirs exist | none found | BLOCKED — ENVIRONMENT |
| tts (Qwen3-TTS) | — | none found | BLOCKED — ENVIRONMENT |
| stt (Whisper MLX) | — | none found | BLOCKED — ENVIRONMENT |
| music (ACE-Step) | env dir (36,811 files) | none found (.safetensors/.gguf/.bin) | BLOCKED — ENVIRONMENT |
| rag | `candidate/environments/rag` 83 files; `scripts/rag.py` | needs :1234 embeddings | BLOCKED — ENVIRONMENT (ingest/query not executed; documents=0 chunks=0 in candidate DB) |
| codegen | CAP_NOTES only | n/a (needs model) | NOT VERIFIED |
| vision (Gemma 12B) | model present, server OFF | yes | BLOCKED — ENVIRONMENT |
| audio_op (FFmpeg) | `/opt/homebrew/bin/ffmpeg` present | n/a | NOT TESTED (no live audio op executed) |
| benchmark | — | — | NOT TESTED |
