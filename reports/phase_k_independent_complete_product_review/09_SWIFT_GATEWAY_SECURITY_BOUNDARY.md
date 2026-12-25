# Phase K — 09 Swift Gateway Security Boundary (§9C — RELEASE-CRITICAL)

## Finding PK-SEC-001 (P1, independently source-confirmed this phase)

**Claim:** The Swift UI Chat tool path executes MCP tools **directly**, bypassing the Python ToolGateway's approval tokens, atomic rate limits, durable dual audit, and correlation IDs. The Python gateway tests passing does not mitigate this (§9C).

## Trace (UI → execution)

`ChatRuntime.swift:885` — `try await MCPToolBridge.shared.call(name, args: args)` → `MCPToolBridge.swift:603 call(_:args:)` (actor `:467`):

```swift
guard let server = MCPRegistry.shared.list().first(where: { $0.name == serverName && $0.enabled })
else { auditLog.append(... "denied_not_enabled" ...); throw ... }
guard server.approved
else { auditLog.append(... "denied_unapproved" ...); throw ... }
guard let client = clients[server.id] else { ... "error_not_running" ... }
let result = try client.call(tool, args: args)   // original unredacted args — correct for execution
auditLog.append(... "ok" ...)
```

## What the Swift path has vs lacks (vs Python gateway)

| Control | Python ToolGateway | Swift MCPToolBridge (UI path) |
|---|---|---|
| Enabled gate | yes | yes (`denied_not_enabled`) |
| Approved gate | token flow | boolean `server.approved` only (`denied_unapproved`) |
| Approval token (server+tool+args-hash, TTL, single-consume) | **yes** | **NO** |
| Rate limiting (atomic reservation) | **yes** | **NO** |
| Durable audit | `agent_tool_executions` + `mcp_audit_log` (SQLite) | **in-memory `auditLog` only** (`:474`) — lost on quit, invisible to collectors |
| Correlation/request IDs | yes (gateway/hub) | **none** (grep zero hits) |
| Arg redaction for audit | yes | yes (`redactArgs` `:516`, fragments key/token/secret/password/auth/credential) — audit-copy only |
| Timeout | hub-enforced | stdio 60 s semaphore-throw + waiter removal, **no child kill** (`:227-235`); HTTP 30 s + `task.cancel()` (`:429-431`) |
| Cancellation | structured | stdio blocking semaphore **not interruptible** by Task cancel; HTTP cancels URLSession task |

## Corroboration

Scratch `agent_tool_executions=0`, `mcp_audit_log=0` while the app demonstrably executes tools in-process (Chat `mcp__*` dispatch exists; Layer-6 screenshot-000 shows a completed `mcp__local-ai-studio__get_model_status` in the owner session) — exactly the expected signature of the bypass. Conversations persist (`conversations.json`, 11 observed) but tool-execution audit does not.

## Verdict

Genuine bypass, **not** equivalence. PK-SEC-001 stands as **P1, release-blocking**. Minimal root-cause fix direction (for owners; Phase K implements nothing): route UI tool calls through ToolGateway, or port token+rate-limit+durable-audit into the bridge with fail-closed behaviour. Required regression: UI-originated call must produce durable audit rows + token/rate-limit enforcement identical to gateway path.
