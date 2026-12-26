# Optimization Technology Matrix

This matrix distinguishes **Download** vs. **Convert** vs. **Quantize** vs. **Fine-tune** vs. **Distill** vs. **Prune** and gates every capability by verified local hardware (`Apple M5 Pro, 24 GB Unified RAM, macOS 26.3`).

| Capability | Operation Type | Framework | License | Supported on Apple M5 Pro (24 GB)? | Hardware Requirement |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Pre-Quantized GGUF / MLX Download | Download | Hugging Face Hub / LM Studio / MLX | Apache 2.0 / MIT | **Yes** | Any macOS / Linux / Windows |
| GGUF Zero-Copy & K/IQ Quant Execution | Execute / Convert | `llama.cpp` / `gmlx` / `mlx-kquant` | MIT / Apache 2.0 | **Yes** | Apple Silicon (macOS 26.2+ for `gmlx`) |
| MLX Affine 2/3/4/6/8-bit Quantization | Quantize / Convert | `ml-explore/mlx` (`mlx-lm`) | MIT | **Yes** | Apple Silicon Unified Memory |
| On-Device LoRA / DoRA / RLVR Fine-Tuning | Fine-tune | `mlx-lm` / `gmlx` | MIT / Apache 2.0 | **Yes** (up to ~14B Q4) | Apple Silicon 16–24 GB+ |
| NVIDIA Model Optimizer (NVFP4, AWQ, QAT, QAD, Minitron, EAGLE-3) | Quantize / Prune / Distill | `NVIDIA/Model-Optimizer` | Apache 2.0 | **No (Gated)** | NVIDIA CUDA GPU (Blackwell SM100+ for native NVFP4) |
| vLLM LLM Compressor (Triton GPTQ, MXFP4xFP8, REAP MoE Pruning) | Quantize / Prune | `vllm-project/llm-compressor` | Apache 2.0 | **No (Gated)** | NVIDIA CUDA GPU + vLLM serving |
| Intel Neural Compressor (AutoRound, SmoothQuant, HQQ, INT8/FP8) | Quantize | `intel/neural-compressor` | Apache 2.0 | **No (Gated)** | Intel Xeon / XPU / ONNX / CUDA |

## Non-Destructive Profile Policy
All Optimization Lab profiles are saved as standalone JSON metadata without modifying or overwriting original model weights.
