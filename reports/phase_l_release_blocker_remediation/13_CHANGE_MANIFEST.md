# Phase L — 13 Change Manifest

**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch:** `main`  
**HEAD Commit (Unchanged):** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)  
**Git History Policy:** Zero commits, pushes, resets, stashes, or branch switches performed during Phase L.

## 1. Core Phase L Production & Test Files Modified / Added

| File | Category | Phase L Purpose |
|---|---|---|
| `integrations/platform/v1_routes.py` | Python API (Modified) | Added `POST /api/v1/tools/execute` (fail-closed, `approved_once=False`, server `X-Request-Id`, fixed `.execute_tool(...)` call and top-level `approval_id`/`approval_token`/`activity_id` hoisting); fixed all 5 `PK-CAP-404` route/method/payload/scope contracts. |
| `integrations/mcp/hub.py` | Python MCP Hub (Modified) | Replaced blind pipelining with staged `server/discover` -> `initialize` negotiation (`2026-07-28`, `2025-11-25`, `2025-06-18`, `2024-11-05`) with `-32022` `data.supported` adaptation, bounded Stage 1 probe window for silent-drop legacy servers, and `BrokenPipeError` stderr draining in `_send()`. |
| `integrations/mcp/candidate/studio_mcp.py` | Python MCP Server (Modified) | Aligned API v1 routes/payloads/methods (`PK-CAP-404`). |
| `integrations/mcp/studio_mcp.py` | Python MCP Server (Modified) | Aligned legacy server API v1 route parity (`PK-CAP-404`). |
| `integrations/plugins/catalogue.json` | Catalogue (Modified) | Added `"2026-07-28"` to `duckduckgo-mcp.protocol_versions` (`PK-MCP-001`). |
| `native/AIStudio/Sources/AIStudio/Core/API/APIClient.swift` | Swift Core (Modified) | Added `executeToolViaGateway(...)` targeting `POST /api/v1/tools/execute` (`PK-SEC-001`). |
| `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift` | Swift Core (Modified) | Removed direct `client.call(...)` inside `actor MCPToolBridge`; routed all dispatches through `APIClient.executeToolViaGateway` (`PK-SEC-001`). |
| `native/AIStudio/Sources/AIStudio/Core/ChatRuntime.swift` | Swift Core (Modified) | Integrated gateway approval/error handling with `MCPToolBridge.shared.call(...)` (`PK-SEC-001`). |
| `native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift` | Swift Tests (Modified) | Added `SWIFT-13a`–`13d` verifying gateway routing/fail-closed behavior; fixed Swift 6 `#SendableClosureCaptures` warning in `SWIFT-11` using `SyncBox<Data>`. |
| `native/AIStudio/Sources/AIStudio/Core/PluginModels.swift` | Swift Core (Modified) | Fixed 3 Swift 6 compiler warnings (`#SendableClosureCaptures` on `outData`/`errData` and unused `errData`) using `@unchecked Sendable` `PipeDataBox`. |
| `tests/test_phase_l_release_blockers.py` | Python Tests (Added/Updated) | Dedicated 29-test Phase L suite (`L-SEC-01..12`, `L-API-01..08`, `L-MCP-01..08`, `L-P4-01`) with standalone + `test_phase_l_release_blockers_suite()` entry point. |
| `tests/test_mcp_phase4.py` | Python Tests (Modified) | Added deterministic `classify_colab_environment` (`P4-10`) and `mode=ro&immutable=1` in `db_snapshot()`. |
| `tests/test_mcp_phase3.py` | Python Tests (Modified) | Made sandbox socket-block error check case-insensitive (`"operation not permitted" in err.lower()`). |
| `scripts/run_phase_e_regression.py` | Regression Runner (Modified) | Registered `test_phase_l_release_blockers.py` as Suite 1 (18 suites total), auto-resolved newest `AI Studio 1.7.0.app` binary (46/46 tests -> 450 total), and hardened `_logical_db_snapshot` with `mode=ro&immutable=1`. |
| `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` | Documentation (Modified) | Appended Section 8 (Phase L learning entry). |
| `reports/phase_l_release_blocker_remediation/*` | Evidence Package (Added/Updated) | Complete Phase L reports (`00_`–`14_`), raw logs (`raw/*`), and verified `SHA256SUMS.txt`. |

## 2. Pre-Existing / Parallel Working-Tree Files (Not Mutated by Final Phase L Verification)

`git status` on `main` (`df11261`) also reflects earlier uncommitted work from Phases A–G and prior SwiftUI visual polish edits (14 SwiftUI view files modified after the `14:56:23` `.app` build). None of those files were reverted or committed; protected databases (`registry/studio.db`, `candidate/registry/studio.db`) and `reports/phase_k_independent_complete_product_review/` remain byte-for-byte unchanged.
