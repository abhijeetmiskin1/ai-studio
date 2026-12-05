# Model Download Report — 2026-12-04

## Outcome

**No model was fully downloaded.** Throughput to Hugging Face measured **35,888 bytes/s** (~35 KB/s). The six assets total ~60 GB, which at that rate is ~19.4 days. Downloads were stopped to avoid uncontrolled watchers; partials remain resumable.

## Preflight

- arm64, macOS 26.3, 24 GB unified memory
- 1.4 TiB free disk (requirement ~60 GB)
- `hf` 2.4.0 system; isolated venv `/tmp/ai-studio-model-download-venv` with `huggingface_hub` 2.5.0 + `hf_xet`
- Existing copies: Inkling metadata only; no weights reused

## Per-model status

| Model | Downloaded | Status | Runtime |
|---|---|---|---|
| Inkling AD-IQ3_S | 23.9 MB of 13.3 GB | download_failed_blocked_network_throughput | runtime_compatible (llama.cpp 2.84.0 = b12877) |
| Ternary PTQ1_0 | 11.2 MB of 5.99 GB | download_failed_blocked_network_throughput | runtime_pending (PrismML Metal not installed) |
| Wan2.1 MLX LowMem | 0 | not_started_blocked_network_throughput | runtime_pending (no Shuttrr) |
| LTX-Video 0.9.5 | 0 | not_started_blocked_network_throughput | runtime_pending (diffusers/MPS present, memory unproven) |
| Hunyuan3D-2mini Turbo | 0 | not_started_blocked_network_throughput | runtime_pending (CUDA-only ops) |
| TRELLIS-image-large | 0 | not_started_blocked_network_throughput | macOS_unsupported |

## Integrity

Partial files hashed (see `MODEL_SHA256SUMS.txt`). No weight file reached full size, so publisher hashes could not be matched.

## Registration

No candidate registry entries were added: no complete asset exists. Manifest is the source of truth.

## Concurrency

Two compatibility workers (LLM, video/3D) ran concurrently with the lead; downloads were limited to two at a time. Worker IDs and timings are in the session ledger.

## Owner action

Provide a faster network path or a Hugging Face token with higher rate limits, then rerun the same pinned `hf download` commands; partials resume.