# AI Studio 1.5.35 — Release Readiness Assessment

**Date:** 2026-12-09  
**Release Verdict:** **READY FOR OWNER VISUAL SPOT-CHECK & COMMIT/INSTALL APPROVAL**

---

## 1. Release Gate Scorecard

| Gate | Status | Evidence |
|---|---|---|
| **All 18 Independent QA Bugs Fixed** | **PASS** | `d4eb343`, `3afc817`, working tree (`test_qa_remediation.py` 13/13, `AIStudio --unit-tests` 13/13) |
| **Visual Audit Polish Across 32 Views** | **PASS (Code-Verified)** | `df11261` + `VoiceAndAudioViews.swift`, `NextGenLabsViews.swift`, `ManagementViews.swift` |
| **MCP Completion (Swift + Python)** | **PASS** | `tools/list`, `resources/list`, `prompts/list`, Approve/Revoke UI, 60s token gate, legacy cmd resolver |
| **Automated Regression Suite** | **PASS (155 / 155)** | All 7 suites green with raw logs archived |
| **Candidate Build & Signature** | **PASS** | `arm64` release build, ad-hoc signed, `codesign --verify --deep --strict --verbose=2` valid (`SHA-256 06db22c420252eb0aa06fcaf1c170e6a862d8d1def8502ab53a4bf2cf92bbc3f`) |
| **Canonical DB & QA Evidence Integrity** | **PASS** | `studio.db` `ok`, `reports/evals/` = 12, `reports/mlflow_bundles/` = 6, QA evidence untouched |
| **Live Interactive GUI Verification** | **PENDING OWNER (60s)** | Blocked inside macOS sandbox (`osascript` `-10827`); owner checklist below |
| **Git Commit / Tag / Install to `/Applications`** | **HELD FOR OWNER APPROVAL** | Per policy: never commit, push, or overwrite installed app without explicit approval |

---

## 2. 60-Second Owner Verification & Install Checklist (Local Terminal)

1. **Launch Candidate App & Visually Spot-Check 6 Updated Views:**
   ```bash
   open "/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.5.35.app"
   ```
   Verify: Overview (`32 Workspaces` + compact hero), Chat (Send button unobstructed), Model Library (MLX labels), Voice & Transcription (`en` / `English` unclipped), Observability Lab (even 4-card KPI row), Integrations (`APPROVED`/`UNAPPROVED` badge + `Approve`/`Revoke` button).
2. **Approve Git Commit (if satisfied):** Tell Gemini to commit the remaining working-tree remediation files cleanly (keeping pre-existing unrelated edits separated if desired).
3. **Optional Install to `~/Applications`:**
   ```bash
   cp -R "/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.5.35.app" "/Users/abhijeetmiskin/Applications/AI Studio.app"
   ```
