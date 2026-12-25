# Live Integration Verification Results (Host Environment Probes)

**Date:** 2026-12-10  
**Policy:** Zero credentials printed, zero packages installed, zero daemons started or modified.

| Integration | Status | Independent Probe Result & Exact Blocker |
|---|---|---|
| **6.1 Brave Search** | `BLOCKED — CREDENTIAL NOT CONFIGURED` | `BRAVE_API_KEY` / `BRAVE_API_KEY_FILE` unset; `web_search_mcp.execute_web_search` returned `code=MISSING_API_KEY`; outbound network also blocked in sandbox. |
| **6.2 Public Web Fetch** | `BLOCKED` | `web_fetch_mcp.fetch_url("https://example.com")` failed with `code=DNS_RESOLUTION_FAILED` (`[Errno 8] nodename nor servname provided, or not known`). TCP `example.com:443` blocked by sandbox. |
| **6.3 GitHub MCP** | `BLOCKED` | `GITHUB_TOKEN` unset; outbound HTTPS blocked by sandbox (`studio-github` stdio protocol + 5 tools verified locally). |
| **6.4 Playwright & Browser** | `BLOCKED` | `node`, `npm`, `npx` = `None` on PATH; Python `playwright` absent; `browser_mcp.detect_browser_backend()` honestly reported `backend_ready=False`, `lifecycle_state="browser_runtime_unavailable"`. Live Chromium navigation not executed. |
| **6.5 Colab (`mcp-colab`)** | `BLOCKED` | `colab-mcp` exited `rc=1` in sandbox (local WebSocket bind blocked + requires interactive browser OAuth pairing). |
| **6.6 Shuttrr (`mcp-shuttrr`)** | `BLOCKED` | Stdio server initialized & exposed 20 tools (`rc=0`), but TCP `127.0.0.1:8484` returned `PermissionError: [Errno 1] Operation not permitted`. |
| **6.7 LM Studio (`:1234`)** | `BLOCKED` | TCP `127.0.0.1:1234` returned `PermissionError: [Errno 1] Operation not permitted`. Live model list, native tool calling, and JSON compat adapter against real LM Studio could not execute in this sandbox. |
