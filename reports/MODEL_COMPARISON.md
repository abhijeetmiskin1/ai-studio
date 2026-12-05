# Model Comparison

All figures measured on this machine on 2026-11-28 unless marked otherwise.

## 1. The two 27B MLX models — duplicate or not?

The directive specifically warned against assuming two checkpoints are duplicates because they share an architecture and file size. The data:

| Property | `qwen3.8-27b-mlx` | `qwen3.8-27b-darrellbest-heretic…` |
|---|---|---|
| Repository | lmstudio-community/Qwen3.8-27B-MLX-4bit | strangecreator/Qwen3.8-27B-Darrellbest-Heretic-MLX-4bit-g64-affine |
| Format | safetensors (MLX), 4-bit affine g64 | safetensors (MLX), 4-bit affine g64 |
| Reported size | 16,081,498,220 B | 16,081,644,704 B |
| Shard sizes | 5,343,268,752 / 5,354,185,100 / 5,357,087,747 | identical |
| tokenizer.json SHA-256 | `06b9509352d2af50…` | identical |
| chat_template SHA-256 | `c3cf9e34abf4f9e3…` | identical |
| index.json SHA-256 | `13b840162b4cb35c…` | identical |
| **shard 1 SHA-256** | `3e904653f778f493…c5cfaea2` | `471a9a81b54dddbf…214aab504` |
| Inode | distinct | distinct |

**Verdict: NOT duplicates.** The identical file sizes are a property of fixed 4-bit group-64 quantisation (same number of tensors, same bits per weight), not proof of identical weights. The SHA-256 of the first weight shard differs, so the Heretic fine-tune has different weights. Both are retained; no storage is recoverable here.

## 2. The three 9B models

Identical settings: ctx 8192, parallel 1, GPU max, `reasoning_effort=none`, same prompts, same seed-free temperature 0.

| Model | Quant | Size | Load | TTFT | tok/s | Coding |
|---|---|---:|---:|---:|---:|---|
| qwen3.8-9b-distill | Q4_K_M | 5.78 GB | 1.03 s | 0.178 s | **46.96** | functional 8/8; not O(1) |
| qwen3.5-9b-heretic | Q4_K_M | 6.70 GB | 3.31 s | 0.183 s | **46.15** | functional 8/8; not O(1) |
| qwen3.8-9b-distill-uncensored-heretic | Q4_K_S | 6.41 GB | 3.06 s | 0.268 s | **47.89** | functional 8/8; not O(1) |

**Interpretation**

- Speed is indistinguishable (≈3 % spread), so speed should not drive the choice.
- All three produce the same list-based LRU, i.e. they ignore an explicit complexity constraint. They are usable for routine coding but their output must be reviewed for algorithmic requirements.
- `qwen3.8-9b-distill` is the recommended default: smallest on disk, fast load, uses the standard (non-uncensored) checkpoint for everyday work.
- The Heretic variants are worth keeping for legitimate reduced-refusal research, but they are not faster and not smaller.

**Removal recommendation:** none on performance grounds. If storage is needed later, the two Heretic 9B variants together free ~13.1 GB, but that is a policy decision for the user, not a technical necessity — the directive requires approval before deleting models.

## 3. Cross-engine summary

| Engine | Model | Purpose | Measured |
|---|---|---|---|
| LM Studio (GGUF) | qwen3.8-9b-distill | default chat/coding | 47 tok/s, JSON/tools/embeddings |
| LM Studio (GGUF) | gemma-4-12b-it-heretic | vision-capable | present; not exercised |
| LM Studio (GGUF) | mist-8b | security knowledge | present; not exercised |
| LM Studio (MLX) | qwen3.8-27b-mlx | deep reasoning (POWER) | estimate 20.97 GiB → refused |
| MFlux | z-image-turbo-mflux-q4 | image generation | 4–21 s, ~4.4 GB peak |
| MLX-Audio | Qwen3-TTS CustomVoice 4bit | expressive speech | 4.4 s audio / 5 s run |
| MLX-Audio | whisper-large-v3-turbo fp16 | transcription | correct on local sample |
| LM Studio | nomic-embed-text v1.5 | embeddings | 768-dim |
