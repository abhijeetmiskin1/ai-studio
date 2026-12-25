# DB-Safe Regression & Integrity Results (Phase G)

## 1. Why Legacy `run_phase_e_regression.py` Was Not Run Blindly
Inspection of `scripts/run_phase_e_regression.py` confirmed two issues:
1. It executes 15 suites including legacy suites (`test_mcp_phase3.py`, `test_mcp_phase4.py`, `test_central_platform.py`, `test_phase2_platform.py`, `test_production_recovery.py`, `test_qa_remediation.py`) that wrote to `candidate/registry/studio.db` during Phase F.2.
2. Its final Swift test entry still targets the older `AI Studio 1.7.0-phaseE-mcp-verified.app` bundle rather than the Phase F.2 hardened bundle `AI Studio 1.7.0-phaseF2-subprocess-hardened.app`.

To preserve strict read-only guarantees in Phase G, only strictly DB-isolated suites and the Phase F.2 native unit tests were executed, with pre- and post-run SHA-256 verification on both SQLite databases.

## 2. Executed DB-Isolated Suites (5 / 5 PASS — 201 Passed, 0 Failed, 0 Skipped)

| Suite | Command | Exit Code | Result | DB Isolation |
|---|---|---:|---|---|
| `test_phase_e1_intent_routing.py` | `python3 tests/test_phase_e1_intent_routing.py` | `0` | **59 passed, 0 failed** | `ISO-02` verified untouched |
| `test_phase_e_mcp_architecture.py` | `python3 tests/test_phase_e_mcp_architecture.py` | `0` | **49 passed, 0 failed** | `ISO-02` verified untouched |
| `test_phase_d_security_redteam.py` | `python3 tests/test_phase_d_security_redteam.py` | `0` | **10 passed, 0 failed** | `RT-10` verified untouched |
| `calc_cases.py` | `environments/math/bin/python tests/calc_cases.py` | `0` | **41 passed, 0 failed** | Stateless math verification |
| `AIStudio --unit-tests` (Phase F.2) | `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio --unit-tests` | `0` | **42 passed, 0 failed** | Includes `SWIFT-12a..12r` |

## 3. Database Preservation Proof
- **`registry/studio.db`:**
  - Before: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`
  - After:  `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (`UNCHANGED`)
- **`candidate/registry/studio.db`:**
  - Before: `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e`
  - After:  `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e` (`UNCHANGED`)
