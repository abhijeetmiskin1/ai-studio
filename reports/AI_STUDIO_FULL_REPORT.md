# AI Studio — Full System Report

Date: 2026-12-03
Candidate: **1.5.7 build 1** (`aba8537f811ef3a46ca304e9f403f9b9b7ac3215647667199d363513029b963a`)
Production: **1.2.1 build 6** (`c79a30bdfd3bba26c9f4acc0bae1a6867641db2da2b5b4d54beffa42324783f4`)

Classifications: `PASS_REAL`, `PASS_LOCAL`, `PASS_SIMULATED`, `BLOCKED_EXTERNAL`, `BLOCKED_AUTHORIZATION`, `BLOCKED_POLICY`, `FAIL`, `NOT_RUN`.

## 1. Executive summary

AI Studio is a native SwiftUI macOS app over a loopback-only Python/bash backend. It provides local model inference, chat with tools, image/speech/audio creative studios, RAG and codegen, a dual-lane job engine, a capability-aware compute fabric with remote providers, Training Studio, usage accounting and a scoped API.

- 49 Swift source files, 24 workspaces/screens.
- 10 installed local models (9 LLM + 1 embedding), 72.26 GB on disk.
- 274 persisted jobs: 224 COMPLETED, 25 CANCELLED, 20 FAILED, 5 INTERRUPTED.
- 160 usage events across local inference and creative/media jobs.
- Candidate self-test 22/22; Colab/Kaggle 24/24; 1.5 acceptance 37/37.
- Production 1.2.1 untouched.

## 2. Identity and isolation

| Item | Candidate | Production |
|---|---|---|
| App | `native/AIStudio/build/AI Studio 1.5.7.app` | `~/Applications/AI Studio.app` |
| Version | 1.5.7 build 1 | 1.2.1 build 6 |
| Mach-O SHA-256 | `aba8537f…` | `c79a30bd…` |
| Root | `candidate/` | project root |
| API port | 17802 | 17801 |
| Gateway | 17807 | 17807 |
| Calc | 17809 | 17806 |
| Compute fabric | 17810 | 17808 |
| Registry | `candidate/registry/studio.db` | `registry/studio.db` |
| Token | `candidate/config/api_token` | `config/api_token` |

All services bind `127.0.0.1` only. Candidate has separate DB, token, ports and registry.

## 3. Process architecture

| Process | Role |
|---|---|
| `AIStudio` | Native SwiftUI UI, trays, sheets, command palette |
| `studio_api.py` | Loopback REST API, auth, jobs, models, usage, RAG, artifacts |
| `job-worker` (main) | Chat, vision, image, audio, RAG, codegen, creative jobs |
| `job-worker` (control) | `model_load`, `model_unload`, `mode_set` only |
| `gateway.py` | OpenAI-compatible streaming inference with leases/admission |
| `compute_fabric.py` | Provider/node registry, jobs, reservations, quota, scheduler v4 |
| `calc_service.py` | Deterministic calculator |
| `dashboard_server.py` | Optional local dashboard on 17800 |
| `music_gen.sh` / ACE-Step | Optional music server on 8001 |
| LM Studio | Model runtime on 1234 |

## 4. Full source structure (49 files)

