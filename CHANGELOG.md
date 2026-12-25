# Changelog

All notable changes to AI Studio are documented in this file.

## [1.8.0-rc1] — 2026-12-25 (Open-Source Product Transformation)

### Added
- **Model Discovery & Hardware Compatibility Backend (`scripts/model_discovery.py`, `scripts/studio_api.py`)**:
  - Live macOS hardware profiler (chip, CPU cores, unified RAM, free disk, hardware tier) and 7-runtime detector (LM Studio, Ollama, MLX, llama.cpp, ComfyUI, MFlux, Magnitude).
  - 38 research-grounded models spanning Dec 2026 releases (Muse Glimmer 1.5, Gemma 4, Qwen3/3.5/3.6, DeepSeek-R1/V4.1, Nemotron 3.5, Llama, Mistral, Phi, Embeddings, Image, Video, Audio, Music, 3D) with strict benchmark provenance.
  - 11 granular size buckets (`0–2 GB` to `64 GB+`) and 6-state compatibility engine.
  - Live Hugging Face Hub search (`/api/discovery/search`), repo variant file inspector (`/api/discovery/variants`), hardware profile (`/api/hardware/profile`), and catalog (`/api/discovery/catalog`) endpoints with offline JSON cache.
- **Model Intelligence & Benchmarks Workspace (`ModelIntelligenceView.swift`)**:
  - Interactive `SwiftUI Charts` Intelligence vs. Model Size explorer with selectable X/Y axes, Pareto frontier overlay, 11 size bucket pills, family/compatibility filters, and honest provenance inspector.
  - 2–5 model side-by-side comparison tab.
  - Live Hugging Face Hub discovery & variant inspector tab with 1-click download.
- **Universal Model Download Center (`SectionModelDownloader.swift`)**:
  - Upgraded to all 11 granular size buckets.
  - Added Pause, Resume, Cancel, Retry, Verify Integrity, Remove, Open in Finder, custom destination folder picker, and persistent queue (`~/Library/Application Support/AIStudio/download_queue.json`).
- **Universal Verified Export (`UniversalExporter.swift`)**:
  - Wired into `ChatView` (Markdown, Plain Text, JSON, HTML) and `ImageStudioView` (PNG, JPEG, TIFF) with post-write existence and non-zero byte verification.
- **First-Run Onboarding & Experience Modes (`OnboardingWizardView.swift`)**:
  - 4-step Setup Wizard (Welcome, Hardware Profile, Beginner/Advanced Mode & Storage, Starter Model) + toolbar Experience Mode toggle.
- **Open-Source Hygiene & Documentation Suite**:
  - `.env.example`, hardened `.gitignore`, `.github/` issue & PR templates, `SECURITY.md`, `PRIVACY.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `THIRD_PARTY_NOTICES.md`, and complete `docs/` guides.

## [1.7.0] — 2026-12-24 (Baseline Preserved at `v1.7.0-opensource-baseline`)
- Native SwiftUI macOS app with multi-user portable storage, per-section model downloaders, LM Studio / Ollama / ComfyUI / MCP / Model Optimization integrations, and self-diagnostics.
