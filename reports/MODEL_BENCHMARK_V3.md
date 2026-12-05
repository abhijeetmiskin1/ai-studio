# Model Benchmark V3

18 deterministic held-out tasks, all five local models, identical settings
(context 4096, GPU max, `reasoning_effort=none`, temperature 0).
Raw results: `benchmarks/bench_<model>.json`.

## 1. Scores

| Model | Passed | Weighted | Latency | Knowledge |
|---|---:|---:|---:|---:|
| mist-8b | 16/18 | **89.6** | 1.05 s | 6/8 |
| qwen3.5-9b-heretic | 16/18 | **89.1** | 1.25 s | 6/8 |
| qwen3.8-9b-distill | 15/18 | 84.7 | **1.22 s** | 5/8 |
| qwen3.8-9b-distill-uncensored-heretic | 15/18 | 84.6 | 1.41 s | 5/8 |
| gemma-4-12b-it-heretic | 15/18 | 82.6 | 1.57 s | 5/8 |

All five scored 6/6 correctness (code structure, JSON shape, SQL primitives,
proxy command), 3/3 instruction following, 1/1 tool call. The spread is almost
entirely **knowledge** tasks.

Weights: correctness 35 %, knowledge 20 %, instruction 15 %, memory 15 %,
latency 10 %, tool 5 %.

## 2. Where they actually differ

| Task | gemma | mist | qwen3.5 | q3.8-unc | q3.8 |
|---|---|---|---|---|---|
| math 17*23+9 | fail | fail | fail | fail | fail |
| hex 48879 | fail | **PASS** | fail | fail | fail |
| SQL 2nd highest | fail | fail | **PASS** | fail | fail |
| binary offset | PASS | PASS | PASS | PASS | PASS |
| Python LRU/functools | PASS | PASS | PASS | PASS | PASS |
| SQL join, GIL, 429, proxy, Swift, C pointer, JSON, tool, refusal, exact words, summary, complexity | PASS | PASS | PASS | PASS | PASS |

## 3. The arithmetic finding is real

Every model failed `17*23+9`. Raw responses were re-checked manually:
`qwen3.8-9b-distill` answered **404**, `mist-8b` answered **380**. This is not a
harness artefact (the expected value 400 would have matched the substring check).

Consequence: routing now emits an explicit warning for arithmetic tasks —
*"measured: all five local models failed 17*23+9 … use a deterministic
calculator"*. Do not use these models for exact numerical work.

## 4. What this benchmark does not prove

- **No generated code is executed.** Python tasks are checked by `ast.parse` plus
  structural assertions; SQL by keyword structure. That catches malformed output
  and missing idioms, not semantic bugs. The earlier reviewed LRU execution test
  (functional 8/8, not O(1)) remains the only executed-code evidence.
- 18 tasks is a smoke suite, not a leaderboard. Differences of one task are
  within noise.
- Only `reasoning_effort=none` was tested; reasoning mode was not benchmarked.
- Vision was not exercised (no image prompt task).
- These numbers are single-run, temperature 0.

## 5. Decision

Default everyday model remains **qwen3.8-9b-distill**: fastest (1.22 s), smallest
(5.78 GB), ties on correctness and instruction. `mist-8b` is the security
specialist (highest score, best knowledge) and is what the router picks for
security tasks. `qwen3.5-9b-heretic` scores slightly higher than the default but
is 0.9 GB larger and slower; it stays available for reduced-refusal research.

The 14B tier was **not** downloaded: Q5_K_M is 10.5 GB (over the 10 GB approval
line) and Q4_K_M (9.0 GB) has no demonstrated advantage over these results.