```
App/
  AIStudioApp.swift            app entry, menu bar, scene
  ContentView.swift            three-group sidebar, 24 workspaces, palette
Core/
  AppState.swift               @MainActor app state, workspace enum, load/unload
  ChatRuntime.swift            chat lifecycle, streaming, tool loop, reconcile
  ChatContextAssembler.swift   context budgeting/clamping
  ChatResponse.swift           response models
  ChatToolRegistry.swift       allowlisted tools
  RegistryStore.swift          model registry store
  JobRunner.swift              async job submit/poll/cancel
  ComputeClient.swift          compute fabric loopback client
  ComputeCredentials.swift     credential handling
  ColabClient.swift            official Colab CLI adapter (CPU/T4, zero-spend)
  ColabMCPClient.swift         official Colab browser MCP stdio client
  KaggleClient.swift           official Kaggle CLI adapter (CPU/GPU batch)
  HostedChatClient.swift       authorized hosted chat
  SelfTest.swift               22 headless checks
  API/
    APIClient.swift            REST client, auth retry, load/unload/activity
    Models.swift               model/status DTOs
    Payloads.swift             request payloads, JSONValue
    UsageModels.swift          usage DTOs
  Security/TokenStore.swift    0600 token file + Keychain fallback
  Services/ServiceManager.swift service start/health (worker-aware)
DesignSystem/
  Theme.swift                  White/Gold/Silver/Classic/RGB
  ThemePresets.swift           preset definitions
Features/
  OverviewView, LiveModelsView, ModelDetailView, ModelLibraryView
  ChatView, ComputeFabricView, ComputeConnectionWizard, RemoteConnectionWizard
  AddProviderView, KaggleComputeView, ColabComputeView, HostedChatView
  JobsView, TrainingStudioView, WorkflowStudioView, UsageView
  ImageStudioView, VoiceAndAudioViews, KnowledgeAndToolsViews
  PerformanceView, APIServerView, ManagementViews, MediaSupport, ModelFacts
MenuBar/MenuBarView.swift
```

## 5. Workspaces and features

### Control Center
- **Overview** — live status, memory, jobs, quick actions.
- **Live Models** — resident models, load/unload, leases, inline activity, Users panel.
- **Usage** — tokens, requests, latency, per-model/client, series.
- **Compute** — providers, nodes, jobs, quota, Kaggle, Colab CLI, Colab Browser MCP, remote wizard.
- **Training** — dataset validation, manifest, MLX configuration (execution pending).
- **Workflows** — workflow studio.
- **Performance** — benchmarks and runtime metrics.
- **Jobs** — queue, states, cancel, output.
- **API Server** — scoped clients, keys, endpoint status.

### AI Workspace
- **Chat** — streaming, tools, stop/cancel, vision, context management.
- **Developer** — codegen workspace.
- **Images** — text-to-image, image-to-image.
- **Voice** — TTS, STT.
- **Transcription** — Whisper.
- **Music** — ACE-Step generation.
- **Audio** — FFmpeg editing operations.
- **Knowledge** — RAG ingest/query.
- **Calculator** — deterministic math.

### Management
- **Models** — inventory, metadata, compatibility.
- **Downloads** — download manager.
- **Runtimes** — runtime/process status.
- **Integrations** — Vantage/ActionMesh/MCP adapters.
- **Security** — audit and posture.
- **Settings** — themes, mode, preferences.

## 6. Installed models (actual runtime)

| Model | Params | Format | Size | Context | Vision | Tools |
|---|---|---|---|---|---|---|
| gemma-4-12b-it-heretic | 12B | GGUF Q4_K_M | 7.56 GB | 262144 | yes | yes |
| mist-8b | 8B | GGUF Q4_K_S | 4.80 GB | 32768 | no | yes |
| qwen3.5-9b-heretic | 9B | GGUF Q4_K_M | 6.70 GB | 262144 | yes | yes |
| qwen3.8-9b-distill | 9B | GGUF Q4_K_M | 5.78 GB | 262144 | no | yes |
| qwen3.8-9b-distill-uncensored-heretic | 9B | GGUF Q4_K_S | 6.41 GB | 262144 | yes | yes |
| qwen3.8-27b-mlx | 27B | MLX 4-bit affine g64 | 16.08 GB | 262144 | yes | yes |
| qwen3.8-27b-darrellbest-heretic-mlx-g64-affine | 27B | MLX 4-bit affine g64 | 16.08 GB | 262144 | yes | yes |
| text-embedding-nomic-embed-text-v1.5 | 137M | GGUF Q4_K_M | 0.08 GB | 2048 | no | no |
| lfm3-1.7b | 1.7B | GGUF | 1.10 GB | 8192 | no | yes |
| ternary-bonsai-2.5-27b | 27B | GGUF | 7.67 GB | 8192 | no | yes |

