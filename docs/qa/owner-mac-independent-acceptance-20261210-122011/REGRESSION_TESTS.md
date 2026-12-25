# Regression Tests — Independent Rerun

Raw: `logs/REGRESSION_RAW2.txt`, per-suite `logs/test_*.out`.

- **When**: 2026-12-10T12:21:34–12:21:36 IST (06:51:34Z), from AI Studio repo root
- **Interpreter**: Python 3.15.2 (`python3`, Homebrew) — note Gemini ran 3.9.6 in sandbox; results identical
- **Syntax**: `bash -n` all four scripts → `ALL_BASH_OK`; `py_compile studio_api.py + test_production_recovery.py` → `ALL_PY_OK`

| Suite | Command | Result | Exit |
|---|---|---|---|
| Production recovery (new) | `python3 tests/test_production_recovery.py` | **28 passed, 0 failed** | 0 |
| Central platform | `python3 tests/test_central_platform.py` | **35 passed, 0 failed** | 0 |
| QA remediation | `python3 tests/test_qa_remediation.py` | **13/13 passed** | 0 |
| **Total** | | **76/76** | |

Matches Gemini's reported 76/76 exactly (counts and pass/fail), now
independently reproduced unsandboxed on the owner Mac. No other suites were
rerun — no new change during this review justified widening scope.
