# AI Studio 1.7.0 — Phase E MCP Lifecycle & Registration Model (`QA-MCP-004`)

**Date:** 2026-12-10  
**Status:** `VERIFIED` (isolated lifecycle, persistence, and 7-server stdio capability sync) | `BLOCKED` (live external/network MCP endpoints)

## 1. Reconciliation of Catalogue vs. Installed vs. Synced States
Independent QA (`QA-MCP-004`) flagged that canonical `registry/studio.db` had 3 legacy rows in `mcp_servers` (`mcp-local-studio`, `mcp-shuttrr`, `mcp-colab`) and `0` rows in `mcp_capabilities`, while the 7 native Phase A/B MCP servers existed in `catalogue.json` without being pre-installed in the canonical DB.

Phase E clarifies and verifies the 4-stage MCP lifecycle model:
1. **Catalogue-Available (`integrations/plugins/catalogue.json`)**: 11 validated schema-1.0 manifests (7 `verified_native` Python stdio servers + 4 `official_external` / `known_publisher` manifests). Zero code runs on discovery.
2. **Installed & Registered (`PluginRegistry.install_plugin`)**: Persists the manifest in `studio_plugins`, initializes all declared permissions to `denied` in `studio_plugin_permissions` (deny-by-default), records an immutable entry in `studio_plugin_install_history`, and registers the stdio command in `mcp_servers` (`approved=1` for `verified_native`, `approved=0` for external/community).
3. **Initialized & Capability-Synced (`MCPHub.sync_server`)**: Spawns the stdio server with allowlisted environment variables, performs dual-era MCP handshake (`2026-07-28 server/discover` -> `2025-11-25 initialize` + `notifications/initialized`), calls `tools/list`, `resources/list`, `prompts/list`, and persists every discovered tool into `mcp_capabilities` with `health_status='healthy'`.
4. **Authorized & Audited (`ToolGateway` + `LocalAgentRuntime`)**: Enforces plugin enabled state, upgrade permission-reapproval gates, JSON schema validation, 19-category / 5-level permissions, and durable redacted audit logging in `agent_tool_executions`.

## 2. Verified Persistence & Sync Results (`PHASE_E_REGISTRY_CONSISTENCY_RESULTS.csv`)
All 7 native stdio MCP servers were installed, restarted across fresh `PluginRegistry`/`ToolGateway`/`MCPHub` instances, and synced over live stdio JSON-RPC in isolated `/tmp` databases (keeping canonical `registry/studio.db` byte-for-byte untouched):

| Server ID | Transport | Synced Tools | Status |
|---|---|---|---|
| `studio-filesystem` | `stdio` | 3 | `VERIFIED` |
| `studio-sqlite` | `stdio` | 3 | `VERIFIED` |
| `studio-terminal` | `stdio` | 1 | `VERIFIED` |
| `studio-browser` | `stdio` | 4 | `VERIFIED` |
| `studio-web-fetch` | `stdio` | 2 | `VERIFIED` |
| `studio-web-search` | `stdio` | 2 | `VERIFIED` |
| `studio-github` | `stdio` | 5 | `VERIFIED` |
| **Total Persisted in `mcp_capabilities`** | — | **20** | **`VERIFIED` (`CON-09`, `CON-10`)** |

## 3. Canonical Database Honesty
Canonical `registry/studio.db` intentionally remains untouched during automated tests (`ISO-01` verified SHA-256 `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`). Its `mcp_capabilities` table is populated lazily when an owner installs and syncs plugins/servers in a live AI Studio session.
