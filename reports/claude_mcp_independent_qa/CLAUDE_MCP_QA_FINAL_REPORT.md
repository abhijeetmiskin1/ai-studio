# AI Studio 1.7.0 — Independent MCP Ecosystem Verification Final Report

**Reviewer Role:** Independent MCP Protocol Engineer, macOS Integration QA Engineer, Security Tester & Release Acceptance Reviewer  
**Mode:** Strict Read-Only QA (zero source, config, DB, bundle, Keychain, or Git modifications)  
**Date:** 2026-12-10T13:43Z  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Observed Git State:** Branch `main`, HEAD `df11261` (`34` modified tracked files, `49` untracked paths; unchanged before and after QA)  
**Primary Candidate Verified:** `native/AIStudio/build/AI Studio 1.7.0-phaseD-acceptance.app`  
- Architecture / Signature: `Mach-O 64-bit executable arm64`, Ad-hoc signed (`codesign --verify --deep --strict` VALID)  
- Executable SHA-256: `7e1202372c177052b604bd01054bd4fbea8363141dac5caee7910700c85e974e`  
- Native Swift `--unit-tests`: **23/23 PASS**  
- **Baseline Drift Observed:** An undocumented newer bundle `AI Studio 1.7.0-phaseD-fix1.app` (`ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538`), modified `KaggleClient.swift`, untracked `.playwright-mcp/`, and updated `candidate/registry/studio.db` (`a76d6bbb...`) exist in the working tree. Canonical `registry/studio.db` remains untouched (`9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca`, `user_version=16`, `integrity_check=ok`).

---

## A. Executive verdict

**PARTIAL** — Important functionality is verified, but critical live or end-to-end gates remain unverified.

Specifically:
- **10 of 11 local stdio MCP servers** initialize cleanly over JSON-RPC, respond to `ping`, expose **107 valid tools** with schemas, and shut down cleanly (`rc=0`).
- **Real read-only tool execution** succeeded locally for `mcp-local-studio` (resources/prompts/error handling), `mcp-shuttrr` (dry-run), `ai-studio` CLI, `studio-filesystem` (real read of `AGENTS.md` + traversal block), `studio-terminal` (`python_version` + unallowlisted block), `studio-sqlite` (read-only `SELECT` on `registry/studio.db` + `DROP` block), `studio-browser` (session manager), and `studio-web-fetch` (SSRF loopback block).
- **Critical live gates remain BLOCKED** in this headless, network-restricted sandbox: live Brave Search (`BRAVE_API_KEY` unset + no outbound sockets), live public Web Fetch, live GitHub API, live Playwright Chromium (`node`/`npx` absent), live Colab browser pairing (`ws://localhost:0` bind/init blocked), live Shuttrr `:8484` daemon, live LM Studio `:1234` model loop, and live macOS GUI WindowServer inspection.
- **2 actionable engineering defects** were discovered during independent Unified Gateway testing (`QA-MCP-001`: intent router substring false-positive on `"binary search tree"`; `QA-MCP-002`: `TOOL_OUT_OF_SCOPE` rejections not persisted to `agent_tool_executions` audit DB), plus **3 architectural/inventory gaps** (`QA-MCP-003`..`QA-MCP-005`).

---

## B. Server-by-server results

