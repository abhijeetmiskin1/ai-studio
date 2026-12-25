# Phase M — 05 MCP Acceptance

**Evidence:** `raw/09_mcp_and_plugin_isolated_e2e.txt`, `raw/10_live_host_acceptance.txt`, `raw/11_live_streaming_and_real_mcp.txt`, `raw/13_live_parallel_e2e_and_ddg.txt`

## 1. Per-Server Live & Isolated Acceptance Matrix

| Server ID | Transport | Protocol Negotiated | Discovered / Approved | Live Sync | Tools Count | Execution Status | Notes & Limitations |
|---|---|---|---|---|---:|---|---|
| `parallel-search` | `streamable_http` (`https://search.parallel.ai/mcp`) | `2025-11-25` | Yes / Yes | **PASS LIVE** (`1835–2065 ms`) | 3 (`web_search`, `web_fetch`, `send_feedback`) | Schema-validated via `ToolGateway` (`INVALID_ARGUMENTS` enforced on missing `search_queries`) | Keyless live web search works today |
| `mcp-local-studio` (`local-ai-studio`) | `stdio` (`candidate/studio_mcp.py`) | `2026-07-28` | Yes / Yes | **PASS** (isolated) | 36 defined (17 default-scoped) | **PASS** (`L-API-07` 8/8 v1 tools E2E) | Scope-filtered by `/api/v1/whoami` when connected to live token |
| `mcp-shuttrr` | `stdio` (`shuttrr_mcp.py`) | `2025-06-18` | Yes / Yes | **PASS** (isolated) | 20 | Isolated protocol verified | Requires external `SHUTTER_URL` / `SHUTTER_API_KEY` for remote Shutter calls |
| `mcp-colab` | `stdio` (`colab-mcp`) | `2025-11-25` | Yes / Yes | **PASS LIVE** (`1082 ms`) | 1 (`open_colab_browser_connection`) | Honest timeout/unpaired until user pairs browser tab | Blocked in offline sandbox (socket bind), succeeds on unrestricted host (`P4-10`) |
| `duckduckgo-mcp` | `stdio` (`uvx duckduckgo-mcp-server`) | `2026-07-28` (automated mock) | Yes / Yes | **TIMED OUT LIVE (45s)** | 2 (mock) / 0 (live timeout) | **Automated `L-MCP-01..08` PASS; Live `uvx` TIMED OUT** | `hub.py` PATH fix resolved `/opt/homebrew/bin/uvx` (no longer `ENOENT`), but live `uvx duckduckgo-mcp-server` timed out at 45s. Disclosed as open external/live issue; use `parallel-search` instead. |

## 2. Phase M Root-Cause Fix in `integrations/mcp/hub.py`

During live testing, `MCPHub` failed with `[Errno 2] No such file or directory: 'uvx'` under minimal-PATH environments because `subprocess.Popen` resolves `cmd[0]` against the parent `PATH` rather than `env["PATH"]`. Added `_resolve_stdio_cmd()` and Homebrew/local PATH augmentation (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`) in `hub.py`, matching `MCPStdioClient.resolveExecutablePath` in Swift.
