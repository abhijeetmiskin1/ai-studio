# Deterministic Tools

The V3 benchmark showed every local model failing `17*23+9`. A warning was not a
fix. V4 adds a real computation layer that the models cannot override.

## 1. Layers

| Layer | Path | Port | Role |
|---|---|---|---|
| Engine | `scripts/calc_engine.py` | — | safe AST evaluation, symbolic, units |
| Service | `scripts/calc_service.py` | 127.0.0.1:17806 | authenticated HTTP wrapper (math venv) |
| API | `POST /api/calc` | 17801 | proxy for UI and integrations |
| CLI | `ai-studio calc "<expr>"` | — | direct engine call |
| MCP | `calculate` tool | — | typed schema |
| Vantage | `StudioClient.calculate()` | — | contract |
| UI | Calculator page | — | manual use |
| Chat | server-side injection | — | verified value given to the model |

The API process has no sympy/pint dependency; the math venv owns those.

## 2. Safety model

- Input is parsed with `ast.parse(mode="eval")` and walked by an allowlist:
  constants, names (`pi`,`e`,`tau`), arithmetic/bitwise operators, unary ops,
  and a fixed function table. No attribute access, subscript, lambda,
  comprehension, f-string, import or call of an unknown name.
- `eval`/`exec`/`sympify`/`parse_expr` are never called. Symbolic expressions are
  converted to SymPy objects node-by-node.
- Bounds: expression ≤512 chars, ≤200 AST nodes, depth ≤40, exponent ≤10 000,
  integers ≤4096 bits, collections ≤1000, 3 s CPU alarm (single-threaded service).
- Rejected, verified: `__import__('os')`, `open('/etc/passwd')`,
  `(1).__class__`, `2**999999`, `lambda`, comprehensions, string literals.

## 3. Operations

| Op | Example | Result |
|---|---|---|
| eval | `17*23+9` | `400` (exact) |
| eval | `1/3+1/6` | `1/2` exact, `0.5` decimal |
| eval | `20% of 50`, `50+10%` | `10`, `55` |
| eval | `0xFF + 1`, `1 << 8` | `256`, `256` |
| base | 48879 → base 16 | `beef` |
| convert | `5 km to miles` | `3.106855961 mile` |
| convert | `72 F to C` | `22.22222222 degree_Celsius` |
| stats | `[1,2,3,4]` | mean 2.5, median 2.5 |
| symbolic | `sin(x)**2+cos(x)**2` simplify | `1` |
| symbolic | `(x+1)**2` expand | `x**2 + 2*x + 1` |
| solve | `2*x+3=7` | `x=2` |
| solve | `x**2-5*x+6=0` | `[2, 3]` |
| matrix | `[[1,2],[3,4]]` det | `-2` |
| verify | 400 claimed vs computed | `match:true` |

## 4. Conformance

`tests/calc_cases.py`: **41/41 pass**, including 8 hostile inputs that must fail.
Raw results: `reports/CALC_CASES.json`.

## 5. Chat integration (verified)

The chat job accepts `calc_expr`. The worker calls the calc service, injects a
system constraint (`Verified deterministic result: 17*23+9 = 400 … do not
recompute`), records a `calc_verified` event, then asks the model to explain.

Job `c7d8734ab5eb` answered **400** with the steps, where the same model alone
previously answered 404. The verified value is authoritative; model text is
explanatory only.

The UI also computes client-side before sending, so the badge appears even if the
worker path is unavailable.

## 6. Honest limits

- Bare `F`/`C` are aliased to Fahrenheit/Celsius for practicality; use `degF`/
  `degC` if you mean farads/coulombs.
- `log` is the natural logarithm; `log10`/`log2` are explicit.
- Symbolic variable names are 1–3 letters.
- Symbolic/solve use SymPy, which is powerful but not a proof assistant.
- The timeout uses SIGALRM; the service is intentionally single-threaded so the
  alarm is effective. Concurrent calc requests queue.
- Unit conversion accepts only known pint units; unknown units are rejected.
