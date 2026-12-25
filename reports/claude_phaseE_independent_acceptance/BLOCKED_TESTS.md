# Independent QA Blocked Tests Inventory

| Area | Classification | Exact Observed Blocker | Required to Unblock |
|---|---|---|---|
| Brave Search live query | `BLOCKED — CREDENTIAL NOT CONFIGURED` | `BRAVE_API_KEY` unset; outbound DNS/HTTPS blocked (`Errno 8`) | Host macOS with Keychain/env `BRAVE_API_KEY` + internet |
| Public HTTPS Web Fetch | `BLOCKED` | `DNS_RESOLUTION_FAILED` (`Errno 8`) | Host macOS with outbound HTTPS |
| GitHub REST API (read-only) | `BLOCKED` | Outbound HTTPS blocked; `GITHUB_TOKEN` unset | Host macOS with outbound HTTPS |
| Playwright Chromium live navigation | `BLOCKED` | `node`, `npm`, `npx`, Python `playwright` absent on PATH | Host macOS with Node 20+ (`npx @playwright/mcp`) |
| Google Colab MCP pairing | `BLOCKED` | `colab-mcp` exited `rc=1` (local WS bind blocked + interactive OAuth) | Host macOS desktop browser session |
| Shuttrr MCP (`:8484`) | `BLOCKED` | TCP `127.0.0.1:8484` `PermissionError: [Errno 1]` | Host macOS with Shuttrr daemon running |
| LM Studio (`:1234`) live model E2E | `BLOCKED` | TCP `127.0.0.1:1234` `PermissionError: [Errno 1]` | Host macOS with LM Studio server running |
| Native macOS WindowServer GUI screenshots | `BLOCKED` | `screencapture -x` returned `rc=1: could not create image from display` | Interactive macOS desktop session with Screen Recording permission |
