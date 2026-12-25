# Phase M — 23 Change Manifest

**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch / HEAD (Unchanged):** `main` / `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)  
**Git History Policy:** Zero commits, pushes, resets, stashes, or branch switches performed.

## Files Modified / Added During Phase M

| File | Category | Change Summary |
|---|---|---|
| `native/AIStudio/Sources/AIStudio/App/ContentView.swift` | Swift UI (Modified) | Fixed compile error at line 977 by passing `dismiss: { showAssistant = false }` to `BotHubPopoverContent`. |
| `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift` | Swift Core (Modified) | Fixed 3 Swift 6 `#SendableClosureCaptures` warnings (`respData`/`respHTTP`/`respErr`) with `@unchecked Sendable` `HTTPResultBox`. |
| `native/AIStudio/Sources/AIStudio/Core/PluginModels.swift` | Swift Core (Modified) | Fixed 3 Swift 6 warnings (`#SendableClosureCaptures` + unused `errData`) with `@unchecked Sendable` `PipeDataBox`. |
| `native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift` | Swift Tests (Modified) | Fixed Swift 6 `#SendableClosureCaptures` warning in `SWIFT-11` using `SyncBox<Data>`. |
| `native/AIStudio/Packaging/build_app.sh` | Build Script (Modified) | Added optional `AI_STUDIO_APP_NAME` env override so new candidates (`AI Studio 1.7.0-phaseM-rc.app`) never overwrite frozen bundles. |
| `integrations/mcp/hub.py` | Python MCP Hub (Modified) | Added `_resolve_stdio_cmd()` and Homebrew/local PATH augmentation (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`) across stdio runners. |
| `scripts/run_phase_e_regression.py` | Regression Runner (Modified) | Auto-resolved newest `AI Studio 1.7.0.app` binary (46/46 Swift tests -> 450 total) and hardened `_logical_db_snapshot` with `mode=ro&immutable=1`. |
| `tests/test_phase_g3_security_remediation.py` | Python Tests (Modified) | Updated `qa_g2_003` to verify active `AI Studio 1.7.0.app` bundle (`1.7.0` / `>=2`) when historical Phase F.2 bundle is absent. |
| `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` | Documentation (Modified) | Appended Section 9 (Phase M learning entry). |
| `reports/phase_m_final_product_completion/*` | Evidence Package (Added) | Complete Phase M reports (`00_`–`24_`), raw logs (`raw/*`), and verified `SHA256SUMS.txt`. |
