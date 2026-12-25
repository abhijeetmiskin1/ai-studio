# Complete Product Acceptance — 04 MCP Tool-by-Tool Results

Backend path executed live: `ToolGateway → (permission ∩ hub policy) → approval → MCPHub → real stdio/HTTP server → normalized result → dual audit (agent_tool_executions + mcp_audit_log)`. Isolated temp DBs only. Raw: `raw_test_results/phaseC*.txt`, `native20_run.txt`.

## Native 20 (gateway built-ins) — re-verified fresh
LIVE PASS (15): fs_list_dir, fs_read_file, fs_search_files, sqlite_list_tables, sqlite_describe_table, sqlite_query_readonly, terminal_run_readonly (+honest enum reject = INVALID_ARGUMENTS, probe artifact "FAIL"), browser_status, browser_open_session (probe read wrong field; direct retest PASS), browser_close_session (direct PASS), fetch_url, extract_links, github_repo_info, github_read_file, github_list_issues, github_list_commits, github_list_releases (5/5 — anonymous quota recovered vs G.2).
BLOCKED (2): web_search, news_search → `MISSING_API_KEY` honest (BRAVE_API_KEY absent everywhere; vault 0 rows).
NOT EXECUTABLE BY DESIGN (1): browser_navigate → `BROWSER_ENGINE_NOT_WIRED` honest (session manager has no engine; message correctly directs to Playwright MCP).

## local-ai-studio exposed 17 — safe reads executed
PASS (7): list_capabilities, get_model_status (models:[] honest, server OFF), get_resource_status, list_jobs, compute_providers, compute_quota, compute_jobs.
FAIL — PRODUCT DEFECT (5→ server returns API `404 unknown path`): list_providers, list_unified_models, list_devices, list_requests, model_detail (+route_model with task arg). Gateway surfaces TOOL_ERROR honestly. **CAP-404 cluster — root cause CLOSED (2026-12-11 probe, `raw_test_results/phaseC6_cap404_rerun.txt`):**
- Authenticated direct HTTP: `/api/v1/models|providers|models/providers|devices|requests` → 404 `{"error":"unknown path"}` (the LEGACY catch-all), while `/api/status|capabilities|whoami` → 200. Current source's v1 branch says `"unknown v1 path"` (`studio_api.py:568-575`) — the live process never reaches it. **Mechanism: version skew.** API PID 1166 started 2026-12-08 22:08; `studio_api.py` mtime 12-10 12:06, `v1_routes.py` 12-10 12:42, candidate server 12-10 22:25. The running API simply has no v1 router. Restart = owner-gated (kills a live service); not executed.
- Independent permanent bug (survives any restart): candidate calls `GET /api/v1/providers` (`studio_mcp.py:395,457`); handler defines `/api/v1/models/providers` (`v1_routes.py:100`). list_providers can never succeed until fixed.
- Correct-schema retest: `get_job{id:nonexistent}` / `wait_job{id}` → honest server `404 not found` TOOL_ERROR (schema now executed; not-found honest, NOT a defect). model_detail/list_unified_models/route_model → `APPROVAL_REQUIRED` in this DB (policy prompt) — dispatch-level result already proven 404. unload_model (`/api/v1/models/{id}/unload`) same skew class, NOT EXECUTED (write; nothing loaded anyway).
NOT EXECUTED — WRITE CLASS (safety): compute_submit, compute_cancel (approval-gated writes; submission would create real compute job — not run).
Approval lifecycle LIVE-PROVEN: prompt policy → `APPROVAL_REQUIRED` (zero dispatch) → `create_pending_approval` token → execute ok → replay `APPROVAL_REPLAY_OR_INVALID`. Dual audit rows present every call.

## shuttrr 20 — daemon down
Discovery 20/20 live. Executed reads (get_memory, get_settings, list_catalog, list_models, list_requests, shuttrr_status): all honest `TOOL_ERROR` "Shuttrr is not running at 127.0.0.1:8484 (Connection refused)". Writes (submit/load/download/cancel…) NOT EXECUTED (daemon down + safety). Status: REGISTERED BUT NOT EXECUTABLE — BLOCKED — ENVIRONMENT (daemon off).
## colab-mcp 1 — open_colab_browser_connection: TIMEOUT 30s honest (no pairing/session). BLOCKED — ENVIRONMENT.
## parallel-search 3 — web_search PASS live keyless (cricket objective returned ICC CWC27 schedule result, 2.4s); web_fetch PASS (example.com); send_feedback NOT TESTED (external write). Requires approval act (isolated DB only in QA).
## playwright-browser-official 25 — browser_navigate PASS live (example.com title; ICC news → 403 Access Denied honest page state); browser_snapshot PASS. Remaining 23 NOT TESTED individually (same live engine proven; destructive/evaluate/upload classes restricted).
## duckduckgo-mcp — sync FAIL: server speaks 2026-07-28 only; hub requests 2025-11-25 → handshake rejected (-32022). 0 tools. FAILED — PRODUCT DEFECT (protocol negotiation).
## Lifecycle/error handling (backend): INVALID_TOOL_IDENTITY, UNKNOWN_SERVER, UNKNOWN_TOOL, INVALID_ARGUMENTS (additionalProperties + enum) all correct + audited; timeout honest (colab 30s); no fake ok anywhere.
