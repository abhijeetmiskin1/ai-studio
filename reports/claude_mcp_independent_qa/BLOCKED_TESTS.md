# Blocked Tests Inventory (Independent MCP QA)

Every test below was attempted or verified against environment prerequisites and classified **BLOCKED** rather than manufactured as passed.

| # | Blocked Test / Gate | What Was Attempted | Exact Reason Blocked | Owner Action Required? | Exact Safe Next Step |
|---|---|---|---|---|---|
| 1 | `studio-web-search` live Brave query | Stdio `tools/call(web_search)` | `MISSING_API_KEY` (`BRAVE_API_KEY` unset) + outbound sockets restricted in sandbox | Yes | Export `BRAVE_API_KEY` on desktop (or store in Keychain) and run read-only `web_search`. |
| 2 | `studio-web-fetch` live public HTTPS fetch | Stdio `tools/call(fetch_url)` to `https://modelcontextprotocol.io/introduction` | Outbound DNS/sockets blocked in sandbox | Yes | Run `fetch_url` on networked macOS desktop. |
| 3 | `studio-github` live GitHub API read | Stdio `tools/call(github_repo_info)` for `modelcontextprotocol/specification` | `NETWORK_UNAVAILABLE` (`Errno 8`) in sandbox | Yes | Run read-only `github_repo_info` on networked desktop. |
| 4 | `playwright-browser-official` & `brave-search-official` | Checked `npx` / `node` on PATH | `node` and `npx` not installed (`NOT_FOUND`) | Yes | Install Node.js LTS (`>=20`) + Chromium if live Playwright browser automation is desired. |
| 5 | `mcp-fetch-reference` | Checked `uvx` on PATH | `uvx` not installed (`NOT_FOUND`) | Optional | Install `uv` only if third-party reference fetch server is needed (native `studio-web-fetch` already provides SSRF-hardened fetch). |
| 6 | `mcp-colab` live browser pairing & notebook session | Spawned `colab-mcp -l ...` via stdio | Exited `rc=1` in sandbox (local WebSocket bind / interactive browser pairing blocked) | Yes | Launch `AI Studio` on interactive desktop, pair Colab extension in browser, and verify `ColabConnectionState.notebookSessionAvailable`. |
| 7 | `mcp-shuttrr` live `:8484` daemon status | Stdio `tools/call(shuttrr_status)` | Shuttrr daemon not running / loopback `:8484` blocked in sandbox | Yes | Start Shuttrr daemon on desktop and re-run `shuttrr_status`. |
| 8 | Live LM Studio `:1234` model E2E & macOS GUI tour | Checked `:1234` and WindowServer availability | Sandbox blocks loopback sockets and has no GUI WindowServer | Yes | Launch LM Studio `:1234` and `open "native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app"` on desktop. |
