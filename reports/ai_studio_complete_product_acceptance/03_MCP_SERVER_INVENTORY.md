# Complete Product Acceptance — 03 MCP Server Inventory

Method: dynamic enumeration from 3 sources reconciled — (a) hub seed config `candidate/config/mcp_servers.json` (4 servers), (b) product scratch registry `mcp_servers` (10 rows), (c) catalogue (`integrations/plugins/catalogue.json`, 12 plugins). Live sync/execution on isolated temp DBs via `/tmp/l6_phaseC*.py` (raw results in `raw_test_results/phaseC*.txt`). No protected DB touched.

| Server ID | Name | Transport | Config source | Live tools (`tools/list`) | Resources/Prompts | Product scratch state | Verdict |
|---|---|---|---|---|---|---|---|
| mcp-local-studio | local-ai-studio | stdio `/usr/bin/python3 -I …/candidate/studio_mcp.py` | seed + scratch + catalogue | **17** (36 defined; scope-filtered) | 4 / 3 | approved=1 enabled=1 | CONNECTED BUT PARTIALLY FAILING (5 tools 404, see 04) |
| mcp-shuttrr | shuttrr | stdio | seed (+config) | 20 | 0 / 0 | NOT in scratch registry | REGISTERED BUT NOT EXECUTABLE (daemon :8484 down; honest errors) |
| mcp-colab | colab-mcp | stdio binary | seed (+config) | 1 | 0 / 0 | NOT in scratch registry | CONNECTED BUT FAILING (connect timeout 30s, no signed-in Chrome tab) |
| mcp-duckduckgo | duckduckgo-mcp-server (uvx) | stdio | candidate config only | 0 — handshake rejected | — | absent | FAILED — PRODUCT DEFECT (protocol 2026-07-28 vs hub 2025-11-25) |
| studio-web-fetch | Web Reader & Fetch | stdio | scratch + catalogue | 2 (native handlers mirror) | 0/0 | approved/enabled | FULLY VERIFIED (backend path) |
| studio-web-search | Web Search (Brave) | stdio | scratch + catalogue | 2 | 0/0 | approved/enabled | BLOCKED — AUTHENTICATION REQUIRED (no key; honest MISSING_API_KEY) |
| studio-github | GitHub Inspector | stdio | scratch + catalogue | 5 | 0/0 | approved/enabled | FULLY VERIFIED unauthenticated (quota recovered; 5/5 live) |
| studio-filesystem | Controlled Workspace FS | stdio | scratch + catalogue | 3 | 0/0 | approved/enabled | FULLY VERIFIED |
| studio-terminal | Controlled Terminal | stdio | scratch + catalogue | 1 | 0/0 | approved/enabled | FULLY VERIFIED (allowlist reject honest) |
| studio-sqlite | SQLite Inspector | stdio | scratch + catalogue | 3 | 0/0 | approved/enabled | FULLY VERIFIED |
| studio-browser | Browser Session & SSRF Guard | stdio | scratch + catalogue | 4 | 0/0 | approved/enabled | PARTIALLY WORKING (lifecycle live; navigate honestly BROWSER_ENGINE_NOT_WIRED) |
| parallel-search | Parallel Search MCP | streamable_http `https://search.parallel.ai/mcp` | catalogue only | 3 (after isolated-DB approval) | 0/0 | NOT installed in product | IMPLEMENTED BUT NOT EXPOSED (works when approved; product needs owner approval act) |
| playwright-browser-official | Playwright MCP | stdio `npx @playwright/mcp@latest --headless` | catalogue + scratch rows | 25 (after approval) | 0/0 | installed, approved=0 enabled=0 | PARTIALLY WORKING (navigate/snapshot live when approved; not approved in product) |
| brave-search-official | Brave Search MCP (official) | stdio `npx @brave/brave-search-mcp-server` | scratch registry ONLY | — | — | approved=0 enabled=0; **not in catalogue** (install: "not found in catalogue") | REGISTERED BUT NOT EXECUTABLE (orphan row; needs BRAVE_API_KEY regardless) |
| mcp-fetch-reference | MCP Reference Fetch | stdio | catalogue only | — | — | not installed; permission row only | BLOCKED BY GUARD (UNHARDENED_OR_DEPRECATED_PLUGIN — live-proven) |

Discovery latency: local syncs 20–140 ms; Parallel 3.5 s; Playwright 1.0–13.9 s (npx cold).
UI exposure: Plugins & Integrations shows 11 plugins · 3 MCP (stale count vs 12 catalogue/10 registry — see 09). Swift UI Chat path uses its own MCPToolBridge (direct stdio), separate from Python hub above.
