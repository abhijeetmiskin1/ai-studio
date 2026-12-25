# AI Studio 1.7.0 — Phase G Executive Summary
**Audit Mode:** Strict Read-Only Independent Architecture, Functional, Security & Product Evaluation  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio` (`main` @ `df112617da5d16e1fc96e7cad2eceb5709fe63aa`)  
**Candidate App:** `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app` (SHA-256: `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`)  
**Audit Date:** 2026-12-10

## Product-Level Verdict

**`PARTIAL — PROMISING CORE, NEEDS CLEANUP AND LIVE VERIFICATION`**

## Executive Dashboard

| Metric | Verified Result | Notes |
|---|---|---|
| Total MCP Servers Inventoried | **14** | 7 native `studio-*` + `mcp-local-studio` + `local-ai-studio` (duplicate) + `mcp-shuttrr` + `mcp-colab` + 3 external catalogue manifests |
| Runnable Local stdio Servers Verified | **10 / 14** | All 7 `studio-*`, `mcp-local-studio`, `local-ai-studio`, `mcp-shuttrr` start in 23–48 ms and speak valid JSON-RPC 2.0 |
| Unique Active Tools Discovered (excl. duplicate) | **76** (+4 resources, +3 prompts) | 20 (`studio-*`) + 36 (`mcp-local-studio`) + 20 (`mcp-shuttrr`); +31 drifted duplicate in `studio_mcp.py`; +8 external catalogue |
| Tools Exposed by `ToolGateway` (`BUILTIN_TOOL_DEFS`) | **14 / 76 (18.4%)** | **CRITICAL:** `ToolGateway.execute_tool()` cannot dispatch ANY `mcp__*` tool discovered from `MCPHub` (returns `UNKNOWN_TOOL`) |
| Tools Verified End-to-End Offline | **12** (+1 resource, +3 prompts) | `studio-filesystem` (3), `studio-sqlite` (3, 2 w/ edge defects), `studio-terminal` (1), `studio-browser` (3 state/status only), `studio://openapi`, 3 prompts |
| Tools Explicitly Failed / Unwired | **1** (`browser_navigate`) | `studio-browser` has no attached Chromium/Playwright engine (`_engine_not_wired`) |
| Tools Blocked by Environment (Honest `BLOCKED`) | **63** (local) + **8** (external) | Sandbox blocks loopback TCP (`17802`/`8484`/`1234`), outbound DNS/TCP, `node`/`npx`/`uvx`, `BRAVE_API_KEY`, WindowServer |
| Critical Architectural Defects Confirmed | **4** | (1) `ToolGateway` `UNKNOWN_TOOL` on all `MCPHub` tools; (2) 6/20 native tools omitted from `ToolGateway`; (3) Dual policy/audit drift; (4) `studio-browser` unwired engine |
| Medium Implementation Defects Confirmed | **4** | (1) Drifted duplicate `studio_mcp.py` (31 vs 36 tools); (2) `sqlite_query_readonly` blocks scalar `REPLACE()`; (3) `sqlite_describe_table` silent empty on missing table; (4) Stale `v1.5.35` server strings |
| DB-Safe Regression Suites Passed | **5 / 5 (201 passed, 0 failed)** | `E.1` (59), `E` (49), `D red-team` (10), `calc_cases` (41), `AIStudio --unit-tests` Phase F.2 (42) |
| Production & Candidate DB Integrity | **100% UNCHANGED** | `registry/studio.db` (`9734a341...`) & `candidate/registry/studio.db` (`58beee44...`) byte-for-byte verified |
| Native Swift Subprocess Hardening (`QA-F1-001`) | **VERIFIED** | `42/42` Swift unit tests pass on Phase F.2 binary; 128 KB stderr deadlock eliminated |
| macOS App Sandbox / Code Signing | **AD-HOC, NO APP SANDBOX** | Application-level jails/SSRF/policies are strong, but OS-level macOS App Sandbox entitlements are absent |
| Interactive macOS GUI Acceptance | **BLOCKED (Headless Sandbox)** | `screencapture` returns `rc=1` (no WindowServer access) |
| Live External/Daemon Integration Verification | **BLOCKED (Offline Sandbox)** | Loopback daemons (`17802`, `8484`, `1234`) & external APIs (Brave, GitHub, Web) require host execution |

## Core Answers to Phase G Mission

1. **Which MCP servers are genuinely useful?**  
   `studio-filesystem`, `studio-sqlite`, `studio-web-fetch`, `studio-web-search`, `studio-github`, `mcp-local-studio` (36-tool platform control plane), and `mcp-shuttrr` (optional media engine). `studio-terminal` is secure but too narrow (5 fixed commands).
2. **Which individual tools actually work?**  
   Offline verified: `fs_list_dir`, `fs_read_file`, `fs_search_files`, `sqlite_list_tables`, `sqlite_describe_table` (minor missing-table quirk), `sqlite_query_readonly` (blocks `REPLACE()`), `terminal_run_readonly`, `browser_status`, `studio://openapi`, and all 3 `mcp-local-studio` prompts. All network/daemon tools fail honestly with structured error codes (`MISSING_API_KEY`, `DNS_RESOLUTION_FAILED`, `NETWORK_UNAVAILABLE`, unreachable loopback).
3. **Which tools are broken, misleading, redundant, incomplete, or unnecessary?**  
   - **Broken/Misleading:** `studio-browser` (`browser_navigate` has no wired browser engine even if Playwright is installed, and `browser_open_session`/`browser_close_session` are omitted from `ToolGateway`).
   - **Broken Dispatch Bridge:** All 56+ dynamically discovered `MCPHub` tools (`mcp__mcp-local-studio__*`, `mcp__mcp-shuttrr__*`) are advertised by `ToolGateway.discover_tools()` but rejected by `ToolGateway.execute_tool()` with `UNKNOWN_TOOL`.
   - **Redundant/Drifted:** `local-ai-studio` (`integrations/mcp/studio_mcp.py`, 31 tools) duplicates `mcp-local-studio` (`candidate/studio_mcp.py`, 36 tools); `brave-search-official` duplicates `studio-web-search`; `mcp-fetch-reference` is unhardened and inferior to `studio-web-fetch`.
4. **What must be fixed before production readiness?**  
   (1) Wire `ToolGateway.execute_tool()` to dispatch `mcp__<server_id>__<tool_name>` via `MCPHub` with unified policy/audit; (2) expose the 6 omitted native tools or route all native tools through one registry; (3) consolidate `studio_mcp.py` and retire `local-ai-studio`, `brave-search-official`, `mcp-fetch-reference`, and the `studio-browser` shim; (4) fix the 2 `studio-sqlite` edge defects; (5) execute live host GUI + daemon + external API acceptance outside the sandbox.
