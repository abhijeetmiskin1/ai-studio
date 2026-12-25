# 11 — Independent Claude Code Desktop Review Handoff (READ-ONLY)

## Purpose

This handoff equips Claude Code Desktop (strictly READ-ONLY) to independently verify all Phase G.3 fixes, audit git diffs, re-run the isolated regression and concurrency stress suites, confirm protected asset checksums, and—when scheduled—validate the next native `.app` rebuild on a live macOS host.

## Files Modified / Created in Phase G.3

- `integrations/agent/gateway.py` (`QA-G2-001` & `QA-G2-002`)
- `integrations/mcp/hub.py` (`QA-G2-001` & `QA-G2-002`)
- `native/AIStudio/Packaging/Info.plist` (`QA-G2-003`)
- `native/AIStudio/Sources/AIStudio/DesignSystem/VisualsAndBots.swift` (`QA-G2-003`)
- `native/AIStudio/Sources/AIStudio/App/ContentView.swift` (`QA-G2-003`)
- `native/AIStudio/Sources/AIStudio/Core/ColabMCPClient.swift` (`QA-G2-003`)
- `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift` (`QA-G2-003`)
- `integrations/observability/telemetry.py` (`QA-G2-003`)
- `tests/test_phase_g3_security_remediation.py` (new 9-test suite)
- `scripts/run_phase_e_regression.py` (registered suite #1 -> 17 suites)
- `docs/learning/AI_STUDIO_ABC_PLUGIN_AGENT_PLI.md` (appended Section 6)
- `reports/phase_g3_security_remediation/*` (this evidence package)

## Independent Verification Commands (Read-Only)

```bash
cd "/Users/abhijeetmiskin/AppData/Ai studio"

# 1. Verify git HEAD and diff scope
git status --short
git rev-parse HEAD
git diff --stat

# 2. Verify evidence package checksums
(cd reports/phase_g3_security_remediation && shasum -a 256 -c SHA256SUMS.txt)

# 3. Verify protected DBs and Phase F.2 binary are untouched
shasum -a 256   "registry/studio.db"   "candidate/registry/studio.db"   "native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio"

# 4. Run dedicated Phase G.3 security & concurrency suite
python3 tests/test_phase_g3_security_remediation.py

# 5. Run full 17-suite isolated regression (temp DBs only)
python3 scripts/run_phase_e_regression.py

# 6. Verify Swift syntax on modified files
swiftc -parse   "native/AIStudio/Sources/AIStudio/DesignSystem/VisualsAndBots.swift"   "native/AIStudio/Sources/AIStudio/App/ContentView.swift"   "native/AIStudio/Sources/AIStudio/Core/ColabMCPClient.swift"   "native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift"
```

## Items Explicitly Remaining for Host / Release Gate

1. Independent Claude Code Desktop read-only audit and sign-off on Phase G.3 diffs and test results.
2. Scheduled native `.app` rebuild outside the nested sandbox (`native/AIStudio/Packaging/build_app.sh`) and verification that the resulting bundle reports `CFBundleShortVersionString = 1.7.0`, `CFBundleVersion = 2`, and passes live macOS GUI acceptance.
