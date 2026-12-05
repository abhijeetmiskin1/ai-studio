# Download Inventory

Measured 2026-11-29. HF cache **22 GB**; LM Studio models **59 GB**;
`~/AI-Studio` **1.7 GB** (includes the ACE-Step venv).

## 1. Added in V4

| Item | Size | Source | Licence | State |
|---|---:|---|---|---|
| ACE-Step VAE | 337 MB | ACE-Step/Ace-Step1.5 | MIT | downloaded |
| Qwen3-Embedding-0.6B (text encoder) | 1.19 GB | ACE-Step/Ace-Step1.5 | UNVERIFIED | downloaded |
| turbo config + modeling code | small | ACE-Step/Ace-Step1.5 | MIT | downloaded |
| torch / torchaudio / torchvision + core | ~1.5 GB venv | PyPI (CUDA pins filtered out) | BSD-style | installed |
| `acestep-5Hz-lm-0.6B` (aux LM) | 1.37 GB | ACE-Step | MIT | downloaded but **unused** (`thinking=false`) |

Reused, not downloaded: the 4.79 GB `mlx-community/ACE-Step-1.5-turbo-bf16`
weights, symlinked into `checkpoints/acestep-v15-turbo/` and accepted by the
native loader.

## 2. Operational models

| Model | Size | Runtime | Verified |
|---|---:|---|---|
| z-image-turbo q4 | 5.9 GB | MFlux | image 512/768/1024 |
| flux2-klein-4b q4 | 4.6 GB | MFlux | edit |
| ACE-Step v15-turbo | 4.79 GB + 1.5 GB assets | native torch/MPS | 10 s track |
| Qwen3-TTS CustomVoice 4bit | 2.3 GB | MLX-Audio | WAV |
| Whisper large-v3-turbo | 1.6 GB | MLX-Audio | transcript |
| Kokoro 82M | 389 MB | MLX-Audio | WAV |
| Nomic embed | 84 MB | LM Studio | vectors |
| 3 × 9B GGUF | 5.8–6.7 GB each | llama.cpp | chat/bench |
| Gemma 12B | 7.56 GB | llama.cpp | vision |
| MiST 8B | 4.8 GB | llama.cpp | chat/bench |
| 2 × 27B MLX | 16.08 GB each | MLX | refused (headroom) |

## 3. Unusable / incomplete (retained, not deleted)

| Item | Size | Why |
|---|---:|---|
| Partial `acestep-5Hz-lm-0.6B` | ~8 MB on disk (Xet metadata) | not needed for text2music; can be pruned |
| `Tongyi-MAI/Z-Image-Turbo` incomplete | ~1.5 GB | not resumed (32.8 GB original); prune preview reports it |
| 27B pair | 32 GB combined | distinct models (shard hashes differ), unusable on 24 GB |

## 4. Not downloaded

| Candidate | Size | Reason |
|---|---:|---|
| `stabilityai/stable-audio-3-small-sfx` | 3.49 GB | gated (`auto`), licence `other` — needs your acceptance + `hf auth login` |
| `stabilityai/stable-audio-3-small-music` | 3.49 GB | same gating |
| `ACE-Step/Ace-Step1.5` full package | 10.09 GB | only needed if the reused turbo weights ever fail to load; over the 10 GB threshold |
| RootMonsteR 14B Q5_K_M / Q4_K_M | 10.5 / 9.0 GB | no measured benefit; not fetched |
| Wan 2.1 / TRELLIS | several GB | deferred on memory grounds |

## 5. Approval status

Nothing above the 10 GB threshold was downloaded. The V4 music path stayed under
it by reusing the cached turbo weights (~1.5 GB new). The only outstanding
licence decision is Stable Audio 3 for sound effects.

## 6. Cleanup candidates (require approval)

- `acestep-5Hz-lm-0.6B` (unused): frees ~1.37 GB logical.
- Incomplete Tongyi cache: `hf cache prune` frees ~1.5 GB.
- ACE-Step turbo MLX duplicate: **do not delete** — it is the file the native
  runtime now loads.
