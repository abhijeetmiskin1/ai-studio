# Complete Product Acceptance — 14 Errors & Failure Analysis

Principle verified across every executed path: **failures are honest** — structured error codes, no fake `ok:true`, no silent success. Inventory of failure classes actually observed live:

| Failure | Where | Behavior | Verdict |
|---|---|---|---|
| API 404 `unknown path` (all `/api/v1/*`) | live :17802 from Dec-8 process | TOOL_ERROR surfaced, audited | PRODUCT DEFECT cluster CAP-404 (skew + 1 path bug) — 04/16 |
| MCP handshake -32022 protocol mismatch | duckduckgo sync | sync ok=false, 0 tools, exact message | PRODUCT DEFECT (negotiation) |
| `SSRF_DNS_PRIVATE` | native fetch ICC | blocked before fetch | Working guard (over-broad note P3) |
| HTTP 403 page state | Playwright ICC / native ESPN | honest page/error, no bypass | Working |
| `MISSING_API_KEY` | native web/news search | explicit, instructive | Working (honest blocked) |
| `BROWSER_ENGINE_NOT_WIRED` | native browser_navigate | explicit, points to Playwright MCP | Working (Layer-4 fix holds) |
| Daemon connection refused | shuttrr reads (×6) | TOOL_ERROR "not running at 127.0.0.1:8484" | Working honesty; env BLOCKED |
| TIMEOUT 30s | colab open connection | honest timeout | Working honesty; env BLOCKED |
| `APPROVAL_REQUIRED` / `APPROVAL_REPLAY_OR_INVALID` | gateway lifecycle | zero-dispatch / replay denied | Working (security) |
| `INVALID_ARGUMENTS` (schema/enum) | gateway validation | rejected pre-dispatch, audited | Working |
| `UNKNOWN_SERVER/TOOL`, `INVALID_TOOL_IDENTITY` | Phase I/C probes | rejected + audited | Working |
| Server 404 `not found` | get_job/wait_job nonexistent id | honest not-found TOOL_ERROR | Working |
| CalcError division-by-zero / unsupported op | calc engine | explicit CalcError | Working |
| P4-10 test FAIL | test_mcp_phase4.py | sandbox assumption inverted on live host | TEST DEFECT (P3), not product |

## Recovery behavior observed
- Transient quota (GitHub anonymous) recovered between G.2 and Layer 6 without code change (04/Phase I-2).
- MCP stdio chatty-stderr/split-frame resilience: SWIFT-4 PASS.
- Subprocess hang/timeout/orphan reaping: SWIFT-12h–l PASS on NEW binary (12).
- No recovery-by-restart was performed by QA anywhere (owner services untouched).

## Error-reporting quality notes
Gateway error codes are consistent and machine-readable; MCP tool errors preserve server text (`unknown path`, handshake detail) inside structuredContent — good for debugging, slightly leaky of internals (acceptable local-app posture; note only).
