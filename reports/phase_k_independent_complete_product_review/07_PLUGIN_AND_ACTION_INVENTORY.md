# Phase K — 07 Plugin & Action Inventory (§8 Phase E)

Catalogue = 12 plugins (file 05). Distinctions enforced: catalogue → installed (`studio_plugins`) → connected (MCP approval/enabled) → authenticated → discovered → executed → external success. No credential values read; presence-only counts: canonical `studio_plugin_credentials` **0 rows**, `studio_plugin_permissions` 13 rows, install-history 15; scratch credentials 0, permissions 17, history 12 (counts only — `raw/proofs_pk_jobs_detail.txt`).

| Plugin | Installed (canon/scratch) | MCP approved | Auth state | Actions tested | Phase K verdict |
|---|---|---|---|---|---|
| studio-web-fetch | 1/1 · 1/1 | 1/1 · 1/1 | n/a (local) | prior PASS (fetch_url; ICC SSRF-blocked honest) | VERIFIED AUTOMATED ONLY (prior live) |
| studio-web-search | 1/1 · 1/1 | 1/1 · 1/1 | Brave key absent | BLOCKED MISSING_API_KEY (prior) | BLOCKED BY ENVIRONMENT (auth) |
| parallel-search | —/1 · (plugins 1/1 scratch) | 0/0 scratch | keyless works | prior LIVE PASS search+fetch incl. cricket | PARTIALLY WORKING (installed≠approved→UI-unexposed) |
| duckduckgo-mcp | —/1 scratch | 0/0 scratch | n/a | **fresh handshake FAIL** | BROKEN (PK-MCP-001) |
| studio-github | 1/1 · 1/1 | 1/1 · 1/1 | anonymous | prior 5/5 PASS live | VERIFIED AUTOMATED ONLY (prior live) |
| studio-filesystem | 1/1 · 1/1 | 1/1 · 1/1 | local jail | prior PASS | VERIFIED AUTOMATED ONLY |
| studio-terminal | 1/1 · 1/1 | 1/1 · 1/1 | readonly scope | prior PASS + honest reject | VERIFIED AUTOMATED ONLY |
| studio-sqlite | 1/1 · 1/1 | 1/1 · 1/1 | local | prior PASS ×3 | VERIFIED AUTOMATED ONLY |
| local-ai-studio | 1/1 · 1/1 | 1/1 · 1/1 (+ dup `mcp-local-studio` canonical) | token file (len measured, never printed) | legacy PASS; **v1 404s fresh** | PARTIALLY WORKING / BROKEN subset (PK-CAP-404) |
| studio-browser | 1/1 · 1/1 | 1/1 · 1/1 | local | status PASS; navigate unwired honest (prior) | PARTIALLY WORKING |
| playwright-browser-official | 1/1 · 1/1 (plugins) | 0/0 both | n/a | 2/25 prior PASS | PARTIALLY WORKING |
| mcp-fetch-reference | 1/1 · 1/1 (plugins) | 0/0 both | n/a | install guard blocks | REGISTERED BUT NOT EXECUTABLE (by design) |
| brave-search-official | 1/1 · 1/1 (plugins) | 0/0 both | key absent | — | REGISTERED BUT NOT EXECUTABLE (orphan) |

**Key divergences (fresh):** (1) scratch installs parallel-search + duckduckgo-mcp as plugins (1/1) while MCP approval stays 0/0 — UI "installed" overstates executability; (2) canonical carries both `local-ai-studio` and `mcp-local-studio` MCP rows 1/1 (duplication); (3) DDG catalogue protocols stale vs installed server (file 05). Secure-path access: token file permissions surface shows `-rw-------` on Security screen (pk_34, UI-presented); credential tables presence-only (0 rows both live registries) — **no secret was read into this package**.
