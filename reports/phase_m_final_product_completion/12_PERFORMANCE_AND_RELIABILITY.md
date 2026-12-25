# Phase M — 12 Performance and Reliability

**Evidence:** `raw/05_perf_benchmarks.txt`, `raw/10_live_host_acceptance.txt`, `raw/11_live_streaming_and_real_mcp.txt`, `raw/12_final_regression_18_suites.txt`

## 1. Measured Latencies (Reproducible Conditions)

| Operation | Test Condition | Measured Performance |
|---|---|---|
| `ToolGateway` initialization | Isolated temp SQLite DB (`raw/05_perf_benchmarks.txt`) | `36.19 ms` |
| `ToolGateway.discover_tools()` | 30 iterations, isolated temp DB | `p50 = 0.417 ms`, `p95 = 0.603 ms` |
| `classify_intent_and_route()` | 300 iterations across 3 prompt classes | `p50 = 0.0111 ms`, `p95 = 0.0148 ms` |
| Live `parallel-search` MCP sync | Live HTTPS Streamable HTTP (`raw/11`, `raw/13`) | `1835–2065 ms` |
| Live `mcp-colab` MCP sync | Live local stdio binary (`raw/11`) | `1082 ms` |
| Full 18-suite isolated regression (450 tests) | Fresh per-suite temp DBs (`raw/12`) | `~47.5 s` total (`29/29` Phase L in `495 ms`; `46/46` Swift in `12.27 s`) |

## 2. Reliability & Resource-Leak Controls Verified

- **Subprocess pipe deadlocks:** Eliminated in `NextGenSubprocessRunner` (`SWIFT-12a..12r`, 18/18 PASS including 15x repeated 70 KB interleaved stderr+stdout and 128 KB stderr-before-stdout), `PluginModels.swift` (`SWIFT-11`, 200 KB drain), and `MCPStdioClient` (`SWIFT-4`).
- **Orphan/zombie prevention:** Process-group termination (`setpgid` + `SIGTERM` -> `SIGKILL` + `waitUntilExit`) verified by `SWIFT-12k` (PID kill-0 check confirms zero orphans) and `MCPHub` (`start_new_session=True` + `os.killpg`).
- **SQLite lock contention & races:** Verified under 4-thread x 100-iteration rate-limit barriers, 10-thread cross-instance `ToolGateway` contention (`BEGIN IMMEDIATE`), 8-thread x 10-iteration approval replay races (`qa_g2_001`), and 5-thread HTTP approval replay races (`L-SEC-11`).
- **Known live external reliability issue:** `uvx duckduckgo-mcp-server` timed out at `30s` and `45s` on live host sync (`raw/11`, `raw/13`).
