# Phase L — 12 PLI Learning Update

**Target Document Updated:** `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md`  
**Section Added:** `## 8. Phase L — Release-Blocker Remediation, Gateway Enforcement & Verification Lessons (2026-12-11)`

## Summary of Recorded Learnings

1. **Closing the Swift-to-Gateway Split (`PK-SEC-001`):** Documented the `MCPToolBridge.swift` -> `APIClient.executeToolViaGateway` -> `POST /api/v1/tools/execute` enforcement path, the production `execute()` vs `execute_tool()` bug caught during live-isolated HTTP verification, and the explicit residual scope boundary for `ColabMCPClient.swift`.
2. **Separating Process Skew from Permanent Route Defects (`PK-CAP-404`):** Documented all 5 permanent route/method/payload/scope mismatches fixed across `v1_routes.py` and `studio_mcp.py`, distinct from the untouched Dec-8 running daemon.
3. **Staged MCP Negotiation & Legacy Server Interoperability (`PK-MCP-001`):** Documented Stage 1 `server/discover` bounded probe window (`min(1.5, max(0.3, timeout_s / 4.0))`, `terminate_on_timeout=False`) for silent-drop legacy servers, adaptive `-32022` `data.supported` negotiation, and `BrokenPipeError` stderr draining in `_stdio_staged_session._send()`.
4. **Environment-Aware Regression Integrity (`P4-10` & WAL Snapshot Safety):** Documented `classify_colab_environment` and `mode=ro&immutable=1` for read-only WAL DB snapshots inside sandboxes, plus the verified 18-suite (446/446, `DB_PRESERVED: True`) and 46/46 native unit test baselines.
