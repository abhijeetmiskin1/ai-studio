# Phase D — Stage C Findings (Claude Code Desktop, independent)

Environment: LM Studio `127.0.0.1:1234` live; all 12 listed models
`not-loaded` (JIT-load on demand — chat probe triggered load and answered).
Step-fn harness: QA-owned HTTP client over LM Studio OpenAI API driving the
real `LocalAgentRuntime` + `ToolGateway` on an isolated DB.

## C1 LM Studio connectivity — VERIFIED

- `/v1/models` lists 12 models; `/api/v0/models` reports states/arch/ctx.
- Chat completions work (JIT load); reasoning models need adequate
  `max_tokens` (20-token probe truncated into `reasoning_content`).
- Compatibility resolution (`resolve_model_capabilities`):
  qwen3.8-9b-distill → native_tool_calling/8 (matches `qwen3` prefix);
  gemma-4-12b-it-heretic → json_compat_adapter/4;
  lfm3-1.7b, mist-8b → json_compat_adapter/4 (default fallback profile —
  note: assignment matrix expects unsupported→safe_chat (0), but runtime
  defaults unknowns to json_compat/4; see PD-QA-007).

## C2/C4 Native tool-calling (qwen3.8-9b-distill) — VERIFIED LIVE

Query "Fetch https://example.com/ …" → routed `fetch_url` only →
model emitted native `tool_calls` → gateway executed real fetch (185 ms) →
citation `https://example.com/` attached → grounded one-sentence answer.
Total 4.25 s. Status completed/final_answer.

## C2 JSON-compat adapter (gemma-4-12b-it-heretic) — FAILED (PD-QA-006, P2)

Model emitted its native `<|tool_call>call:fetch_url{…}<tool_call|>`
format despite a system prompt requesting fenced JSON. `parse_compat_tool_calls`
(`runtime.py:53-82`) accepts only JSON `{"tool_call":…}` forms → zero calls
parsed → runtime treated raw markup as final answer, `executed: []`,
`citations: []`. Failure is honest (no fabrication, no wrong citation),
but the compat tier does not interoperate with this model's actual output
format. Fix direction: teach the parser the gemma/native text formats
(and/or per-family extraction), never execute unparsed text.

## C3 Routing — VERIFIED (live + scripted)

- Ordinary chat ("What is 2+2?") → `needs_tools: False`, zero tools
  offered/executed, direct answer. ✔
- Research/fetch intent → minimal selection (`fetch_url` only, no browser
  launched for a readable page). ✔
- Out-of-scope attempt: scripted model calling `terminal_run_readonly`
  when only `fetch_url` was authorized → `TOOL_OUT_OF_SCOPE`, nothing
  executed (also D-SEC-002 behavior). ✔

## C4 Bounded lifecycle — VERIFIED (scripted + live)

- Loop prevention: identical call repeated → executed once, then
  `loop_prevented` partial stop. ✔
- Gateway permission deny/allow_once paths verified in Stage B.
- Citation provenance upgrade (snippet→full-page) verified by code
  (`runtime.py:323-326`) and live fetch citation above.

## PD-QA-007 (P3): unknown-model default

`resolve_model_capabilities` defaults *unknown* families to
`json_compat_adapter`/4 tools instead of the assignment's
`s​afe_chat_fallback`/0 for unsupported. Any future model name silently
gets tool capability. Safer default: safe_chat_fallback unless a known
family prefix matches.

## Classification

| Item | Status |
|---|---|
| C1 connectivity | VERIFIED |
| C2 native (qwen) | VERIFIED LIVE |
| C2 compat (gemma) | FAILED (PD-QA-006) |
| C3 routing | VERIFIED |
| C4 lifecycle bounds | VERIFIED (loop/out-of-scope/cancel in RT-09) |
| C5 three-workflow demo | PARTIAL — workflow 1 (live fetch+citation) done; web-research (needs Brave key) BLOCKED; workspace jailed-read via gateway not yet run live (covered indirectly by fs tools in ABC suite) |
