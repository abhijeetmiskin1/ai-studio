# Phase M — 00 Executive Summary

**Product:** AI Studio 1.7.0  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch / HEAD:** `main` / `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)  
**Date:** 2026-12-11  
**Final Verdict:** `IMPLEMENTATION COMPLETE — OWNER SETUP REQUIRED`

## 1. What a User Can Do Today

- **Run real local LLM inference & streaming via LM Studio (port `1234`):** Live-verified against running LM Studio (`PID 67306`, 10+ local models discovered including `holo2-4b`, `lfm3-1.7b`, `gemma-4-12b-it-heretic`, `qwen3.8-9b-distill`). Non-streaming completion (`holo2-4b` -> `'LIVE OK'`, 25 tokens) and SSE streaming (`21` chunks) both passed live.
- **Execute MCP & native tools securely through `ToolGateway`:** Chat/agent MCP dispatch (`ChatRuntime` -> `MCPToolBridge` -> `APIClient.executeToolViaGateway` -> `POST /api/v1/tools/execute` -> `ToolGateway` -> `MCPHub`) enforces Bearer auth, `X-Studio-Request: 1`, `compute:execute`/`master` scope, single-use token-bound approvals (zero `approved_once=True` HTTP bypass, 5-thread concurrent replay tested), atomic sliding-window rate limits, anti-spoof server `X-Request-Id`, secret redaction, and durable dual SQLite audit.
- **Use live & local MCP servers:** `parallel-search` (live Streamable HTTP, `2025-11-25`, 3 tools: `web_search`, `web_fetch`, `send_feedback`), `mcp-local-studio` (`2026-07-28`, 36 defined / 17 default-scoped tools), `mcp-shuttrr` (`2025-06-18`, 20 tools), and `mcp-colab` (`2025-11-25`, 1 tool, live sync verified in 1.08s).
- **Use verified native plugins:** `studio-filesystem` (jailed roots), `studio-sqlite` (3-layer read-only authorizer + path jail), `studio-web-fetch` (SSRF-hardened), `studio-terminal` (jailed roots), `studio-github` (with `GITHUB_TOKEN`), and `studio-web-search` (with `BRAVE_API_KEY`). Deprecated `mcp-fetch-reference` is blocked by default.

## 2. Phase M Fixes Completed

1. **Fixed Swift compile error (`native/AIStudio/Sources/AIStudio/App/ContentView.swift:977`):** Passed required `dismiss: { showAssistant = false }` to `BotHubPopoverContent`.
2. **Eliminated all 7 Swift 6 compiler warnings:** Fixed `#SendableClosureCaptures` and unused variable warnings in `PluginModels.swift`, `RemediationUnitTests.swift`, and `MCPToolBridge.swift`.
3. **Fixed regression runner & G.3 test drift:** Updated `scripts/run_phase_e_regression.py` to auto-resolve the newest `AI Studio 1.7.0.app` (running 46/46 native tests -> **450/450** aggregate) with `mode=ro&immutable=1` WAL snapshots, and updated `tests/test_phase_g3_security_remediation.py` to validate the active `AI Studio 1.7.0.app` bundle when the removed historical Phase F.2 bundle is absent.
4. **Fixed `MCPHub` stdio PATH resolution (`integrations/mcp/hub.py`):** Added `_resolve_stdio_cmd()` and Homebrew/local PATH augmentation (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`) so bare commands like `uvx` or `npx` resolve reliably under macOS GUI/minimal-PATH launches.
5. **Protected frozen bundles in `build_app.sh`:** Added optional `AI_STUDIO_APP_NAME` env override so Phase M release candidates build into `AI Studio 1.7.0-phaseM-rc.app` without overwriting frozen `AI Studio 1.7.0.app`.

## 3. What Still Requires Owner Action / External Setup

1. **Rebuild `AI Studio 1.7.0-phaseM-rc.app` outside sandbox** (17 Swift files post-date the `14:56:23` build of `AI Studio 1.7.0.app`).
2. **Launch the rebuilt app and capture fresh workspace screenshots** into `reports/phase_m_final_product_completion/screenshots/` (headless sandbox cannot drive macOS WindowServer GUI).
3. **Optional credentials:** Add `BRAVE_API_KEY` or `GITHUB_TOKEN` to Keychain if those plugins are needed.
4. **Known live external limitation:** `uvx duckduckgo-mcp-server` timed out at 45s on live sync (automated protocol tests `L-MCP-01..08` pass; use `parallel-search` for keyless live web search).
5. **Independent read-only QA** by Claude Code Desktop on `reports/phase_m_final_product_completion/`.
