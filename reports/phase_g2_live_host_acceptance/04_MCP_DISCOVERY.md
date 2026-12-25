# 04 — MCP Discovery Acceptance

Independently verified in an isolated temporary DB via `MCPHub.seed_local_servers()` + `sync_server()` + `ToolGateway.discover_tools()`:

- **Native `studio-*` Servers**: 7 servers, **20 native tools** (`BUILTIN_TOOL_DEFS` == 20, schemas derived directly from `build_server()._tools`, zero drift).
- **`mcp-local-studio`**: Live stdio sync succeeded (`protocol_version: 2026-07-28`, `tools_count: 36`, `resources_count: 4`, `prompts_count: 3`, `133 ms`). All 36 tools discovered via `ToolGateway` under canonical `mcp__mcp-local-studio__<tool_name>`.
- **`mcp-shuttrr`**: Live stdio sync succeeded (`protocol_version: 2025-06-18`, `tools_count: 20`, `159 ms`). All 20 tools discovered via `ToolGateway` under canonical `mcp__mcp-shuttrr__<tool_name>`.
- **Identity & Uniqueness**: `unique_names: true` (zero duplicate tool identities across all discovered tools).
- **Honesty Checks**: `browser_navigate` advertises `execution_capable: false`; `mcp-fetch-reference` is marked `deprecated: true, disabled_by_default: true` and blocked from accidental install.
- **UI Discovery Consistency**: `BLOCKED BY ENVIRONMENT` (GUI unavailable).
