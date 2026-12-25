# Database Preservation & Read-Only Inspection Audit

**Mode:** Read-only (`sqlite3` URI `mode=ro&immutable=1`)  
**Classification:** `VERIFIED` (zero mutations during QA; canonical hash matches exactly)

## 1. Canonical Database (`registry/studio.db`)
- **Size:** `1,409,024` bytes
- **SHA-256:** `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`
- **Expected SHA-256:** `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (**EXACT MATCH**)
- **`PRAGMA user_version`:** `16`
- **`PRAGMA integrity_check`:** `ok`
- **Tables (immutable snapshot):** `41`
- **`mcp_servers` rows (`3`):** `mcp-local-studio` (stdio, approved=1, enabled=1, health=unknown), `mcp-shuttrr` (stdio, approved=1, enabled=1, health=unknown), `mcp-colab` (stdio, approved=1, enabled=1, health=unknown)
- **`mcp_capabilities` rows:** `0` (lazy sync on live `MCPHub.sync_server`; isolated test DBs used for verification)
- **`studio_plugins` table:** Not materialized in canonical DB (created on first live Phase B/C plugin action).

## 2. Candidate Database (`candidate/registry/studio.db`)
- **Size:** `315,392` bytes
- **SHA-256:** `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442`
- **Phase E Baseline SHA-256:** `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442` (**EXACT MATCH**)
- **Discrepancy Note vs. Older Reference Hash:** Section 3.3 cited an earlier historical hash (`f90bce6d294053cbc7c5454f6b7b3af712ab4fe7cf3015551095799ab29fd701`). The current `a76d6bbb...` state predates Phase E (already recorded in `PHASE_E_BASELINE_SHA256SUMS.txt` and `PHASE_E_DATABASE_RECONCILIATION.md`) and was untouched by Phase E and by this independent QA.
- **`PRAGMA user_version`:** `0`
- **`PRAGMA integrity_check`:** `ok`
- **Tables:** `19` (`mcp_servers`: `0` rows; `mcp_capabilities` / `studio_plugins`: N/A).
