# Phase M — 09 Workflow Acceptance

| Workflow | Verification Level | Evidence | Status |
|---|---|---|---|
| **Chat -> Intent Routing -> Tool Selection -> Gateway Auth -> Execution -> Audit** | Isolated E2E + Swift Unit Tests | `test_phase_e1_intent_routing.py` (59/59), `test_phase_l_release_blockers.py` (29/29), `SWIFT-13a..13d` (4/4) | **PASS (Automated/Isolated)**; interactive GUI walkthrough pending owner rebuild |
| **Calculator / SymPy Symbolic Computation** | Live Python Engine | `calc_cases.py` (`41/41 VERIFIED_JSON`) | **PASS** |
| **Local File Read & Directory Inspection (Jailed)** | Isolated ToolGateway E2E | `raw/09_mcp_and_plugin_isolated_e2e.txt` (`fs_list_dir`, `fs_read_file` ok; out-of-jail blocked) | **PASS** |
| **SQLite Read-Only Inspection** | Isolated ToolGateway E2E | `test_phase_g1_mcp_gateway.py` (14/14), `raw/09_mcp_and_plugin_isolated_e2e.txt` (`PATH_OUTSIDE_JAIL`) | **PASS** |
| **Live Local LLM Chat & Streaming** | Live LM Studio (`holo2-4b`) | `raw/10_live_host_acceptance.txt`, `raw/11_live_streaming_and_real_mcp.txt` | **PASS LIVE** |
| **NextGen Datasets, Experiments, Eval & Kaggle Pipelines** | Isolated Regression | `test_nextgen_integrations.py` (30/30), `test_kaggle_gpu_pipeline.py` (11/11), `SWIFT-12a..12r` (18/18) | **PASS (Isolated)**; remote Kaggle/HF/MLflow require external credentials |
| **Production Recovery & Job Lifecycle** | Isolated Regression | `test_production_recovery.py` (28/28), `test_central_platform.py` (35/35) | **PASS (Isolated)** |
