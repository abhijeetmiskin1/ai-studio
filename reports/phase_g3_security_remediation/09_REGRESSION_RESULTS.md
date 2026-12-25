# 09 — Full 17-Suite Isolated Regression Results

**Runner:** `python3 scripts/run_phase_e_regression.py --csv reports/phase_g3_security_remediation/regression_results.csv`
**Aggregate Result:** **17/17 suites VERIFIED — 415 passed, 0 failed**
**Database Preservation:** `DB_PRESERVED: True` (both `registry/studio.db` and `candidate/registry/studio.db` SHA-256 unchanged)

| # | Suite | Passed | Failed | Duration (ms) | Status |
|---|---|---:|---:|---:|---|
| 1 | `test_phase_g3_security_remediation.py` | 9 | 0 | 6795 | VERIFIED |
| 2 | `test_phase_g1_mcp_gateway.py` | 14 | 0 | 2249 | VERIFIED |
| 3 | `test_phase_e1_intent_routing.py` | 59 | 0 | 669 | VERIFIED |
| 4 | `test_phase_e_mcp_architecture.py` | 49 | 0 | 1246 | VERIFIED |
| 5 | `test_phase_d_security_redteam.py` | 10 | 0 | 164 | VERIFIED |
| 6 | `test_abc_plugin_agent_ecosystem.py` | 19 | 0 | 561 | VERIFIED |
| 7 | `test_mcp_phase3.py` | 20 | 0 | 11100 | VERIFIED |
| 8 | `test_mcp_phase4.py` | 12 | 0 | 2962 | VERIFIED |
| 9 | `test_mcp_connectivity.py` | 12 | 0 | 538 | VERIFIED |
| 10 | `test_central_platform.py` | 35 | 0 | 621 | VERIFIED |
| 11 | `test_nextgen_integrations.py` | 30 | 0 | 1770 | VERIFIED |
| 12 | `test_phase2_platform.py` | 11 | 0 | 653 | VERIFIED |
| 13 | `test_production_recovery.py` | 28 | 0 | 565 | VERIFIED |
| 14 | `test_qa_remediation.py` | 13 | 0 | 296 | VERIFIED |
| 15 | `test_kaggle_gpu_pipeline.py` | 11 | 0 | 107 | VERIFIED |
| 16 | `calc_cases.py` | 41 | 0 | 466 | VERIFIED_JSON |
| 17 | `AIStudio --unit-tests (Phase F.2 app)` | 42 | 0 | 2315 | VERIFIED |
| | **TOTAL** | **415** | **0** | **32,777** | **17/17 PASS** |

Raw CSV output is preserved at `reports/phase_g3_security_remediation/regression_results.csv`.
