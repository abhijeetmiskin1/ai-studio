<p align="center">
  <img src="docs/assets/hero-banner.png" alt="AI Studio for macOS — Native Apple Silicon Multimodal AI Workstation" width="100%">
</p>

# AI Studio (macOS)

**Local-first, hardware-aware multimodal AI workstation for Apple Silicon.**

AI Studio pairs a native **SwiftUI** desktop app with a loopback-only Python orchestration backend so you can discover, compare, download, optimize, and run open-weight **LLMs, Vision, Image, Video, Voice, Music, 3D, and Hybrid RAG** privately on your Mac—with real unified-RAM budgeting and zero cloud lock-in.

---

## RAM Optimization & Less-Memory Profiles

AI Studio's built-in **Native Optimization Engine** replaces guesswork with disk-aware memory budgeting (`scripts/model_estimation.py`), automatic KV-cache quantization (`Q4_0` / `Q8_0` / `FP16`), Flash Attention, profile-tuned eval batch sizes, and idle TTL auto-unloading—so even a **14 GB 30B Q3 model (Muse Glimmer)** fits below **15 GiB** in Less-RAM mode without swap thrashing.

<p align="center">
  <img src="docs/assets/ram-optimization-profiles.png" alt="AI Studio Disk-Aware RAM Optimization Profiles and Savings Chart" width="100%">
</p>

| Model | Less RAM (`Q4_0` KV) | All-Round 2× (`Q8_0` KV) | Speed (`Q8_0` KV) | Unopt 32K `FP16` Baseline | Saved (Less RAM) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **Qwen3 4B (Q4)** | **2.74 GiB** (8K) | 3.40 GiB (24K) | 3.98 GiB (32K) | 4.73 GiB | **2.00 GiB (−42%)** |
| **Qwen3 8B (Q4)** | **4.94 GiB** (4K) | 5.57 GiB (16K) | 5.99 GiB (16K) | 7.42 GiB | **2.48 GiB (−33%)** |
| **Gemma 4 12B (Q4)** | **7.19 GiB** (4K) | 7.98 GiB (16K) | 8.40 GiB (16K) | 10.55 GiB | **3.36 GiB (−32%)** |
| **Muse Glimmer 30B (14 GB)** | **13.48 GiB** (4K) | 14.21 GiB (12K) | 14.64 GiB (12K) | 17.71 GiB | **4.23 GiB (−24%)** |

> *Estimates computed by `scripts/model_estimation.py` using binary MiB, on-disk model sizes, profile overhead, and KV scaling. Verified by automated regression tests (`tests/test_optimization_profiles.py`).*

---

## Verified Local Benchmarks (Apple M5 Pro · 24 GB)

All numbers below are real measured results recorded in `benchmarks/summary.json` on **MacBook Pro M5 Pro, 24 GB unified memory, macOS 26.3** (Nov 28, 2026).

<p align="center">
  <img src="docs/assets/measured-benchmarks-m5pro.png" alt="Verified Local Benchmarks on Apple M5 Pro 24 GB" width="100%">
</p>

- **LLM Decode (LM Studio / llama.cpp Metal, ctx 8192, parallel 1)**: `qwen3.8-9b-distill` (**46.96 tok/s**, 178 ms TTFT, 1.03s load), `qwen3.5-9b-heretic` (**46.15 tok/s**, 183 ms TTFT), `qwen3.8-9b-distill-uncensored-heretic` (**47.89 tok/s**, 268 ms TTFT).
- **Image Generation (MFlux 0.24.0 Z-Image Turbo Q4, 8 steps, low-ram)**: `512×512` in **4s** (4.52 GB peak MLX), `768×768` in **13s** (4.45 GB), `1024×1024` in **21s** (4.41 GB).
- **Speech Loop (MLX-Audio)**: **Qwen3-TTS 1.7B 4bit** generated 4.4s audio in **5s** (`RTF 1.14`); **Whisper large-v3-turbo** transcribed it in **4s** with exact match.

---

## Architecture & Why AI Studio Is Better

<p align="center">
  <img src="docs/assets/architecture-and-comparison.png" alt="AI Studio Loopback Architecture and Feature Comparison Matrix" width="100%">
</p>

