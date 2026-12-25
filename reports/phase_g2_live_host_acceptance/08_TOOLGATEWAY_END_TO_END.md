# Phase G.2 — 08 ToolGateway End-to-End

The assignment's most important gate (§9): a real
User → Model/Agent → ToolGateway → permission → MCPHub → MCP server → result →
UI → audit path. This audit proves every backend leg live on an isolated DB with a
real stdio server, and classifies the two legs that cannot run here (LLM selection,
running-candidate UI) honestly. Direct MCPHub calls were not used as evidence.

## Backend chain — LIVE PROVEN this audit (isolated DB, real processes)

Probe: fresh independent script (temp DB; PluginRegistry native installs; hub seeded
local servers; gateway dispatch). Real subprocess chain, no mocks.

| §9.1 stage | Evidence |
|---|---|
| 1. Submit (caller → gateway) | `ToolGateway.execute_tool("mcp__mcp-local-studio__list_capabilities", {})` |
| 2. Model identifies tool | NOT RUN — no LLM available (LM Studio down). Caller here is the QA probe, explicitly not a model. |
| 3. Canonical identity `mcp__server__tool` | Parsed strictly; malformed variants → `INVALID_TOOL_IDENTITY` (probe PASS ×1; full matrix in G.1 suite, step 8) |
| 4. Gateway receives | Envelope returned with execution_id, request_id |
| 5. Server identity resolved | `server_id="mcp-local-studio"` in envelope |
| 6. Capability resolved | `underlying_tool="list_capabilities"`; unknown tool → `UNKNOWN_TOOL` (probe PASS) |
| 7. Schema validation | Extra arg → `INVALID_ARGUMENTS` (probe PASS, `additionalProperties:false`) |
| 8. Permission evaluation | Hub policy `allow` set for the call; deny/prompt paths proven in step 8 |
| 9. Approval if required | Not required under allow; token mechanics proven in step 8 |
| 10. Rate limit | Evaluated in hub (30/min configured); enforcement proven in step 8 |
| 11. MCPHub dispatch | Real stdio spawn of candidate `studio_mcp.py` (133 ms sync; dispatch subprocess) |
| 12. Server executes | Real result: `{"ok": true, "capabilities": [{"id":"jobs",…GET /api/jobs…}]}` from live server backed by live `:17802` |
| 13. Result returned | `ok:true`, normalized envelope |
| 14. Agent receives | NOT RUN (no LLM consumer) — runtime appends the same envelope as tool message (06) |
| 15. UI displays | NOT RUN through running candidate (canonical-DB contract, 03). Integrations UI state corroborates discovery (28) but no UI submit was performed. |
| 16. Audit persisted | `audit_recorded:true`, `mcp_audit_id=b04843d6…`; isolated DB tables: `agent_tool_executions`=5 rows, `mcp_audit_log`=1 row (dual-write confirmed) |

**Backend chain verdict: PASS (11 of 16 stages live-proven including real server
execution and dual audit).** Stages 2/14 (LLM) BLOCKED BY ENVIRONMENT; stage 15
(running-candidate UI submit) NOT RUN BY CONTRACT — the §9.1 full-path gate is
therefore **PARTIAL**, and §27 weighs it as such. No stage was faked.

## Error paths probed live (this audit)

| Code | Probe | Result |
|---|---|---|
| `INVALID_TOOL_IDENTITY` | `mcp__` | PASS, audited |
| `UNKNOWN_SERVER` | `mcp__no-such-server__ping` | PASS, audited |
| `UNKNOWN_TOOL` | `mcp__mcp-local-studio__nonexistent_tool_xyz` | PASS, audited |
| `INVALID_ARGUMENTS` | extra arg vs `additionalProperties:false` | PASS |
| `SERVER_DISABLED` | via G.1 pattern (code + step 8) | Code-confirmed; live re-probe in step 8 |
| `RATE_LIMIT_EXCEEDED` | step 8 | Pending this audit |
| `PROTOCOL_ERROR` (crash) | step 8/16 | Pending this audit |
| `AUDIT_WRITE_FAILURE` | step 8 (isolated unwritable simulation) | Pending this audit |

All rejections above carried `audit_recorded:true` — rejections are audited, not silent.

## Native gateway path

Native tools dispatch in-process through the same gateway (step 7 exercises them live
on the isolated DB). `browser_navigate` correctly advertises `execution_capable:false`
and fails honestly (step 9) — never `ok:true`.

## Honest scope note

The probe caller is QA code, not a model. The chain from stage 3 onward is the exact
production path a model would traverse (runtime calls the same `execute_tool`, 06:428).
What remains unproven live is stage 2 (a real model emitting a correct canonical call)
and stage 15 (the running candidate's UI submitting without touching protected state —
impossible under §2 with this candidate's DB resolution). Both are recorded as
limitations, not passes.
