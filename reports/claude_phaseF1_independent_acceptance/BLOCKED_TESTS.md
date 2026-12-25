# Phase F.1 Blocked Tests & Release-Blocker Classification

| # | Area | Severity | Prevents Release? | Cause | Required Action |
|---|---|---|---|---|---|
| 1 | **Native GUI Acceptance (15 UI features)** | High (Release Gate) | **Yes** | Sandbox WindowServer block (`screencapture rc=1`) | Launch `.app` on interactive Mac desktop and capture real screenshots |
| 2 | **LM Studio (`127.0.0.1:1234`)** | High (Release Gate) | **Yes** | Sandbox loopback TCP block (`Errno 1`) | Run live model discovery, chat, tool-calling through `ToolGateway`, and fallback on host |
| 3 | **Public HTTPS Fetch (`https://example.com`)** | Medium | **Yes (if web in scope)** | Sandbox outbound TCP/DNS block (`Errno 1`/`8`) | Run live read-only `fetch_url` on host |
| 4 | **Brave Search (`studio-web-search`)** | Medium | **Yes (if search in scope)** | `BRAVE_API_KEY` unset + outbound network blocked | Configure key on host and run read-only search |
| 5 | **Playwright / Chromium (`studio-browser`)** | Medium | **Yes (if browser in scope)** | `node`/`npm`/`npx` absent in sandbox PATH | Verify host Node/Playwright/Chromium and run headless navigation + screenshot |
| 6 | **GitHub (`studio-github`)** | Low-Medium | **Conditional** | `GITHUB_TOKEN` unset + outbound network blocked | Verify read-only repo metadata on host |
| 7 | **Shuttrr (`127.0.0.1:8484`)** | Low-Medium | **Conditional** | Sandbox loopback TCP block (`Errno 1`) | Verify service health and read-only `shuttrr_status` on host |
| 8 | **Colab Pairing (`mcp-colab`)** | Low-Medium | **Conditional** | Headless sandbox (no browser OAuth / WS bind) | Verify authenticated browser pairing on host |
| 9 | **`NextGenClient.swift` Pipe Deadlock (`QA-F1-001`)** | Low-Medium | **No (recommended fix)** | Sequential stdout-then-stderr read + no timeout | Port concurrent pipe drain from `PluginModels.swift` + add timeout |
| 10 | **MCP Protocol Version (`2025-11-25` vs `2025-06-18`)** | Info | **No** | Legitimate MCP version negotiation by `mcp-shuttrr` | None required (`MCPHub` handles negotiation cleanly) |
