# Complete Product Acceptance — 17 Final Acceptance Matrix

Statuses per assignment Part 14 (exactly one primary per capability). "Backend" = gateway/isolated-DB live execution; "UI" legs all NOT VERIFIED (locked, file 10) except screenshot-000 observations.

## Capability matrix
| Capability | Implementation | Live result | UI accessible | Test level | Status | Evidence |
|---|---|---|---|---|---|---|
| Native fs (3) | gateway built-ins | PASS | partial (chat tools) | L3 | FULLY VERIFIED (backend) | 04/native20 |
| Native sqlite (3) | gateway built-ins | PASS | partial | L3 | FULLY VERIFIED (backend) | 04 |
| Native terminal readonly | gateway built-in | PASS + honest reject | partial | L3 | FULLY VERIFIED (backend) | 04 |
| Native github (5) | gateway plugin | PASS 5/5 live anon | partial | L3 | FULLY VERIFIED (backend) | 04, I2 |
| Native fetch/extract (2) | gateway built-ins | PASS (ICC blocked by SSRF guard) | partial | L3 | PARTIALLY WORKING | 04/08 |
| Native web/news search (2) | Brave API | MISSING_API_KEY | yes (tool listed) | L2 | BLOCKED — AUTHENTICATION REQUIRED | 04 |
| Native browser (4) | session mgr | status/open/close PASS; navigate unwired honest | yes | L3 | PARTIALLY WORKING | 04 |
| Parallel search/fetch | MCP (catalogue) | PASS keyless live | **no** (not installed) | L3 backend / L0 UI | IMPLEMENTED BUT NOT EXPOSED | 08 |
| Playwright official (25) | MCP (catalogue) | navigate/snapshot PASS; 23 untested | no (approved=0) | L3 (2 tools) | PARTIALLY WORKING | 04/08 |
| DuckDuckGo MCP | MCP (catalogue) | handshake FAIL | no | L1 | FAILED — PRODUCT DEFECT | 03/04 |
| local-studio reads (7) | candidate MCP→API | PASS | yes | L3 | FULLY VERIFIED (backend) | 04 |
| local-studio CAP-404 (6) | candidate MCP→API v1 | 404 FAIL | yes (listed) | L3 | FAILED — PRODUCT DEFECT | 04 |
| local-studio writes (2) | compute | not executed (safety) | yes | L1 | NOT TESTED — SAFETY RESTRICTION | 04 |
| shuttrr (20) | MCP→daemon | discovery PASS, exec refused (daemon down) | yes | L2 | BLOCKED — ENVIRONMENT | 04 |
| colab (1) | MCP | sync PASS, exec TIMEOUT | yes | L2 | BLOCKED — ENVIRONMENT | 04 |
| Brave-official row | registry orphan | uninstallable | no | L0 | REGISTERED BUT NOT EXECUTABLE | 03/05 |
| mcp-fetch-reference | catalogue | install guard blocks | no | L0 | REGISTERED BUT NOT EXECUTABLE (by design) | 06 |
| Approval lifecycle | gateway+hub | PASS incl. replay-denial | dialog NOT VERIFIED | L3 backend | PARTIALLY WORKING | 04/13 |
| Rate-limit/audit/redaction | gateway+hub | PASS (suite+live) | n/a | L3 | FULLY VERIFIED (backend path) | 12/13 |
| Swift-path audit durability | MCPToolBridge | in-memory only | yes (primary UI path) | L3 (source+behavior) | FAILED — PRODUCT DEFECT | 10/13 |
| Chat inference (12 models) | LM :1234 | server OFF; owner session historical PASS | yes | L2 | BLOCKED — ENVIRONMENT | 07 |
| Routing (route_model) | API v1 | 404 | yes | L3 | FAILED — PRODUCT DEFECT (CAP-404) | 04/07 |
| Vision (3 VLM) | LM | not executed | yes | L1 | NOT VERIFIED | 07 |
| Embeddings/RAG | rag.py→:1234 | not executed (docs=0) | partial | L1 | BLOCKED — ENVIRONMENT | 07/09 |
| Image gen/edit | MFlux | weights absent | yes | L0 | BLOCKED — ENVIRONMENT | 07 |
| TTS/STT | Qwen3/Whisper | weights absent | yes | L0 | BLOCKED — ENVIRONMENT | 07 |
| Music (ACE-Step) | env present | weights absent | yes | L0 | BLOCKED — ENVIRONMENT | 07 |
| Jobs lifecycle | API ledger | reads PASS; create NOT TESTED (protected DB) | yes | L2–L3 | PARTIALLY WORKING | 09/11-G |
| Calculator | calc_engine/service | engine PASS direct; UI Compute PASS (GUI pass 31) | via chat tool + Calculator screen | L4 (UI) | FULLY VERIFIED (UI eval+compute) | 09/12/19 |
| Codegen | API cap | not executed | yes | L1 | NOT VERIFIED | 07/09 |
| Audio ops (ffmpeg) | binary present | not executed | yes | L1 | NOT TESTED | 07 |
| GUI screens (32) | SwiftUI app | tour CAPTURED+verified 31+Settings (GUI pass); Calculator/Chat operated | — | L4 visual | PARTIALLY WORKING (recordings/inference legs open) | 10/19 |
| Recordings (12) | — | 0 captured (stills only) | — | — | NOT VERIFIED | 11/18/19 |

## Counts (measured)
Discovery: 78 tools / 13 servers (20 native + 58 MCP), 0 duplicates. Native-20: 15 PASS / 2 BLOCKED-auth / 1 unwired-honest / 2 probe-artifact-resolved-PASS (counted in 15). Local-17: 7 PASS / 6 CAP-404 FAIL / 2 honest-notfound-now-executed / 2 safety-skipped. Suites: G.3 11/11; runner 416 pass / 1 test-defect fail; Swift new-binary 42/42. Critical (P0) defects: **0**. P1: 2 (CAP-404, SEC-001).
