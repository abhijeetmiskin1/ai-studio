# Complete Product Acceptance — 13 Security & Permission Review

Backend controls live-proven this audit (isolated DBs, real servers). UI dialog legs NOT VERIFIED (locked). G.2/G.3 evidence preserved and reused where noted; everything below marked LIVE was re-executed or fresh-run in Layer 6 unless cited as G.2.

## Controls VERIFIED live
| Control | Evidence |
|---|---|
| Deny-default: unknown server/tool, bad identity, invalid args all rejected + audited | 04 lifecycle; Phase I probe |
| Token-bound approvals (60s TTL, args_sha256, atomic consume, replay denied) | 04 + Phase I gate1→OK→replay-denied; G.3 suite 5 approval checks PASS fresh (12) |
| Legacy `approved_once` boolean never authorizes MCP | G.3 suite PASS fresh (12) |
| Atomic durable rate-limit reservation (concurrent) | G.3 100-iteration checks PASS fresh (12) |
| Fail-closed dual audit (agent_tool_executions + mcp_audit_log) | counts land every probe (04, Phase I agent=5/mcp=3+) |
| Secret redaction in results/logs | hub `redact_secrets`; Swift SWIFT-8e/10b PASS (12). No secret observed in any Layer-6 raw output |
| SQLite 3-layer (tokenizer, mode=ro, authorizer) | G.2 19/19 (preserved); native sqlite×3 PASS live (04) |
| FS jail / traversal rejection | SWIFT-3b PASS; native fs PASS (04) |
| SSRF guard (native fetch) | ICC → SSRF_DNS_PRIVATE; localhost/private blocked (SWIFT-10a) — working, possibly over-broad for one host (16, P3) |
| API auth + scopes (401 enforced; per-scope 403 design) | authenticated probes: whoami scopes {compute:execute, compute:read, jobs:read, status:read}; unauth 401 (phaseC6) |
| Install guard UNHARDENED_OR_DEPRECATED_PLUGIN | live on mcp-fetch-reference (03/06) |
| Approval-required server sync refusal | parallel/playwright refused until approve act (03) — correct |

## Architecture finding (security-relevant) — L6-SEC-001
The Swift UI's own tool path (`ChatRuntime` → `MCPToolBridge.call`) executes `mcp__*` tools **directly against stdio servers**, gated only on enabled+approved, with an **in-memory-only audit array** — it bypasses the Python ToolGateway entirely (no durable audit, no rate-limit reservation, no approval-token machinery). Proven by source read + the zero-row audit tables after the owner's completed UI tool call (file 10). The gateway path is strong; the UI path is a parallel, weaker implementation. Any future approval/audit guarantee must cover BOTH paths or unify them. Priority P1 (silent-loss of audit trail for the most-used path). Not exploited this audit; recorded, not fixed (read-only assignment).

## Credential posture
Vault 0 rows; BRAVE_API_KEY / GITHUB_TOKEN / PARALLEL_API_KEY absent from env (presence-only checks; values never read/printed). Brave native search therefore honestly BLOCKED. Parallel works keyless (hosted, no key presented by QA). No credential was typed, moved, or modified by QA.

## Not verified (locked UI)
Approval dialog presentation, one-click approve/deny UX, permission-prompt clarity, Connected Accounts screens.
