# AI Studio — M3 Correction & Repair Final Report

- **Branch**: `fix/m3-correction-and-repair` (branched from `integration/m3-production-readiness` at `510c5f0`)
- **Preserved Baseline**: `main` at `00cf1f2` (`tag: v1.7.0-opensource-baseline`), `feat/open-source-transformation` (`bfbb0ea`), `feat/advanced-inference-optimization` (`81adb36`), `integration/m3-production-readiness` (`510c5f0`), offline backup `backups/v1.7.0-opensource-baseline-20261225/AI-Studio-macOS.zip`, and `/Applications/AI Studio.app` (untouched).
- **Verified Host**: Apple M5 Pro, arm64, 18 CPU cores, 24.0 GB unified memory, macOS 26.3 (Build 25D2125).
- **Release Candidate**: `dist/AI-Studio-macOS-M3-Corrected-RC.zip` (7.7 MB)
  - **SHA-256**: `1f3745684291d06e5a258e3f4ae19543eac60f680ccaa0f967cdc6a2b2eb0cc2`
  - **Previous RC Preserved**: `dist/AI-Studio-macOS-M3-RC.zip` (`7877cf747572d6670631c9157e30812d260fb95929ec358aedcf7deb48df4d47`)

## Summary of Verification Statuses

| Area | Status | Evidence |
|---|---|---|
| Priority 1 — Dec 2026 HF & OpenEvals Research + 60-Model Catalogue (10 Categories, 11 Size Ranges) | **PASS** | `scripts/model_discovery.py` expanded to **60 verified models** (adding 20 Dec 2026 champions: `Muse-Glimmer-1.5-30B`, `Qwen4-35B-A3B`, `DeepSeek-V4.1-Flash`, `NemoChonk-Nano-95B-A7B`, `Qwen3.8-Flash-Next`, `gpt-oss-20b`, `Qwen-Image-2512`, `HiDream-I1 Full`, `GLM-Image`, `LTX-2.5`, `HunyuanVideo 1.5`, `Chatterbox`, `Orpheus TTS 3B`, `Kyutai Pocket TTS`, `Qwen3-ASR 1.7B`, `ACE-Step 1.5 XL Turbo`, `YuE2-3B`, `TRELLIS.2`, `Hunyuan3D 2.1`, `Step1X-3D`); all 8 categories in `SectionModelDownloader.swift` updated to lead with Dec 2026 champions. |
| Priority 1 & 4 — Remove Misunderstood `Model Intelligence` Scatter-Plot Tab, Fix Category Filter IDs & 1-Click HF Downloads | **PASS** | Removed `.intelligence` from sidebar (`AppState.swift`, `ContentView.swift`); fixed broken category filter IDs in `TopHFRecommendationsSection.swift` (`"llm"`, `"embedding"`, `"threed"`), curated the 20-model Dec 2026 Top Picks default view, and wired **1-click Download / Pause / Resume / Cancel / Verify / Remove** via `SectionModelDownloader.shared`. |
| Priority 2 & 3 — Repair Model Optimization, Apple Silicon Detection, MoE Routing & Live AppState Wiring | **PASS** | Fixed `scripts/advanced_inference.py` (`_is_apple_silicon`, `_macos_version`, `lmstudio`/`llama.cpp` runtime keys, `size_gb`/`is_moe` + `MOE_CATALOG` fallback in `recommend_backend_for_model`, CLI 4th `port` arg + Magnitude `/inference/v1` benchmark routing); wired `OptimizationLabView.swift` to `@EnvironmentObject private var state: AppState`. |
| Automated Python Unit & Acceptance Suite | **PASS** | `python3 -m unittest discover -s tests -v` — **36/36 tests passed** (0 failures, 0 errors), including `test_dec_2026_champions_present_across_all_modalities` and exact category-key regression checks. |
| Swift 6 Production Release Build & Archive | **PASS** | `COPYFILE_DISABLE=1 bash scripts/package_release.sh` — **Build complete! (119.13s)**, **0 errors, 0 warnings**, ZIP security & hygiene verified. |
| Security & License Audit | **PASS** | Zero `shell=True`, zero hardcoded personal paths, zero `auto_install: true`, zero credential/DB leaks in ZIP, all 60 models carry explicit license & provenance. |
| Live Loopback Benchmarking (`127.0.0.1:1234` / `10100`) & Multi-GB HF Download | **BLOCKED** | Offline CLI sandbox blocks loopback sockets and outbound multi-GB weight downloads; optional runtimes (`magnitude`, `llama-cli`, `ollama`, `mlx`) are not installed on host PATH. |
| Interactive GUI Launch of New RC Bundle (`dist/AI Studio.app`) | **BLOCKED** | Command sandbox prohibits executing binaries inside `dist/AI Studio.app`; `/Applications/AI Studio.app` was intentionally not overwritten. Requires manual double-click of `dist/AI Studio.app` by the user. |

