# Installation Guide

## System Requirements
- **OS**: macOS 14.0 (Sonoma) or newer (tested on macOS 26.3).
- **Hardware**: Apple Silicon (M1/M2/M3/M4/M5) recommended for MLX & Metal acceleration; 16 GB+ unified memory recommended (8 GB Macs can run 0–5 GB models).
- **Disk Space**: 2 GB for the application + storage for downloaded models (configurable destination folder).
- **Optional Runtimes**: LM Studio, Ollama, MLX (`mlx-lm`, `mlx-vlm`), `llama.cpp`, ComfyUI, MFlux.

## Option 1: Install from Packaged Release (Recommended)
1. Download `AI-Studio-macOS.zip` and `SHA256SUMS.txt` from the release page.
2. Verify checksum integrity:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
3. Unzip `AI-Studio-macOS.zip` and drag `AI Studio.app` to `/Applications`.
4. Launch `AI Studio.app`. On first launch, complete the 4-step **Setup Wizard** to inspect your Mac's hardware tier and pick a starter model.

## Option 2: Build from Source
```bash
git clone <your-repo-url>
cd "Ai studio"
cp .env.example .env
# Optional: run backend tests
python3 -m unittest discover -s tests
# Build and package AI Studio.app + AI-Studio-macOS.zip
bash scripts/package_release.sh
```
The packaged bundle is written to `dist/AI Studio.app` and `dist/AI-Studio-macOS.zip`.
