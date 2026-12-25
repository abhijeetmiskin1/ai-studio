# M3 Packaged Application Validation

**Archive Audited:** `dist/AI-Studio-macOS.zip` (rebuilt cleanly on `integration/m3-production-readiness`).

## 1. Component Provenance Breakdown (Honest Disclosure)
| Component | Packaging Status | Details |
| :--- | :--- | :--- |
| Native SwiftUI Binary (`Contents/MacOS/AIStudio`) | **Bundled** | Universal/arm64 Swift 6 release binary |
| Python Backend Scripts (`Contents/Resources/scripts/`) | **Bundled** | 72 Python backend & adapter scripts included |
| Standalone Python Interpreter | **External Dependency** | **Not bundled** (`HAS_PY_RUNTIME=False`); uses macOS/user `python3` on PATH |
| Local Inference Engines (`LM Studio`, `MLX`, `Magnitude`, `gmlx`, `llama.cpp`, `Ollama`) | **Optional External Dependencies** | Detected dynamically; never bundled or auto-installed |
| Model Weights (GGUF / MLX / Diffusion / Audio) | **Downloaded When Needed** | Downloaded on user request via Download Center or HF Hub |
| User Database & API Tokens | **Created on First Launch** | Excluded from release archive (verified `0` `.db` / `api_token` entries) |

## 2. Important Honesty Note
Because the archive relies on host `python3` and optional external inference engines, AI Studio should be described as a **lightweight macOS app bundle with bundled backend scripts** rather than a fully self-contained offline runtime bundle.
