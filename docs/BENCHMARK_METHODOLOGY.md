# Benchmark Methodology

AI Studio enforces strict empirical honesty for all local performance measurements:

1. **Multi-Trial Execution**: `run_live_local_benchmark` in `scripts/advanced_inference.py` executes `N` sequential streaming trials (default `3`, configurable `1..5`) against a live loopback OpenAI-compatible endpoint (`127.0.0.1:<port>`).
2. **Metrics Captured Per Trial**:
   - **TTFT (ms)**: Time to first non-empty content/reasoning delta token.
   - **Total Wall Time (s)**: End-to-end request duration.
   - **Decode Throughput (tok/s)**: `completion_tokens / max(0.001, total_s - ttft_s)`.
   - **Aggregates**: Median, min, and max decode tok/s; median TTFT (ms).
3. **Explicit Status Semantics**:
   - `PASS`: At least 1 trial completed with valid streaming output.
   - `BLOCKED`: Loopback socket blocked by execution sandbox or server unreachable.
   - `FAIL`: Endpoint reachable but returned HTTP/inference error.
4. **Zero Fabrication Rule**: Vendor-reported numbers (e.g., Magnitude DFlash2 acceptance lengths or gmlx 3x Qwen3.8-27B claim) are always labeled as vendor-reported and never mixed into local measured results.
