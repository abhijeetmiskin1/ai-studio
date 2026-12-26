# AI Studio — M3 Model Optimization Root-Cause Audit

## Why Model Optimization Appeared Broken / Duplicated

1. **Duplicate Sidebar Surface**: `OptimizationLabView.swift` (`Optimization Lab`) sat directly above the existing `MagnitudeView.swift` (`Model Optimization`), confusing users about which screen actually controlled optimization.
2. **Disconnected Static Model List**: `OptimizationLabView.swift` did not inject `@EnvironmentObject private var state: AppState`. Its model picker only offered 5 hardcoded sample IDs (`gemma-4-12b-q4`, etc.) instead of the user's actually installed/loaded local models (`state.models`, `state.loadedModels`, `state.magnitudeModels`).
3. **No Real "Apply Optimization" Action**: Each candidate card in `OptimizationLabView` only had a `Save Profile` button that wrote a JSON file to disk. It never invoked `state.loadModel(model, context:)` (Studio scheduler / LM Studio) or `state.launchOptimizedModel(model)` (Magnitude tiered VRAM/RAM/NVMe engine).
4. **Hardcoded Benchmark Target**: `runLiveBenchmark()` hardcoded `args: ["benchmark", "", "3"]` targeting port `1234` only, ignoring any model loaded in Magnitude (`port=10100`) or selected in `AppState`.
5. **Missing Optional Runtimes on Host**: On this host Mac, `magnitude`, `gmlx`, `llama-cli`, `ollama`, `mlx`, and `mlx_lm` are not installed on PATH. Unavailable backends must be honestly hardware/runtime-gated rather than presenting active-looking buttons that silently fail.

## Root-Cause Fixes Implemented on `fix/m3-correction-and-repair`

- Injected `@EnvironmentObject private var state: AppState` into `OptimizationLabView`.
- Populated the model picker with live local models (`state.magnitudeModels` + `state.loadedModels` + `state.models`) first, defaulting to the active local model on appear.
- Added **Apply & Load** on every candidate card:
  - Routes Magnitude candidates to `state.launchOptimizedModel(vm.selectedModelID)`.
  - Routes LM Studio / llama.cpp candidates to `state.loadModel(vm.selectedModelID, context: cand.contextLength)`.
  - Disables **Apply & Load** with an explicit tooltip whenever the required runtime is not installed (`!cand.runnableNow`) or the model is not downloaded locally yet.
- Added a **Magnitude Runtime** button in the header to jump directly to `MagnitudeView` for runtime installation/start/stop.
- Wired **Run 3-Trial Benchmark** to pass the active loaded model ID and active port (`10100` for Magnitude, `1234` for LM Studio).
