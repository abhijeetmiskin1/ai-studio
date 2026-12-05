# AI Studio 1.1.1 — Optimization Pass

Date: 30 November 2026 · Installed app retained at **1.1.1 (build 3)** · 14 models preserved · no downloads

## Supported capabilities (verified, not assumed)

| Capability | LM Studio llama.cpp (2.83.0) | LM Studio MLX NAX (1.14.0) | Evidence |
|---|---|---|---|
| Context length | Yes | Yes | Loaded qwen at requested 8192; `/api/v0/models` reports `loaded_context_length: 8192`, max 262144 |
| GPU offload | Yes (`--gpu max`) | runtime-managed | CLI accepted; used by worker |
| Parallel predictions | Yes (`--parallel 1`) | runtime-managed | load accepted; kept at 1 |
| Idle TTL | Yes (`--ttl`) | runtime-managed | load accepted |
| Speculative MTP | **Yes, active by default for qwen3.8-9b-distill** | not tested | Decode 71.9 vs 44.9 tok/s with MTP off |
| Native tool calls | **Yes** | not tested | Valid `tool_calls` with `calculator({"expression":"17*23+9"})` |
| Tool-result round trip | **Yes** | not tested | Returned tool message produced final “400” |
| Structured JSON output | Yes (schema-valid) | not tested | Valid JSON, but wrong arithmetic 404 |
| Prefix/prompt caching | **Yes, effective** | not tested | Cold TTFT ~1.7 s → 0.04 s on repeated prefix |
| Exact token reporting | Yes | not tested | usage block on every call |
| Flash Attention | **Not exposed via supported CLI/config** | not exposed | Engine-config files rejected: only vLLM supports them |
| KV-cache q8/fp16 | **Not exposed via supported CLI/config** | internal keys only | `lms load --engine-config-file` → “supported only by vLLM” |
| Draft-model speculation | Not evaluated | — | No compatible draft model; downloads prohibited |

## Changes retained

**No code or configuration change was justified.** 1.1.1 remains installed.

Existing runtime behavior that already delivers the measured benefits:

- Speculative MTP is on by default (see decode result); leaving it on.
- Prefix caching is automatic; stable prefixes are reused without code changes.
- Context 8192, parallel 1, TTL 600–900 s, worker admission/lease policy unchanged.
- Deterministic calculator path remains the correct arithmetic path.
- 1.1.1 chat fixes, empty-response safeguard and exactly-once persistence remain untouched.

## Changes rejected (with reasons)

| Candidate | Result |
|---|---|
| q8/4-bit KV cache | **Rejected**: engine config is vLLM-only in LM Studio 0.4.28; CLI has no KV flag. No undocumented injection attempted. |
| Flash Attention toggle | **Rejected**: same unsupported interface; estimator references it but CLI config cannot apply it. |
| Speculative decoding off | **Rejected**: 44.9 tok/s vs 71.9 with MTP — materially worse. |
| Explicit `--speculative-draft-mtp` pin | **Not needed**: already active by default; forcing it risks unsupported models. |
| Draft-model speculation | **Rejected**: no compatible installed draft model and no downloads allowed. |
| Universal tool schemas | **Rejected**: calculator schema alone cost 295 prompt tokens; tools should be selected on demand, not injected everywhere. |
| Structured JSON for arithmetic | **Rejected for correctness**: schema-valid `{"answer":404}` for `17*23+9`; deterministic calculator returns `400`. |
| Larger context / longer TTL | **Rejected**: no measured benefit; increases residency/memory risk. |
| Tool execution loop integration | **Deferred**: native calls work, but a full validate→authorize→execute→feed-back loop was not completed; no claim made. |
| Context assembler | **Deferred**: current native chat sends only the latest turn. Adding history would increase tokens without an agreed budget/acceptance in this pass. |

## Measured results

Representative model: `qwen3.8-9b-distill` (5.38 GiB weights, 8192 context, parallel 1, temperature 0.2, reasoning off, 1872-token prompt).

| Configuration | Cold TTFT | Warm TTFT | Decode tok/s (3 trials) | Median decode |
|---|---:|---:|---|---:|
| Default (MTP active) | 1.694 s | 0.040 s | 65.55, 73.22, 71.89 | **71.89** |
| MTP explicitly off | 1.576 s | 0.039 s | 44.63, 44.89, 45.10 | **44.89** |
| Repeated-prefix run | 1.806 s | 0.042 s | 66.93, 65.48, 58.59 | 65.48 |

- **MTP benefit:** +60.1% median decode (71.89 vs 44.89 tok/s) at identical 5.38 GiB weight size.
- **Prefix-cache benefit:** repeated prompt TTFT fell from ~1.7 s to **0.04 s (~42×)**; the runtime does not report cached-token counts, so this is latency evidence, not a token-savings claim.
- **Preload time:** 1.03–2.85 s for the 9B GGUF.
- **Memory:** weights 5.38 GiB; system headroom after load was ~3.6 GB at 8192 context (noisy, shared machine). No q8 comparison exists because the setting cannot be applied.
- **Structured output:** valid schema, incorrect arithmetic (404 vs 400).
- **Tool call:** 1/1 valid name and JSON arguments; tool-result round trip produced the correct final answer. Malformed-call execution was not tested because no executor is wired into this app.

## Recommended presets

| Model | Efficient | Balanced | Deep |
|---|---|---|---|
| qwen3.8-9b-distill | 4096 ctx, 256 out, reasoning off | 8192 ctx, 512 out, reasoning none/low | 8192+ ctx, 1024 out, low reasoning |
| qwen3.5-9b / MiST-8B | 4096, 256 | 8192, 512 | 8192, 1024 |
| Gemma 4 12B (vision) | 4096, 256 | 8192, 512 | 8192, 512 |
| Qwen3.8-27B MLX | not recommended | 4096 initial | 4096, only if admission succeeds |
| Creative runtimes | unchanged | unchanged | unchanged |

These are recommendations; only context/TTL/parallel are exposed by the current load path. Flash/KV controls remain unavailable.

## Correctness / verification

- Deterministic calculator via queued chat job `af2254b204b7`: prompt 65, completion 4, final answer **400**.
- 1.1.1 chat repair unchanged (no source edits this pass): queued two-turn and streaming persistence remain the installed baseline.
- Structured JSON answered 404 for 17*23+9 — recorded as a model-correctness limitation.
- Native tool call arguments were syntactically valid; no arbitrary model text was executed.
- 14 registry models preserved; no model loaded at finish; gateway stopped; loopback-only security unchanged.

## Remaining limitations

- KV-cache quantization and Flash Attention cannot be applied through the installed runtime's supported interface.
- No tool-execution loop is wired into native chat; only the deterministic calculator path executes.
- Native chat has no bounded multi-turn context assembler yet; it sends the current turn only.
- Cache token metrics are not exposed; benefit is measured as TTFT.
- RAG and media benchmarks were not repeated (unchanged).
- Agent workers: four real agents were launched at 05:25:24Z; two failed on upstream disconnect and two stalled without usable output. No agent-authored change was integrated; the measurements and report were done by the Lead.

## Rollback

No update was installed. If a future optimization build is rolled back, use the existing 1.1.1 backup set:

- `~/AI-Studio/backups/AI Studio.app.1.1.0.replaced-1.1.1-20261130_011933`
- `~/AI-Studio/backups/native-source-1.1.0.20261129_230319.tar.gz`
- `~/AI-Studio/backups/studio.db.pre-1.1.1.20261129_230319`

**Recommendation: retain 1.1.1 unchanged.** The only measured wins (MTP, prefix cache) are already active; every configuration change evaluated was either unsupported or worse.
