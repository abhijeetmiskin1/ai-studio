# Phase M — 18 Independent Review

**Pre-Handoff Self-Audit (Preceding External Read-Only Audit by Claude Code Desktop)**

## 1. Real Issues Caught & Fixed During Phase M Independent Verification

1. **Broken Swift build (`ContentView.swift:977`):** Caught missing `dismiss:` argument on `BotHubPopoverContent` introduced during earlier UI polish. Fixed and syntax-verified.
2. **All 7 Swift 6 compiler warnings:** Eliminated `#SendableClosureCaptures` and unused variable warnings across `PluginModels.swift`, `RemediationUnitTests.swift`, and `MCPToolBridge.swift`.
3. **G.3 regression failure (`10/11`):** Caught stale hardcoded dependency on the removed historical Phase F.2 `.app` bundle; updated `test_phase_g3_security_remediation.py` to validate the active `AI Studio 1.7.0.app` bundle when F.2 is absent (**11/11 PASS**).
4. **`MCPHub` minimal-PATH `ENOENT` on `uvx`:** Caught and fixed in `integrations/mcp/hub.py` via `_resolve_stdio_cmd()` + Homebrew/local PATH augmentation.
5. **Frozen bundle overwrite risk in `build_app.sh`:** Added `AI_STUDIO_APP_NAME` override so `AI Studio 1.7.0-phaseM-rc.app` builds cleanly without overwriting `AI Studio 1.7.0.app`.

## 2. Discrepancies Explicitly Disclosed for Claude Code Desktop

- `candidate/registry/studio.db` byte SHA-256 differs from Phase L due to live WAL checkpointing by host Studio API (`PID 91160`), while logical identity (`user_version=0`, 0 tables, `quick_check=ok`) remained unchanged throughout Phase M (`DB_PRESERVED: True`).
- Live `uvx duckduckgo-mcp-server` timed out at 45s despite automated protocol tests (`L-MCP-01..08`) passing; do not mark live DDG as passing.
- `AI Studio 1.7.0.app` (`14:56:23`) predates 17 Swift source files; `AI Studio 1.7.0-phaseM-rc.app` must be built by the owner outside the sandbox.
- `ColabMCPClient.swift` remains a direct stateful stdio bridge for Colab browser pairing.