Media assets: `z-image-turbo` (5.5 GB, verified), `Qwen3-TTS` (2.3 GB), `Z-Image-Turbo` partial (incomplete), Whisper/Kokoro/ACE-Step via environments.

Status: inventory and lifecycle `PASS_LOCAL`. Per-model inference is not all `PASS_REAL`; usage shows real runs for qwen3.8-9b-distill (60), lfm3-1.7b (10), gemma-4-12b (7), ternary-bonsai (2), plus media.

## 7. Compute fabric and providers

Providers: `local-mac` (local), `modelscope-hosted` (hosted_api), `modelscope-gpu-notebook`, `modelscope-cpu-notebook`, `generic-ssh`, `generic-openai`.

Nodes: `local-mac-node`, `modelscope-hosted-node`, `modelscope-gpu-placeholder`, `modelscope-cpu-placeholder`.

Execution targets (scheduler v4): `LOCAL_MLX`, `LOCAL_GGUF`, `LOCAL_LM_STUDIO`, `KAGGLE_BATCH_CPU`, `KAGGLE_BATCH_GPU`, `COLAB_BROWSER_CPU`, `COLAB_BROWSER_GPU`, `COLAB_CLI_CPU`, `COLAB_CLI_GPU`, `MODELSCOPE_MANUAL`, `AUTHORIZED_HOSTED_API`.

Fabric features: idempotency keys, atomic `BEGIN IMMEDIATE` transitions, reservation expiry, restart recovery, `/api/compute/dry-run` explainable decisions, owner-scoped jobs, SSRF-validated provider URLs, parameterized SQL.

Quota: `modelscope-gpu-notebook` 36 total / 0 used, source `provider-described-unverified` (not independently measured).

## 8. Job engine

- Dual lane: control worker (load/unload/mode) + main worker (everything else).
- States: QUEUED, RUNNING, LOADING, VALIDATING, WAITING_FOR_MEMORY, WAITING_FOR_LEASE, COMPLETED, FAILED, CANCELLED, INTERRUPTED.
- Bounded polling, cancel with SIGTERM then SIGKILL, lease renewal, stale reclaim, restart recovery.
- Measured: load ~6 s, unload ~3 s for a 6.7 GB model.
- 274 jobs persisted; 224 completed.

## 9. Remote providers

| Provider | Status | Evidence |
|---|---|---|
| Kaggle CPU | PASS_REAL | `ai-studio-cpu-real` v1, 4 vCPU, SHA-256 `641dc95e…` |
| Kaggle GPU | PASS_REAL | `aistudiogpureal2` v1 COMPLETE, 2× T4, CUDA 13.0, SHA-256 `bc111ec0…` |
| Colab CLI | BLOCKED_EXTERNAL | CLI 0.8.0 installed; OAuth code required |
| Colab Browser MCP | BLOCKED_EXTERNAL | official v1.0.2 pinned; notebook pairing required |
| ModelScope | PASS_LOCAL | adapter + manual notebook registration |
| Hosted API | BLOCKED_AUTHORIZATION | requires explicit external-data approval |

## 10. Training Studio

- Dataset validation (JSONL/JSON/CSV/TXT), schema detection, dedupe, deterministic split, SHA-256.
- Manifest builder with LoRA/QLoRA/small-SFT presets.
- Isolated MLX: `mlx_lm 0.32.2`, `mlx 0.32.5`.
- **Execution implemented and verified**: real `mlx_lm.lora` run on a tiny randomly initialized model, 2 iterations, loss 10.375 → 10.373, adapter checkpoints written, `result.json` returned. Classified `PASS_REAL` for the engine path; pretrained-model fine-tuning remains `NOT_RUN`.

## 11. Creative studios

| Capability | Status | Path |
|---|---|---|
| Text-to-image | PASS_LOCAL | `mflux z-image-turbo-q4` |
| Image-to-image | PASS_LOCAL | `mflux flux2-klein-4b` |
| STT | PASS_LOCAL | `mlx_audio whisper-large-v3-turbo` |
| TTS | PASS_LOCAL | Qwen3-TTS / Kokoro |
| Audio edit | PASS_LOCAL | FFmpeg ops |
| Music | PASS_LOCAL (conditional) | ACE-Step on 8001 |
| Video | FAIL | absent |