| MCP server | Installed | Process | Initialize | Tools listed | Real tool execution | UI | Security | Verdict |
|---|---|---|---|---|---|---|---|---|
| `mcp-local-studio` | VERIFIED | VERIFIED | VERIFIED | VERIFIED (36 tools, 4 res, 3 prm) | VERIFIED (resources/prompts/err) | BLOCKED | VERIFIED | **VERIFIED (Local)** |
| `local-ai-studio` (root) | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (31 tools, 4 res, 3 prm) | NOT TESTED (parity w/ candidate) | BLOCKED | VERIFIED | **VERIFIED (Protocol)** |
| `mcp-shuttrr` | VERIFIED | VERIFIED | VERIFIED | VERIFIED (20 tools) | VERIFIED (dry-run) / BLOCKED (`:8484`) | BLOCKED | VERIFIED | **BLOCKED (Live Daemon)** |
| `mcp-colab` | VERIFIED | FAILED (`rc=1`) | FAILED | FAILED (0) | BLOCKED (browser pairing / WS) | BLOCKED | VERIFIED (state enum) | **BLOCKED (Sandbox WS)** |
| `ai-studio` CLI | VERIFIED | VERIFIED | N/A (CLI) | VERIFIED (`plugins-summary`) | VERIFIED (`--help`, isolated `--db`) | BLOCKED | VERIFIED | **VERIFIED** |
| `studio-web-fetch` | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (2 tools) | BLOCKED (public HTTPS) / VERIFIED (SSRF) | BLOCKED | VERIFIED | **BLOCKED (Live Net)** |
| `studio-web-search` | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (2 tools) | BLOCKED (`MISSING_API_KEY`) | BLOCKED | VERIFIED | **BLOCKED (Credential)** |
| `studio-browser` | UNLISTED IN CATALOGUE | VERIFIED | VERIFIED | VERIFIED (4 tools) | VERIFIED (session mgr) / BLOCKED (Chromium) | BLOCKED | VERIFIED | **BLOCKED (Browser)** |
| `studio-github` | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (5 tools) | BLOCKED (`NETWORK_UNAVAILABLE`) | BLOCKED | VERIFIED | **BLOCKED (Live Net)** |
| `studio-filesystem` | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (3 tools) | VERIFIED (`AGENTS.md` + traversal block) | BLOCKED | VERIFIED | **VERIFIED** |
| `studio-terminal` | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (1 tool) | VERIFIED (`python_version` + allowlist) | BLOCKED | VERIFIED | **VERIFIED** |
| `studio-sqlite` | CATALOGUE ONLY | VERIFIED | VERIFIED | VERIFIED (3 tools) | VERIFIED (`SELECT` RO + `DROP` block) | BLOCKED | VERIFIED | **VERIFIED** |
| `brave-search-official` | BLOCKED (no `npx`) | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | NOT TESTED | **BLOCKED** |
| `playwright-browser-official` | BLOCKED (no `npx`) | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | NOT TESTED | **BLOCKED** |
| `mcp-fetch-reference` | BLOCKED (no `uvx`) | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | NOT TESTED | **BLOCKED** |

---

## C. Unified gateway

Pipeline stages verified across `integrations/agent/gateway.py` and `integrations/agent/runtime.py` on an isolated `/tmp` DB:
- **DISCOVER → NORMALIZE → VALIDATE → AUTHORIZE → EXECUTE → VERIFY → RECORD → RETURN**: **7 of 8 stages VERIFIED**; **RECORD** has a gap on runtime-level `TOOL_OUT_OF_SCOPE` rejections (`QA-MCP-002`).

| Scenario | Classification | Observed Evidence |
|---|---|---|
| Scenario 1 — Ordinary conversation (`"Explain what a binary search tree is."`) | **FAILED (`QA-MCP-001`)** | Router set `needs_tools=True` because `"search"` matched inside `"binary search tree"`. Zero tools executed only because model emitted none. |
| Scenario 2 — Web research | **BLOCKED** | Routing **VERIFIED** (`['web_search', 'news_search', 'fetch_url']` in `6.28ms`); live Brave/HTTPS execution **BLOCKED** (missing key + sandbox network restriction). |
| Scenario 3 — Workspace question | **VERIFIED** | Selected `['fs_list_dir', 'fs_read_file', 'fs_search_files']`, enforced `local_file_read`, read real `AGENTS.md` in `1ms`, zero unrelated calls. |
| Scenario 4 — Multi-step & loop guard | **VERIFIED** | Executed `fs_list_dir` once, halted repeated identical call with `stop_reason=loop_prevented`. |
| Scenario 5 — Unsupported model (`tinyllama:1.1b`) | **VERIFIED** | Resolved `compat_mode=safe_chat_fallback`, `selected_tools=[]`, `0` tool calls executed. |
| Scenario 6 — Unauthorized tool | **VERIFIED** | `terminal_run_readonly` denied with `PERMISSION_DENIED` (`terminal_read_only` defaults to `denied`), recorded in audit DB. |
| Scenario 7 — Scope enforcement | **PARTIAL (`QA-MCP-002`)** | Unsolicited `fs_read_file` blocked with `TOOL_OUT_OF_SCOPE` (`blocked=True`), **but `audit_rows_in_db=0`** because runtime returned before gateway audit recording. |
| Scenario 8 — Cancellation | **VERIFIED** | `cancel_event.set()` halted execution immediately (`status=cancelled`, `stop_reason=user_cancelled`). |

---

## D. Security

