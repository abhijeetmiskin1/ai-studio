# Phase K — 05 MCP Server Inventory (§7 Phase D)

Fresh enumeration (mode=ro) of all three registries + catalogue + isolated hub syncs. Credential *values* never read; presence counts only (`raw/proofs_pk_final.txt`, `raw/proofs_pk_jobs_detail.txt`, `raw/ddg_probe.txt`).

## Registry states (fresh, this audit)

**Canonical `mcp_servers` (14 rows — id, enabled, approved):** brave-search-official 0/0 · local-ai-studio 1/1 · mcp-colab 1/1 · mcp-fetch-reference 0/0 · mcp-local-studio 1/1 · mcp-shuttrr 1/1 · playwright-browser-official 0/0 · studio-browser 1/1 · studio-filesystem 1/1 · studio-github 1/1 · studio-sqlite 1/1 · studio-terminal 1/1 · studio-web-fetch 1/1 · studio-web-search 1/1.
**Canonical `studio_plugins` (11, all enabled=1/installed=1):** brave-search-official, local-ai-studio, mcp-fetch-reference, playwright-browser-official, studio-browser, studio-filesystem, studio-github, studio-sqlite, studio-terminal, studio-web-fetch, studio-web-search.
**Scratch `mcp_servers` (12):** brave-search-official 0/0 · duckduckgo-mcp 0/0 · local-ai-studio 1/1 · parallel-search 0/0 · playwright-browser-official 0/0 · studio-browser 1/1 · studio-filesystem 1/1 · studio-github 1/1 · studio-sqlite 1/1 · studio-terminal 1/1 · studio-web-fetch 1/1 · studio-web-search 1/1.
**Scratch `studio_plugins` (12, ALL enabled=1/installed=1)** incl. parallel-search + duckduckgo-mcp → **plugin-installed but MCP-unapproved divergence** (UI badge counts plugins; execution gates on MCP approval).
**Candidate DB:** no `mcp_servers`/`studio_plugins` tables (API ledger only).

Duplicate-ish pair in canonical: `local-ai-studio` **and** `mcp-local-studio` both 1/1 (candidate config uses `mcp-local-studio`; Swift registry uses `local-ai-studio`). Brave-official orphan: plugin installed 1/1, MCP 0/0, uninstallable (Layer-6) — registry inconsistency, fresh-confirmed.

## Catalogue (`integrations/plugins/catalogue.json`, 12 plugins — fresh full dump)

| Plugin | Transport | Command / endpoint | Declared protocols |
|---|---|---|---|
| studio-web-fetch | stdio | `python3 integrations/mcp/servers/web_fetch_mcp.py` | 2025-11-25, 2025-06-18, 2024-11-05 |
| studio-web-search | stdio | `web_search_mcp.py` | same |
| parallel-search | streamable_http | `https://search.parallel.ai/mcp` | 2025-11-25, 2025-06-18 |
| duckduckgo-mcp | stdio | `uvx duckduckgo-mcp-server` | 2025-11-25, 2025-06-18, 2024-11-05 ⚠️ installed server actually serves **only 2026-07-28** (catalogue drift) |
| studio-github / -filesystem / -terminal / -sqlite | stdio | python servers | old trio |
| local-ai-studio | stdio | `python3 -I integrations/mcp/candidate/studio_mcp.py` | 2026-07-28, 2025-11-25, 2025-06-18, 2024-11-05 |
| studio-browser | stdio | `browser_mcp.py` | old trio |
| playwright-browser-official | stdio | `npx -y @playwright/mcp@latest --headless` | 2025-11-25, 2025-06-18 |
| mcp-fetch-reference | stdio | `uvx mcp-server-fetch` | 2025-06-18, 2024-11-05 |

## Fresh isolated syncs (temp DB, Phase K — `raw/ddg_probe.txt` + prior seed)

| Server | Protocol negotiated | Tools | Latency | Verdict |
|---|---|---|---|---|
| mcp-colab | 2025-11-25 | 1 | 449–837 ms | healthy (unpaired session — sync ≠ paired) |
| mcp-local-studio | **2026-07-28** | 17 (res 4, prompts 3) | ~126 ms | healthy — hub *can* negotiate 2026 |
| mcp-shuttrr | 2025-06-18 | 20 | ~157 ms | healthy discovery; daemon down for exec |
| duckduckgo-mcp | **FAIL `-32022`** | — | — | serves only 2026-07-28; refuses `initialize` fallback (requested 2025-11-25) |

**DuckDuckGo determination (§7):** genuine negotiation-compatibility defect, **not** hub-down (same hub negotiated 2026-07-28 with local-studio minutes earlier). Aggravated by catalogue drift: catalogue promises 2025-11-25 support the installed `uvx duckduckgo-mcp-server` no longer provides. Fix belongs to owners (pin server version or teach hub `server/discover`-only path); Phase K changed neither. → **PK-MCP-001 (P2)**.

## Distinctions (§5.1)

Registered ≠ Configured ≠ Connected ≠ Discovered ≠ Operational ≠ Authenticated ≠ Fully tested. Examples: parallel-search = Registered+Configured (scratch plugin 1/1) but MCP-unapproved (0/0) → not executable via gateway; DDG = Connected-attempted, never Discovered; Brave-official = Registered orphan; Playwright = Configured, approval 0/0, 2/25 tools prior-tested. Integrations UI badge (`ManagementViews.swift:146`: `"\(installedPlugins) plugins · \(mcpServers.count) MCP"`) drifts by registry source — captured "11 plugins · 3 MCP" (Layer 6/7) vs "11 · 5" (one Phase K frame): source-dependent, cited not harmonized (PK-UI-003).

Machine-readable inventory: `raw/mcp_inventory_pk.csv`.
