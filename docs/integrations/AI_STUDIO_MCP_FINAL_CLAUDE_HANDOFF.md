# AI Studio 1.5.35 — MCP Phase 4 Final Independent QA Handoff (Claude Code Desktop)

**Handoff Scope:** MCP Phase 4 Final Release Closure  
**Independent QA Rule:** Read-only forensic inspection only. Do **not** edit application source files, commit/reset Git, or overwrite any candidate bundle during QA.

---

## 1. Frozen Final Candidate & Preserved Bundles

- **Repository:** `/Users/abhijeetmiskin/AppData/Ai studio` (`main` @ `df11261` + uncommitted Phase 4 working tree)
- **Final Candidate Under Test:** `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app`
  - Binary SHA-256: `93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4`
  - Arch / Version / Signature: `arm64`, `1.5.35`, ad-hoc signed (`codesign --verify --deep --strict`)
- **Preserved Bundles (Must Remain Unchanged):**
  - Baseline `AI Studio 1.5.35.app`: `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc`
  - Phase 3 `AI Studio 1.5.35-phase3.app`: `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5`
  - Phase 3 QA `AI Studio 1.5.35-phase3qa.app`: `5841c785336057fb8e9a6c747677b48b6a14f102879bb270ec5dcd99b3d151e9`
- **Canonical Databases (Verified Byte-for-Byte Unchanged):**
  - `registry/studio.db`: `6840660596cbdee385bf8396a1c82f54f44492d7dc58415457b0eb17fc24fe50` (`user_version=16`, `integrity_check=ok`, 41 tables)
  - `candidate/registry/studio.db`: `f90bce6d294053cbc7c5454f6b7b3af712ab4fe7cf3015551095799ab29fd701` (`user_version=0`, `integrity_check=ok`, 19 tables)

---

## 2. Specific Phase 4 Corrections to Independently Verify

1. **Registry Persistence (`MCPRegistry.swift` + `ManagementViews.swift`):** Confirm zero `try?` swallowing on `remove()`/`setEnabled()`, atomic rollback on write/permission failure, `lastLoadError` on invalid JSON, and credential redaction in errors.
2. **Colab Connection-State Semantics (`ColabMCPClient.swift` + `ColabComputeView.swift` + `ManagementViews.swift`):** Confirm 7-state `ColabConnectionState`, `PROTOCOL ONLY (UNPAIRED)` amber pill in `IntegrationsView`, and `Run CPU Check` disabled until paired.
3. **Database Isolation (`integrations/nextgen_cli.py` + `integrations/core/schema.py`):** Confirm `--db <tmp>`, `AI_STUDIO_DB=<tmp>`, `STUDIO_REGISTRY_DB=<tmp>`, and `MCPHub(db_path=<tmp>)` never touch `registry/studio.db`.
4. **Calculator Regression Environment (`environments/math/bin/python`):** Confirm `41/41` pass under `environments/math/bin/python` (`pint 0.26.2`, `sympy 1.14.0`).
5. **Evidence Integrity:** Run `shasum -a 256 -c reports/mcp_phase4_final_acceptance/SHA256SUMS.txt` from repository root (expected: 6/6 `OK`).

---

## 3. Reproducible Read-Only Verification Commands

```bash
cd "/Users/abhijeetmiskin/AppData/Ai studio"
shasum -a 256 -c reports/mcp_phase4_final_acceptance/SHA256SUMS.txt
codesign --verify --deep --strict "native/AIStudio/build/AI Studio 1.5.35-mcp-final.app"
"native/AIStudio/build/AI Studio 1.5.35-mcp-final.app/Contents/MacOS/AIStudio" --unit-tests
"environments/math/bin/python" -u tests/calc_cases.py
python3 -u tests/test_mcp_phase4.py
python3 -u tests/test_mcp_phase3.py
```

---

## 4. Remaining Interactive Desktop Gates (Not Defects in Automated Verification)

- Live macOS GUI inspection & screenshots of `AI Studio 1.5.35-mcp-final.app` (`BLOCKED` in headless sandbox).
- Live Google Colab signed-in browser tab pairing (`BLOCKED` in sandbox).
- Live Shuttrr `:8484` daemon tool invocation (`BLOCKED`: daemon binary not built in `candidate/environments/shuttrr/daemon`).
