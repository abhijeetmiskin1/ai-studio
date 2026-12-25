# Phase G.2 — 02 Architecture and Feature Inventory (source-verified)

Independent source review of the Phase G.1 claims. All paths relative to repo root.

## Verified architecture map

```
SwiftUI app (native/AIStudio) ──HTTPS loopback──> scripts/studio_api.py (:17802, PID 1166)
        │                                            └─> LocalAgentRuntime (integrations/agent/runtime.py)
        │                                                    └─> ToolGateway (integrations/agent/gateway.py, 1625 ln)
        └─NextGenClient/subprocess──────────────────> integrations/nextgen_cli.py
                                                              └─> ToolGateway ──native handlers──> integrations/mcp/servers/*.py (in-process)
                                                                    └─mcp__*────> MCPHub (integrations/mcp/hub.py, 1180 ln)
                                                                                       ├─ one-shot stdio JSON-RPC (_stdio_rpc_batch / _run_session)
                                                                                       ├─ PersistentStdioSession (warm, crash-recovering)
                                                                                       └─ servers: candidate/studio_mcp.py (36 tools), shuttrr_mcp.py (20), colab-mcp (protocol-only)
PluginRegistry (integrations/plugins/registry.py) + catalogue.json (11 plugins) ── permissions, install guards
SQLite: tokenizer validator + mode=ro/query_only + C authorizer (integrations/mcp/servers/sqlite_mcp.py)
Regression: scripts/run_phase_e_regression.py — per-suite temp DB (STUDIO_REGISTRY_DB + AI_STUDIO_DB), protected-hash checks
```

## Claim-by-claim source verification (static, pre-live)

| G.1 claim | Source evidence | Static verdict |
|---|---|---|
| `mcp__<server>__<tool>` strict identity, `INVALID_TOOL_IDENTITY` | `gateway.py:57-104` regexes + exact 3-segment split | CONFIRMED in code |
| All discovered `mcp__*` dispatch via `MCPHub.call_tool()` | `gateway.py:964-1286` `_execute_mcp_tool`: identity→server→enabled→capability→schema→permission→approval→cancel→hub→normalize→redacted audit | CONFIRMED in code |
| 20 native tools, zero schema drift | `_extract_server_schemas()` (`gateway.py:110-134`) reads each `build_server()._tools`; `BUILTIN_TOOL_DEFS` (`gateway.py:156-435`) exactly 20 entries: FS 3, SQLite 3, terminal 1, browser 4, web-fetch 2, web-search 2, GitHub 5 | CONFIRMED in code. **Note:** assignment §5 expects FS=4/GitHub=4 (total 20); code + G.1 CSV say FS=3/GitHub=5 (total 20). Live discovery must settle; totals agree. |
| `browser_navigate` `execution_capable: false`, honest failure | `gateway.py:245-263`; `browser_mcp.py` (PD-QA-002 fix present); catalogue `engine_wired:false` | CONFIRMED in code |
| Strictest-wins permission intersection | `gateway.py:611-659` `evaluate_effective_permission` (native: registry governs unless hub deny; linked: rank intersection; hub-only: hub_mapped) | CONFIRMED in code |
| Token-bound approval: 60 s TTL, args_sha256, `hmac.compare_digest`, atomic consume `cur.rowcount==1` | `hub.py:512-546` `validate_approval`; `hub.py:490-510` `create_pending_approval` (`secrets.token_urlsafe`) | CONFIRMED in code |
| Durable sliding-window rate limit, both planes | `hub.py:459-488` (mcp_audit_log) + `gateway.py:661-683` (agent_tool_executions); enforced under `_rate_lock` in `hub.call_tool` (`hub.py:1045-1060`) and gateway native path (`gateway.py:1519-1537`) | CONFIRMED in code |
| Fail-closed audit on ok executions | `gateway.py:1251-1263` (MCP) + `gateway.py:1562-1574` (native): ok + audit failure → `AUDIT_WRITE_FAILURE`, ok=False | CONFIRMED in code |
| Crash empty-response → `PROTOCOL_ERROR` (no fake ok) | `hub.py:1076-1079` (`if not resps`) + error-branch `hub.py:1081-1084` | CONFIRMED in code |
| Direct `MCPHub.call_tool` also enforces policy (no bypass) | `hub.py:1008-1043`: disabled→`SERVER_DISABLED`, deny→`PERMISSION_DENIED`, prompt→approval required; `preauthorized` skips only when gateway already authorized (gateway passes `preauthorized=True` at `gateway.py:1222`) | CONFIRMED in code — hub is itself an enforcement point, acceptable defence-in-depth |
| SQLite 3-layer defence | `sqlite_mcp.py:62-149` tokenizer (comments rejected, REPLACE only before `(`), `152-170` `mode=ro`+`query_only`, `79-91` C authorizer (SELECT/READ/RECURSIVE/function-ok, else DENY), `TABLE_NOT_FOUND` `200-210` | CONFIRMED in code |
| Catalogue reconciliation + install guard | `catalogue.json`: `local-ai-studio`→`candidate/studio_mcp.py` v1.7.0; `studio-browser engine_wired:false`; `mcp-fetch-reference` deprecated + `trust_tier:reference_unhardened`; guard `registry.py:433-438` `UNHARDENED_OR_DEPRECATED_PLUGIN` | CONFIRMED in code |
| Legacy duplicate deprecated non-destructively | `integrations/mcp/studio_mcp.py` header (DEPRECATED, superseded by candidate) | CONFIRMED |
| Regression runner isolation | `run_phase_e_regression.py:230-248`: temp dir per run, both env vars per suite, protected SHA before/after **every** suite; strict calc JSON parser `71-176` | CONFIRMED in code. Weakness noted: text-parser (`179-214`) counts PASS tags — a suite printing PASS lines while failing could inflate; fresh run will be read raw. |
| 36× discovery batching | `gateway.py:688-845` single-connection batched reads (plugins/perms/policies/servers/caps) | CONFIRMED in code |
| `additionalProperties` backward-compatible | `validate_arguments` (`gateway.py:438+`) enforces only when declared `false` | CONFIRMED in code |

## Tests present (not yet re-run this audit)

- `tests/test_phase_g1_mcp_gateway.py` (554 ln): 14 named checks — discovery/drift,
  dispatch (real stdio test-echo + real mcp-local-studio), error codes, timeout/crash/cancel,
  concurrency + persistent session, deny + token approvals, rate limit + redaction,
  audit fail-closed, all-20 reachable, SQLite adversarial matrix, catalogue guards.
- `tests/test_phase_e1_intent_routing.py` (354 ln), `tests/test_phase_e_mcp_architecture.py` (563 ln).
- Swift: `NextGenSubprocessRunner` referenced in `NextGenClient.swift`; 42 tests claimed.

## Open inventory questions for live phases

1. FS=3 vs 4 / GitHub=5 vs 4 — live `discover_tools` + live server `tools/list` settle it.
2. Does the running candidate window show live MCP state (3 CONNECTED) and populated
   Plugins (PD-QA-009 successor behaviour in F.2 build)?
3. Model supply: LM Studio down — does the app surface any usable model/provider?
4. Shuttrr `:8484` daemon state (Phase D: down; process `shuttrr_mcp.py` running as MCP child).
5. Brave/GitHub credential presence (presence only, never values).
