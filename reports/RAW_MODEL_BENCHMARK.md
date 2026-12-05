# Raw Model Benchmark

These are **raw model** results, measured without tools, repair loops or sandbox.
They are deliberately kept separate from `ASSISTED_SYSTEM_BENCHMARK.md`; V4 did
not re-run or alter them, because the models did not change.

Source: `benchmarks/bench_<model>.json`, 18 deterministic tasks, context 4096,
GPU max, `reasoning_effort=none`, temperature 0.

| Model | Passed | Weighted | Latency | Knowledge |
|---|---:|---:|---:|---:|
| mist-8b | 16/18 | 89.6 | 1.05 s | 6/8 |
| qwen3.5-9b-heretic | 16/18 | 89.1 | 1.25 s | 6/8 |
| qwen3.8-9b-distill | 15/18 | 84.7 | 1.22 s | 5/8 |
| qwen3.8-9b-distill-uncensored-heretic | 15/18 | 84.6 | 1.41 s | 5/8 |
| gemma-4-12b-it-heretic | 15/18 | 82.6 | 1.57 s | 5/8 |

Key raw findings (unchanged):

- **Arithmetic**: all five failed `17*23+9`; raw answers observed were 404 and
  380. V4 fixes this at the system level, not the model level.
- **Hex**: only mist-8b converted 48879 → `beef`.
- **SQL second-highest**: only qwen3.5-9b-heretic produced an `OFFSET`/`DENSE_RANK`
  form.
- **O(1) LRU**: every model produced a list-based O(n) implementation.
- Correctness/instruction/tool tasks: all models 6/6, 3/3, 1/1 — the spread is
  knowledge, not compliance.

## Why this file exists separately

A V4 reader should not conclude the models improved. They did not. The system now
computes exact arithmetic, converts units, solves equations and verifies code;
the model scores below the tool layer are identical to V3.

## Method notes

- 18 tasks is a smoke suite, not a leaderboard; one-task differences are noise.
- No generated code was executed for these raw results (AST/keyword checks only).
- Vision was not part of this suite; it is tested separately with a real image.
- Single run per model.
