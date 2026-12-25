# Phase L — 06 PK-MCP-001 Protocol Compatibility

**Finding:** `PK-MCP-001` (P2 — DuckDuckGo MCP server protocol-version mismatch `-32022` on `2026-07-28` vs `2025-11-25`)  
**Status:** Remediated in `integrations/mcp/hub.py` and `integrations/plugins/catalogue.json`; verified across all protocol versions (`L-MCP-01..08`, **8/8 PASS**).

## 1. Root Cause Recap

`MCPHub._run_session()` and `PersistentStdioSession._ensure_started()` previously pipelined `server/discover` (`2026-07-28`), `initialize` (`2025-11-25`), `notifications/initialized`, and follow-up calls in a single write batch. Servers serving only `2026-07-28` (such as `uvx duckduckgo-mcp-server`) rejected the pipelined `initialize` with JSON-RPC error `-32022` (`data.supported: ["2026-07-28"]`).

## 2. Staged Handshake Design (`integrations/mcp/hub.py`)

Both `_stdio_staged_session` (one-shot) and `PersistentStdioSession._ensure_started` (persistent) now perform staged negotiation:
1. **Stage 1 (`server/discover`, `2026-07-28`):** Sends `server/discover` and waits up to a bounded probe window (`min(1.5, max(0.3, timeout_s / 4.0))`, `terminate_on_timeout=False`). If the server responds with `2026-07-28` capabilities, negotiation completes statelessly without ever sending `initialize`.
2. **Stage 2 (`initialize` fallback):** If Stage 1 returns an error (`-32601` Method not found) or times out silently (legacy MCP servers that drop unknown methods), the hub sends `initialize` (`2025-11-25`).
3. **Adaptive `-32022` Negotiation:** If `initialize` returns `-32022` with `data.supported`, the hub selects the highest mutually supported version (`2026-07-28`, `2025-11-25`, `2025-06-18`, `2024-11-05`) and continues (`2026-07-28` statelessly without `notifications/initialized`, or legacy `initialize` + `notifications/initialized`). If no mutually supported version exists, the hub fails closed with `UNSUPPORTED_PROTOCOL_VERSION`.
4. **Catalogue Alignment (`integrations/plugins/catalogue.json`):** Added `"2026-07-28"` to `duckduckgo-mcp.protocol_versions`.

## 3. Additional Interoperability Bugs Fixed During Regression

1. **Silent-Drop Legacy Server Stall:** Legacy servers that silently ignore `server/discover` previously blocked for the full 30s timeout and caused `test_qa_remediation.py` to fail. Bounding Stage 1 to `min(1.5, max(0.3, timeout_s / 4.0))` with `terminate_on_timeout=False` fixed `test_qa_remediation.py` (**13/13 PASS**).
2. **Broken-Pipe Stderr Masking:** When a child process exited immediately on startup (e.g., `colab-mcp` blocked from binding a socket in a sandbox), `_stdio_staged_session._send()` raised raw `[Errno 32] Broken pipe` before draining child `stderr`. Catching `OSError` in `_send()`, joining `err_thread`, and surfacing `stderr` restored diagnostic accuracy (`test_mcp_phase3.py` **20/20 PASS**).

## 4. Verification Matrix (`L-MCP-01..08`)

| Test ID | Protocol Scenario | Result |
|---|---|---|
| `L-MCP-01` | Exact DDG `-32022` stateless `2026-07-28` server: negotiate, discover 2 tools, execute `tools/call` | **PASS** (`proto=2026-07-28`, `tools=2`) |
| `L-MCP-02` | Native `2026-07-28` `server/discover` succeeds without ever sending `initialize` | **PASS** |
| `L-MCP-03` | `2025-11-25`-only server staged negotiation | **PASS** (`negotiated=2025-11-25`) |
| `L-MCP-04` | `2025-06-18`-only server staged negotiation | **PASS** (`negotiated=2025-06-18`) |
| `L-MCP-05` | `2024-11-05`-only server staged negotiation | **PASS** (`negotiated=2024-11-05`) |
| `L-MCP-06` | Unsupported protocol version fails closed | **PASS** (`UNSUPPORTED_PROTOCOL_VERSION`) |
| `L-MCP-07` | `PersistentStdioSession` negotiates DDG `2026-07-28` and serves repeated calls | **PASS** |
| `L-MCP-08` | `catalogue.json` lists `2026-07-28` for `duckduckgo-mcp` | **PASS** |

*Honesty note:* All 8 protocol tests ran against deterministic local mock servers replicating the exact Phase K `-32022` wire response; live network `uvx duckduckgo-mcp-server` execution was not run in the offline sandbox and is included in `11_OWNER_ACTIONS.md`.
