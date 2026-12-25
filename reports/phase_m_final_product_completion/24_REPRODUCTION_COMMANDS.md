# Phase M — 24 Reproduction Commands

All commands below run from `/Users/abhijeetmiskin/AppData/Ai studio` without mutating canonical databases or Git history.

## 1. Full 18-Suite DB-Isolated Regression (450/450 PASS, `DB_PRESERVED: True`)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
python3 scripts/run_phase_e_regression.py
```

## 2. Dedicated Phase L Release-Blocker Suite (29/29 PASS) & G.3 Security Suite (11/11 PASS)

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
python3 tests/test_phase_l_release_blockers.py
python3 tests/test_phase_g3_security_remediation.py
```

## 3. Native Swift 1.7.0 Unit Tests (46/46 PASS) & Syntax Check

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
"native/AIStudio/build/AI Studio 1.7.0.app/Contents/MacOS/AIStudio" --unit-tests
swiftc -parse native/AIStudio/Sources/AIStudio/App/ContentView.swift native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift native/AIStudio/Sources/AIStudio/Core/PluginModels.swift native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift
```

## 4. Protected Hashes & Phase M Manifest Verification

```zsh
cd "/Users/abhijeetmiskin/AppData/Ai studio"
shasum -a 256 registry/studio.db reports/phase_k_independent_complete_product_review/SHA256SUMS.txt
cd "/Users/abhijeetmiskin/AppData/Ai studio/reports/phase_m_final_product_completion"
shasum -a 256 -c SHA256SUMS.txt
```
