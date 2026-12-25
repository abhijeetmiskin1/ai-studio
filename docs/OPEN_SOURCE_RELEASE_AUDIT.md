# Open-Source Release Audit

**Date**: 2026-12-25  
**Branch**: `feat/open-source-transformation` (baseline preserved on `main` at `00cf1f2`, tag `v1.7.0-opensource-baseline`)  
**Release Artifact**: `dist/AI-Studio-macOS.zip` (`7.4 MB`)  
**SHA-256**: `55e661c17fc0a168ad43904b4c85c39e49829e300b53c0d73f14efc61983ee84`

## Verification Matrix

| Area | Status | Evidence & Notes |
| --- | --- | --- |
| Baseline & User Data Preservation | **PASS** | `main` untouched at `00cf1f2`; tag `v1.7.0-opensource-baseline` and offline backup `backups/v1.7.0-opensource-baseline-20261225/AI-Studio-macOS.zip` preserved; `/Applications/AI Studio.app` untouched. |
| Model Discovery & Hardware Engine (`scripts/model_discovery.py`) | **PASS** | 38 research-grounded models (Dec 2026), 11 size buckets, 7-runtime detector, 6-state compatibility engine, Pareto frontier calculator, live HF search & variant resolver with offline JSON cache. `py_compile` clean. |
| Studio API Discovery Endpoints (`scripts/studio_api.py`) | **PASS** | Added `/api/hardware/profile`, `/api/discovery/catalog`, `/api/discovery/search`, `/api/discovery/variants`. `py_compile` clean. |
| Python Unit Test Suite (`tests/`) | **PASS** | `python3 -m unittest discover -s tests -v`: **21/21 OK** in `1.167s` (`test_model_discovery.py`, `test_part5_intelligence.py`, `test_phase2_platform.py`). |
| Native Swift 6 Debug Build | **PASS** | `swift build --disable-sandbox` succeeded with 0 errors (`14.20s`). |
| Native Swift 6 Release Build & Packaging | **PASS** | `bash scripts/package_release.sh` succeeded (`118.63s`), produced signed `dist/AI Studio.app`, `dist/AI-Studio-macOS.zip` (`7.4 MB`), and `dist/SHA256SUMS.txt`. |
| Universal 11-Bucket Download Center | **PASS (Build)** | Upgraded `SectionModelDownloader.swift` with 11 size buckets, Pause/Resume/Cancel/Retry/Verify/Remove/Open in Finder, custom destination picker, and persistent `download_queue.json`. |
| Intelligence vs. Size Charts & Comparison UI | **PASS (Build)** | `ModelIntelligenceView.swift` compiled & wired into `AppState` and `ContentView` (`Model Intelligence` workspace). |
| Universal Verified Export | **PASS (Build)** | `UniversalExporter.swift` compiled & wired into `ChatView` (`.md`, `.txt`, `.json`, `.html`) and `ImageStudioView` (`.png`, `.jpg`, `.tiff`). |
| First-Run Onboarding & Experience Modes | **PASS (Build)** | `OnboardingWizardView.swift` compiled & wired into `ContentView` sheet + toolbar Experience menu. |
| Open-Source Hygiene & Docs | **PASS** | `.env.example`, hardened `.gitignore`, `.github/` issue/PR templates, `README.md`, `CHANGELOG.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `PRIVACY.md`, `THIRD_PARTY_NOTICES.md`, and 11 guides in `docs/`. |
| macOS `.dmg` Creation (`hdiutil`) | **BLOCKED (Sandbox)** | `hdiutil` is restricted in the sandboxed build runner; `.app` and `.zip` built cleanly. Run `bash scripts/package_release.sh` in standard Terminal to also emit `.dmg`. |
| Interactive Live GUI Click-Through & Live Multi-GB Download | **NOT TESTED** | Automated compilation and unit tests passed; live GUI interaction (clicking charts, `NSSavePanel` modal export, live multi-GB HF download pause/resume, Apple notarization) requires interactive desktop execution outside the sandbox. |

## Open-Source Readiness Summary
- No secrets, API tokens, or user-local runtime databases are committed.
- All default backend services bind strictly to `127.0.0.1`.
- Benchmark scores carry explicit provenance and never fabricate unverified metrics.
- Remaining pre-public-release steps for maintainer: run `bash scripts/package_release.sh` in Terminal if `.dmg` is desired, perform interactive GUI smoke test of the new `Model Intelligence` and `OnboardingWizardView` screens, and optionally notarize with an Apple Developer ID certificate.
