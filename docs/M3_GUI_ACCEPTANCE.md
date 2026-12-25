# AI Studio — M3 GUI Acceptance

## Verified GUI Changes (`fix/m3-correction-and-repair`)

1. **Removed Misunderstood `Model Intelligence` Sidebar Tab**:
   - Removed `.intelligence` from `Workspace.controlSection` (`AppState.swift`) and `SidebarGroup.controlCenter.workspaces` (`ContentView.swift`).
   - Updated `OnboardingWizardView.swift` copy so users are directed to **Downloads & Model Hub** and **Runtimes / Optimization Lab**.
   - **Status**: **PASS** (verified by `test_m3_correction_ui_cleanup_and_optimization_wiring` and clean Swift 6 release build).
2. **Integrated Top Hugging Face Recommendations into `DownloadsView`**:
   - Added `TopHFRecommendationsSection.swift` directly above `AllModelsDownloadHubView` in `ManagementViews.swift`.
   - Displays all 11 size-bucket filter pills (`Top Picks`, `0–2 GB` through `64+ GB`), recommendation badge, license pill, file size vs. estimated runtime RAM, 6-state hardware fit pill, and `Copy Repo` action.
   - **Status**: **PASS** (verified by clean Swift 6 release build and live JSON schema validation against `scripts/model_discovery.py catalog`).
3. **Repaired `OptimizationLabView` Controls**:
   - Connected to `@EnvironmentObject private var state: AppState` for real local installed/loaded models.
   - Added **Apply & Load** button wired to `state.launchOptimizedModel(...)` and `state.loadModel(..., context:)`, hardware-gated when runtimes/models are absent.
   - Added **Magnitude Runtime** shortcut button and active-model/port benchmark wiring.
   - **Status**: **PASS** (verified by clean Swift 6 release build and unit tests).
4. **Live Installed App Smoke Check (`/Applications/AI Studio.app`)**:
   - Verified untouched production install (`v1.7.0`, `00cf1f2`) launches cleanly (`Engine Online · Loopback Verified`, `Studio API 127.0.0.1:17802`, `Managed Gateway 127.0.0.1:17817`).
   - **Status**: **PASS** (production install confirmed untouched).
5. **Interactive Launch of New RC Bundle (`dist/AI Studio.app`)**:
   - **Status**: **BLOCKED** — macOS command sandbox prohibits executing binaries inside `dist/AI Studio.app`, and `client:open_app("AI Studio")` launches `/Applications/AI Studio.app` (which must not be overwritten). Manual double-click of `dist/AI Studio.app` by the user is required for visual GUI sign-off of the new RC.
