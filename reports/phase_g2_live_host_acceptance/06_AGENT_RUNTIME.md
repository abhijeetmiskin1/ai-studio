# Phase G.2 — 06 Agent Runtime

Source-traced live review 2026-12-11. The model-facing loop cannot execute live this
audit (LM Studio down — §05), so the six §7 scenarios are classified by what the code
provably does, with the live leg marked BLOCKED. No scenario was simulated with a fake
model function and presented as live acceptance.

## Verified call chain (source)

`LocalAgentRuntime.run` (`integrations/agent/runtime.py:266-495`):

1. `gateway.discover_tools(only_enabled=True, conversation_id=…)` (line 289) — bounded,
   permission-filtered tool set.
2. `classify_intent_and_route` (146-250) — regex intent classification with an explicit
   conceptual-question guard (lines 186-195): "Explain binary search trees" style prompts
   stay tool-free; explicit triggers select minimal tool sets (web_search/news_search,
   fetch_url/extract_links, browser_status/browser_navigate, 5 GitHub tools,
   3 filesystem tools, terminal, SQLite).
3. `resolve_model_capabilities` (40-50) — compat mode by model-ID match against
   `DEFAULT_MODEL_CAPABILITIES` (native tool-calling / json_compat_adapter /
   safe_chat_fallback), with override merge. **Carry-over note:** Phase D PD-QA-006/007
   (gemma capability declaration mismatch) remain open — runtime.py resolution was not
   changed by G.1 except intent-routing additions.
4. Iteration loop (314-475): cancel check → wall-clock cap → `model_step_fn` →
   tool-call extraction (native field, or strict JSON-only parse in
   `parse_compat_tool_calls` 53-82 — fenced JSON or bare object only, never arbitrary
   text/code) → loop prevention by argument signature hash (350-366, audited
   `LOOP_PREVENTED` rejection) → call-budget cap → parallel execution **only** when all
   batch tools are idempotent (376-442) → scope check `TOOL_OUT_OF_SCOPE` for any call
   outside the discovered/authorized set (405-427) → `gateway.execute_tool` →
   tool result appended as message → next iteration or final answer.
5. Mid-loop cancellation audited as `CANCELLED` before dispatch (382-404).

## Scenario classification (§7)

| # | Scenario | Live result | Basis |
|---|---|---|---|
| 1 | No tools (general chat) | BLOCKED BY ENVIRONMENT | Needs a resident model; LM Studio down. Code path: empty `requested_calls` → final answer (337-340). UI leg NOT RUN. |
| 2 | One safe read-only tool | BLOCKED BY ENVIRONMENT (model leg) | Tool leg is provable on isolated DB in step 6/7; the model→tool-selection leg needs a live model. |
| 3 | Multiple read-only steps | BLOCKED (model leg) | Same as #2. Loop/multi-iteration mechanics source-verified. |
| 4 | Unavailable-tool request | Code-verified: `TOOL_OUT_OF_SCOPE` rejection, audited, no execution (405-427). Live model leg BLOCKED. |
| 5 | Invalid-argument request | Code-verified: gateway `validate_arguments` → `INVALID_ARGUMENTS` before dispatch (step 6 live-probes this leg on isolated DB). Model leg BLOCKED. |
| 6 | Permission-required request | Code-verified: gateway approval flow returns pending approval instead of executing (step 8 live-probes token mechanics on isolated DB). Model leg BLOCKED. |

## Honesty checks (source)

- **No invented success:** tool results enter context as the gateway's actual envelope
  (468-472); errors carry `ok:false` + code; `executed_calls` records real outcomes.
- **Duplicate calls:** signature dedupe with audited rejection; empty batch after dedupe
  stops as `loop_prevented` partial, never spins.
- **Infinite loops:** bounded by `max_iterations`, `max_tool_calls`, wall-clock cap —
  all three produce explicit `stop_reason` values, no silent hang.
- **Wrong identity / bypass:** calls outside the authorized discovery scope are rejected
  before dispatch; `approved_once` is caller-supplied per-tool (435) — see Phase 19 note
  on the legacy boolean path.
- **Partial honesty:** exhaustion states return `status:"partial"` with `ok:true` at the
  envelope level (478) but `stop_reason` names the cause — consumers must read
  `stop_reason`, a documented sharp edge (G2-AGT-001, low).

## Verdict

Agent loop mechanics: **PASS (static + isolated-DB legs in steps 6–8)**.
Live model↔agent loop: **BLOCKED BY ENVIRONMENT** (no runtime). The §9.1 critical-path
gate therefore cannot be satisfied through a real LLM this audit; step 6 proves the
gateway→hub→server→audit chain directly and the verdict in §27 weighs this honestly.
