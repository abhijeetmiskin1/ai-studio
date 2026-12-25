# Phase F.2 Changes Summary

Only two Swift files (plus PLI documentation) were modified:

1. **`native/AIStudio/Sources/AIStudio/Core/NextGenClient.swift`**:
   - Added `NextGenTimeoutPolicy`, `NextGenClientError`, `NextGenSubprocessResult`, and `NextGenSubprocessRunner`.
   - Updated `NextGenClient.runRaw` and `NextGenClient.decode` to route through `NextGenSubprocessRunner.run(...)` with optional `timeout: TimeInterval? = nil`.
   - Post-F.2 SHA-256: `44b2f6de591a005a922fcf62d2109eb6e4c96b793584905660445dca643249cc`.
2. **`native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift`**:
   - Added `SyncBox<U>` Swift 6 concurrency helper and 18 focused subprocess hardening tests (`SWIFT-12a` .. `SWIFT-12r`).
   - Post-F.2 SHA-256: `06bb6bb6208b59fddde4fda96be9bbfa71bf12f8ca696c2866dc75b0abdba1f2`.
3. **`docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md`**:
   - Appended Section 4 documenting OS pipe-buffer deadlock mechanics, concurrent draining, tiered timeouts, and Swift 6 concurrency safety.
4. **New Candidate Bundle**:
   - Built & ad-hoc signed `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app` (executable SHA-256: `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`). All prior `.app` bundles preserved untouched.
