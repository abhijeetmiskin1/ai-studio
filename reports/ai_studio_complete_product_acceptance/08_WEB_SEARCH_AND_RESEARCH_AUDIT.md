# Complete Product Acceptance — 08 Web Search, Browsing & Research Audit

Backend (gateway→hub→real server) live-executed on isolated DBs; UI legs NOT VERIFIED (screen locked, see 10). Raw: `raw_test_results/phaseC3_run.txt`, `phaseC5_run.txt`, `phaseF_cricket_weather.txt`, `native20_run.txt`.

## Search capability (3 distinct engines — do not conflate)
| Engine | Path | Result | Classification |
|---|---|---|---|
| Native web_search/news_search (Brave) | gateway built-in → Brave API | `MISSING_API_KEY` honest failure (BRAVE_API_KEY absent in env & vault 0 rows) | BLOCKED — AUTHENTICATION REQUIRED |
| Parallel Search MCP (`parallel-search`) | gateway→hub→`search.parallel.ai/mcp` (streamable HTTP) | **PASS keyless**: `web_search` 2.4–2.6s, `web_fetch` PASS. Requires owner approval act before first sync (correct refusal proven); product scratch registry does NOT have it installed | IMPLEMENTED BUT NOT EXPOSED (product) / FULLY VERIFIED (backend path) |
| DuckDuckGo MCP (`duckduckgo-mcp`) | uvx stdio | sync FAIL handshake: server speaks protocol 2026-07-28 only, hub requests 2025-11-25 (-32022). 0 tools | FAILED — PRODUCT DEFECT (protocol negotiation) |

## Mandatory cricket scenario (assignment Part 7) — Workflow B backend leg
Query: *"Find the next scheduled India vs Pakistan international cricket match. Verify tournament, date, venue, match format, official source."*

Capability chain honestly executed: Parallel `web_search` (objective + queries) → official ICC result → Parallel `web_fetch` of the ICC page with extraction objective → independent second-source search (Business Standard corroboration).

**Verified answer (from official ICC source, retrieved live):**
- **Fixture CONFIRMED**: India-Pakistan, ICC Men's Cricket World Cup 2027 (ODI format), **10 October 2027, Johannesburg** (South Africa). ICC groups: India & Pakistan both Group A.
- Official source: `https://www.icc-cricket.com/news/fixture-schedule-announced-for-icc-men-s-cricket-world-cup-2027`, publish_date 2026-10-01. Exact ICC text: *"The much-anticipated India-Pakistan match will be played on October 10 in Johannesburg"*; tournament begins 2 Oct (Super Series, Windhoek), group stage 7 Oct Cape Town (Australia v India), Final 21 Nov Johannesburg.
- Independent corroboration: Business Standard (pub 2026-10-02) — "IND vs PAK match date and time" section, same Group A draw.
- Honest negatives: native `fetch_url` on ICC → `SSRF_DNS_PRIVATE` (guard blocks; possibly over-broad for this host); ESPN → HTTP 403; Playwright → 403 Access Denied page (honest page state). No bypass attempted; Parallel hosted extraction is the working route.

**Workflow B verdict (backend): PASS with citations. UI leg: NOT VERIFIED — BLOCKED — ENVIRONMENT (locked screen; the in-app agent's scoped-17 tool set as captured in screenshot 000 contains no web-search tool, so the UI answer would likely have been the honest "cannot browse" seen in the owner's own session — an exposure gap, see 16).**

## Other research probes
- Weather (Mumbai, live): PASS via Parallel — weather.com observed 2026-12-11 01:30 UTC haze 77°F; corroborated by aqi.in/weather15 (24–26°C, smoky haze). Multi-source consistent.
- Fetch/link extraction (native): `fetch_url` example.com PASS; `extract_links` PASS (native20 matrix).
- Tech/news multi-source (Workflow A backend leg): search+fetch+citation mechanics proven by cricket+weather; full "latest local AI models" research brief NOT separately executed backend — classified PARTIALLY WORKING (mechanics FULLY VERIFIED, brief NOT TESTED).

## Browsing (Playwright official MCP)
`browser_navigate` PASS live real Chromium (example.com → "Example Domain"; icc-cricket.com → honest 403 page state); `browser_snapshot` PASS. Native in-app `browser_navigate` honestly `BROWSER_ENGINE_NOT_WIRED` (PD-QA-002 fix holds). 23/25 Playwright tools not individually executed (same engine; evaluate/upload/drop classes safety-restricted).
