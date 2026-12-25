# Phase F — Blocked Tests Register

Every item below is genuinely **`BLOCKED`** by the current sandbox environment (never converted into a pass).

| Area | Exact Blocker | Observed Error / Evidence | Required Host Action |
|---|---|---|---|
| **Native GUI Launch & Acceptance (15 UI features)** | Headless WindowServer sandbox | `screencapture -x /tmp/phase_f_probe.png` -> `could not create image from display` (`rc=1`) | Launch `.app` on host macOS desktop and capture real screenshots in `reports/phase_f_host_acceptance/gui/` |
| **Brave Search (`studio-web-search`)** | Credential unset + outbound network blocked | `BRAVE_API_KEY: UNSET`; `web_search` -> `MISSING_API_KEY`; `DNS Errno 8` / `TCP Errno 1` | Configure `BRAVE_API_KEY` on host and run read-only live query |
| **Public HTTPS Fetch (`studio-web-fetch`)** | Outbound TCP/DNS blocked | `1.1.1.1:443` -> `PermissionError: [Errno 1]`; `example.com` -> `gaierror: [Errno 8]` | Run read-only `fetch_url` against `https://example.com` on host |
| **GitHub (`studio-github`)** | Credential unset + outbound network blocked | `GITHUB_TOKEN: UNSET`; `github_repo_info` -> `NETWORK_UNAVAILABLE` | Configure `GITHUB_TOKEN` (or test unauthenticated public repo) on host |
| **Playwright & Chromium (`studio-browser`)** | External runtime absent | `which node/npm/npx` -> `None`; `browser_status` -> `browser_runtime_unavailable` | Verify Node/npx/Playwright/Chromium on host and run headless navigation + screenshot |
| **Colab Pairing (`mcp-colab`)** | Headless sandbox; no browser OAuth / WS bind | Binary exists (`candidate/environments/mcp/colab-mcp/bin/colab-mcp`), pairing blocked | Launch `colab-mcp` on host with authenticated browser session |
| **Shuttrr (`mcp-shuttrr` live backend)** | Loopback TCP blocked | `127.0.0.1:8484` -> `PermissionError: [Errno 1]` | Verify Shuttrr service health at `127.0.0.1:8484` and run read-only `shuttrr_status` on host |
| **LM Studio (`127.0.0.1:1234`)** | Loopback TCP blocked | `127.0.0.1:1234` -> `PermissionError: [Errno 1]` | Start LM Studio on host, verify `/v1/models`, chat completion, tool calling through gateway, and fallback |
