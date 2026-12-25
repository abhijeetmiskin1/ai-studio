# Phase G.2 — 10 Local Studio and Shuttrr

Live verification 2026-12-11 (isolated temp DB; real stdio subprocesses).

## mcp-local-studio (candidate/studio_mcp.py v1.7.0)

| Check | Result |
|---|---|
| Real process starts | PASS — fresh stdio spawn initializes as `ai-studio-candidate 1.7.0` |
| Initialize succeeds | PASS — partner protocol `2026-07-28` (sync) + direct probe |
| Actual inventory | **17 tools live** (scope-filtered), 4 resources, 3 prompts |
| Static definition | 36 tools (`len(TOOLS)==36` by import) |
| Schemas valid | All 17 live tools declare `additionalProperties:false`, sane required lists |
| Structured content parsed | PASS — gateway normalized `structuredContent` (dispatch in §08 returned real capabilities payload) |
| ToolGateway dispatch | **PASS LIVE** — `list_capabilities` through gateway→hub→server→`:17802` returned `ok:true` with real capabilities (`jobs`, `/api/jobs`, …) |
| Permission checks | PASS — policy evaluated in gateway before dispatch (§08); deny mechanics §11 |
| Audit records | PASS — dual rows (`agent_tool_executions` + `mcp_audit_log` with `mcp_audit_id`) |
| Errors not disguised | PASS — error codes probed §08; unreachable-API path returns honest error text, never ok |

**The 17-vs-36 finding (G2-MCP-001, Medium):** live `tools/list` is filtered by
`allowed_tools()` to the seeded token's scopes. Token `candidate-compute` scopes:
`compute:execute, compute:read, jobs:read, status:read` → 2+3+3+9 = **17 tools**.
The 19 unreachable tools include model management (`load_model`, `unload_model`,
`switch_model`), media generation, chat/calculator/knowledge execution,
`cancel_job`, `get_artifact`, `export_artifact`, asset tools. G.1's "36" was measured
in the offline sandbox where the API is unreachable and the filter falls back to the
full catalog. On the live host **36 is false for this server registration**.
This is secure-by-design (least privilege; server refuses the master token), but
every "36 tools" claim (catalogue card description in capture 32 says 36 while its
meta line says 7 — also wrong) must be corrected to state defined-vs-exposed counts.
Widening scopes is an owner decision; QA did not touch any token.

Read-only tools executed live through the gateway: `list_capabilities` (PASS LIVE).
Other scope-visible read tools (`get_model_status`, `list_unified_models`,
`list_jobs`, `compute_quota`, …) were **not** individually dispatched this audit —
discovery + one full dispatch + error matrix prove the path; classifying all 17 as
LIVE PASS would overclaim (§7 discipline). Write-capable defined tools
(`compute_submit`, `compute_cancel`) = **UNSAFE TO TEST** under §2 (external effects)
and additionally unreachable under current scopes; code-inspected only.

## mcp-shuttrr (shuttrr_mcp.py)

| Check | Result |
|---|---|
| Real process starts | PASS — fresh stdio spawn |
| Initialize | PASS — protocol `2025-06-18`, health `healthy` on sync (154 ms) |
| Inventory | **20 tools** — exact match with expected |
| Schemas | Present via sync; all 20 registered as capabilities |
| ToolGateway dispatch | NOT RUN this audit (no safe read-only shuttrr scenario executed; daemon `:8484` has no listener — `lsof` NONE — so daemon-backed calls would fail environmentally) |
| Permission bypass | None found statically (§11): hub/gateway policy applies to `mcp__mcp-shuttrr__*` identically |

The running candidate's shuttrr child (PID 72460) is alive as an MCP stdio process;
that proves process liveness, not daemon-backed tool success (§1 discipline). Shuttrr
verdict: **PARTIAL** — discovery/lifecycle PASS LIVE (20/20), execution NOT RUN
(daemon down; no safe execution attempted). Never converted to PASS.

## Verdict

- Local Studio: **PASS** for the exposed read-only surface executed (1 tool full-chain
  LIVE + discovery/error/audit PASS); **G2-MCP-001** records the 36-claim defect.
- Shuttrr: **PARTIAL** (20/20 discovery LIVE; execution NOT RUN, daemon absent).
