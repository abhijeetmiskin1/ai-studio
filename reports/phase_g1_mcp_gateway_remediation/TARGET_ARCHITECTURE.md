# Phase G.1 — Target Unified MCP ToolGateway Architecture

## Execution Pipeline (11 Steps — Native & MCPHub Unified)
1. **Identity Parse & Validation**: Strict `mcp__<server_id>__<tool_name>` (`INVALID_TOOL_IDENTITY` on extra `__`, empty segments, or invalid characters) vs. authoritative 20-tool `BUILTIN_TOOL_DEFS`.
2. **Server / Plugin Existence**: `UNKNOWN_SERVER` / `PLUGIN_NOT_INSTALLED`.
3. **Approval & Enabled Gate**: `SERVER_DISABLED` / `PLUGIN_DISABLED` / `PERMISSION_REAPPROVAL_REQUIRED`.
4. **Capability Lookup**: Synced `mcp_capabilities` check (`UNKNOWN_TOOL`).
5. **Argument Schema Validation**: `validate_arguments()` enforcing required keys, types, enums, min/max, and `additionalProperties: false` when declared (`INVALID_ARGUMENTS`).
6. **Unified Permission Engine**: `evaluate_effective_permission()` intersecting `PluginRegistry` and `MCPHub` policies (`denied` > `allow_once`/`prompt` > `allow`).
7. **Token-Bound Approval Gate**: 60-second one-time `approval_id` + `approval_token` bound to `(server_id, tool_name, args_sha256)` with atomic consumption (`APPROVAL_REQUIRED`, `APPROVAL_MISMATCH`, `APPROVAL_TOKEN_MISMATCH`, `APPROVAL_REPLAY_OR_INVALID`, `APPROVAL_EXPIRED`).
8. **Cancellation Check**: Pre-execution `cancel_event` check (`CANCELLED`).
9. **Durable Sliding-Window Rate Limit**: Per-`(server_id, tool_name)` 60-second SQLite-backed window under thread lock (`RATE_LIMIT_EXCEEDED`, HTTP 429).
10. **Transport Execution & Normalization**: Native handler or `MCPHub.call_tool()` (one-shot `_stdio_rpc_batch` or optional `PersistentStdioSession`), normalizing `structuredContent`/text blocks, failing closed on empty crash responses (`PROTOCOL_ERROR`) and timeouts (`TIMEOUT`).
11. **Redaction, Provenance & Fail-Closed Durable Audit**: `redact_secrets()` applied to args, previews, errors, and returned results; written durably to `agent_tool_executions` (and `mcp_audit_log` for MCPHub calls) with `AUDIT_WRITE_FAILURE` fail-closed surfacing on ok executions.
