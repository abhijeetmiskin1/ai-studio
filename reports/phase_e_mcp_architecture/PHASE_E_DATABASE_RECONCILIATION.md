# Phase E Stage A & E — Database Reconciliation (`QA-MCP-004` & `QA-MCP-005`)

**Date:** 2026-12-10

## 1. Database Identity & Integrity

| Database | SHA-256 | Size | `user_version` | `integrity_check` | Tables (`immutable=1`) | Status |
|---|---|---:|---:|---|---:|---|
| `registry/studio.db` (Canonical) | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | 1,409,024 B | 16 | `ok` | 41 | **VERIFIED — Byte-for-byte unchanged since Phase 4** |
| `candidate/registry/studio.db` (Candidate) | `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442` | 315,392 B | 0 | `ok` | 19 | **VERIFIED — Legitimate isolated candidate runtime state** |

## 2. Why `mcp_capabilities` Is Empty in Canonical `registry/studio.db`

Investigation of `integrations/mcp/hub.py`, `integrations/plugins/registry.py`, and `registry/studio.db` confirms:
1. **`mcp_servers` in `registry/studio.db`** contains the 3 seeded legacy local servers (`mcp-local-studio`, `mcp-shuttrr`, `mcp-colab`), all `enabled=1, approved=1`.
2. **`mcp_capabilities` has `0` rows** in `registry/studio.db` because capability discovery is **lazy** (`MCPHub.sync_server(server_id)` populates `mcp_capabilities` on explicit sync), and all Phase 3/4/A–D automated tests strictly isolated their writes to ephemeral `/tmp` databases to preserve canonical `registry/studio.db`.
3. **Catalogue vs. Installed separation is intentional:** The 7 Phase A/B native MCP servers in `integrations/plugins/catalogue.json` are **catalogue-discovered** (not auto-installed) so installation remains explicit and permission-aware (default `denied` across all 19 categories).
4. **WAL Read-Only Visibility Note:** Opening `registry/studio.db` with `?mode=ro&immutable=1` reads only the main DB file (`41` tables), whereas standard SQLite read-only (`?mode=ro`) also reads uncheckpointed WAL frames (`46` tables) without modifying the database file.

## 3. Preservation Guarantee

Phase E performs **zero** writes to canonical `registry/studio.db` or `candidate/registry/studio.db`. All Phase E persistence, restart, capability-sync, and rollback acceptance tests run against isolated temporary SQLite databases.
