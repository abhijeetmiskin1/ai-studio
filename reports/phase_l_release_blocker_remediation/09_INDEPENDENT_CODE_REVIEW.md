# Phase L — 09 Independent Code Review

**Reviewer Mode:** Self-audit / pre-handoff independent code review (preceding external read-only review by Claude Code Desktop)  
**Scope:** All Phase L Python, Swift, catalogue, and test changes against `main` (`df11261`)  
**Date:** 2026-12-11

## 1. Security & Correctness Findings Caught and Fixed During Review

| Severity | File | Finding | Resolution |
|---|---|---|---|
| **P1 (Fixed)** | `integrations/platform/v1_routes.py:556` | `_handle_tools_execute` called non-existent `self._get_gateway().execute(...)` instead of `.execute_tool(...)`, raising `AttributeError` on every call; also omitted top-level `approval_id`/`approval_token`/`activity_id` expected by `APIClient.swift`. | Fixed to call `.execute_tool(...)` and hoist top-level approval/activity fields; verified by `L-SEC-01..12`. |
| **P2 (Fixed)** | `integrations/mcp/hub.py` | Stage 1 `server/discover` probe waited full `timeout_s` (30s) on legacy MCP servers that silently drop unknown methods, breaking `test_qa_remediation.py`. | Bounded Stage 1 probe window to `min(1.5, max(0.3, timeout_s / 4.0))` with `terminate_on_timeout=False`; verified `test_qa_remediation.py` 13/13 PASS. |
| **P2 (Fixed)** | `integrations/mcp/hub.py` | `_stdio_staged_session._send()` raised raw `BrokenPipeError` when a child exited early on startup, hiding diagnostic `stderr` (such as sandbox `bind: operation not permitted`). | Caught `OSError` in `_send()`, drained `err_thread`, and raised descriptive stderr message; verified `test_mcp_phase3.py` 20/20 PASS. |
| **P3 (Fixed)** | `tests/test_mcp_phase4.py` | `db_snapshot()` opened WAL-mode `candidate/registry/studio.db` with `mode=ro` (without `immutable=1`), failing in sandboxes that cannot create `-shm`. | Updated URI to `mode=ro&immutable=1`; verified `test_mcp_phase4.py` 12/12 PASS and `DB_PRESERVED: True`. |

## 2. Residual / Accepted Scope Boundaries (Disclosed Transparently)

1. **`ColabMCPClient.swift` Direct Bridge (`ColabComputeView.swift:259` -> `ColabMCPClient.swift:224,242`):**
   - `ColabMCPClient` invokes `tools/call` directly on the dedicated `colab-mcp` browser-pairing bridge rather than through `POST /api/v1/tools/execute`.
   - This is distinct from general chat/agent MCP tool execution (`MCPToolBridge.swift`, which has zero direct `client.call(...)` and is 100% routed through `ToolGateway`).
   - Recommendation: Keep disclosed as a scoped exception for 1.7.0; route `ColabMCPClient` through `ToolGateway` in a follow-up if Colab pairing is brought under unified agent audit.
2. **Stale Running Host Daemon (`PID 1166`, started Dec 8):**
   - Live `:17802` still runs pre-v1 code until the owner restarts it.
3. **Post-14:56 SwiftUI Visual Polish Edits:**
   - `AI Studio 1.7.0.app` (`Dec 11 14:56:23`) includes all 4 core Phase L Swift files (`14:40–14:41`) and passes 46/46 unit tests, but 14 SwiftUI view polish files modified after `14:56:23` require an owner rebuild outside the sandbox.
4. **Offline Sandbox Boundaries:**
   - Live `uvx duckduckgo-mcp-server` network execution and LM Studio (`:1234`) live inference were not executed in Phase L and require owner-host verification.
   - `pytest` is not installed in any host Python interpreter; `tests/test_phase_l_release_blockers.py` ran standalone (`29/29`) and via direct invocation of `test_phase_l_release_blockers_suite()`.

## 3. Code Quality & Regression Hygiene Check

- No `approved_once=True` bypass exists on HTTP `/api/v1/tools/execute` (`approved_once=False` hardcoded).
- No weakened assertions in any existing or new test suite.
- No modifications to canonical `registry/studio.db`, `candidate/registry/studio.db`, Phase K evidence, or Git history.