## Deep-Audit & December 2026 Catalogue Fixes (Verified on `fix/m3-correction-and-repair`)
1. **December 2026 Champions Across All Modalities (`scripts/model_discovery.py` + `SectionModelDownloader.swift`)**: Added 20 verified December 2026 champions across LLM, Coding, Reasoning, Image, Video, Voice/TTS, Transcription/ASR, Music, and 3D (60 total models in `model_discovery.py`) and prepended them to all 8 categories in `SectionModelDownloader.catalog` so both the global Download Hub and per-tab download drawers lead with current state-of-the-art models.
2. **Broken Category Filter IDs Fixed (`TopHFRecommendationsSection.swift`)**: Corrected `"text"` -> `"llm"`, `"embeddings"` -> `"embedding"`, and `"3d"` -> `"threed"` so all 11 category filter chips return real models, and curated the default `"Top Picks"` view to highlight the 20 December 2026 champions.
3. **Apple Silicon & macOS 26.2+ detection (`scripts/advanced_inference.py`)**: Replaced broken `hw.get("os") == "Darwin"` and empty `hw.get("macos_version")` checks with `_is_apple_silicon(hw)` and `_macos_version(hw)` + normalized `"lmstudio"` / `"llama.cpp"` runtime keys, restoring accurate `gmlx` `os_compatible_here`, MLX/gmlx optimization gating, and installed runtime status on Apple M5 Pro / macOS 26.3.
4. **Backend recommendation schema & MoE fallback (`scripts/advanced_inference.py`)**: Fixed `recommend_backend_for_model` to read `size_gb` and `is_moe` (plus `MOE_CATALOG` fallback for MoE Inspector models like `deepseek-v4.1-flash-ud-q2`) instead of silently defaulting every model to `6.0 GB / is_moe=False`.
5. **Magnitude benchmark CLI port & `/inference/v1` routing (`scripts/advanced_inference.py`)**: Parsed optional 4th CLI arg `port` in `benchmark` and routed port `10100` to `/inference/v1/models` and `/inference/v1/chat/completions`.
6. **1-click Downloads & Zero-Warning Swift 6 Build (`TopHFRecommendationsSection.swift`, `LibraryView.swift`)**: Wired every recommended model row directly to `SectionModelDownloader.shared` with live progress, Pause/Resume/Cancel, Verify/Remove, and Installed badge; removed unused `let home` in `LibraryView.swift`.

## Required Evidence Documents (10/10 Created)
1. `docs/M3_CORRECTION_AUDIT.md`
2. `docs/M3_HUGGINGFACE_RESEARCH.md`
3. `docs/M3_TOP_MODEL_RECOMMENDATIONS.md`
4. `docs/M3_MODEL_DOWNLOAD_ACCEPTANCE.md`
5. `docs/M3_OPTIMIZATION_ROOT_CAUSE.md`
6. `docs/M3_OPTIMIZATION_LIVE_TESTS.md`
7. `docs/M3_BACKEND_COMPARISON.md`
8. `docs/M3_GUI_ACCEPTANCE.md`
9. `docs/M3_SECURITY_AND_LICENSE_AUDIT.md`
10. `docs/M3_FINAL_REPORT.md`