| Why AI Studio Stands Out | AI Studio | LM Studio | Ollama | Cloud APIs |
| :--- | :---: | :---: | :---: | :---: |
| **100% Local / Loopback-Only Privacy** | YES | YES | YES | NO |
| **Disk-Aware RAM Estimation (GGUF/MLX + Fuzzy ID)** | YES | PARTIAL | NO | N/A |
| **1-Click KV Quant / Flash Attn / TTL Profiles** | YES | MANUAL | MANUAL | N/A |
| **Lease-Aware Safe Model Eviction** | YES | NO | PARTIAL | N/A |
| **OpenAI + Anthropic Dual-Protocol Gateway (`:17817`)** | YES | PARTIAL | PARTIAL | 1 VENDOR |
| **Auto-Compacting Context Fit (Coding Harnesses)** | YES | NO | NO | NO |
| **Built-In Image, Video, Voice, Music & 3D Studios** | YES | NO | NO | PAID |
| **Local Hybrid RAG (BM25 + Dense Vectors + SQLite)** | YES | NO | NO | ADD-ON |
| **Zero Per-Token / Subscription Cost** | YES | YES | YES | NO |
| **Native SwiftUI App + 11-Bucket Download Center** | YES | Electron | CLI | Web |

```mermaid
flowchart TB
    A["Native SwiftUI App (20+ Workspaces)"] --> C["Studio API (127.0.0.1:17802)"]
    B["Claude Code · Codex · OpenAI SDK"] --> D["Managed Gateway (127.0.0.1:17817)"]
    C --> E["Admission Scheduler & Native Optimization Engine"]
    D --> E
    E --> F["Disk-Aware RAM Estimator (Q4_0 / Q8_0 / FP16 KV)"]
    E --> G["LM Studio · MLX · llama.cpp · Ollama"]
    E --> H["MFlux · Video · ACE-Step Music · 3D"]
    E --> I["Whisper STT · Qwen3-TTS · SQLite Hybrid RAG"]
```

---

## Key Capabilities

- **Model Intelligence & Benchmarks**: Interactive Intelligence vs. Model Size charts (`SwiftUI Charts`) with Pareto frontier overlay, 2–5 model side-by-side comparison, live Hugging Face Hub discovery, and strict benchmark provenance badges.
- **11-Bucket Universal Model Download Center**: Granular size buckets (`0–2 GB` to `64 GB+`) across Text/LLM, Vision, Image, Video, Audio/Voice, Music, 3D, and Embeddings with **Download, Pause, Resume, Cancel, Retry, Verify Integrity, Remove, Open in Finder**, custom destination folder selection, and persistent queue state.
- **Hardware & Runtime Compatibility Engine**: Live detection of Apple Silicon chip, macOS version, unified memory, Metal wired cap, free disk space, and 7 local inference runtimes.
- **Multimodal Local Studios & Verified Export**: Chat, Developer, Image Studio (Z-Image Turbo Q4 & FLUX.2 Klein 4B), Video Studio, Voice & Transcription, Music Studio, 3D Studio, Dataset Lab, Training Studio, and verified `NSSavePanel` export.
- **Privacy & Loopback-Only Architecture**: Studio API (`127.0.0.1:17802`) and Managed Gateway (`127.0.0.1:17817`) bind exclusively to loopback by default—zero telemetry or cloud routing.

## Quick Start

```bash
git clone <your-repo-url>
cd "Ai studio"
cp .env.example .env
# Build and package the native macOS app
bash scripts/package_release.sh
```

Or download `AI-Studio-macOS.zip` from Releases, verify its SHA-256 checksum against `SHA256SUMS.txt`, unzip `AI Studio.app` into `/Applications`, and launch it.

## Documentation

- [Installation Guide](docs/INSTALLATION.md) · [Quickstart Guide](docs/QUICKSTART.md) · [Feature Overview](docs/FEATURES.md)
- [Architecture](docs/ARCHITECTURE.md) · [Apple Silicon Optimization](docs/APPLE_SILICON_OPTIMIZATION.md) · [Inference Engines](docs/INFERENCE_ENGINES.md)
- [Model Discovery & Benchmarks](docs/MODEL_DISCOVERY.md) · [Universal Model Downloads](docs/MODEL_DOWNLOADS.md) · [Supported Models](docs/SUPPORTED_MODELS.md)
- [Hardware Compatibility](docs/HARDWARE_COMPATIBILITY.md) · [Multimodal Generation](docs/MULTIMODAL_GENERATION.md) · [Performance Comparison](docs/PERFORMANCE_COMPARISON.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md) · [Security Policy](SECURITY.md) · [Privacy Policy](PRIVACY.md) · [Contributing](CONTRIBUTING.md) · [Third-Party Notices](THIRD_PARTY_NOTICES.md) · [Changelog](CHANGELOG.md)

## License

AI Studio application source code is open-source (see `LICENSE`). Downloaded model weights and external inference runtimes retain their own respective licenses (e.g., Apache 2.0, MIT, Gemma Terms, Llama Community License); always review each model's license before commercial use.
