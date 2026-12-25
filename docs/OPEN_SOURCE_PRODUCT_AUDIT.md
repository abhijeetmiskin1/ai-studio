# AI Studio — Open-Source Product Audit (Phase 0 Baseline)

**Audit Date:** 2026-12-25  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Active Branch:** `feat/open-source-transformation` (branched from `2702c3b`)  
**Preserved Baseline:** `main` (`00cf1f2`, tag `v1.7.0-opensource-baseline`) + offline snapshot `backups/v1.7.0-opensource-baseline-20261225/`  
**Current Packaged Version:** `1.7.0` (historical tag `v1.5.35` also preserved)

---

## 1. Existing Architecture

- **Native macOS Client (`native/AIStudio/`)**: Swift 6 / SwiftUI macOS application (`com.abhijeet.aistudio.native`) with 30+ feature views (`ChatView`, `ImageStudioView`, `VideoStudioView`, `VoiceAndAudioViews`, `LiveModelsView`, `ModelLibraryView`, `ModelDetailView`, `ManagementViews`, `KnowledgeAndToolsViews`, `TrainingStudioView`, `ComputeFabricView`, `APIServerView`, `PerformanceView`, `UsageView`, `WorkflowStudioView`, `PluginMarketplaceView`, `NextGenLabsViews`, etc.) and 26+ core modules (`AppState`, `ChatRuntime`, `SectionModelDownloader`, `LocalModelManager`, `MCPRegistry`, `MCPToolBridge`, `StudioPaths`, `KeychainStore`, etc.).
- **Local Backend & Scheduler (`scripts/`)**:
  - `studio_api.py` — HTTP API on `127.0.0.1:17802` exposing 43 endpoints (`/api/status`, `/api/models`, `/api/jobs`, `/api/downloads`, `/api/storage`, `/api/benchmarks`, `/api/calc`, `/api/route`, `/api/usage/*`, `/api/magnitude/*`, `/api/security`, `/api/training`, etc.).
  - `studio_schema.sql` — SQLite schema for jobs, leases, models, usage events, and approvals.
  - `job-worker` — Memory-admitted local job scheduler for chat, vision, codegen, RAG, image, video, voice, transcription, and music jobs.
  - `calc_service.py` / `calc_engine.py` — Deterministic math/symbolic/unit service on `127.0.0.1:17809`.
  - `package_release.sh` — Self-contained `.app` bundle builder (`dist/AI Studio.app`) and distributable ZIP packager (`dist/AI-Studio-macOS.zip`).
- **Integrations (`integrations/`)**:
  - MCP stdio server (`integrations/mcp/candidate/studio_mcp.py`), Shuttrr media bridge, Colab/Kaggle compute clients, training/privacy helpers, Vantage/ActionMesh adapters, and evaluation harnesses.

---

## 2. Working Features (Verified at Baseline)

- **Multi-User Path Resolution**: `StudioPaths.swift` and `studio_api.py` resolve user-writable data directories dynamically (`~/Library/Application Support/AIStudio` or `AI_STUDIO_ROOT`) rather than requiring the developer's home directory.
- **Disk Model Discovery**: `_discover_disk_models()` in `studio_api.py` discovers local GGUF/MLX/LM Studio/Ollama models on disk even before LM Studio API returns them.
- **Chat & Streaming**: `ChatView` + `ChatRuntime` support streaming, queued jobs, tool calls, RAG citations, web search toggle, and Markdown/code rendering.
- **Per-Section Model Downloader (v1–v2)**: `SectionModelDownloader.swift` provides 1-click downloads across 8 categories with basic Mac RAM/disk detection and `AllModelsDownloadHubView`.
- **Self-Contained macOS Packaging**: `scripts/package_release.sh` compiles the Swift release binary, bundles Python scripts, UI, and integrations into `dist/AI Studio.app` and `dist/AI-Studio-macOS.zip`.

---

## 3. Incomplete, Disconnected & Missing Features (Gaps to Close)

1. **Dynamic Model Discovery & Live HF Metadata (Phase 1 & 8)**:
   - Currently `SectionModelDownloader.catalog` is a static Swift dictionary of 42 models; there is **no live Hugging Face Hub API discovery**, no dynamic file/GGUF variant resolution, no live likes/downloads/last-updated sync, and no offline SQLite/JSON metadata cache.
   - Missing 2026 frontier local models (`Muse Glimmer 1.5 30B`, `Gemma 4 E2B/E4B/12B/26B-A4B/31B`, `Qwen3.5/3.6/3.8/4`, `DeepSeek-R1-0528-Qwen3-8B`, `DeepSeek-V4.1-Flash`, `NVIDIA Nemotron 3.5 Lightning 30B-A3B`, `Qwen3-Embedding`, `BGE-M3`, `Nomic Embed v1.5`).
   - Size buckets are currently 6 coarse ranges instead of the full **11 granular size buckets** (`0–2 GB`, `2–5 GB`, `5–7 GB`, `7–10 GB`, `10–14 GB`, `14–20 GB`, `20–24 GB`, `24–32 GB`, `32–48 GB`, `48–64 GB`, `64 GB+`).
