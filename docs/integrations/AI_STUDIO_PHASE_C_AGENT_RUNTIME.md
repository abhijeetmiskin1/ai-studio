# Phase C — Unified Agent Runtime, Model Compatibility & Citations

## 1. Execution Lifecycle (`integrations/agent/runtime.py` + `gateway.py`)
`USER REQUEST -> INTENT CLASSIFICATION -> CONTEXT-BOUNDED TOOL DISCOVERY -> INTELLIGENT ROUTING -> MODEL COMPATIBILITY ADAPTER -> SCHEMA VALIDATION -> GATEWAY PERMISSION CHECK -> EXECUTION (SAFE PARALLEL / SEQUENTIAL) -> PROVENANCE EXTRACTION -> BOUNDED MULTI-STEP LOOP -> VERIFIED CITATIONS -> REDACTED AUDIT TRACE`

## 2. Three-Tier Model Compatibility Matrix

| Model Family | Compatibility Mode | Max Tools Budget | Parallel Calls | Behavior |
|---|---|---|---|---|
| `qwen2.5-coder`, `qwen3`, `llama-3.1` | `native_tool_calling` | 6–8 | Qwen: Yes / Llama: No | Native OpenAI-style structured `tool_calls`. |
| `mistral`, `gemma`, `phi` | `json_compat_adapter` | 3–4 | No | Strictly parses fenced/raw JSON `{"tool_call": ...}` and validates schema before gateway execution; rejects arbitrary text. |
| `tinyllama` (small/unsupported) | `safe_chat_fallback` | 0 | No | Zero tool calls; falls back cleanly to plain chat without faking tool support. |

## 3. Source Citations & Provenance (`extract_provenance()`)
- Every search, fetch, or GitHub result emits structured source records (`source_id`, `title`, `canonical_url`, `retrieved_url`, `domain`, `published_at`, `retrieved_at`, `retrieval_method`, `snippet_only`, `content_sha256`, `execution_id`, `request_id`).
- When a URL is both searched (`snippet_only: true`) and subsequently fetched (`web_fetch_full`, `snippet_only: false`), `LocalAgentRuntime` upgrades the provenance record so citations accurately distinguish full-page extraction from search snippets.

## 4. Safety Bounds & Recovery
- Configurable `AgentLimits(max_iterations=5, max_tool_calls=8, max_wall_clock_s=60.0, max_parallel_workers=3)`.
- Duplicate `(tool, canonical_args)` hashes halt infinite loops (`stop_reason="loop_prevented"`).
- `threading.Event` cancellation stops pending steps immediately (`status="cancelled"`).
- Safe parallelism (`ThreadPoolExecutor`) applies ONLY when every tool in a batch is marked `idempotent: true`.
