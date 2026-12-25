# Phase D — Independent Test-Total Reconciliation (Claude Code Desktop)

Question: executive report claimed 251/251; Phase A/B/C matrix summed to
161/161; Phase D report claims 284/284. Which is reproducible?

## Method

Every suite listed in either claim was re-run independently on this
desktop (2026-12-10, sequential, exit codes captured directly — note the
engineering harness logged `EXIT=0` even for the crashing codegen suite,
so their wrapper exit codes are unreliable; per-suite PASS lines are not).

## Per-suite results (independent runs today)

| Suite | Interpreter | Claimed | Measured | Exit |
|---|---|---|---|---|
| test_phase_d_security_redteam.py | /usr/bin/python3 | 10/10 | **10/10** | 0 |
| test_abc_plugin_agent_ecosystem.py | /usr/bin/python3 | 18/18 | **18/18** | 0 |
| test_mcp_phase4.py | /usr/bin/python3 | 12/12 | **11/12** | 1 |
| test_mcp_phase3.py | /usr/bin/python3 | 20/20 | **20/20** | 0 |
| test_mcp_connectivity.py | /usr/bin/python3 | 12/12 | **12/12** | 0 |
| test_central_platform.py | /usr/bin/python3 | 35/35 | **34/35** | 1 |
| test_nextgen_integrations.py | /usr/bin/python3 | 30/30 | **30/30** | 0 |
| test_phase2_platform.py | /usr/bin/python3 | 11/11 | **11/11** | 0 |
| test_production_recovery.py | /usr/bin/python3 | 28/28 | **28/28** | 0 |
| test_qa_remediation.py | /usr/bin/python3 | 13/13 | **13/13** | 0 |
| compute_scheduler_test.py | /usr/bin/python3 | 31/31 | **31/31** | 0 |
| calc_cases.py | environments/math | 41/41 | **41/41** | 0 |
| Swift --unit-tests (phaseD bundle) | native arm64 | 23/23 | **23/23** | 0 |
| **Subtotal (their 13 suites)** | | **284** | **282** | |

Additional runnable suites in `tests/` not counted by anyone:

| Suite | Measured |
|---|---|
| deep_regression_test.py | 16/16 |
| test_kaggle_gpu_pipeline.py | 11/11 |

Non-standalone / live-service scripts (excluded from totals, honestly):
- `codegen_lru_tests.py` — fragment expecting prepended model code; crashes standalone (NameError). Not a suite.
- `security_audit.py`, `acceptance_api.py` — live probes against `:17802`; runnable here, deferred to Stage F (they touch service state; read-only probes only).
- `bench_suite.py` — needs a loaded model; Stage C.
- `acceptance_v3.sh` / `acceptance_v4.sh` / `acceptance_artifacts.sh` / `run_benchmarks.sh` — shell harnesses; Stage F.

## The two failures (root causes)

1. **P4-10 (test_mcp_phase4.py:192,197)** — `classification = "BLOCKED" if
   not colab_sync.ok else "PARTIAL"`, then asserts `== "BLOCKED"`. In the
   engineering sandbox colab-mcp cannot bind `ws://localhost`, sync fails,
   BLOCKED holds. On this real desktop colab-mcp binds and sync succeeds →
   PARTIAL → check fails. **Test assumes its sandbox; not an app defect.**
   Correct handling: environment-aware expectation (as done for P3 counts
   in QA3-002). Severity: test-only, P3.
2. **central_platform "request_logs records verified client_id/device_id
   and ignores forged X-Studio-Client"** — `GET /api/v1/requests?request_id=…`
   returned `[]`. **Root-caused (in-process instrumentation, no source
   changes): audit-after-response race.** `_log_authenticated_request`
   runs in the handler's `finally` *after* `send_json` has flushed the
   response (`scripts/studio_api.py:567-574`); the client immediately
   queries `/api/v1/requests` on a new connection/thread and deterministically
   (5/6 runs) reads `request_logs` before the INSERT commits. With a
   print-instrumented `log_request` the scheduling flips and it passes;
   with a zero-I/O wrapper it fails again (147 successful log calls).
   → **PD-QA-001, P2**: Activity/attribution queries issued right after a
   request can miss its row. Fix (authorized cycle): commit the audit row
   before the response completes, or poll-with-timeout in clients.
   Anti-spoofing itself works: when the row is present, `client_name`
   is the verified registry name, not the forged `X-Studio-Client` value
   (`studio_api.py:432-433`).

## 251 arithmetic (Phase 4)

`reports/mcp_phase4_final_acceptance/full_regression_output.txt` lists:
calc 41 + scheduler 31 + deepreg 16 + nextgen 30 + kaggle 11 +
remediation 13 + central 35 + phase2 11 + connectivity 12 + phase3 20 +
phase4 12 = 232 Python, + Swift 19 = **251**. ✔ closes exactly.
So 251 was real for its suite set (11 Python + Swift-19).

## 161 arithmetic (Phase A/B/C)

No file actually contains "161/161" except the Phase D report itself
(grep found no other source). The ABC TEST_MATRIX.csv has 27 rows.
The 161 figure cannot be traced to an authoritative inventory — most
likely a sum of sub-counts (18 ABC + subsets of others) that was never
itemized. **Verdict: 161 is not reproducible as stated.**

## Authoritative inventory (this QA)

- Their 13-suite set: **282/284** reproducible today (2 failures above).
- Full standalone runnable set (+deepreg 16, +kaggle 11): **309/311**.
- Excluded honestly: codegen fragment (crashes), live-service probes
  (Stage F), shell harnesses (Stage F), bench_suite (Stage C).

## Database identity (feeds Stage 0.2)

- Canonical table count: **46** (WAL-aware live read), **41** (bare main
  file only). Delta = FTS5 shadow tables (`chunks_fts*` ×6) +
  `sqlite_sequence` in the 3.4 MB uncheckpointed WAL. Their "41" is the
  main-file count; both numbers describe the same healthy file.
- Candidate DB hash: measured `ca238b16…` (now, and their own redteam
  RT-10 re-run printed `ca238b16a1ff…`); their report/baseline/freeze say
  `f90bce6d…`. Same file, same pragmas (0/ok/19) — hash differs by
  checkpoint/WAL state at hash time. **File-hash identity is the wrong
  tool for WAL-mode DBs; logical identity (pragmas + table/row counts)
  is stable and matches.** No evidence any test mutated either DB:
  P4-11 and RT-10 byte-checks passed in my runs too.
