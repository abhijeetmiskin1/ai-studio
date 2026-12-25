# Phase G.2 — 22 Defect Register

Copy-ready handoffs for Gemini + Neon. QA fixed nothing (§2/§28). Severities: Critical /
High / Medium / Low / Info. "Repro" = exact steps already executed this audit.

---

## G2-REG-001 — G.1 gateway suite crashes on live host (tools_count assert)
- **Priority:** High (test trust) · **Severity:** Medium product / High evidence
- **Root cause:** `tests/test_phase_g1_mcp_gateway.py:226` asserts `sync_local["tools_count"] == 36`; live sync returns 17 because `candidate/studio_mcp.py::allowed_tools()` scope-filters by the `candidate-compute` token (status:read 9 + jobs:read 3 + compute:read 3 + compute:execute 2 = 17). Sandbox (API unreachable) fell back to full catalog → 36.
- **Repro:** with `:17802` live: `STUDIO_REGISTRY_DB=/tmp/x.db AI_STUDIO_DB=/tmp/x.db python3 tests/test_phase_g1_mcp_gateway.py` → AssertionError at line 226 (tools_count 17).
- **Expected:** suite passes live; assert compares against exposed count derived from token scopes, or seeds a full-scope test token in its temp env.
- **Actual:** suite crashes in setup; runner counts EXECUTION_FAILED.
- **Fix direction:** make the assertion environment-aware (whoami scopes → expected exposed set); never widen production token scopes to satisfy a test.
- **Regression test:** run suite with live API reachable in CI-equivalent harness; add explicit exposed-vs-defined count check.

## G2-MCP-001 — "36 tools" claims false on live host (17 exposed)
- **Priority:** High · **Severity:** Medium
- **Root cause:** least-privilege scope filter (`studio_mcp.py:364-370`) + stale claims in G.1 report, catalogue card (description "36 tools", meta "7 tools" — G2-CAT-001), assignment §5/§11.
- **Repro:** §07 probe (sync → 17; whoami scopes; arithmetic 9+3+3+2).
- **Expected:** all surfaces state "36 defined, 17 exposed to seeded token".
- **Acceptance:** catalogue meta/description corrected; G.1 docs errata; test asserts exposed set.

## G2-UI-001 — LM Studio shown UP while server down
- **Priority:** High · **Severity:** Medium (false-success class)
- **Root cause:** Swift endpoint status for :1234 not reflecting liveness (stale cache or non-socket probe). Other rows (gateway/ACE-Step DOWN) correct.
- **Repro:** §17 listener map (no :1234 listener, curl refused) vs captures 12/27 badge UP; Evaluation/Live Models correctly show 0.
- **Expected:** DOWN/UNKNOWN within one probe cycle of socket refusal.
- **Fix direction:** probe on screen entry + short timer; fail closed UNKNOWN on error.
- **Regression test:** stop a dummy loopback service the UI probes; assert badge flips.

## G2-REG-002 — Runner cumulative file-hash stamp false-fails 16 suites
- **Priority:** Medium · **Severity:** Medium
- **Root cause:** `run_phase_e_regression.py:224-272` compares every suite against one pre-run file hash; a single WAL checkpoint flip of `candidate/registry/studio.db` (app-exit churn, logical identity intact) stamps all later suites DB_MUTATED.
- **Repro:** §20 fresh run (400 pass / 16 stamp-fails; canonical byte-identical; candidate logical pragmas identical).
- **Fix direction:** per-suite previous-hash comparison and/or logical-identity check (user_version/quick_check/table-count + row-count deltas on protected tables); treat checkpoint-only churn distinctly.
- **Acceptance:** rerun with apps exited mid-run still yields clean VERIFIED rows for passing suites.

## G2-SEC-001 — `custom_handlers` seam defaults ok=True, skips hub audit/limit
- **Priority:** Medium · **Severity:** Medium (review)
- **Location:** `gateway.py:1356-1363` (and native at 1713).
- **Root cause:** test facility reachable by construction; missing `ok` defaults True; bypasses `MCPHub.call_tool` reserve/audit.
- **Expected:** production wiring cannot inject handlers; missing ok must fail closed.
- **Fix direction:** explicit opt-in flag default-off outside tests; default ok False; audit custom executions identically.
- **Regression test:** attempt execution with handler returning `{}`; assert ok:false.

## G2-CAT-001 — Core Platform card contradictory tool counts (36 vs 7)
- **Priority:** Low · **Severity:** Low · **Location:** catalogue metadata → Integrations UI (capture 32).
- **Fix:** single generated count from defined/exposed sets (see G2-MCP-001).

## G2-MOD-001 — Live Models "19 installed" merges fallback sources undisclosed
- **Priority:** Low · **Severity:** Low · canonical is 16 (Evaluation card correct).
- **Fix:** label merged/fallback entries and counts.

## G2-AGT-001 — Runtime partial exhaustion returns ok:true envelope
- **Priority:** Low · **Severity:** Low · `runtime.py:478` — `stop_reason` carries cause; document + consider ok:false for partial with no answer.

## G2-BASE-001 — Frozen Phase F.2 bundle plist reports 1.5.35/1
- **Priority:** Info · **Severity:** Minor (explained, §21/PLI §6.4: source fixed to 1.7.0/2 by G.3; frozen bundle untouched by design). Next build picks up 1.7.0/2. No action on the frozen bundle.

## Pre-existing (not G.2 regressions)
- **P4-10** — phase4 suite colab-mcp BLOCKED classification (11/12), reproduced §20.
- **PD-QA-006/007** — gemma capability declaration (Phase D, still open).

## Positive closures verified this audit
PD-QA-002 class (browser honest failure), PD-QA-009 class (candidate Integrations populated `10 plugins · 3 MCP`, subprocess 42/42), G.3 QA-G2-001/002/003 mechanisms (source + suite PASS), catalogue install guard, SQLite 3-layer, approval/rate/audit stack — all live-proven, zero fake successes.
