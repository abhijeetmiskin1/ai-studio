# Phase G.1 — Full 16-Suite DB-Isolated Regression Results

Command: `python3 scripts/run_phase_e_regression.py`
Native Candidate: `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio` (`sha256=915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`)

| # | Suite | Passed | Failed | Exit | Verification | Duration |
|---:|---|---:|---:|---:|---|---:|
| 1 | `test_phase_g1_mcp_gateway.py` | 14 | 0 | 0 | `VERIFIED_TEXT` | 2179 ms |
| 2 | `test_phase_e1_intent_routing.py` | 59 | 0 | 0 | `VERIFIED_TEXT` | 634 ms |
| 3 | `test_phase_e_mcp_architecture.py` | 49 | 0 | 0 | `VERIFIED_TEXT` | 1040 ms |
| 4 | `test_phase_d_security_redteam.py` | 10 | 0 | 0 | `VERIFIED_TEXT` | 124 ms |
| 5 | `test_abc_plugin_agent_ecosystem.py` | 19 | 0 | 0 | `VERIFIED_TEXT` | 488 ms |
| 6 | `test_mcp_phase3.py` | 20 | 0 | 0 | `VERIFIED_TEXT` | 10465 ms |
| 7 | `test_mcp_phase4.py` | 12 | 0 | 0 | `VERIFIED_TEXT` | 2798 ms |
| 8 | `test_mcp_connectivity.py` | 12 | 0 | 0 | `VERIFIED_TEXT` | 533 ms |
| 9 | `test_central_platform.py` | 35 | 0 | 0 | `VERIFIED_TEXT` | 628 ms |
| 10 | `test_nextgen_integrations.py` | 30 | 0 | 0 | `VERIFIED_TEXT` | 1777 ms |
| 11 | `test_phase2_platform.py` | 11 | 0 | 0 | `VERIFIED_UNITTEST` | 569 ms |
| 12 | `test_production_recovery.py` | 28 | 0 | 0 | `VERIFIED_TEXT` | 583 ms |
| 13 | `test_qa_remediation.py` | 13 | 0 | 0 | `VERIFIED_TEXT` | 302 ms |
| 14 | `test_kaggle_gpu_pipeline.py` | 11 | 0 | 0 | `VERIFIED_TEXT` | 108 ms |
| 15 | `calc_cases.py` | 41 | 0 | 0 | `VERIFIED_JSON` | 476 ms |
| 16 | `AIStudio --unit-tests (Phase F.2 app)` | 42 | 0 | 0 | `VERIFIED_TEXT` | 2302 ms |
| **Total** | **16 Suites** | **406** | **0** | **0** | **ALL VERIFIED** | **25.0 s** |

- `DB_PRESERVED: True` (both `registry/studio.db` and `candidate/registry/studio.db` byte-for-byte unchanged).
