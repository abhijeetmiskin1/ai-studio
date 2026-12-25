# Phase E Stage A — Artifact Provenance & Reconciliation (`QA-MCP-005`)

**Date:** 2026-12-10  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch / HEAD:** `main` @ `df11261`  
**Baseline Checksums:** `reports/phase_e_mcp_architecture/PHASE_E_BASELINE_SHA256SUMS.txt`  
**Full Bundle File Comparison:** `reports/phase_e_mcp_architecture/PHASE_E_BUNDLE_COMPARISON.csv`

---

## 1. Complete Artifact Provenance Table

| Artifact | Origin | Current Hash / State | Relationship to Phase D | Relationship to Fix1 | Action |
|---|---|---|---|---|---|
| `AI Studio 1.7.0-phaseD-acceptance.app` | Phase D frozen candidate | `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e` (`23/23` Swift tests, codesign valid) | Original frozen Phase D candidate | Superseded by Fix1 for `PD-QA-009` | **Preserve untouched** |
| `AI Studio 1.7.0-phaseD-fix1.app` | Post-Phase-D P1 remediation build (`PD-QA-009` + `SWIFT-11`) | `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` (`24/24` Swift tests, codesign valid) | Contains all 23 Phase D Swift tests + `SWIFT-11` | Authoritative Fix1 bundle | **Preserve untouched** |
| `native/AIStudio/Sources/AIStudio/Core/KaggleClient.swift` | Modified for `PD-QA-009` pipe-drain deadlock fix | Modified in working tree | Post-Phase-D intentional P1 fix | Compiled into `phaseD-fix1.app` (`SWIFT-11` PASS) | **Preserve & include in Phase E** |
| `integrations/mcp/servers/browser_mcp.py` | Modified for `PD-QA-002` (`_engine_not_wired` honesty guard) | `8cd5942e9764841d6b6519699219b2ed57bbdb867b332526d9a76f7a2aa0d83a` | Post-Phase-D P1 fix | Active Python backend | **Extend in Stage D (QA-MCP-003)** |
| `integrations/plugins/{security,registry}.py` & `integrations/agent/runtime.py` | Phase D security hardening (`D-SEC-001..003`) | Verified in `PHASE_E_BASELINE_SHA256SUMS.txt` | Present in working tree (Python loaded at runtime) | Present for both Phase D & Fix1 | **Extend in Stages B & C** |
| `.playwright-mcp/page-2026-12-10T12-48-24-607Z.yml` | Interactive desktop Playwright MCP page snapshot (`1,560` bytes) | Untracked test artifact | Generated after Phase D during desktop QA | Non-code snapshot artifact | **Preserve untouched** |
| `candidate/registry/studio.db` | Candidate runtime SQLite DB | `a76d6bbb099477579d89f1e1cf6e410c8ffac2b5798611daa2400ad78e2a3442` (`uv=0`, `ok`, `19` tables) | Updated legitimately by desktop candidate run | Isolated from canonical DB | **Preserve untouched** |
| `registry/studio.db` | Canonical SQLite DB | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` (`uv=16`, `ok`, `41` tables) | Byte-for-byte identical since Phase 4 | Byte-for-byte untouched | **Preserve untouched** |
| 5 earlier `.app` bundles (`1.5.35*`, `1.7.0-agent-ecosystem`) | Prior release phases | All 5 hashes verified in `PHASE_E_BASELINE_SHA256SUMS.txt` | Preserved | Preserved | **Preserve untouched** |

---

## 2. Provenance Verification Summary (10/10 Questions Resolved)

1. **D-SEC-001/002/003 in Fix1:** Yes — those fixes are in Python backend modules (`security.py`, `registry.py`, `runtime.py`) shared by both bundles at runtime.
2. **P1 fixes in Fix1:** Yes — `PD-QA-009` (`KaggleClient.swift` pipe-drain fix + `SWIFT-11` returning 200 KB child output without deadlock) is compiled into `phaseD-fix1.app` (`24/24` PASS), and `PD-QA-002` (`_engine_not_wired`) is in `browser_mcp.py`.
3. **Bundle manifest diff (`PHASE_E_BUNDLE_COMPARISON.csv`):** Exactly 1 of 5 files differs (`Contents/MacOS/AIStudio`); `Info.plist`, icon, and bundle structure are identical and internally consistent.
4. **Database isolation:** `candidate/registry/studio.db` changed legitimately from desktop candidate execution (`integrity_check=ok`, `19` tables); canonical `registry/studio.db` remained byte-for-byte unchanged (`9734a341...`).
