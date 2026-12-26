#!/bin/bash
# Run the deterministic benchmark suite across the five existing models.
set -uo pipefail
S="${HOME}/AI-Studio"
mkdir -p "${S}/benchmarks"
for M in qwen3.8-9b-distill qwen3.5-9b-heretic qwen3.8-9b-distill-uncensored-heretic gemma-4-12b-it-heretic mist-8b; do
  echo "=== ${M} ==="
  lms unload --all >/dev/null 2>&1
  sleep 1
  lms load "$M" -c 4096 --parallel 1 --gpu max --ttl 300 -y >/dev/null 2>&1
  python3 -I "${S}/tests/bench_suite.py" "$M" none > "${S}/benchmarks/bench_${M}.json" 2>"${S}/logs/bench_${M}.err"
  jq -c '{model,tasks_passed,tasks_total,weighted_score}' "${S}/benchmarks/bench_${M}.json" 2>/dev/null
done
lms unload --all >/dev/null 2>&1
echo "benchmarks done"
