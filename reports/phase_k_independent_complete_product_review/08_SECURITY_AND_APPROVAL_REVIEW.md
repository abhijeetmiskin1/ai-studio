# Phase K — 08 Security & Approval Review (§9 Phase F, gateway path)

Scope note: this file covers the **Python ToolGateway/MCPHub path**. The Swift UI path bypassing it is PK-SEC-001, detailed in file 09 — a gateway PASS does not downgrade that finding (§9C rule).

## A. MCP approval lifecycle — VERIFIED AUTOMATED ONLY (fresh suite)

- `approved_once=True` alone never authorizes MCPHub-dispatched tools (`integrations/agent/gateway.py:1294` — re-read this phase).
- Tokens bound to server + tool + exact `args_sha256` (`gateway.py:1355`; hub create/validate `hub.py:476,497-554`): 60 s TTL, atomic single-consume (`:545-550`), replay → `APPROVAL_REPLAY_OR_INVALID` (409).
- Fresh evidence: G.3 suite **11/11 rc0** (`raw/suite_g3_fresh.txt`) incl. replay/barrier checks (G.3-era metrics: 80 replay attempts → 10 successes/70 rejections; 400-call barrier → 200/200/200; cross-instance 2/8 approvals — historical, suite-internal).
- Missing-ID/token rejection, wrong-scope, expired-token rejection: suite-covered; Phase K did not live-probe forged tokens against production registries (would require mutating approval state — forbidden). Recorded as automated-only, honestly.

## B. Native rate-limit atomicity — VERIFIED AUTOMATED ONLY (fresh suite)

Atomic SQLite reservation/finalization in hub; reservation precedes handler; G.3 barrier checks fresh-pass. Failure/timeout/cancel/audit-write-failure consistency and cross-process scope are suite-evidenced (shared SQLite file), not live-concurrency-probed this phase. No stuck-reservation evidence in scratch (`approvals`/`mcp_policies` 0 rows presence-only).

## D. Other boundaries (static review + harmless isolated evidence)

| Boundary | Finding | Evidence level |
|---|---|---|
| SSRF / DNS-private | Native fetch to ICC blocked by guard (prior live); Swift SSRF unit tests (SWIFT-10a/b) fresh 42/42 suite | automated + prior live |
| Path traversal / FS jail | studio-filesystem prior PASS within jail; no escape demonstrated | prior live |
| Shell/terminal | readonly scope; destructive arg honestly rejected (prior) | prior live |
| Credential storage | `studio_plugin_credentials` 0 rows (canonical+scratch, presence-only); token file `-rw-------` (UI-presented pk_34); **no values read** | fresh counts |
| API binding/auth | loopback-only binds (lsof fresh); bearer required (401 unauth, 200 auth measured); scoped-token whoami prior (master=false, compute/jobs/status scopes) | **fresh live** |
| SQLite hardening | mode=ro probes used by QA; suite `integrations/core/schema.py` authorizer path suite-covered | automated |
| Prompt-injection via tool output / provenance | **not independently tested** — no claim made; recorded as open review item for owners | NOT VERIFIED |
| Subprocess isolation | stdio servers spawned per-hub; Swift stdio timeout does **not** kill child (waiter removal only, `MCPToolBridge.swift:227-235`) — orphan-risk observation feeding PK-SEC-001 context | source |
| Audit failure behaviour (gateway) | fail-closed design (gateway.py); custom-handler fail-closed check in G.3 suite fresh-pass | automated |

**Section verdict:** gateway-path security controls are real, suite-proven fresh (11/11), and honestly scoped automated-only for the token-forgery/concurrency edges. This says nothing about the Swift path — see file 09.
