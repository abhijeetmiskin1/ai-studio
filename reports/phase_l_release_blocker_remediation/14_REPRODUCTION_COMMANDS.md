# Phase L — 14 Reproduction Commands

All commands below were executed from `/Users/abhijeetmiskin/AppData/Ai studio` and can be re-run read-only by an independent reviewer (e.g., Claude Code Desktop) without mutating canonical databases or Git history.

## 1. Dedicated Phase L Release-Blocker Suite (29/29 PASS)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
python3 tests/test_phase_l_release_blockers.py
python3 -c "import tests.test_phase_l_release_blockers as m; m.test_phase_l_release_blockers_suite(); print('PYTEST_ENTRYPOINT_OK')"
```

## 2. Full 18-Suite DB-Isolated Regression Runner (446/446 PASS, `DB_PRESERVED: True`)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
python3 scripts/run_phase_e_regression.py
```

## 3. Native Swift 1.7.0 Binary Verification (46/46 PASS, `SWIFT-13a..13d`)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" -c "Print :CFBundleVersion" "native/AIStudio/build/AI Studio 1.7.0.app/Contents/Info.plist"
shasum -a 256 "native/AIStudio/build/AI Studio 1.7.0.app/Contents/MacOS/AIStudio"
"native/AIStudio/build/AI Studio 1.7.0.app/Contents/MacOS/AIStudio" --unit-tests
```

## 4. Swift Syntax Check (`swiftc -parse`, exit 0)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
swiftc -parse native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift native/AIStudio/Sources/AIStudio/Core/API/APIClient.swift native/AIStudio/Sources/AIStudio/Core/ChatRuntime.swift native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift native/AIStudio/Sources/AIStudio/Core/ColabMCPClient.swift
```

## 5. Protected Hash & Phase L Evidence Checksum Verification

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
shasum -a 256 registry/studio.db candidate/registry/studio.db reports/phase_k_independent_complete_product_review/SHA256SUMS.txt
cd "/Users/abhijeetmiskin/AppData/Ai studio/reports/phase_l_release_blocker_remediation"
shasum -a 256 -c SHA256SUMS.txt
```
