# Performance Comparison — Apple M5 Pro (24 GB)

**Hardware:** Apple M5 Pro · 18 CPU cores · 24.0 GB unified memory · macOS 26.3 (`Build 25D2125`).

## 1. Local Live Benchmark Status
- **LM Studio (`127.0.0.1:1234`)**: Process verified listening via `lsof`.
- **Automated Sandbox Benchmark Run (`run_live_local_benchmark`)**: **BLOCKED (Sandbox Network Policy)** — the non-networked CLI sandbox blocks outbound TCP connections even to `127.0.0.1:1234`, so `run_live_local_benchmark` honestly returned `status: BLOCKED` rather than fabricating metrics.
- **Native App Execution**: Inside the compiled macOS `AI Studio.app` (`Optimization Lab -> Run 3-Trial Local Benchmark`), the app runs outside the offline CLI sandbox and streams live tokens directly from `127.0.0.1:1234` (or `127.0.0.1:10100` for Magnitude) to record real median decode tok/s and TTFT.

## 2. Optional Backends Not Yet Installed Locally
- **Magnitude**: `NOT TESTED` (CLI/app not installed on this machine; adapter detection verified `PASS`).
- **gmlx / llama.cpp / Ollama**: `NOT TESTED` (binaries not installed on PATH; capability matrix and recommendation routing verified `PASS` via 26 unit tests).
