# Phase F.2 Focused & Regression Test Results

## 1. Focused Native Swift Subprocess Hardening Suite (`AIStudio --unit-tests`)
- **Binary**: `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio --unit-tests`
- **Exit Code**: `0`
- **Result**: **`42/42 passed`** (`24` existing Swift unit tests + `18` new `QA-F1-001` tests `SWIFT-12a`..`SWIFT-12r`).
- **Key Highlights**:
  - `SWIFT-12d` / `12e`: `200 KB` stdout and `200 KB` stderr drained cleanly without truncation or deadlock.
  - `SWIFT-12f`: **Exact `QA-F1-001` reproduction (`128 KB` stderr before `OK\n` stdout)** completed in **`18 ms`** (previously deadlocked > `1003.5 ms` until killed).
  - `SWIFT-12g`: Interleaved `150 KB` stdout + `150 KB` stderr completed cleanly.
  - `SWIFT-12h..12k`: Hung child, open stdout, open stderr, and PID reap (`Darwin.kill(pid, 0) != 0`) verified.
  - `SWIFT-12l`: Swift `Task.cancel()` terminates child and throws `NextGenClientError.cancelled`.
  - `SWIFT-12m`: Non-zero exit (`7`) preserved and `Bearer`/`sk-` secrets redacted from stderr.
  - `SWIFT-12n..12r`: Launch failure, spaces in paths/args, explicit `1024 B` cap truncation flag + JSON validation, timeout policy mapping, and `15x` repeated `70 KB` stderr + stdout stress runs all passed.

## 2. Full 15-Suite Existing Regression Harness (`FULL_REGRESSION_RESULTS.txt`)
- **Command**: `python3 scripts/run_phase_e_regression.py`
- **Aggregate**: **`374 passed, 0 failed`** (`0` skipped; `calc_cases.py` = `41/41 VERIFIED_JSON`, Phase E `.app --unit-tests` = `24/24`).
- Combined with the new Phase F.2 `.app`'s `18` additional Swift tests, total verified checks = **`392 passed, 0 failed`**.
