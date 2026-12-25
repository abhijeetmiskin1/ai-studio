# Complete Product Acceptance — 12 Automated Test Results (Part 12)

Fresh runs 2026-12-11 on this host. Commands + real results; automated ≠ live acceptance (assignment rule kept throughout).

| Suite / command | Result | Notes |
|---|---|---|
| `python3 tests/test_phase_g3_security_remediation.py` | **11/11 PASS** (6.1s, rc=0) | QA-G2-001 token approvals, QA-G2-002 atomic rate-limit (200 accept/200 reject exact), QA-G2-003 versions (`raw_test_results/suite_g3.txt`) |
| `python3 tests/test_mcp_phase4.py` (direct) | 11/12 (P4-10 FAIL) | see below |
| `python3 scripts/run_phase_e_regression.py` (17 suites) | **416 passed, 1 failed**, rc=1, DB_PRESERVED True | Runner targets FROZEN F.2 binary (915087ea…) for its Swift row — documented G2-REG-002 design. Canonical hash unchanged throughout; candidate logical identity intact (WAL churn only) (`raw_test_results/regression_runner_full.txt`) |
| `AI Studio 1.7.0.app/.../AIStudio --unit-tests` (NEW binary) | **42/42 PASS** (2.2s, rc=0) | Fresh on the running candidate binary, incl. PD-QA-009 pipe-drain + SWIFT-12 subprocess hardening (`raw_test_results/swift_unit_tests_170.txt`) |

## The one failure — P4-10 root-caused (test assumption, not product defect)
`test_mcp_phase4.py:189-197`: classification = BLOCKED if colab sync fails else PARTIAL; check asserts BLOCKED ("in sandbox"). Written for a network-restricted sandbox where the colab MCP sync cannot complete. On this live host sync **succeeds** (1 tool, protocol 2025-11-25) → classification PARTIAL → check FAIL. Product truth unchanged: colab `open_colab_browser_connection` execution still honestly times out (no pairing/session, file 04). Classification wording in the test conflates "sync succeeded" with "feature works" — recommend rewriting P4-10 to assert execution-level honesty. **Not counted as a product failure.**

## Suite breakdown (runner)
G.3 11/11 · G.1 gateway 14/14 (note: G.1 suite's old live tools_count==36 assert no longer crashes the runner run — suite passes as-is; the 36-claim remains false in docs/catalogue, see 15) · E.1 intent 59/59 · E MCP arch 49/49 · D redteam 10/10 · ABC 19/19 · Phase3 20/20 · Phase4 11/12 · connectivity 12/12 · central 35/35 · nextgen 30/30 · phase2 11/11 · recovery 28/28 · QA remediation 13/13 · kaggle 11/11 · calc_cases 41/41 · Swift (F.2) 42/42.

## Live-vs-mock honesty
These suites run isolated temp DBs and stub transports by design; they prove logic/security invariants. Live-service proof in this package comes only from files 03–11 executions against real servers/binaries. No suite result was used to claim an external service works.