Detailed findings with reproduction steps and root causes are recorded in `MCP_SECURITY_FINDINGS.md`. Summary:
- **Core defenses independently reproduced as VERIFIED:** SSRF loopback/RFC1918/metadata/obfuscated IP blocking, redirect-hop blocking, prompt-injection tag-breakout escaping (`D-SEC-001`), empty-scope blocking (`D-SEC-002`), manifest loader-env & command-substitution blocking (`D-SEC-003`), 19-category x 5-level permissions, cross-plugin Keychain isolation, filesystem jail, terminal allowlist, and SQLite read-only enforcement.
- **5 Independent QA Findings (Read-Only, Not Fixed):**
  - `QA-MCP-001` (**Medium**): Intent router substring false positive (`"search"` matches `"binary search tree"`).
  - `QA-MCP-002` (**Medium**): `TOOL_OUT_OF_SCOPE` blocks are not logged to `agent_tool_executions` audit DB.
  - `QA-MCP-003` (**Medium**): `studio-browser` (`browser_mcp.py`) is absent from `catalogue.json`, while `ToolGateway` maps `browser_navigate` to `playwright-browser-official` (which requires `npx`).
  - `QA-MCP-004` (**Low**): Canonical `registry/studio.db` has 0 rows in `mcp_capabilities` and none of the 7 new Phase A/B/C native servers installed.
  - `QA-MCP-005` (**Informational**): Undocumented newer bundle `AI Studio 1.7.0-phaseD-fix1.app` + modified `KaggleClient.swift` + updated `candidate/registry/studio.db` present in working tree.

---

## E. GUI

**BLOCKED** — Headless sandbox lacks a macOS WindowServer / Screen Recording session. Zero screenshots or recordings were fabricated. Full details in `GUI_ACCEPTANCE_RESULTS.md`.

---

## F. Performance

Measured directly across 3 cold stdio runs per server (`spawn + initialize + ping + tools/list + clean EOF exit`, `errors=0`, full table in `MCP_PERFORMANCE_RESULTS.csv`):
- Native Python servers (`studio-web-fetch`, `studio-web-search`, `studio-browser`, `studio-github`, `studio-filesystem`, `studio-terminal`, `studio-sqlite`): **27.7 ms – 43.8 ms** median.
- `mcp-local-studio` (36 tools): **115.8 ms**; `local-ai-studio` root (31 tools): **104.6 ms**; `mcp-shuttrr` (20 tools): **155.2 ms**.
- Gateway intent routing: **6.28 ms** (cold first call); real `fs_read_file` via gateway: **1 ms**.

---

## G. Blockers

All 8 blocked gates are documented with exact attempted commands, root cause, owner action required, and safe next step in `BLOCKED_TESTS.md`.

---

## H. Final acceptance decision

- **Does MCP infrastructure work?** **YES (Verified locally)** — JSON-RPC stdio framing, capability discovery, schema validation, and subprocess cleanup work reliably across all 10 runnable Python MCP servers.
- **Do individual servers work?** **PARTIAL** — Local servers (`mcp-local-studio`, `studio-filesystem`, `studio-terminal`, `studio-sqlite`, `studio-browser` manager, `ai-studio` CLI) work end-to-end; networked/external servers (`web-search`, `web-fetch` public, `github`, `playwright`, `colab`, `shuttrr :8484`) are **BLOCKED** by sandbox network/runtime/credential constraints.
- **Do real tools work?** **YES for local tools; BLOCKED for networked/daemon/browser tools.**
- **Does the unified gateway work?** **PARTIAL** — Core authorization, validation, execution, fallback, loop-guard, and cancellation work, but `QA-MCP-001` (intent substring false-positive) and `QA-MCP-002` (missing DB audit row on `TOOL_OUT_OF_SCOPE`) should be fixed before release.
- **Is the native UI truthful?** **BLOCKED (Not Verified Live)** — Unit tests (`23/23`) pass, including `ColabConnectionState`, but live WindowServer GUI inspection is unexecuted.
- **Do security protections work?** **YES (Verified on all tested boundaries)** with `QA-MCP-002` audit-logging gap noted.
- **Is the complete MCP ecosystem ready for release?** **NO (Conditional Hold)** — Fix `QA-MCP-001`, `QA-MCP-002`, and `QA-MCP-003`, reconcile `phaseD-fix1.app` drift (`QA-MCP-005`), and complete the live desktop gates (Brave Search, public Fetch, Playwright, LM Studio `:1234`, and GUI screenshots) before release sign-off.

---

## I. Independent Engineering Learning Record

- **Protocol & Transport:** All 7 Phase A/B native servers inherit `StdioMCPServer` (`integrations/mcp/servers/_stdio_server.py`), implementing newline-delimited JSON-RPC 2.0 with `initialize`, `ping`, `tools/list`, `resources/list`, `prompts/list`, and `tools/call` returning both `content` and `structuredContent`.
- **SQLite Read-Only Concurrency Subtlety:** Opening `registry/studio.db` via `mode=ro&immutable=1` ignores the `-wal` file (showing 41 main-file tables), whereas `studio-sqlite` opens read-only without `immutable=1` and sees the live WAL state (46 tables) without mutating `registry/studio.db` (`SHA-256` unchanged).
- **Gateway vs. Runtime Responsibility Split:** Scope filtering occurs in `LocalAgentRuntime._run_one` before `ToolGateway.execute_tool`, which prevents execution cleanly but bypasses `ToolGateway._record_execution` unless explicitly logged.
