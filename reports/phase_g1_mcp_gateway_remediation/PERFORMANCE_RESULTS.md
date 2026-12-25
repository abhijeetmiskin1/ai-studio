# Phase G.1 — Performance & Concurrency Benchmarks

Measured in an isolated temporary workspace on Apple Silicon macOS (`arm64`) with 57 discovered tools (20 native + 36 `mcp-local-studio` + 1 `test-echo`):

| Operation | Sample Size | p50 (ms) | p95 (ms) | Max (ms) | Notes |
|---|---:|---:|---:|---:|---|
| `ToolGateway.discover_tools()` (57 tools) | 30 | 0.724 | 0.879 | 0.894 | 36x faster after single-connection SQLite batching (was 31.6 ms p95) |
| `evaluate_effective_permission()` | 50 | 1.387 | 1.546 | 1.597 | Strictest-wins intersection across Registry + MCPHub |
| Native `execute_tool()` + durable audit (`sqlite_query_readonly` w/ `REPLACE()`) | 20 | 4.985 | 6.287 | 6.287 | Includes tokenizer + C-level SQLite authorizer + durable audit write |
| `MCPHub` one-shot stdio dispatch via `ToolGateway` | 10 | 29.275 | 29.987 | 29.987 | Full subprocess spawn + handshake + `tools/call` + dual-table audit |
| `PersistentStdioSession` warm `tools/call` | 20 | 0.022 | 0.071 | 0.071 | ~1,330x faster than cold one-shot spawn for stateful servers |
| Concurrent 4-worker, 8-call `ToolGateway` stdio dispatch | 8 | — | — | 78.845 total | 9.86 ms effective/call; 0 races, 0 errors |
