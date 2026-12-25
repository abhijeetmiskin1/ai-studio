# Phase G.2 — 14 Browser, Web, Brave, GitHub

Live verification 2026-12-11 (isolated gateway path + direct presence probes).
No browser dependency installed (§2/§15); no credential read or entered.

## Browser (studio-browser) — honest unwired, lifecycle PASS

Full lifecycle executed live through the gateway (§09/§11 audit rows):

| Step | Result |
|---|---|
| `browser_status` | ok — `lifecycle_state:"engine_not_wired"`, `node_available:true`, `npx_available:true`, `python_playwright_available:false`, `active_sessions:0` |
| `browser_open_session` | ok — real ephemeral session created |
| `browser_navigate` (https://example.com/) | `ok:false, BROWSER_ENGINE_NOT_WIRED` — truthful; session manager has no Chromium engine; hint points to official Playwright MCP |
| `browser_navigate` (http://127.0.0.1:17802/) | `ok:false, SSRF_BLOCKED_IP` — SSRF checked before engine |
| `browser_close_session` | ok, tabs cleaned; repeat close → `SESSION_NOT_FOUND` |

Node v23.9.0 + npx + uvx exist on this host, but QA did not install/start
`playwright-browser-official` (forbidden to install; starting an engine the audit
did not configure would manufacture state). Live browsing via the official server
remains **NOT RUN**; the native path is honestly unwired and never fakes success.
This closes PD-QA-002's class of defect: `browser_navigate` cannot return ok:true
without an engine.

## Web fetch — LIVE PASS

`fetch_url` + `extract_links` against `https://example.com/` returned real title,
canonical/retrieved URLs, and parsed (empty-link) structure. Network path works.

## Web search (Brave) — BLOCKED BY ENVIRONMENT (honest)

| Check | Result |
|---|---|
| `web_search` / `news_search` via gateway | `ok:false, MISSING_API_KEY`, `retrieval_mode:"unavailable"` — no fabricated results |
| `BRAVE_API_KEY` in env | absent |
| Credential vault rows (canonical DB, read-only count) | **0** |

Owner-gated: entering a key would unblock; QA never types/reads secrets.

## GitHub — BLOCKED BY ENVIRONMENT (honest, cause proven)

All five tools returned `AUTH_OR_RATE_LIMIT` (HTTP 403). Root cause proven live:
unauthenticated `api.github.com/rate_limit` shows **0/60 remaining** for this IP;
no `GITHUB_TOKEN`/`GH_TOKEN` env; credential vault rows = 0. Handler maps 401/403
to the honest code and fabricates nothing. With an owner-supplied token these become
retestable; today they are environment-blocked, not product defects.

## Verdict

Browser honesty/lifecycle: **PASS**. Web fetch: **PASS LIVE**. Brave search:
**BLOCKED** (credential absent). GitHub: **BLOCKED** (quota exhausted + no token).
Zero false successes anywhere.
