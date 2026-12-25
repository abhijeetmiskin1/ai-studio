# 13 — Phase G.3 Final Acceptance Matrix

| Gate / Requirement | Target | Evidence | Status |
|---|---|---|---|
| `QA-G2-001` MCP `approved_once=True` bypass removed | Zero bypass, zero server dispatch on missing/invalid/tampered/expired/replayed tokens | `02_QA_G2_001_ROOT_CAUSE_AND_FIX.md`, `03_APPROVAL_SECURITY_TESTS.md`, `test_phase_g3_security_remediation.py` | **IMPLEMENTED & UNIT/CONCURRENCY VERIFIED** |
| `QA-G2-002` Atomic native rate-limit reservation | 0 over-admissions across 100 x 4-thread barrier runs (400 calls) & cross-instance contention; fail-closed on reservation error | `04_QA_G2_002_ROOT_CAUSE_AND_FIX.md`, `05_RATE_LIMIT_CONCURRENCY_RESULTS.md`, `test_phase_g3_security_remediation.py` | **IMPLEMENTED & UNIT/CONCURRENCY VERIFIED** |
| `QA-G2-003` Canonical version metadata `1.7.0` / `2` | `Packaging/Info.plist`, Swift fallbacks, MCP `clientInfo`, OTLP telemetry aligned | `06_QA_G2_003_VERSION_SOURCE_OF_TRUTH.md`, `07_VERSION_METADATA_TESTS.md`, `swiftc -parse` | **IMPLEMENTED & STATIC/SYNTAX VERIFIED** |
| Full Isolated Regression | All suites pass with `DB_PRESERVED: True` | `09_REGRESSION_RESULTS.md` (**17/17 suites, 415 passed, 0 failed**) | **VERIFIED** |
| Protected DB & Phase F.2 `.app` Preservation | Exact pre/post SHA-256 match | `01_BASELINE_AND_PRESERVATION.md` | **VERIFIED** |
| PLI Knowledge Base Update | Section 6 appended | `12_PLI_UPDATE.md`, `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` | **VERIFIED** |
| Evidence Integrity | 14 reports + CSV + `SHA256SUMS.txt` | `shasum -a 256 -c SHA256SUMS.txt` | **VERIFIED** |
| Full SwiftPM `.app` Rebuild | Next scheduled host build via `build_app.sh` | Deferred (Phase F.2 `.app` preserved; nested `sandbox-exec` blocks `swift build`) | **DEFERRED / ENV-BLOCKED** |
| Independent Claude Code Desktop Review | Read-only QA verification & sign-off | `11_INDEPENDENT_CLAUDE_REVIEW_HANDOFF.md` | **PENDING** |
| Live macOS GUI Release Acceptance | Live host run on rebuilt 1.7.0 `.app` | Not executed in Phase G.3 | **PENDING** |

## Final Status

**`IMPLEMENTATION COMPLETE — INDEPENDENT REVIEW PENDING`**
