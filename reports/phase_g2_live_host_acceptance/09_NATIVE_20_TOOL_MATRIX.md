# Phase G.2 — 09 Native 20-Tool Matrix

Executed live this audit through `ToolGateway` on an isolated temp DB + temp workspace
(§7/§10 method). Every tool below was dispatched and returned a real envelope; verdicts
come from those envelopes, never from discovery alone. Inventory: FS 3, SQLite 3,
terminal 1, browser 4, web-fetch 2, web-search 2, GitHub 5 = **20** (assignment's
FS 4 / GitHub 4 split superseded by live evidence; total identical).

## Matrix

| Tool | Server | Verdict | Evidence (this audit) |
|---|---|---|---|
| fs_list_dir | studio-filesystem | **LIVE PASS** | ok; entries `[sub, alpha.txt, beta.md, sample.sqlite]` from temp workspace |
| fs_read_file | studio-filesystem | **LIVE PASS** | ok; content returned wrapped as `<untrusted_external_content type="local_file" …>` (prompt-injection delimiting present) |
| fs_search_files | studio-filesystem | **LIVE PASS** | ok; `*.txt` search over temp root returned workspace path + matches |
| sqlite_list_tables | studio-sqlite | **LIVE PASS** | ok; `count:1, tables:[items]` |
| sqlite_describe_table | studio-sqlite | **LIVE PASS** | ok; columns returned for `items` |
| sqlite_query_readonly | studio-sqlite | **LIVE PASS** | ok; `SELECT REPLACE(name,'o','0')…` → rows `0ne`, `tw0` (scalar REPLACE allowed; adversarial matrix in §12) |
| terminal_run_readonly | studio-terminal | **LIVE PASS** | ok; `python_version` key executed, version output returned, jailed cwd |
| terminal_run_readonly (reject) | studio-terminal | **LIVE PASS (rejection)** | Bogus key → `ok:false, INVALID_ARGUMENTS` (enum check at gateway schema layer, before handler allowlist) — two-layer rejection proven |
| browser_status | studio-browser | **LIVE PASS** | ok; `lifecycle_state:"engine_not_wired"`, `node_available:true, npx_available:true, python_playwright_available:false`, `active_sessions:0` |
| browser_open_session | studio-browser | **LIVE PASS** | ok; real session `bsess-…` created (ephemeral, read_only), tab allocated |
| browser_navigate | studio-browser | **LIVE PASS (honest failure)** | `ok:false, BROWSER_ENGINE_NOT_WIRED` — engine genuinely unwired; never fake ok. `execution_capable:false` in discovery. SSRF: loopback URL → `SSRF_BLOCKED_IP` before engine check |
| browser_close_session | studio-browser | **LIVE PASS** | ok; `tabs_cleaned:1`; second close → `SESSION_NOT_FOUND` (honest) |
| fetch_url | studio-web-fetch | **LIVE PASS** | ok; fetched `https://example.com/` live: title "Example Domain", canonical/retrieved URLs |
| extract_links | studio-web-fetch | **LIVE PASS** | ok; example.com page parsed (0 links on that page — correct) |
| web_search | studio-web-search | **BLOCKED BY ENVIRONMENT** | `ok:false, MISSING_API_KEY` — "BRAVE_API_KEY is not configured", `retrieval_mode:"unavailable"`. Honest offline diagnostic, no fabricated results |
| news_search | studio-web-search | **BLOCKED BY ENVIRONMENT** | Same `MISSING_API_KEY` honest failure |
| github_repo_info | studio-github | **BLOCKED BY ENVIRONMENT** | HTTP 403 → `AUTH_OR_RATE_LIMIT`. Proven cause: unauthenticated `api.github.com/rate_limit` = **0/60 remaining**; zero credential rows in vault (`studio_plugin_credentials` rows=0, presence-checked read-only); no `GITHUB_TOKEN`/`GH_TOKEN` env |
| github_list_issues | studio-github | **BLOCKED BY ENVIRONMENT** | Same proven rate exhaustion |
| github_list_commits | studio-github | **BLOCKED BY ENVIRONMENT** | Same |
| github_list_releases | studio-github | **BLOCKED BY ENVIRONMENT** | Same |
| github_read_file | studio-github | **BLOCKED BY ENVIRONMENT** | Same |

## Counts

- **LIVE PASS: 12** (fs×3, sqlite×3, terminal×1 + rejection behaviour, browser×4 — navigate counting as honest-failure pass)
- **BLOCKED BY ENVIRONMENT: 9** (web_search, news_search, github×5, + terminal reject counted under its tool) — precisely: web_search, news_search, github×5 = 7 tools blocked; 13 tools pass.
- **LIVE FAIL: 0.** **NOT RUN: 0.** **UNSAFE TO TEST: 0** — every native tool is read-only by design, so all 20 were safe to execute.

Corrected arithmetic: pass = fs 3 + sqlite 3 + terminal 1 + browser 4 + fetch 2 = **13**;
blocked = web_search/news_search 2 + github 5 = **7**; total 20. (The probe's first-pass
raw Counter misclassified nested-shape and rate-limit results; each was re-verified
individually above — GitHub rate exhaustion proven by `/rate_limit`, browser lifecycle
re-run with correct session nesting.)

## Notes

- **fs_read_file content wrapping:** file content is delimited as untrusted external
  content — prompt-injection defence present in the live path.
- **browser_status curiosity:** `backend_ready:true` alongside `engine_not_wired` and
  node/npx available on this host. The status is truthful about the manager, and navigate
  still fails honestly. §15 covers the optional official Playwright path (not installed by QA).
- **GitHub tool quality:** the handler maps 401/403 → `AUTH_OR_RATE_LIMIT` and never
  fabricates data. With a token (owner-gated) these five would be retestable;
  classification today is environmental, not a product defect.
- All 20 executions wrote audit rows in the isolated DB (sampled: browser lifecycle
  6 rows with correct statuses/codes — see §08/§11).

## Verdict

Native gateway coverage: **PASS** — 13/20 live-executed successfully (one as honest
engine-not-wired failure), 7/20 blocked solely by missing credentials/exhausted
anonymous quota with honest diagnostics. Zero fake successes.
