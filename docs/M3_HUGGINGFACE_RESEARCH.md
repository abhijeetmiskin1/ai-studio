# AI Studio — M3 Hugging Face Authoritative Research (December 2026)

- **Date Verified**: 2026-12-25
- **Sources Consulted**:
  - OpenEvals Local LLM Leaderboard (`huggingface.co/spaces/OpenEvals/local-llm-leaderboard`, updated 2026-12-24 16:16 UTC, 53 runs ranked)
  - Meta Superintelligence Labs Muse Glimmer 1.5 (`huggingface.co/meta-models/Muse-Glimmer-1.5-30B-NVFP4`, `huggingface.co/collections/meta-models/muse-glimmer-15`)
  - Qwen 3.5 Collection (`huggingface.co/collections/Qwen/qwen35`, `huggingface.co/Qwen/Qwen3.5-4B`, `huggingface.co/unsloth/Qwen3.5-9B-GGUF`)
  - Google DeepMind Gemma 4 (`huggingface.co/collections/google/gemma-4`, `huggingface.co/google/gemma-4-E4B-it`, `huggingface.co/google/gemma-4-12B-it`)
  - Microsoft / Unsloth Phi-4 Mini Instruct (`huggingface.co/unsloth/Phi-4-mini-instruct-GGUF`)
  - DeepSeek R1-0528 (`huggingface.co/deepseek-ai/DeepSeek-R1-0528`, `huggingface.co/unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF`)

## Key Research Findings

1. **OpenEvals Local LLM Leaderboard (v0.1 Preview, Dec 2026)**:
   - Evaluates local agentic coding via 50% DeepSWE (113 tasks) + 50% Terminal-Bench 2.1 (88 tasks) on the Pi harness (1 attempt/task).
   - **Pareto Frontier**: **Inkling 2 Mini** (smallest sizes), **Muse Glimmer 1.5 30B** (20–35 GB; `NVFP4` scores 70–72.3 in ~20–21 GB, `Q8_0` scores 75.0 in ~31.5 GB), and **DeepSeek-V4.1-Flash** (UD-Q2_K_XL scores 82.0 in ~58 GB).
   - **Apple Silicon MoE Note**: `Qwen4-35B-A3B` (`oQ4h-mtp` on oMLX Mac Studio M3 Ultra) scores 56/113 on DeepSWE.
2. **2–5 GB Priority Tier (Best for 8–16 GB Laptops & Fast Everyday Use on 24 GB Macs)**:
   - **Qwen 3.5 4B (Q4_K_M, 2.8 GB file / ~4.3 GB runtime RAM)**: 79.1 MMLU-Pro, Apache 2.0, multimodal (text+image+code). Best intelligence per GB in 2–5 GB.
   - **Gemma 4 E4B (4-bit, 3.2 GB file / ~4.8 GB runtime RAM)**: 69.4 MMLU-Pro, 128K context, text+image+audio, Apache 2.0. Best multimodal in 2–5 GB.
   - **Phi-4 Mini Instruct (Q4_K_M, 2.5 GB file / ~3.9 GB runtime RAM)**: 3.8B, 128K context, MIT, strong function calling.
   - **Qwen 2.5 Coder 7B (Q4_K_M, 4.7 GB file / ~6.7 GB runtime RAM)**: 88.4 HumanEval, Apache 2.0. Best coding model under 5 GB.
   - **DeepSeek R1 Distill Qwen 7B (Q4_K_M, 4.7 GB file / ~6.7 GB runtime RAM)**: 55.5 AIME 2024, MIT. Best compact reasoning under 5 GB.
3. **5–7 GB Priority Tier (Sweet Spot for 16 GB Macs & Multitasking on 24 GB Macs)**:
   - **Qwen 3.5 9B (UD-Q4_K_XL, 6.0 GB file / ~8.3 GB runtime RAM)**: 82.5 MMLU-Pro (official card, surpassing GPT-OSS-120B 80.8), 256K context, Apache 2.0. Best intelligence per GB in 5–7 GB.
   - **DeepSeek R1-0528 Qwen3 8B (Q4_K_M, 5.2 GB file / ~7.3 GB runtime RAM)**: 86.0 AIME 2024, 84.0 MMLU-Pro, MIT. Best reasoning in 5–7 GB.
   - **Qwen 2.5 Coder 7B (Q6_K, 6.3 GB file / ~8.7 GB runtime RAM)**: Near-lossless 6-bit coder, Apache 2.0.
4. **24 GB Apple M5 Pro Sweet Spot (7–20 GB)**:
   - **Gemma 4 12B Unified (4-bit, 7.4 GB file / ~10.1 GB runtime RAM)**: 77.2 MMLU-Pro, 78.8 GPQA, 72.0 LiveCodeBench, Apache 2.0. Best overall daily driver for 24 GB Mac.
   - **Gemma 4 26B A4B MoE (4-bit, 15.5 GB file / ~20.2 GB runtime RAM)**: 3.8B active params (~45–75 tok/s), Apache 2.0.
   - **Qwen 3.6 27B (Q4_K_M, 15.0 GB file / ~19.6 GB runtime RAM)**: 86.2 MMLU-Pro, 77.2 SWE-bench Verified, Apache 2.0.
   - **Muse Glimmer 1.5 30B (MLX 4-bit / INT4, 18.0 GB file / ~23.3 GB runtime RAM)**: Apache 2.0, INT4w/INT8a accelerated on Apple M5+ Neural Accelerators; keep context <= 16K on 24 GB Macs.
