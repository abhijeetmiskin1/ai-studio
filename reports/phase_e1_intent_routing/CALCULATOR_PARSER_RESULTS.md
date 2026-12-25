# Calculator JSON Parser Results (`QA-E-002`)

## Defect Summary
In Phase E, the regression harness reported `tests/calc_cases.py` as `1/1` suite pass rather than extracting its structured JSON counts (`{"total": 41, "passed": 41, "failures": []}`). Reconciled Phase E total was `315` checks across 14 suites rather than `275`.

## Implementation (`scripts/run_phase_e_regression.py::parse_calculator_json_output`, line 39)
- Parses full `stdout` strictly as JSON (`json.loads`); rejects any surrounding non-JSON text.
- Validates required keys (`total`, `passed`, `failures`), `int` (non-`bool`) types, non-negative values, `passed <= total`, and `len(failures) == total - passed`.
- Marks `EXECUTION_FAILED` when `returncode != 0` even if `stdout` contains valid JSON.

## Unit Test Verification (`CALC-01` .. `CALC-12`)

| Case ID | Scenario | Expected `parser_status` | Result |
|---|---|---|---|
| `CALC-01` | Valid `41/41` JSON | `VERIFIED_JSON` (`ok=True`, `41/41`) | PASS |
| `CALC-02` | Valid partial pass (`8/10`) | `VERIFIED_JSON` (`ok=False`, `8/10`) | PASS |
| `CALC-03` | Valid zero-test JSON (`0/0`) | `VERIFIED_JSON` (`ok=True`, `0/0`) | PASS |
| `CALC-04` | Malformed JSON | `PARSE_ERROR` | PASS |
| `CALC-05` | Missing `failures` field | `PARSE_ERROR` | PASS |
| `CALC-06` | Wrong field types (`bool`/`str`) | `PARSE_ERROR` | PASS |
| `CALC-07` | Negative counts | `PARSE_ERROR` | PASS |
| `CALC-08` | `passed > total` | `PARSE_ERROR` | PASS |
| `CALC-09` | `len(failures) != total - passed` | `PARSE_ERROR` | PASS |
| `CALC-10` | Non-zero exit (`rc=2`) despite valid JSON | `EXECUTION_FAILED` | PASS |
| `CALC-11` | Empty stdout | `PARSE_ERROR` | PASS |
| `CALC-12` | Unexpected extra output around JSON | `PARSE_ERROR` | PASS |

## Live Regression Harness Run (`REGRESSION_MATRIX.csv`)
- `environments/math/bin/python tests/calc_cases.py`: `41 pass, 0 fail | rc=0 | VERIFIED_JSON | 479 ms`
- **15-Suite Aggregate**: **374 passed, 0 failed** (`0` skipped).
