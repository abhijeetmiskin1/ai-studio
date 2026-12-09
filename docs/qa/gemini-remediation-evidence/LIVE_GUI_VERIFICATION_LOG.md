# Phase 11 — Live Verification & Evidence Log (Commit `d4eb343`)

- **Date (UTC):** 2026-12-09
- **Candidate Bundle:** `native/AIStudio/build/AI Studio 1.5.35.app`
- **Candidate Binary SHA-256:** `9355dd249f5af2dc3020a26a3ed389f1124de6978a90bcf84aed133c3116355b`
- **Codesign Check:** `codesign --verify --deep --strict --verbose=2` → **PASS** (`valid on disk`, `satisfies its Designated Requirement`)

---

## 1. Live Service Port Status (Verified via `lsof`)

| Service | Port | Observed State | Notes |
|---|---|---|---|
| Studio API | `127.0.0.1:17802` | **UP** | Python PID 1166 listening on loopback |
| Calculator | `127.0.0.1:17809` | **UP** | Python PID 1102 listening on loopback |
| Compute | `127.0.0.1:17810` | **UP** | Python PID 1239 listening on loopback |
| Gateway | `127.0.0.1:17817` | **DOWN** | Optional local gateway not started |
| LM Studio | `127.0.0.1:1234` | **UP** | Local LM Studio listener active |
| ComfyUI | `127.0.0.1:8188` | **DOWN** | Optional ComfyUI backend not started |

---

## 2. Headless Verification Executed Against Signed Candidate Binary

| Check | Result | Raw Log |
|---|---|---|
| `AIStudio --unit-tests` (signed candidate binary) | **12/12 PASS** (exit 0) | `swift_unit_tests.log` |
| `tests/test_qa_remediation.py` | **10/10 PASS** (exit 0) | `python_remediation_tests.log` |
| Canonical DB read-only integrity (`registry/studio.db?mode=ro`) | **`integrity_check: ok`**, 36 tables | `BUILD_AND_SIGNATURE_MANIFEST.txt` |
| Shared artifact preservation | `reports/evals`: 12 files, `reports/mlflow_bundles`: 6 files (0 new files) | `BUILD_AND_SIGNATURE_MANIFEST.txt` |

---

## 3. macOS Sandbox Boundary for Live GUI / AX / Screenshot Recapture

Attempted live AppleScript / Accessibility probe from the agent execution environment:

```bash
osascript -e 'tell application "System Events" to get name of first process whose frontmost is true'
# Output: 40:85: execution error: An error of type -10827 has occurred. (-10827)
# Exit code: 1
```

**Honest Finding:** The agent's macOS sandbox blocks LaunchServices / WindowServer / System Events (`kLSNoExecutableErr` `-10827`), and `/Users/abhijeetmiskin/Applications/AI Studio.app` lies outside Connected Folders (`Operation not permitted`). Therefore, automated before/after PNG screenshots and live AX `entire contents` latency timings for **BUG-0008 (Jobs)**, **BUG-0009 (Usage)**, **BUG-0016 (Sidebar arrows)**, and **BUG-0017 (`⌘K` Command Palette)** could not be executed from inside the sandbox and are **not** claimed as visually verified.

---

## 4. Owner Live Desktop Verification & Install Checklist

Run from an unlocked Terminal session on macOS:

```bash
# 1. Install the signed candidate bundle
rm -rf "/Users/abhijeetmiskin/Applications/AI Studio.app"
ditto "/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.5.35.app" "/Users/abhijeetmiskin/Applications/AI Studio.app"
codesign --verify --deep --strict "/Users/abhijeetmiskin/Applications/AI Studio.app"

# 2. Launch installed app
open "/Users/abhijeetmiskin/Applications/AI Studio.app"
```

Then visually spot-check the 5 UI fixes (takes ~60 seconds):
1. **Overview (BUG-0013):** Confirm header displays `32 Workspaces`.
2. **Eval Lab (BUG-0001):** Confirm subtitle states Studio Native benchmarks + optional CLI detection.
3. **Jobs (BUG-0008):** Confirm `JOB` column IDs stay on a single line with middle truncation (no vertical character wrapping).
4. **Usage (BUG-0009):** Open Usage and confirm initial list renders 50 rows with a `Show 50 more` button; AX traversal completes in `< 2s`.
5. **Sidebar & `⌘K` (BUG-0016 / BUG-0017):** Press `↑`/`↓` in sidebar to step through all 32 destinations including Help; press `⌘K` to toggle Command Palette.
