# Supported Models

AI Studio supports any compatible **GGUF** or **MLX** model from Hugging Face Hub, plus a curated 38-model research-grounded catalog (verified December 2026) organized across 11 size buckets:

## Highlights by Size Range
- **0–2 GB**: `Gemma 4 E2B` (MMLU-Pro 60.0), `Qwen3-Embedding-0.6B`, `Nomic Embed Text v1.5` (MTEB Eng 62.28), `Whisper Large v3 Turbo` (Q4).
- **2–5 GB (High Efficiency)**: `Gemma 4 E4B` (MMLU-Pro 69.4), `Qwen3-4B-Instruct-2507` (MMLU-Pro 69.1, GPQA 54.8), `DeepSeek-R1-Distill-Qwen-7B` (AIME 2024 55.5), `BGE-M3` (MTEB Multilingual 59.56), `Z-Image Turbo Q4`.
- **5–7 GB (Best 16 GB Mac Sweet Spot)**: `DeepSeek-R1-0528-Qwen3-8B` (AIME 2024 86.0, MMLU-Pro 84.0), `Gemma 4 12B Unified` (Q4, MMLU-Pro 77.2, GPQA 78.8, LCB v6 72.0, AIME 2026 77.5), `FLUX.2 Klein 4B`.
- **7–14 GB**: `DeepSeek-R1-Distill-Qwen-14B` (AIME 2024 69.7), `Phi-4 14B`, `Qwen3-Embedding-8B` (MTEB Multilingual 70.58), `Wan 2.1 / LTX-Video` local video checkpoints.
- **14–24 GB (24 GB Creator Mac Sweet Spot)**: `Gemma 4 26B A4B` (25.2B total / 3.8B active MoE; MMLU-Pro 82.6, GPQA 82.3, AIME 2026 88.3), `Qwen3.6-27B` (Q4; SWE-bench Verified 77.2, GPQA 87.8, MMLU-Pro 86.2, AIME 2026 94.1), `Muse Glimmer 1.5 30B MLX 4-bit` (Meta Superintelligence Labs, Apache 2.0; ~57 tok/s prose on M5 Pro).
- **24–48 GB**: `Gemma 4 31B` (MMLU-Pro 85.2, GPQA 84.3, AIME 2026 89.2, LMArena Elo 1452), `Muse Glimmer 1.5 30B MLX 8-bit` (OpenEvals Local LLM Leaderboard Q8_0 75.0), `Qwen3.6-35B-A3B` (SWE-bench V 73.4, GPQA 86.0).
- **48–64 GB & 64 GB+**: `DeepSeek-R1-Distill-Llama-70B` (AIME 2024 70.0, GPQA 65.2), `DeepSeek-V4.1-Flash` (`UD-Q2_K_XL` 82.0 / `UD-IQ2_XXS` 79.4 / `UD-IQ1_S` 76.8 on HF OpenEvals Local LLM Leaderboard v0.1 Preview).

Note: Parameter counts, active MoE parameters, download file sizes, and estimated runtime RAM are tracked as separate fields and never conflated.
