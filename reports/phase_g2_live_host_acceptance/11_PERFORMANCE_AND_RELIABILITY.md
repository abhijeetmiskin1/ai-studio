# 11 — Performance & Reliability

- **Observed Live Stdio Sync Latencies (1 sample each, isolated temp DB, Apple Silicon `arm64`)**:
  - `mcp-local-studio` sync (36 tools + 4 resources + 3 prompts): `133 ms`
  - `mcp-shuttrr` sync (20 tools): `159 ms`
- **Phase G.1 Multi-Sample Benchmarks (Offline Automated Reference — Not Re-Benchmarked Under Live GUI Load)**:
  - Discovery p95 (`n=30`, 57 tools): `0.879 ms`
  - Permission eval p95 (`n=50`): `1.546 ms`
  - Native execute + audit p95 (`n=20`): `6.287 ms`
  - One-shot stdio dispatch p95 (`n=10`): `29.987 ms`
  - Warm `PersistentStdioSession` p95 (`n=20`): `0.071 ms`
- **Live GUI Responsiveness / Process Leak Audit**: `BLOCKED BY ENVIRONMENT` (WindowServer & `/bin/ps` unavailable).
