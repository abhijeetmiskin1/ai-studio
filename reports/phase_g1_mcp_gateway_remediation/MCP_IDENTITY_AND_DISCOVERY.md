# Phase G.1 — Canonical MCP Identity & Unified Discovery

- **Canonical Format**: `mcp__<server_id>__<tool_name>`
  - `server_id`: `^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$` (no `__`)
  - `tool_name`: `^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$` (no `__`)
  - Exactly 3 `__`-delimited segments required; malformed inputs (`mcp__`, `mcp__a`, `mcp__a__`, `mcp____b`, `mcp__a__b__c`, `mcp__a/b__c`) fail closed with `INVALID_TOOL_IDENTITY` and are durably audited.
- **Batched Discovery (`ToolGateway.discover_tools`)**:
  - Reads `studio_plugins`, `studio_plugin_permissions`, `mcp_servers`, `mcp_capabilities`, and `mcp_policies` in a single SQLite connection.
  - Excludes disabled/unapproved `MCPHub` servers when `only_enabled=True`; includes them with `enabled: False, available: False` when `only_enabled=False`.
  - Emits complete normalized metadata: `tool_id`, `name`, `plugin_id`, `server_id`, `underlying_tool`, `category`, `description`, `input_schema`, `required_args`, `required_permission`, `permission_level`, `approval_required`, `max_calls_per_min`, `risk_level`, `idempotent`, `enabled`, `available`, `execution_capable`, `provenance`.
  - Verified zero duplicate tool names across 57 discovered tools (20 native + 36 `mcp-local-studio` + 1 `test-echo`), with p95 latency **`0.879 ms`**.
