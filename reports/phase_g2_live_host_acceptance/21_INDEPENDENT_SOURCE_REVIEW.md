# Phase G.2 — 21 Independent Source Review

Review of actual G.1 + G.3 changes against baseline plus live-host evidence from this
audit. Priority files read in full or in relevant part; line refs to current tree.

## Claim challenges (§22 fifteen) — verdicts

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Every discovered MCP tool uses unified ToolGateway | CONFIRMED | `_execute_mcp_tool` dispatch (§08 live) |
| 2 | No capability bypasses permission enforcement | CONFIRMED with note | Direct hub call also enforces deny/prompt (live §11); G.3 closed the `approved_once` MCP bypass. Note: `custom_handlers` seam remains (below) |
| 3 | Native definitions cannot drift | CONFIRMED | Schema derived from `build_server()._tools` at import; live equality probed §07 |
| 4 | Approval tokens cannot be replayed | CONFIRMED | Atomic consume + G.3 `BEGIN IMMEDIATE` + lock; live replay rejected (§11); G.3 8×10 concurrency suite PASS in §20 run |
| 5 | Rate limiting cannot be bypassed by concurrency | CONFIRMED (G.3) | Atomic reservation (`_reserve_native_execution`, `gateway.py:689-770`); G.3 barrier suites PASS (9/9) |
| 6 | Audit failure fail-closed | CONFIRMED | Live §11 + reservation-failure-zero-handler (G.3 lifecycle check) |
| 7 | Schema validation cannot be bypassed | CONFIRMED | Live `INVALID_ARGUMENTS` incl. `additionalProperties` (§08) |
| 8 | Canonical identities unambiguous | CONFIRMED | Strict 3-segment parse; malformed matrix audited (§08) |
| 9 | Deprecated plugins cannot execute | CONFIRMED | Install guard live-proven (§15); legacy not seeded |
| 10 | Browser declarations truthful | CONFIRMED | `engine_wired:false`, `execution_capable:false`, live honest failure (§14) |
| 11 | DB protections at all three layers | CONFIRMED | Live adversarial matrix 19/19 (§12) |
| 12 | Regression suites cannot pollute protected DBs | PARTIAL | Env isolation held (canonical untouched); runner's file-hash stamp over-fires (G2-REG-002) |
| 13 | Persistent stdio sessions recover safely | CONFIRMED (static + G.1/G.3 suites) | Crash→`PROTOCOL_ERROR`; not force-crashed live this audit |
| 14 | Subprocess cancellation does not leak children | CONFIRMED | Runner source + SWIFT-12k/l live 42/42 (§16) |
| 15 | Non-MCP tools remain compatible | CONFIRMED | Legacy native `approved_once` preserved (G.3 §6.1); 400 checks pass (§20) |

## Five G.1 review fixes — re-verified

1. Atomic `cur.rowcount` consume — present, live replay rejected (§11).
2. Crash empty-response `PROTOCOL_ERROR` — present in hub `_run_session` (static §02).
3. 36× discovery batching — present; live p95 1.133 ms (§19).
4. SQLite comment/quoted-table alignment — live matrix PASS (§12).
5. `additionalProperties` backward-compat — present; live extra-arg rejected where declared (§08).

## Defects / review items found in source

| ID | Severity | Location | Issue |
|---|---|---|---|
| G2-SEC-001 | Medium (review) | `gateway.py:1356-1363` | `custom_handlers` seam: caller-supplied handler short-circuits `MCPHub.call_tool`, defaults missing `ok` to **True**, skips hub audit-log/rate-reserve. Intended test facility (G.3 uses it), but reachability from any non-test caller must be proven impossible by engineering. Recommend: gate behind explicit `allow_custom_handlers` construction flag, default False in production wiring, and never default `ok` to True. |
| G2-SEC-002 | Low (review) | `gateway.py` native path + `runtime.py:435` | Legacy `approved_once` boolean still authorizes **native** allow_once tools without token. Preserved deliberately for compat; runtime passes caller-approved names. Acceptable if callers are trusted (in-app runtime), but document the trust boundary. |
| G2-REG-002 | Medium | `run_phase_e_regression.py:224-272` | Cumulative single-baseline file-hash mutation stamp (§20). |
| G2-MCP-001 | Medium | `candidate/studio_mcp.py:364-370` + claims | Scope-filtered 17-vs-36 (§07). Behaviour secure; claims/docs/tests wrong. |
| G2-UI-001 | Medium | Swift endpoint-status probing | LM Studio UP falsehood (§04/§17). |
| G2-BASE-001 | Minor | Frozen bundle plist | 1.5.35 (explained: source fixed by G.3; bundle frozen by design) (§01). |
| G2-MOD-001 | Low | Live Models counts | 19 (merged) vs 16 (canonical) undisclosed (§05). |
| G2-CAT-001 | Low | Catalogue card metadata | "36 tools" vs "7 tools" contradiction (§15). |
| G2-AGT-001 | Low | `runtime.py:478` | Partial exhaustion returns envelope `ok:true` with `stop_reason` carrying cause — consumers must check `stop_reason`. |

## PLI review (§29) — `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` (134 ln, read-only review)

**Strengths:** §§3–6 are accurate, mechanism-level root-cause writing (intent guards,
pipe deadlock, drift elimination, G.3 TOCTOU/token analysis). §6.4 correctly explains
the bundle-version archaeology. All mechanisms described were verified in code.

**Missing / misleading (handoff to Gemini+Neon, PLI doc not edited):**
1. §5.6/§5.1 still state "36 tools" unqualified and §5.6 "16 suites" — both stale on the
   live host (17 exposed; 17 suites incl. G.3). Add defined-vs-exposed distinction
   (scope filtering) and the G.1-suite live-host crash (G2-REG-001) as a debugging lesson.
2. No mention of G2-UI-001 (stale endpoint status) — add as a false-success case study
   alongside PD-QA-002: status must be probed, not cached.
3. The runner's cumulative-hash stamp (G2-REG-002) deserves a §3-style entry: logical vs
   file-byte identity for WAL databases.
4. `custom_handlers` trust boundary (G2-SEC-001) undocumented.

No PLI edit was made (QA read-only, §29).