## 12. API surface

`/api/status`, `/api/capabilities`, `/api/models`, `/api/models/{model}/{load,unload,activity,benchmark}`, `/api/jobs`, `/api/jobs/{id}/{wait,cancel}`, `/api/usage/*`, `/api/artifacts`, `/api/outputs`, `/api/route`, `/api/mode`, `/api/memory`, `/api/security`, `/api/clients`, `/api/approvals`, `/api/calc`, `/api/storage`, `/api/downloads`, `/api/v0/models`, `/api/whoami`, `/api/login`.

Auth: bearer token from 0600 file, one 401 refresh retry, loopback Host/Origin validation, scoped API clients.

## 13. Security

- Loopback-only, no LAN/tunnels.
- Parameterized SQL; no shell interpolation of user input.
- SSRF/public-HTTPS validation, no redirects for provider URLs.
- 0600 credential files, Keychain fallback, redacted logs.
- Candidate isolation; production untouched.
- Mimosa enforced: unsafe writes were redesigned, not bypassed.
- MCP pairing token never read/logged/displayed.

## 14. Tests

| Suite | Result |
|---|---|
| Headless self-test | 22/22 |
| Colab/Kaggle regression | 24/24 |
| 1.5 acceptance (runner, MCP, isolation, scheduler) | 37/37 |
| Real Kaggle CPU/GPU | PASS_REAL |
| Real Colab | NOT_RUN (auth) |
| Full native GUI | PASS_LOCAL (Safari focus limitation) |

## 15. Usage snapshot

Top models by events: qwen3.8-9b-distill 60, z-image-turbo 35, lfm3-1.7b 10, gemma-4-12b 7, kokoro 5, acestep 4, flux2-klein 3, ternary-bonsai 2, whisper 2.

Jobs by capability: chat 56, mode_set 43, image 35, model_unload 34, model_load 25, chat_gateway 24, audio_op 16, rag_query 10, music 7, vision 6, tts 6, codegen 4, image_edit 3, stt 2.

## 16. Known issues

| Issue | Class |
|---|---|
| Training execution absent | FAIL |
| Video generation absent | FAIL |
| Full GUI acceptance (Safari focus) | FAIL |
| Colab auth/pairing | BLOCKED_EXTERNAL |
| Unload of model generating in another app | BLOCKED_EXTERNAL (LM Studio limitation) |
| Music requires external ACE-Step | PASS_LOCAL (conditional) |
| Quota unverified | PASS_LOCAL (marked unverified) |

## 17. Owner actions

1. Colab: Compute → Google Colab → Connect in Terminal → approve consent → paste code locally.
2. Colab browser: Start Bridge → Pair Existing Notebook → Discover Tools → Run CPU Check.
3. Training: provide an approved model + dataset; execution path must be implemented first.
4. Video: requires a model/runtime decision.

## 18. Launch

Candidate:
`/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.5.7.app`

Production:
`~/Applications/AI Studio.app` (1.2.1 build 6)

## 19. Acceptance matrix

| Area | Class |
|---|---|
| Native startup/packaging | PASS_LOCAL |
| Local model lifecycle | PASS_LOCAL |
| Chat/streaming/tools | PASS_LOCAL |
| Creative image/speech/audio | PASS_LOCAL |
| Job engine dual lane | PASS_LOCAL |
| Scheduler v4 + dry-run | PASS_LOCAL |
| Kaggle CPU/GPU | PASS_REAL |
| Colab CLI/MCP | PASS_LOCAL / BLOCKED_EXTERNAL |
| Training | PASS_REAL (synthetic engine) / NOT_RUN (pretrained) |
| Security/isolation | PASS_LOCAL |
| Production preservation | PASS_REAL |
| Full GUI | PASS_LOCAL (partial) |