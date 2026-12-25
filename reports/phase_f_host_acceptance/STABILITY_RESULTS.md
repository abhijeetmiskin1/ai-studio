# Phase F-H — Stability & Resource Usage Results

## Measured Stability Probes
1. **Repeated Intent Routing (200x continuous iterations)**:
   - Latency: `p50 = 0.0114 ms`, `p95 = 0.0137 ms` (consistent with Phase E.1 `0.012 ms`, well under `5.0 ms` threshold).
   - Memory (`ru_maxrss`): `20,463,616` B before -> `20,496,384` B after (`+32,768` B / `32 KB` delta, zero leak).
   - Error rate: `0 / 200` (`0.0%`).
2. **Backend CLI Cold Invocation (`nextgen_cli.py plugins-summary`)**:
   - Duration: `90.1 ms`, `rc=0`, `72,706` B JSON output.
3. **MCP Stdio Server Process Lifecycle (9 servers)**:
   - All 9 launched stdio servers (`studio-filesystem`, `studio-sqlite`, `studio-terminal`, `studio-browser`, `studio-web-fetch`, `studio-web-search`, `studio-github`, `mcp-local-studio`, `mcp-shuttrr`) exited cleanly with `rc=0` and `0` orphaned processes (`27.04 ms` to `148.98 ms` per full handshake + shutdown cycle).
4. **Full 15-Suite Regression Stability**:
   - `374 passed, 0 failed`, `0` skipped, `0` hanging processes, `0` DB mutations.

## Blocked Stability Measurements
- Interactive GUI memory/CPU soak, repeated UI reconnect cycles, live LM Studio model inference latency, and Playwright Chromium launch/teardown latency remain **`BLOCKED`** pending host Mac execution outside the sandbox.
