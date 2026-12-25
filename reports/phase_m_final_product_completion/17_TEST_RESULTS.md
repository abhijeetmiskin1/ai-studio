# Phase M — 17 Test Results

**Raw Evidence:** `raw/12_final_regression_18_suites.txt`, `raw/regression_results.csv`, `raw/09_mcp_and_plugin_isolated_e2e.txt`, `raw/10_live_host_acceptance.txt`, `raw/11_live_streaming_and_real_mcp.txt`, `raw/13_live_parallel_e2e_and_ddg.txt`

## 1. Final 18-Suite DB-Isolated Regression (`450/450 PASS`, `DB_PRESERVED: True`)

| # | Suite | Pass | Fail | Status | Parser | Duration |
|---|---|---:|---:|---|---|---:|
| 1 | `test_phase_l_release_blockers.py` | 29 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 495 ms |
| 2 | `test_phase_g3_security_remediation.py` | 11 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 7036 ms |
| 3 | `test_phase_g1_mcp_gateway.py` | 14 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 2551 ms |
| 4 | `test_phase_e1_intent_routing.py` | 59 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 655 ms |
| 5 | `test_phase_e_mcp_architecture.py` | 49 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 1097 ms |
| 6 | `test_phase_d_security_redteam.py` | 10 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 125 ms |
| 7 | `test_abc_plugin_agent_ecosystem.py` | 19 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 486 ms |
| 8 | `test_mcp_phase3.py` | 20 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 10369 ms |
| 9 | `test_mcp_phase4.py` | 12 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 3134 ms |
| 10 | `test_mcp_connectivity.py` | 12 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 535 ms |
| 11 | `test_central_platform.py` | 35 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 636 ms |
| 12 | `test_nextgen_integrations.py` | 30 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 1741 ms |
| 13 | `test_phase2_platform.py` | 11 | 0 | `VERIFIED` | `VERIFIED_UNITTEST` | 583 ms |
| 14 | `test_production_recovery.py` | 28 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 645 ms |
| 15 | `test_qa_remediation.py` | 13 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 1638 ms |
| 16 | `test_kaggle_gpu_pipeline.py` | 11 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 108 ms |
| 17 | `calc_cases.py` | 41 | 0 | `VERIFIED` | `VERIFIED_JSON` | 504 ms |
| 18 | `AIStudio --unit-tests (1.7.0 app)` | 46 | 0 | `VERIFIED` | `VERIFIED_TEXT` | 12274 ms |
| **Total** | **18 Suites** | **450** | **0** | **18/18 VERIFIED** | — | — |

## 2. Live Host Acceptance Probes

| Live Probe | Result | Raw Evidence |
|---|---|---|
| LM Studio `/v1/models` (`127.0.0.1:1234`) | **PASS LIVE** (HTTP `200`, 10+ local models) | `raw/10_live_host_acceptance.txt` |
| LM Studio non-streaming completion (`holo2-4b`) | **PASS LIVE** (HTTP `200`, `'LIVE OK'`, 25 tokens) | `raw/10_live_host_acceptance.txt` |
| LM Studio SSE streaming (`holo2-4b`) | **PASS LIVE** (`21` chunks) | `raw/11_live_streaming_and_real_mcp.txt` |
| Live `parallel-search` MCP sync | **PASS LIVE** (`2025-11-25`, 3 tools, `1835–2065 ms`) | `raw/10`, `raw/11`, `raw/13` |
| Live `mcp-colab` MCP sync | **PASS LIVE** (`2025-11-25`, 1 tool, `1082 ms`) | `raw/11_live_streaming_and_real_mcp.txt` |
| Live `uvx duckduckgo-mcp-server` sync | **TIMED OUT (30s & 45s)** | `raw/11`, `raw/13` |
| `swiftc -parse` (all Phase M modified Swift files) | **PASS (`rc=0`)** | Verified after final Swift edits |
