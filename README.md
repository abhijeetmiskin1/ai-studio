# AI Studio (macOS)

**Local-first, hardware-aware multimodal AI workstation for macOS.**

AI Studio combines a native SwiftUI desktop application with a loopback-only Python orchestration backend so you can discover, compare, download, optimize, and run open-weight LLMs, vision-language models, image/video/audio/music/3D generators, and embeddings on your own Mac—without cloud lock-in.

## Key Capabilities

- **Model Intelligence & Benchmarks (`Model Intelligence` workspace)**: Interactive Intelligence vs. Model Size charts (`SwiftUI Charts`) with Pareto frontier overlay, 2–5 model side-by-side comparison, live Hugging Face Hub discovery, and strict benchmark provenance badges (`Official benchmark`, `Independent evaluation`, `Community evaluation`, `Vendor-reported`, `Not evaluated`).
- **11-Bucket Universal Model Download Center**: Granular size categories (`0–2 GB` through `64 GB+`) across Text/LLM, Vision, Image, Video, Audio/Voice, Music, 3D, and Embeddings with **Download, Pause, Resume, Cancel, Retry, Verify Integrity, Remove, Open in Finder**, custom destination folder selection, and persistent queue state.
- **Hardware & Runtime Compatibility Engine**: Live detection of Apple Silicon chip, macOS version, unified memory, free disk space, and 7 local inference runtimes (LM Studio, Ollama, MLX, llama.cpp, ComfyUI, MFlux, AI Studio Native Optimization Engine) with 6-state compatibility classification (`Optimal`, `Compatible`, `Tight`, `Heavy / Offload`, `Unsupported`, `Missing Runtime`).
- **Multimodal Local Studios & Verified Export**: Chat (streaming + web/URL/PDF/calculator/knowledge tools), Image Studio (Z-Image Turbo Q4 & FLUX.2 Klein 4B), Video Studio, Voice & Transcription, Music Studio, 3D Studio, Dataset Lab, Training Studio, and verified `NSSavePanel` export (`Markdown`, `TXT`, `JSON`, `HTML`, `PNG`, `JPEG`, `TIFF`, media files).
- **First-Run Onboarding & Experience Modes**: 4-step Setup Wizard with hardware detection, Beginner/Advanced UI mode toggle, and starter model recommendations.
- **Privacy & Loopback-Only Architecture**: Studio API (`127.0.0.1:17802`) and Managed Gateway (`127.0.0.1:17817`) bind exclusively to loopback by default. No telemetry or cloud routing.

## Quick Start

```bash
git clone <your-repo-url>
cd "Ai studio"
cp .env.example .env
# Build and package the native macOS app
bash scripts/package_release.sh
```

Or download the latest packaged macOS release (`AI-Studio-macOS.zip`) from Releases, verify its SHA-256 checksum against `SHA256SUMS.txt`, unzip `AI Studio.app` into `/Applications`, and launch it.

## Documentation

- [Installation Guide](docs/INSTALLATION.md)
- [Quickstart Guide](docs/QUICKSTART.md)
- [Feature Overview](docs/FEATURES.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Model Discovery & Benchmarks](docs/MODEL_DISCOVERY.md)
- [Universal Model Downloads](docs/MODEL_DOWNLOADS.md)
- [Supported Models](docs/SUPPORTED_MODELS.md)
- [Hardware Compatibility](docs/HARDWARE_COMPATIBILITY.md)
- [Inference Engines](docs/INFERENCE_ENGINES.md)
- [Multimodal Generation](docs/MULTIMODAL_GENERATION.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Security Policy](SECURITY.md)
- [Privacy Policy](PRIVACY.md)
- [Contributing](CONTRIBUTING.md)
- [Third-Party Notices](THIRD_PARTY_NOTICES.md)
- [Changelog](CHANGELOG.md)

## License

AI Studio application source code is open-source (see `LICENSE`). Downloaded model weights and external inference runtimes retain their own respective licenses (e.g., Apache 2.0, MIT, Gemma Terms, Llama Community License); always review each model's license before commercial use.