2. **Intelligence vs. Model Size Explorer & Model Comparison (Phase 2 & 7)**:
   - No interactive **Intelligence vs. Download Size / Parameter Count / Estimated RAM / Quantization** charts with Pareto frontier or honest benchmark provenance (`Official`, `Independent`, `Community`, `Vendor-reported`, `Local`, `Provisional`, `Not evaluated`).
   - No side-by-side **2–5 Model Comparison** view.
3. **Hardware-Aware Compatibility Engine (Phase 3 & 9)**:
   - Current `LocalMacProfile` only reads `machdep.cpu.brand_string`, total RAM, and free disk — missing CPU core count, GPU/Metal device detection, available memory, runtime availability checks (`MLX`, `llama.cpp`, `Ollama`, `LM Studio`, `Transformers`, `ComfyUI`), context-aware memory math, and the 6 explicit fit states (`Excellent fit`, `Good fit`, `Possible with reduced context`, `Memory constrained`, `Not recommended`, `Unsupported`).
4. **Universal Download Manager with Pause/Resume & Verification (Phase 4)**:
   - Current `SectionModelDownloader` supports Download / Cancel / Retry, but lacks **Pause & Resume**, **real-time download speed & ETA**, **downloaded vs. total bytes**, **file integrity verification (size/SHA256)**, **custom destination folder selection**, **persistent queue across restarts**, and **actual GGUF file variant picker**.
5. **Universal Export Across All Modalities (Phase 6)**:
   - Chat exports Markdown only (missing TXT, JSON, HTML).
   - Image Studio has Save/Reveal, needs explicit format export (PNG / JPEG / WebP) with non-overwrite protection & file verification.
   - Video Studio has Open/Reveal, needs explicit **Export Video…** save action with filename editing & verification.
   - Voice / Music / Transcription need consistent **Export…** actions with format options & verification.
6. **First-Run Onboarding & Beginner/Advanced Mode (Phase 13)**:
   - No guided first-launch onboarding wizard (Hardware check -> Runtime check -> Storage setup -> Download first model -> Quick test) and no Beginner/Advanced UI complexity toggle.
7. **Security, Hygiene & Open-Source Release Readiness (Phase 11, 14, 15)**:
   - Hardcoded `/Users/abhijeetmiskin` paths remain in `config/*.json`, `registry/MODEL_INVENTORY.json`, `native/AIStudio/Packaging/build_app.sh`, and some tests.
   - Missing `.env.example`, `SECURITY.md`, `PRIVACY.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `THIRD_PARTY_NOTICES.md`, `INSTALLATION.md`, `QUICKSTART.md`, `FEATURES.md`, `ARCHITECTURE.md`, `MODEL_DISCOVERY.md`, `MODEL_DOWNLOADS.md`, `SUPPORTED_MODELS.md`, `HARDWARE_COMPATIBILITY.md`, `INFERENCE_ENGINES.md`, `MULTIMODAL_GENERATION.md`, `TROUBLESHOOTING.md`, `CHANGELOG.md`, and `.github/` templates.
   - Note on security scan: 0 real leaked API keys in production code; the 4 regex hits were synthetic red-team test fixtures in `tests/` and `RemediationUnitTests.swift`.

---

## 4. Recommended Implementation Priorities

1. **P1 (Backend + Core)**: Build `scripts/model_discovery.py` (live Hugging Face Hub API discovery, GGUF/MLX variant resolver, curated benchmark dataset with strict provenance, 11 size buckets, SQLite/JSON cache with offline fallback, and hardware/runtime compatibility engine) and wire into `scripts/studio_api.py` (`/api/discovery/*`, `/api/hardware/profile`, `/api/downloads/manager/*`).
2. **P2 (Universal Download Manager)**: Add resumable/pausable downloads, speed/ETA/byte progress, SHA256/size verification, destination picker, and persistent queue state.
3. **P3 (Intelligence vs. Size & Comparison UI)**: Build native SwiftUI `ModelIntelligenceView.swift` using `SwiftUI Charts` (Intelligence vs. Size, Params, RAM, Coding, Reasoning, Quantization, Pareto frontier) + 2–5 Model Comparison + live HF Model Discovery & Details sheet.
4. **P4 (Universal Export)**: Upgrade Chat, Image, Video, Voice, Music, Transcription, and Developer views with a shared `UniversalExporter` utility (format selector, editable filename, non-overwrite guard, post-write verification).
5. **P5 (Onboarding & Modes)**: Add `OnboardingWizardView.swift` + Beginner/Advanced mode toggle + Diagnostics & Safe Reset.
6. **P6–P8 (Security, Docs, Tests, Release)**: Clean hardcoded paths, add full open-source community/governance/docs suite, run automated + live tests, rebuild & sign `dist/AI Studio.app` + `dist/AI-Studio-macOS.zip` + SHA256 checksums, and write the final release audit & implementation report.
