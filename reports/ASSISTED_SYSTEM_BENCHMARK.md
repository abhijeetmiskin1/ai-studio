# Assisted-System Benchmark

Raw model scores are **unchanged** and live in `RAW_MODEL_BENCHMARK.md` /
`MODEL_BENCHMARK_V3.md`. This file measures the *system*: model plus
deterministic tools, sandbox and repair loop. The two are never merged into a
single "model score".

## 1. Raw vs assisted, same tasks

| Task | Raw model (V3) | Assisted system (V4) |
|---|---|---|
| `17*23+9` | all five models failed (404 / 380 observed) | **400**, exact, via calculator |
| `1/3` exactness | float only | `1/2`-style exact fractions |
| Unit conversion | not attempted | exact via pint |
| Symbolic simplify | not attempted | `sin²+cos² → 1` |
| LRU with O(1) | all 9B models produced O(n) lists | static check rejects O(n), repair produces `OrderedDict`, sandboxed tests pass |
| Generated code execution | not executed | executed in sandbox (no network, no home reads, writes confined) |
| Injection-style expression | n/a | rejected by the parser |

## 2. Calculator conformance (41 cases)

`tests/calc_cases.py` → **41/41**:

- arithmetic, precedence, exact fractions, powers, modulo, bitwise, shifts (10)
- percentages (2)
- base conversion (3)
- functions: sqrt, factorial, gcd, log10 (4)
- units: km→miles, F→C, hours→minutes, kg→lb (4)
- statistics: mean, median, stdev (3)
- symbolic: identity, expand (2)
- solve: linear, quadratic (2)
- matrix determinant, verify true/false (3)
- hostile inputs rejected (8)

Raw evidence: `reports/CALC_CASES.json`.

## 3. End-to-end assisted results

| Check | Evidence |
|---|---|
| Chat arithmetic | job `c7d8734ab5eb`: answer contains 400, event `calc_verified: 17*23+9=400` |
| Codegen static | `imports:["collections"]`, no O(n) primitives |
| Codegen runtime | sandbox `passed:true`, `rc:0`, 10 assertions |
| Codegen isolation | sandbox denies network and home reads; verified with a probe that could not read the API token or open a socket |
| Repair loop | bounded at 2 attempts; reports attempts used |

## 4. What this does and does not show

Shows: the system can produce exact arithmetic, exact unit conversions, symbolic
results and verified code without trusting model text.

Does not show: that the underlying models became better. Their raw scores are
identical. A user asking for arithmetic through the chat interface now gets a
correct answer because the system computes it, not because the model learned it.

## 5. Limitations

- The calculator covers arithmetic, units, symbolic, stats and small matrices —
  not calculus over arbitrary inputs, not numerical optimisation, not proofs.
- Static code checks are heuristics (syntax, imports, obvious O(n) primitives,
  lock presence, recursion). They cannot prove complexity.
- Sandbox verification requires a test file; without one, only static checks run
  and the report says so.
- The repair loop is capped at 2 retries to avoid agent loops; a genuinely hard
  bug may remain unfixed and is reported as `passed:false`.
