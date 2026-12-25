# Phase C — Model Compatibility Matrix

| Model Family | Compatibility Mode | Context Window (Default) | Max Tool Definitions | Parallel Calls | Automated Verification | Live LM Studio Run |
|---|---|---:|---:|---|---|---|
| `qwen2.5-coder` / `qwen3` | `native_tool_calling` | 32,768 | 8 | Yes (idempotent only) | `VERIFIED` (C3, C5) | `BLOCKED` (sandbox has no live `:1234` model loaded) |
| `llama-3.1` | `native_tool_calling` | 16,384 | 6 | No | `VERIFIED` (Swift 10d, registry) | `BLOCKED` (sandbox) |
| `mistral` / `gemma` / `phi` | `json_compat_adapter` | 4,096–8,192 | 3–4 | No | `VERIFIED` (C4, strict JSON parse) | `BLOCKED` (sandbox) |
| `tinyllama` / unsupported | `safe_chat_fallback` | 2,048 | 0 | No | `VERIFIED` (C4, 0 tool calls) | `BLOCKED` (sandbox) |
