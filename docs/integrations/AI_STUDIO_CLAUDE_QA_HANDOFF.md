# AI Studio 1.5.35 — Independent QA Handoff (Claude Code Desktop)

**Handoff Scope:** MCP Ecosystem Phase 3  
**Independent QA Rule:** Read-only forensic verification. Do **not** modify application source code, commit/reset Git, or overwrite candidate app bundles during QA.

---

## 1. Frozen Build & Repository Identity

- **Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`
- **Branch / Base Commit:** `main` @ `df11261` (with uncommitted Phase 3 working-tree changes)
- **Preserved Baseline Candidate:**
  - Path: `native/AIStudio/build/AI Studio 1.5.35.app`
  - Binary SHA-256: `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc`
- **Phase 3 Candidate Under Test:**
  - Path: `native/AIStudio/build/AI Studio 1.5.35-phase3.app`
  - Binary SHA-256: `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5`
- **Primary Phase 3 Code Changes:**
  - `integrations/mcp/hub.py`
  - `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift`
  - `native/AIStudio/Sources/AIStudio/Features/ManagementViews.swift`
  - `native/AIStudio/Sources/AIStudio/App/AIStudioApp.swift`
  - `tests/test_mcp_phase3.py`

---

## 2. Evidence Artifacts to Verify

1. `docs/integrations/AI_STUDIO_MCP_PHASE3_ACCEPTANCE.md`
2. `docs/integrations/AI_STUDIO_MCP_PHASE3_TOOL_MATRIX.csv`
3. `docs/integrations/AI_STUDIO_MCP_OWNER_ACCEPTANCE.md`
4. `reports/mcp_phase3_acceptance/SHA256SUMS.txt` and JSON/CSV files:
   - `server_discovery.json`
   - `tool_inventory.json`
   - `tool_execution_matrix.csv`
   - `mcphub_lifecycle.json`
   - `security_audit.json`
   - `performance_metrics.json`

Verify evidence integrity:
```bash
cd "/Users/abhijeetmiskin/AppData/Ai studio/reports/mcp_phase3_acceptance"
shasum -a 256 -c SHA256SUMS.txt
```

---

## 3. Reproducible Read-Only Verification Commands

1. **Verify candidate binaries & signatures:**
   ```bash
   cd "/Users/abhijeetmiskin/AppData/Ai studio"
   shasum -a 256 \
     "native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio" \
     "native/AIStudio/build/AI Studio 1.5.35-phase3.app/Contents/MacOS/AIStudio"
   codesign --verify --deep --strict "native/AIStudio/build/AI Studio 1.5.35-phase3.app"
   ```
2. **Run Swift native unit tests:**
   ```bash
   "native/AIStudio/build/AI Studio 1.5.35-phase3.app/Contents/MacOS/AIStudio" --unit-tests
   ```
   Expected: `13/13 PASSED`.
3. **Run Phase 3 MCP verification suite:**
   ```bash
   python3 -u tests/test_mcp_phase3.py
   ```
   Expected: `20/20 checks passed`.
4. **Run Phase 2 MCP connectivity + platform regression suites:**
   ```bash
   python3 -u tests/test_mcp_connectivity.py
   python3 -u tests/test_phase2_platform.py
   python3 -u tests/test_central_platform.py
   python3 -u tests/test_qa_remediation.py
   ```
5. **Verify database integrity & preserved artifact directories:**
   ```bash
   python3 -c '
   import sqlite3, os
   for p in ["registry/studio.db", "candidate/registry/studio.db"]:
       c = sqlite3.connect(p)
       print(p, "user_version=", c.execute("PRAGMA user_version").fetchone()[0],
             "integrity=", c.execute("PRAGMA integrity_check").fetchone()[0])
       c.close()
   print("evals=", len(os.listdir("reports/evals")), "mlflow=", len(os.listdir("reports/mlflow_bundles")))
   '
   ```

---

## 4. Known Honest Boundaries (Do Not Treat as Hidden Regressions)

- **`colab-mcp` live WebSocket & Colab tab:** Classified `BLOCKED` inside headless sandbox (`PermissionError` on loopback socket bind). Must be verified on the owner's live desktop session per `AI_STUDIO_MCP_OWNER_ACCEPTANCE.md`.
- **Native macOS GUI screenshots / live button clicks:** Classified `BLOCKED` in headless sandbox. Must be captured/verified by the owner or Claude Code Desktop on the interactive desktop session.
- **Live `studio_api :17802` and `shuttrr :8484` daemon tool execution:** Classified `PARTIAL` until both daemons are started in the live desktop environment.
- **`tests/calc_cases.py`:** 9/41 cases require `pint`/`sympy` (not installed in default system `python3`).
- **`registry/studio.db` `user_version`:** Advanced additively from `0` to `16` during `P3-18` (`nextgen_cli.py mcp-seed`), with `PRAGMA integrity_check = ok` and zero data loss.
