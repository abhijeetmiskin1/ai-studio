# AI Studio Native 1.1.2 — Context and Tool Execution

Installed at `~/Applications/AI Studio.app` · **1.1.2 (build 4)** · arm64 · ad-hoc signed · self-test **18/18**

## Changes

**Bounded conversation context** — new `ChatContextAssembler` used by both queued and streaming chat. It builds: stable system prompt → relevant chronological history → latest user request, within a token budget that reserves output and tool-schema capacity. History is estimated at chars/4 because the installed runtime exposes no tokenizer to the app; the UI labels it “estimated”. Stored history is never truncated; only the request is bounded. The latest user turn is always preserved, older turns are dropped first, and context is strictly scoped to the originating conversation. Stable prefixes remain cacheable.

**Integrated tool execution** — new `ChatToolRegistry` plus a tool-aware `ChatRuntime` loop:
- deterministic selection of 0–2 relevant tools (calculator, local knowledge search); no universal schema injection;
- native function calling with strict JSON-schema validation;
- unknown tool names and malformed arguments rejected; one bounded repair round;
- duplicate `(tool, arguments)` calls are suppressed;
- maximum 4 tool rounds; no shell/arbitrary command execution; read-only tools only;
- calculator reuses the deterministic calc service; knowledge search reuses `rag_query` through the existing scheduler;
- chat job is terminal before a heavyweight retrieval job is scheduled (no lease held across workloads);
- cancellation propagates; tool name, status, result, duration and citations persist on the assistant message;
- final assistant message is persisted exactly once; each inference round is counted as an inference call, not a separate user request. Retrieval executed as a tool is excluded from usage request counts.

**Diagnostics** — assistant Details now show estimated context tokens, omitted older messages, inference-call count, tool rounds, tool name/status/result/duration and citations. A visible badge shows e.g. `calculator · completed` or `knowledge_search · completed · 4 citations`.

Files changed: `Core/ChatContextAssembler.swift`, `Core/ChatToolRegistry.swift` (new); `Core/ChatRuntime.swift`, `Core/API/Payloads.swift`, `Features/ChatView.swift`, `Core/SelfTest.swift`; backend `scripts/job-worker` (tool passthrough, retrieval estimate, tool-usage exclusion), `scripts/rag.py` (bounded passage text in query results); `Packaging/Info.plist`.

## Verification

| Test | Result |
|---|---|
| Multi-turn memory (“favourite number 47”, then “what number?”) | **PASS** — final reply `47` |
| Separate conversation isolation | **PASS** — `UNKNOWN`, no leakage of 47 |
| Queued chat with history | **PASS** — memory test above |
| Streaming chat with history | **PASS** — gateway stream remembered `47` |
| Calculator tool | **PASS** — tool called, verified **400**, 2 inference calls, 1 round, 22 ms |
| RAG tool with citations | **PASS** — dashboard port **17800**, 4 citations, 2 inference calls, 3.0 s |
| Unknown tool rejection | **PASS** — self-test fixture rejects `run_shell` |
| Malformed argument rejection | **PASS** — truncated JSON rejected |
| Context bound | **PASS** — 200-message fixture bounded, latest preserved, estimate ≤ 4096 |
| Tool loop bound | **PASS** — 4 rounds / 1 repair policy |
| Scheduler-safe retrieval | **PASS** — `rag_query` job `49799b0149c6` completed while chat model resident; no deadlock |
| Tool usage accounting | **PASS** — retrieval job has **0** usage events; chat shows 2 inference calls for 1 logical request |
| Exactly-once assistant | **PASS** — one assistant message per send |
| Installed self-test | **18/18** |

Real screenshots: [calculator tool](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat112/calculator-tool.png) · [RAG tool](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat112/rag-tool.png) · [installed calculator](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat112/calculator-tool-installed.png) · [memory](/Users/abhijeetmiskin/AI-Studio/reports/native11/chat112/memory-installed.png)

## Limits / not claimed

- Token accounting is estimated (chars/4), not tokenizer-exact; labelled as such.
- Only calculator and local knowledge search are exposed. MCP/codegen/creative tools, structured-JSON fallback, and a pathological 4-round model loop were not exercised.
- Cancellation and repair paths are implemented but were not driven through the GUI; the registry rejection and bound policies are fixture-tested.
- Inference rounds (2) remain separate usage events; they are one logical request and this is shown in chat diagnostics. Tool execution itself is not counted.
- No new models, no downloads, no runtime replacement, no repeated benchmarks. Fourteen models preserved.

## Rollback

- Previous app: `~/AI-Studio/backups/AI Studio.app.1.1.1.replaced-20261130_181826`
- Native source snapshot: `~/AI-Studio/backups/native-source-1.1.1.20261130_181826.tar.gz`
- Config/scripts: `~/AI-Studio/backups/studio-config_20261130_181826.tar.gz`
- Database snapshot: `~/AI-Studio/backups/studio.db.pre-1.1.2.20261130_181826`
