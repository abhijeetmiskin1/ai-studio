# Calculator Test-Count Discrepancy Investigation (`QA-E-002`)

**File:** `tests/calc_cases.py`  
**Interpreter:** `environments/math/bin/python` (Python `3.15.2` with SymPy math dependencies intact)  
**Classification:** **`VERIFIED` (All 41/41 tests execute and pass)** — Discrepancy caused solely by Phase E's regression output parser.

## 1. Direct Independent Execution
Command:
```bash
environments/math/bin/python tests/calc_cases.py
```
Exact `stdout` (`rc=0`, `486 ms`):
```json
{
  "total": 41,
  "passed": 41,
  "failures": []
}
```

## 2. Root Cause of the `1/1` vs. `41/41` Discrepancy
- `tests/calc_cases.py` was **NOT** truncated, wrapped, or modified; all **41** SymPy/math test cases are discovered, executed, and pass (`0` failures).
- The Phase E regression harness (`PHASE_E_REGRESSION_MATRIX.csv`) parsed test stdout using regexes for text summaries (`N passed, M failed`, `N/M passed`, `Ran N tests`). Because `calc_cases.py` outputs JSON (`"passed": 41`), none of the text regexes matched, and the harness fell back to `(1, 0)` on `exit_code == 0`.
- **Reconciled True Total Across All 14 Independent Suites:** **`315` passed, `0` failed** (`275 - 1 + 41 = 315`), with zero double-counting across the 14 suites (see `REGRESSION_REPRODUCTION.csv`).
