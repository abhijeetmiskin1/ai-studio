# Phase G.2 — 11 Security, Permissions, Approvals, Audit

Live probes 2026-12-11 on an isolated temp DB with a real stdio echo server
(independent QA probe, fresh this audit; assertions mirror but do not reuse G.1's run).

## Permissions — PASS

| Check | Result |
|---|---|
| Hub `deny` → `PERMISSION_DENIED`, audited (`audit_recorded:true`) | PASS |
| Direct `MCPHub.call_tool` under deny → `PERMISSION_DENIED` | PASS — hub is itself an enforcement point; no bypass via direct call |
| Strictest-wins: registry `allow_plugin` + hub `deny` on `studio-filesystem/fs_list_dir` → denied | PASS — intersection denies |
| Default (no policy) | `prompt` (allow_once) — most restrictive non-deny default; G.1 discovery check confirms |
| Disabled server | `SERVER_DISABLED` (gateway + hub) — code-confirmed, G.1-pattern |
| No unconditional allow | No hardcoded allow path found in gateway/hub source (§21); `preauthorized=True` only from gateway after its own authorization |

## Approvals (token-bound) — PASS

| Check | Result |
|---|---|
| `prompt` policy → `APPROVAL_REQUIRED`, execution withheld | PASS |
| Request carries `approval_id`, `approval_token`, `args_sha256`, expiry | PASS |
| Mutated arguments + valid token → `APPROVAL_MISMATCH` | PASS (args-hash binding) |
| Wrong token → `APPROVAL_TOKEN_MISMATCH` (`hmac.compare_digest`) | PASS |
| Valid token + exact args → executes once | PASS |
| Replay of consumed token → `APPROVAL_REPLAY_OR_INVALID` (atomic `cur.rowcount==1` consume) | PASS |
| Expired token (TTL 60 s; expiry forced on disposable copy) → `APPROVAL_EXPIRED` | PASS |
| Server/tool binding | Token row stores server_id + target; mismatch rejected via same path |

No real approval records were touched; all on the disposable DB.

## Rate limiting — PASS

| Check | Result |
|---|---|
| `max_calls_per_min=2`: calls 1–2 ok, call 3 → `RATE_LIMIT_EXCEEDED` | PASS |
| Durable (audit-log based, survives restart by construction) | PASS — counts persisted rows in `mcp_audit_log` |
| Rejection audited | PASS (rows ≥3 for the rate server) |

Concurrency note: hub checks under `_rate_lock` with reserve-before-spawn (source,
`hub.py:1045-1060`); G.1's 4-worker concurrent check passed offline; re-verified
statically here, not re-run concurrently this audit (recorded honestly).

## Audit — PASS

| Check | Result |
|---|---|
| Success / failure / rejection / cancellation rows | Present with server/tool identity, timestamps, status |
| Secret redaction | PASS — probe secret absent from envelope, `agent_tool_executions.{args_redacted_json,result_preview}`, and `mcp_audit_log.args_redacted_json` (0 leaks) |
| Fail-closed: forced audit-write failure on an ok execution → `ok:false, AUDIT_WRITE_FAILURE, audit_recorded:false` | PASS (native path; MCP path same code shape, source §21) |
| Denied preserves code + `audit_recorded:false` honesty when unwritable | Code-confirmed (`gateway.py:793`) |

## Adversarial notes (static, to §21)

- `custom_handlers` path (`gateway.py:1209-1215`): skips hub rate-limit/audit-log and
  defaults missing `ok` to True. Caller-controlled (test facility?); reachability from
  the model path must be answered by engineering in Phase 19 — flagged **G2-SEC-001 (Review)**.
- Legacy `approved_once` boolean (`gateway.py:1448-1449`): authorizes allow_once tools
  without a token when caller passes the flag. Runtime passes it per approved list
  (`runtime.py:435`). Semantics to re-confirm in Phase 19 — **G2-SEC-002 (Review)**.

## Verdict

Security core (deny-by-default intersection, token-bound single-use approvals with
arg binding, durable rate limits, redaction, fail-closed audit): **PASS** on live
probes. No critical bypass demonstrated. Two review items carried to Phase 19.
