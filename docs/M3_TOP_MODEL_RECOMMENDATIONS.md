# AI Studio — M3 Top Model Recommendations (All 11 Size Ranges)

All 40 curated models in `scripts/model_discovery.py` now include **file size (GB)**, **realistic runtime RAM (GB)** (weights + runtime overhead + 8K KV cache), **recommendation badge**, **license**, **provenance**, and **6-state hardware fit** evaluated live for the user's Mac, surfaced directly inside **Downloads & Model Hub** (`TopHFRecommendationsSection.swift`).

| Size Bucket | Top Recommended Model | Repo ID | File Size | Est. Runtime RAM | License | Recommendation Badge | 24 GB M5 Pro Fit |
|---|---|---|---|---|---|---|---|
| **0–2 GB** | Qwen 2.5 1.5B Instruct | `Qwen/Qwen2.5-1.5B-Instruct-GGUF` | 1.1 GB | ~2.2 GB | Apache 2.0 | Best for low memory / speed | Excellent fit |
| **0–2 GB** | Qwen 2.5 Coder 3B Instruct | `bartowski/Qwen2.5-Coder-3B-Instruct-GGUF` | 1.9 GB | ~3.2 GB | Apache 2.0 | Best coding (<2 GB) | Excellent fit |
| **2–5 GB** | **Qwen 3.5 4B (Q4_K_M)** | `Qwen/Qwen3.5-4B` | 2.8 GB | ~4.3 GB | Apache 2.0 | **Best intelligence per GB (2–5 GB)** | Excellent fit |
| **2–5 GB** | **Phi-4 Mini Instruct (Q4_K_M)** | `unsloth/Phi-4-mini-instruct-GGUF` | 2.5 GB | ~3.9 GB | MIT | **Best small function-calling (2–5 GB)** | Excellent fit |
| **2–5 GB** | **Gemma 4 E4B (4-bit)** | `google/gemma-4-E4B-it` | 3.2 GB | ~4.8 GB | Apache 2.0 | **Best multimodal (2–5 GB)** | Excellent fit |
| **2–5 GB** | Qwen 2.5 Coder 7B (Q4_K_M) | `bartowski/Qwen2.5-Coder-7B-Instruct-GGUF` | 4.7 GB | ~6.7 GB | Apache 2.0 | Best coding (2–5 GB) | Excellent fit |
| **5–7 GB** | **Qwen 3.5 9B (UD-Q4_K_XL)** | `unsloth/Qwen3.5-9B-GGUF` | 6.0 GB | ~8.3 GB | Apache 2.0 | **Best intelligence per GB (5–7 GB)** | Excellent fit |
| **5–7 GB** | **DeepSeek R1-0528 Qwen3 8B** | `unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF` | 5.2 GB | ~7.3 GB | MIT | **Best reasoning (5–7 GB)** | Excellent fit |
| **5–7 GB** | Qwen 2.5 Coder 7B (Q6_K) | `Qwen/Qwen2.5-Coder-7B-Instruct-GGUF` | 6.3 GB | ~8.7 GB | Apache 2.0 | Best high-precision coding (5–7 GB) | Excellent fit |
| **7–10 GB** | **Gemma 4 12B Unified (4-bit)** | `google/gemma-4-12B-it` | 7.4 GB | ~10.1 GB | Apache 2.0 | **Best overall (24 GB Mac)** | Excellent fit |
| **7–10 GB** | Qwen 2.5 Coder 14B (Q4_K_M) | `bartowski/Qwen2.5-Coder-14B-Instruct-GGUF` | 9.0 GB | ~12.1 GB | Apache 2.0 | Best coding (7–10 GB) | Good fit |
| **10–14 GB** | DeepSeek Coder V2 Lite (16B MoE) | `bartowski/DeepSeek-Coder-V2-Lite-Instruct-GGUF` | 10.4 GB | ~13.8 GB | DeepSeek License | Best fast MoE coding | Good fit |
| **14–20 GB** | **Qwen 3.6 27B (Q4_K_M)** | `unsloth/Qwen3.6-27B-GGUF` | 15.0 GB | ~19.6 GB | Apache 2.0 | Best dense flagship (24 GB Mac) | Possible w/ reduced ctx |
| **14–20 GB** | **Gemma 4 26B A4B (MoE 4-bit)** | `google/gemma-4-26B-A4B-it` | 15.5 GB | ~20.2 GB | Apache 2.0 | Best fast MoE flagship | Possible w/ reduced ctx |
| **14–20 GB** | Muse Glimmer 1.5 30B (MLX 4-bit) | `mlx-community/Muse-Glimmer-1.5-30B-Uncensored-MLX-4bit` | 18.0 GB | ~23.3 GB | Apache 2.0 | Best coding / agentic (OpenEvals Pareto) | Memory constrained |
| **20–24 GB** | Muse Glimmer 1.5 30B (NVFP4 QAD) | `meta-models/Muse-Glimmer-1.5-30B-NVFP4` | 20.0 GB | ~25.8 GB | Apache 2.0 | Best 20–24 GB agentic (32 GB+ Mac) | Not recommended (24 GB) |
| **24–32 GB** | Muse Glimmer 1.5 30B (Q8_0 / MLX 8-bit) | `Xylolabs/Muse-Glimmer-1.5-30B-MLX-8bit` | 31.5 GB | ~40.2 GB | Apache 2.0 | Best 48 GB+ workstation coder | Not recommended (24 GB) |
| **32–48 GB** | DeepSeek R1 Distill Llama 70B | `bartowski/DeepSeek-R1-Distill-Llama-70B-GGUF` | 43.0 GB | ~54.6 GB | MIT | Best 64 GB workstation reasoning | Not recommended (24 GB) |
| **48–64 GB** | DeepSeek-V4.1-Flash (UD-Q2_K_XL) | `unsloth/DeepSeek-V4.1-Flash-GGUF` | 58.0 GB | ~73.3 GB | MIT | #1 OpenEvals Local LLM (64–96 GB+) | Not recommended (24 GB) |
| **64+ GB** | gpt-oss-120b (MoE 4-bit) | `openai/gpt-oss-120b` | 68.0 GB | ~85.8 GB | Apache 2.0 | Workstation MoE (96–128 GB+) | Not recommended (24 GB) |

### Multimodal & Specialized Picks Included in Catalog
- **Embeddings**: `nomic-embed-text-v1.5` (0.27 GB, Apache 2.0), `BAAI/bge-m3` (1.4 GB, MIT), `Qwen/Qwen3-Embedding-8B` (4.9 GB, Apache 2.0).
- **Image**: `mflux-community/z-image-turbo-mflux-q4` (3.8 GB, Apache 2.0), `dhairyashil/FLUX.1-schnell-mflux-4bit` (6.5 GB, Apache 2.0).
- **Video**: `mlx-community/Wan2.1-T2V-1.3B-8bit` (2.1 GB, Apache 2.0), `FastVideo/FastWan2.2-TI2V-5B-FullAttn-Diffusers` (9.5 GB, Apache 2.0).
- **Voice / ASR / Music / 3D**: `Kokoro-82M-bf16` (0.33 GB), `whisper-large-v3-turbo-asr-4bit` (0.50 GB), `ACE-Step-1.5-turbo-bf16` (3.5 GB), `tencent/Hunyuan3D-2` (8.2 GB, CUDA-only gated).
