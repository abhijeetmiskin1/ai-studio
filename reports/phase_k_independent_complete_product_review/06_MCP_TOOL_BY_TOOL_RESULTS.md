# Phase K — 06 MCP Tool-by-Tool Results (§7 Phase D)

Execution policy honoured: Phase K executed **no mutating/sensitive tool**. Fresh executions this phase = isolated hub syncs (colab/local-studio/shuttrr healthy; DDG `-32022` FAIL) + direct read-only HTTP dispatch checks for CAP-404. All other results are Layer-6 isolated-DB raw evidence, reviewed in file 02 and honestly scoped as prior evidence (not re-run per §3). Per-tool rows below; latency where measured.

## Native gateway tools (20) — prior isolated evidence, accepted

| Tool | Result (prior) | Notes |
|---|---|---|
| fs_list_dir / fs_read_file / fs_search | LIVE PASS | real reads vs temp fixtures |
| sqlite_query / sqlite_schema / sqlite_tables (3) | LIVE PASS | isolated DB |
| terminal_readonly | LIVE PASS | `rm_rf_obviously` honestly rejected `INVALID_ARGUMENTS` (probe-artifact line, counted in 21-line raw) |
| github repo_info / issues / commits / releases / read_file (5) | LIVE PASS 5/5 | live anonymous GitHub (python/cpython) |
| fetch_url | LIVE PASS | example.com len 890; ICC URL blocked by SSRF guard (honest) |
| extract_links | LIVE PASS | |
| web_search / news_search | BLOCKED `MISSING_API_KEY` | Brave credential absent — honest |
| browser_status | LIVE PASS | `backend_ready=true`, lifecycle `engine_not_wired`, node/npx/python-playwright present |
| browser_open_session | probe FAIL artifact | session JSON present, probe missed `sid` → navigate/close NOT RUN (not a product fail) |
| browser_navigate / browser_close | NOT RUN (cascade) | navigate additionally known-unwired honest (PD-QA-002 fix era) |

Count reconciliation: 15 PASS + 2 artifact-lines + 2 blocked + 2 not-run = 21 raw lines for 20 tools (file 02).

## local-studio (candidate MCP, 17 tools)

| Tool / group | Result | Evidence |
|---|---|---|
| 7 legacy reads (status/capabilities/whoami/models-list legacy, devices, requests…) | LIVE PASS (prior) + Phase K spot 200s | `GET /api/whoami|status|capabilities|models` 200 fresh |
| `list_unified_models` → `GET /api/v1/models` (`studio_mcp.py:392,455`) | **404 FAIL** | fresh direct HTTP 404 `unknown path` |
| `list_providers` → `GET /api/v1/providers` (`:395,457`) | **404 FAIL — permanent wrong path** | handler is `/api/v1/models/providers` (`v1_routes.py:100`) |
| get model by id → `/api/v1/models/{mid}` (`:460`) | 404 FAIL | fresh |
| route → `POST /api/v1/models/route` (`:462`) | 404 FAIL | fresh (v1 POST catch-all) |
| switch → `POST /api/v1/models/switch` (`:464`) | 404 FAIL | fresh |
| unload → `POST /api/v1/models/{mid}/unload` (`:555`) | 404 FAIL | fresh |
| 2 writes (load via jobs) | NOT TESTED — SAFETY | would write candidate DB; forbidden |

Six-tool CAP-404 set = above FAIL rows. Mechanism: PID 1166 started Dec 8; current `studio_api.py` (mtime Dec 10 12:06) contains v1 router, but running process predates it (404 body `"unknown path"` vs current source `"unknown v1 path"`, `studio_api.py:571,1035`). Restart = OWNER ACTION (forbidden to QA).

## External MCP servers

| Server | Tools | Tested | Result |
|---|---|---|---|
| mcp-colab | 1 | sync fresh PASS (449 ms, 2025-11-25); exec prior TIMEOUT | BLOCKED BY ENVIRONMENT (unpaired) |
| mcp-shuttrr | 20 | discovery PASS; exec refused (daemon down) | BLOCKED BY ENVIRONMENT |
| parallel-search | (search+fetch) | prior keyless LIVE PASS incl. cricket fixture | executes backend; MCP-approved=0 scratch → unexposed in UI path |
| playwright-browser-official | 25 | navigate+snapshot prior PASS; 23 untested | PARTIALLY WORKING |
| duckduckgo-mcp | — | **fresh handshake FAIL `-32022`** | BROKEN (PK-MCP-001) |
| brave-search-official | — | orphan row | REGISTERED BUT NOT EXECUTABLE |
| mcp-fetch-reference | — | install guard | NOT EXECUTABLE (by design) |

## Lifecycle checks (§5.4) — what Phase K could/couldn't verify

Verified fresh: discovery/identity (syncs), protocol negotiation (2026 + 2025-11-25 + 2025-06-18 all negotiated), unknown-path rejection (v1 404s — albeit wrong layer), error propagation (DDG error surfaced verbatim). Not re-verified (prior suite evidence): invalid-identity rejection, timeouts/cancellation, crash/restart, concurrent calls, permission rejection, approval grant+replay (suite-proven, file 08), audit durability (gateway path only — Swift path PK-SEC-001), duplicate/collision (78 unique, 0 dup prior). No destructive/external-write/financial tool was executed; permission enforcement for those classes was **not** independently live-probed this phase beyond suite evidence — stated plainly rather than inferred.
