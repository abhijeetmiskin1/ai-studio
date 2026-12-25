# Phase G.2 — 20 Regression and Compatibility

Fresh full run this audit: `python3 scripts/run_phase_e_regression.py --csv /tmp/g2_regression.csv`
(raw log retained at `/tmp/g2_regression_raw.txt`). Runner targets the exact Phase F.2
binary (sha256 printed: `915087ea…`, matching expected). 17 suites (G.1 reported 16;
a `test_phase_g3_security_remediation.py` suite has since been added by engineering).

## Raw result

Aggregate: **400 passed, 16 failed** (parser-counted). `DB_PRESERVED: False`. Canonical DB
hash identical before/after (`9734a341…`); candidate DB file hash differed
(before `053ef6fd…` — already different from this audit's start-of-day `58beee44…` —
after `afd634c4…`). Per-suite detail:

| Suite | Pass | Fail | rc | Parser | Notes |
|---|---|---|---|---|---|
| test_phase_g3_security_remediation | 9 | 0 | 0 | VERIFIED_TEXT | **VERIFIED** (only suite stamped clean) |
| test_phase_g1_mcp_gateway | 0 | 1 | 1 | EXECUTION_FAILED | Crashes at setup assert (see below) |
| test_phase_e1_intent_routing | 59 | 1 | 0 | VERIFIED_TEXT | fail is mutation stamp |
| test_phase_e_mcp_architecture | 49 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_phase_d_security_redteam | 10 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_abc_plugin_agent_ecosystem | 19 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_mcp_phase3 | 20 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_mcp_phase4 | 11 | 1 | 0 | VERIFIED_TEXT | rc=1: pre-existing P4-10 (colab classification) reproduced |
| test_mcp_connectivity | 12 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_central_platform | 35 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_nextgen_integrations | 30 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_phase2_platform | 11 | 1 | 0 | VERIFIED_UNITTEST | mutation stamp |
| test_production_recovery | 28 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_qa_remediation | 13 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| test_kaggle_gpu_pipeline | 11 | 1 | 0 | VERIFIED_TEXT | mutation stamp |
| calc_cases | 41 | 1 | 0 | VERIFIED_JSON | mutation stamp |
| AIStudio --unit-tests | 42 | 1 | 0 | VERIFIED_TEXT | mutation stamp (42/42 re-verified directly in §16) |

## Root cause 1 — G2-MCP-001 breaks engineering's own G.1 suite on the live host

`test_phase_g1_mcp_gateway.py:226` asserts `sync_local["tools_count"] == 36`. On the live
host the seeded candidate-compute token scopes the server to **17** (§07), so the suite
crashes in setup (reproduced isolated: `AssertionError … tools_count: 17`). The sandbox
claim "406/406" cannot reproduce on a live host with the API reachable. Severity: the
suite's expectation is wrong for live hosts, not the product behaviour (secure-by-design
filter) — but a regression suite that crashes when the system is healthy is a real
engineering defect (**G2-REG-001**, High for test trust).

## Root cause 2 — runner mutation stamp is cumulative + file-hash-only (G2-REG-002)

Runner logic (`run_phase_e_regression.py:224-272`): `canon_before/cand_before` captured
once; after **every** suite it compares current file hashes against that single baseline.
The candidate DB file flipped exactly once during the window (its mtime 01:25:10 falls
inside the run; both AIStudio apps exited during the window — owner action, QA sent no
signals; WAL checkpoint on exit rewrites the main file). From that suite onward **every**
suite is stamped `DB_MUTATED` (16 false fails) even though logical identity is intact:

- canonical: `9734a341…` unchanged all audit; mtime still Dec 10 12:33:52.
- candidate logical: `user_version=0, quick_check=ok, 19 tables` — identical to baseline
  (bare-main count 41→46 difference earlier was WAL shadow tables, explained in §01).
- No suite wrote either DB (env isolation held; canonical never moved).

The runner design conflates *file-byte* churn of a WAL DB with *logical* mutation, and
the cumulative baseline turns one flip into 16 failures. **G2-REG-002 (Medium):** compare
per-suite (previous-suite hash) and/or logical pragmas, and quiesce/ignore checkpoint
churn of the non-target candidate DB.

## What actually passed

Excluding the two artifacts above: **400 checks genuinely passed**, including G.3's
9/9 security-remediation checks (approval-bypass closure, atomic rate-limit under
concurrency, version-source checks) and Swift 42/42. calc_cases 41/41 under the project
python (runner correct). Only genuine functional failure: pre-existing **P4-10**
(colab-mcp BLOCKED classification in phase4 suite, 11/12) — known since Phase D era.

## G.1 SHA256SUMS verification

`reports/phase_g1_mcp_gateway_remediation/SHA256SUMS.txt` (18 entries) — verified in
step 12 against current files (pending at time of writing).

## Verdict

Regression evidence: **PARTIAL**. The suites' functional content passes (400) on the live
host, but engineering's headline claims do not reproduce as stated: 17 suites (not 16),
G.1 suite crashes live (G2-REG-001), runner over-stamps mutation (G2-REG-002),
`DB_PRESERVED: False` is a file-hash artefact with canonical DB provably untouched.
G.1's "406/406, DB_PRESERVED True" was a sandbox-truth that does not transfer unchanged.
