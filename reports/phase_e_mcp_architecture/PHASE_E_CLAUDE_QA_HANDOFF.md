# AI Studio 1.7.0 — Phase E Independent QA Handoff (Claude Code Desktop)

**Candidate Bundle:** `native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app`  
**Evidence Directory:** `reports/phase_e_mcp_architecture/`  
**Overall Phase E Status:** `PARTIAL` (all 5 offline/architectural QA findings remediated and verified across 14 suites / 275 checks; live network/daemon/GUI tests and independent Claude QA re-verification remain open)

## 1. Finding-by-Finding Remediation Map

| Finding ID | Root Cause | Files Changed | Verification Evidence |
|---|---|---|---|
| `QA-MCP-001` | Bare substring matching in `classify_intent_and_route` triggered `web_search` on conceptual CS queries (`binary search tree`) | `integrations/agent/runtime.py` | `PHASE_E_ROUTING_RESULTS.csv` (`22/22 VERIFIED`, 10/10 negative conceptual queries select 0 tools) |
| `QA-MCP-002` | `TOOL_OUT_OF_SCOPE`, `CANCELLED`, `LOOP_PREVENTED`, and `UNKNOWN_TOOL` rejections skipped `agent_tool_executions`; audit DB failures were unhandled | `integrations/agent/gateway.py`, `integrations/agent/runtime.py` | `PHASE_E_AUDIT_INTEGRITY_RESULTS.csv` (`11/11 VERIFIED`, including simulated DB write failure preserving deny-by-default) |
| `QA-MCP-003` | `studio-browser` missing from `catalogue.json`; `ToolGateway` mapped `browser_navigate` to `playwright-browser-official`; missing `lifecycle_state` | `integrations/plugins/catalogue.json`, `integrations/agent/gateway.py`, `integrations/mcp/servers/browser_mcp.py`, `tests/test_abc_plugin_agent_ecosystem.py` | `PHASE_E_BROWSER_ARCHITECTURE.md`, `PHASE_E_REGISTRY_CONSISTENCY_RESULTS.csv` (`CON-01..CON-07`) |
| `QA-MCP-004` | Unclear separation between catalogue-available, installed, and synced `mcp_capabilities` lifecycle | `tests/test_phase_e_mcp_architecture.py` | `PHASE_E_MCP_LIFECYCLE_MODEL.md`, `PHASE_E_REGISTRY_CONSISTENCY_RESULTS.csv` (`CON-08..CON-10`, all 7 native servers synced = 20 tools) |
| `QA-MCP-005` | Unreconciled bundle/DB/artifact provenance (`phaseD-fix1.app`, `KaggleClient.swift`, `.playwright-mcp/`, `candidate/registry/studio.db`) | Read-only provenance audit | `PHASE_E_ARTIFACT_PROVENANCE.md`, `PHASE_E_BUNDLE_COMPARISON.csv`, `PHASE_E_DATABASE_RECONCILIATION.md`, `PHASE_E_BASELINE_SHA256SUMS.txt` |

## 2. Reproducible Read-Only Verification Commands for Claude Code Desktop
```bash
cd "/Users/abhijeetmiskin/AppData/Ai studio"
shasum -a 256 -c reports/phase_e_mcp_architecture/SHA256SUMS.txt
python3 tests/test_phase_e_mcp_architecture.py
python3 tests/test_phase_d_security_redteam.py
python3 tests/test_abc_plugin_agent_ecosystem.py
environments/math/bin/python tests/calc_cases.py
"native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app/Contents/MacOS/AIStudio" --unit-tests
codesign --verify --deep --strict --verbose=2 "native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app"
```

## 3. Live Checks Remaining for Host macOS / Independent QA
See `PHASE_E_BLOCKED_TESTS.md`: live Brave Search, public HTTPS Fetch, GitHub API, `@playwright/mcp` Chromium navigation, LM Studio `:1234`, Shuttrr `:8484`, Colab OAuth pairing, and SwiftUI WindowServer GUI inspection.
