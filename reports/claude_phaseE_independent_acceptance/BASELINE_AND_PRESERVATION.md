# Baseline & Preservation Audit (Independent Read-Only QA)

**Date:** 2026-12-10  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch:** `main`  
**HEAD Commit:** `df11261` (`Fix 3 UI defects caught in QA screenshot audit (hero blowout, Chat orb overlap, MLX runtime label)`)  
**Policy:** Strict read-only QA. Zero modifications outside `reports/claude_phaseE_independent_acceptance/`.

## 1. Pre-Test Git & Working Tree Snapshot
- `git log -n 3`: HEAD confirmed at `df11261` (no commits added by Phase E or QA).
- Tracked modified files: 35 files (pre-existing Phase D / Fix1 / Phase E uncommitted modifications).
- Untracked directories/files include `integrations/agent/`, `integrations/mcp/servers/`, `integrations/plugins/`, `.playwright-mcp/`, `reports/phase_e_mcp_architecture/`, `tests/test_phase_e_mcp_architecture.py`, and this QA directory `reports/claude_phaseE_independent_acceptance/`.
- `docs/integrations/PHASE_E_EXECUTIVE_REPORT.md`: **NOT PRESENT** (exists only at `reports/phase_e_mcp_architecture/PHASE_E_EXECUTIVE_REPORT.md`).

## 2. Phase E Evidence Checksums Verification
Independently ran `shasum -a 256 -c reports/phase_e_mcp_architecture/SHA256SUMS.txt`:
- **Result:** `rc=0`, **`16/16 OK`**. Every listed Phase E artifact matched its recorded SHA-256 digest.

## 3. Host Runtime & Service Environment Snapshot
- Available: `/usr/bin/python3` (`3.9.6`), `environments/math/bin/python` (`3.15.2`), `/usr/bin/git`, `/usr/bin/swift`, `/usr/bin/sqlite3`.
- Absent from PATH: `node`, `npm`, `npx`, `uvx`, `gh`.
- Unset environment credentials: `BRAVE_API_KEY`, `BRAVE_API_KEY_FILE`, `GITHUB_TOKEN`, `OPENAI_API_KEY`, `SHUTTER_URL`, `SHUTTER_API_KEY`.
- Network & WindowServer: Loopback (`:1234`, `:8484`) blocked (`PermissionError: [Errno 1]`), outbound DNS/HTTPS blocked (`gaierror: [Errno 8]`), `screencapture` blocked (`rc=1: could not create image from display`).

## 4. Preservation Guarantee
All 8 `.app` bundles (7 prior + Phase E), `registry/studio.db`, `candidate/registry/studio.db`, Keychain, Git state, and `reports/phase_e_mcp_architecture/` were re-verified after all QA tests and remained **byte-for-byte unchanged**.
