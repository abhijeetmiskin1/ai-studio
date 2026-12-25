# Phase L — 08 Regression Results

**Runner:** `python3 scripts/run_phase_e_regression.py --csv reports/phase_l_release_blocker_remediation/raw/regression_results.csv`  
**Raw Logs:** `raw/regression_18_suites.txt`, `raw/regression_results.csv`, `raw/phase_l_tests_standalone.txt`, `raw/swift_unit_tests_1_7_0.txt`  
**Aggregate Result:** **18/18 suites VERIFIED — 450 passed, 0 failed (`rc=0`), `DB_PRESERVED: True`**  
**Native 1.7.0 Binary Result:** **46 passed, 0 failed (`rc=0`, integrated as Suite 18)**

## 1. Full 18-Suite DB-Isolated Regression Table

| # | Suite | Pass | Fail | Status | Parser | Duration |
|---|---|---:|---:|---|---|---:|
| 1 | `test_phase_l_release_blockers.py` | 29 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 483 ms |
| 2 | `test_phase_g3_security_remediation.py` | 11 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 7390 ms |
| 3 | `test_phase_g1_mcp_gateway.py` | 14 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 2219 ms |
| 4 | `test_phase_e1_intent_routing.py` | 59 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 738 ms |
| 5 | `test_phase_e_mcp_architecture.py` | 49 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 1299 ms |
| 6 | `test_phase_d_security_redteam.py` | 10 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 140 ms |
| 7 | `test_abc_plugin_agent_ecosystem.py` | 19 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 515 ms |
| 8 | `test_mcp_phase3.py` | 20 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 10616 ms |
| 9 | `test_mcp_phase4.py` | 12 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 2879 ms |
| 10 | `test_mcp_connectivity.py` | 12 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 540 ms |
| 11 | `test_central_platform.py` | 35 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 626 ms |
| 12 | `test_nextgen_integrations.py` | 30 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 1767 ms |
| 13 | `test_phase2_platform.py` | 11 | 0 | `VERIFIED` | `VERIFIED_UNITTEST` | 567 ms |
| 14 | `test_production_recovery.py` | 28 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 559 ms |
| 15 | `test_qa_remediation.py` | 13 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 1633 ms |
| 16 | `test_kaggle_gpu_pipeline.py` | 11 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 102 ms |
| 17 | `calc_cases.py` | 41 | 0 | `VERIFIED` | `VERIFIED_JSON` | 464 ms |
| 18 | `AIStudio --unit-tests (1.7.0 app)` | 46 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 12264 ms |
| **Total** | **18 Suites** | **450** | **0** | **18/18 VERIFIED** | — | — |

## 2. Native 1.7.0 Binary & Swift Syntax Verification

- **`AI Studio 1.7.0.app/Contents/MacOS/AIStudio --unit-tests`:** **46 passed, 0 failed** (`rc=0`), including `SWIFT-13a`–`13d` (not yet present in the older Phase F.2 `.app` invoked by Suite 18 of `run_phase_e_regression.py`).
  - `CFBundleShortVersionString`: `1.7.0`
  - `CFBundleVersion`: `2`
  - Binary SHA-256: `d7879ff1649ecb4370636f5934ad1780d5ac113a46294208999b19a434b8fd94`
  - Binary mtime: `Dec 11 14:56:23 2026` (newer than all 4 core Phase L Swift files modified `14:40–14:41`; older than later SwiftUI visual polish edits, which require an owner rebuild outside sandbox).
- **`swiftc -parse`** on `MCPToolBridge.swift`, `APIClient.swift`, `ChatRuntime.swift`, `RemediationUnitTests.swift`, and `ColabMCPClient.swift`: **PASS (`rc=0`)**.
- **`pytest` Note:** `pytest` is not installed in any Python interpreter on this host (`/usr/bin/python3`, `/opt/homebrew/bin/python3`, `/opt/homebrew/bin/python3.11`). `tests/test_phase_l_release_blockers.py` was executed standalone (`29/29 PASS`) and its pytest-compatible entry point `test_phase_l_release_blockers_suite()` was imported and invoked directly (`PYTEST_ENTRYPOINT_OK`).

## 3. Protected Database Integrity

- `registry/studio.db`: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (before == after)
- `candidate/registry/studio.db`: `547151b1ae207be7d79aa3c6838c3cd879eee4558b56406aafc00adce0ce29be` (before == after)
- `DB_PRESERVED`: `True`
