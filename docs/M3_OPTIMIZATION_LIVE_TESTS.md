# AI Studio — M3 Optimization Live Tests

- **Host**: Apple M5 Pro, 18 cores, 24.0 GB unified memory, macOS 26.3 (Build 25D2125)
- **Branch**: `fix/m3-correction-and-repair`

| Test | Command / Path | Result | Notes |
|---|---|---|---|
| Advanced inference CLI snapshot & manual backend override | `python3 scripts/advanced_inference.py snapshot gemma-4-12b-q4 mlx` | **PASS** | Returns valid JSON with 6 backends, 7 hardware-gated optimizers, 4 MoE architectures, 9 trending repos (`auto_install: false`), and manual override respected. |
| OptimizationLabView AppState wiring & Apply & Load compilation | `swift build -c release` (via `package_release.sh`) + `test_m3_correction_ui_cleanup_and_optimization_wiring` | **PASS** | Compiles cleanly with zero Swift 6 errors; `Apply & Load` routes to `state.launchOptimizedModel(...)` or `state.loadModel(..., context:)`. |
| Hardware-gated compression registry (CUDA/XPU vs. Apple Silicon) | `test_hardware_gated_optimization_registry` | **PASS** | Accurately distinguishes Download, Convert, Quantize, Fine-tune, Distill, and Prune; gates CUDA-only tools on Apple Silicon. |
| Live 3-trial loopback token/s benchmark against port 1234 / 10100 | `scripts/advanced_inference.py benchmark` | **BLOCKED** | Non-networked CLI sandbox blocks loopback TCP sockets (`127.0.0.1:1234` / `10100`); `magnitude`, `llama-cli`, `ollama`, `mlx` binaries are not installed on host PATH. Must be run interactively in the desktop app with LM Studio or Magnitude running. |
| Live Magnitude tiered VRAM/RAM/NVMe model load | `MagnitudeView` / `ServiceManager.shared.startMagnitude` | **BLOCKED** | Magnitude CLI/app is not installed on this host (`magnitudeInstalled() == false`); UI honestly gates the action and points to the Model Optimization install tab. |
