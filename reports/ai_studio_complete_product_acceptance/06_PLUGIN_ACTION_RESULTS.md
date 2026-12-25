# Complete Product Acceptance — 06 Plugin Action Results

| Plugin | Actions tested live (backend) | Passed | Blocked | Verdict |
|---|---|---|---|---|
| studio-web-fetch | fetch_url, extract_links | 2/2 | — | FULLY VERIFIED (backend) |
| studio-web-search | web_search, news_search | 0 | 2 (MISSING_API_KEY honest) | BLOCKED — AUTHENTICATION REQUIRED |
| parallel-search | web_search, web_fetch (isolated approval) | 2/2 | send_feedback not tested (write) | IMPLEMENTED BUT NOT EXPOSED in product (needs owner approve) |
| duckduckgo-mcp | sync/handshake | 0 | protocol reject | FAILED — PRODUCT DEFECT |
| studio-github | 5 reads | 5/5 | — | FULLY VERIFIED (unauthenticated) |
| studio-filesystem | 3 reads (jailed temp workspace) | 3/3 | — | FULLY VERIFIED |
| studio-terminal | allowlisted run + reject | 2/2 | — | FULLY VERIFIED |
| studio-sqlite | 3 reads | 3/3 | — | FULLY VERIFIED |
| local-ai-studio | 12 reads attempted | 7 pass, 5 CAP-404 fail | 2 writes safety-skipped | PARTIALLY WORKING |
| studio-browser | status/open/close live; navigate unwired honest | 3 + 1 honest | — | PARTIALLY WORKING |
| playwright-browser-official | navigate, snapshot (isolated approval) | 2 | 23 not individually tested | PARTIALLY WORKING (approved only in QA DB) |
| brave-search-official | install | — | not in catalogue | REGISTERED BUT NOT EXECUTABLE |
| mcp-fetch-reference | install | — | UNHARDENED guard | BLOCKED BY GUARD (correct) |

Auth presence (no values read): vault `studio_plugin_credentials` = 0 rows; BRAVE_API_KEY / GITHUB_TOKEN / PARALLEL_API_KEY absent from QA env. GitHub reads succeed unauthenticated today (rate_limit recovered) — authenticated paths NOT VERIFIED.
UI execution legs (Install/Uninstall buttons, Connected Accounts entry): NOT VERIFIED — screen locked (see 10).
