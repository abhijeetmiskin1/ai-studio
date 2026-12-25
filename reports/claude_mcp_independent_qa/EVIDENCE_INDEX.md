# Evidence Index — Independent MCP Ecosystem QA

**Directory:** `reports/claude_mcp_independent_qa/`  
**Generated:** 2026-12-10  
**Integrity Manifest:** `reports/claude_mcp_independent_qa/SHA256SUMS.txt`

| # | File | Purpose |
|---:|---|---|
| 1 | `CLAUDE_MCP_QA_FINAL_REPORT.md` | Complete Sections A–H independent QA report + learning record |
| 2 | `MCP_SERVER_INVENTORY.csv` | Complete 14-server inventory across native registry, DB, CLI config, and plugin catalogue |
| 3 | `MCP_TOOL_INVENTORY.csv` | All 107 tools discovered via live stdio `tools/list` with schema & annotation metadata |
| 4 | `MCP_PROTOCOL_RESULTS.csv` | Live JSON-RPC `initialize`, `ping`, `tools/list`, `resources/list`, `prompts/list`, and exit codes |
| 5 | `MCP_LIVE_EXECUTION_RESULTS.csv` | Real read-only tool executions and honest `BLOCKED` / `VERIFIED` outcomes |
| 6 | `UNIFIED_GATEWAY_RESULTS.csv` | Scenarios 1–8 execution evidence against isolated `/tmp` DB |
| 7 | `MCP_SECURITY_FINDINGS.md` | Reproducible security & architectural findings (`QA-MCP-001`..`QA-MCP-005`) |
| 8 | `MCP_PERFORMANCE_RESULTS.csv` | Repeated stdio startup/init/tools-list/shutdown latency measurements |
| 9 | `GUI_ACCEPTANCE_RESULTS.md` | Honest `BLOCKED` GUI report + headless `23/23` Swift `--unit-tests` verification |
| 10 | `BLOCKED_TESTS.md` | Complete inventory of all 8 sandbox-blocked live gates with owner next steps |
| 11 | `EVIDENCE_INDEX.md` | This index |
| 12 | `SHA256SUMS.txt` | SHA-256 verification manifest for all 11 evidence files above |
| — | `screenshots/` | Intentionally empty (GUI blocked in headless sandbox) |
| — | `recordings/` | Intentionally empty (GUI blocked in headless sandbox) |
