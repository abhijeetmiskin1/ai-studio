# Phase M — 15 Failures and Remaining Blockers

No hidden failures exist. Every open item below is transparently classified:

| # | Item | Classification | Impact & Next Step |
|---|---|---|---|
| 1 | **17 Swift files post-date frozen `AI Studio 1.7.0.app`** | Owner Build Required (Outside Sandbox) | Run `AI_STUDIO_APP_NAME="AI Studio 1.7.0-phaseM-rc.app" bash native/AIStudio/Packaging/build_app.sh` in Terminal (`16_OWNER_ACTIONS.md`). |
| 2 | **Interactive macOS GUI walkthrough & fresh workspace screenshots** | Owner GUI Action (Headless Sandbox Boundary) | Launch `AI Studio 1.7.0-phaseM-rc.app`, test Chat -> Approval -> ToolGateway -> Audit interactively, and capture fresh screenshots into `reports/phase_m_final_product_completion/screenshots/`. |
| 3 | **Live `uvx duckduckgo-mcp-server` timed out at 45s** | External / Live MCP Limitation | Automated protocol tests (`L-MCP-01..08`) pass and `hub.py` resolves `/opt/homebrew/bin/uvx`, but live `uvx duckduckgo-mcp-server` timed out at 45s (`raw/13`). Use `parallel-search` (verified live in `1.83s`) for keyless web search. |
| 4 | **`ColabMCPClient.swift` direct stdio `tools/call`** | Disclosed Scoped Exception | Dedicated stateful browser-pairing bridge in `ColabComputeView.swift`, separate from Chat/Agent `MCPToolBridge`. |
| 5 | **`studio-browser` is `engine_wired: false`** | Explicitly Incomplete / Scoped | Documented honestly in `catalogue.json` and `ToolGateway`; use optional `playwright-browser-official` for live browser navigation. |
| 6 | **Optional credentials unconfigured (`BRAVE_API_KEY`, `GITHUB_TOKEN`)** | External Owner Configuration | Add via Plugins & Integrations -> Connected Accounts (Keychain) if needed. |
| 7 | **`pytest` not installed on host Python** | Host Environment Note | `test_phase_l_release_blockers.py` runs standalone (`29/29`) and via direct `test_phase_l_release_blockers_suite()` invocation. |
