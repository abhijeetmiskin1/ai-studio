# Model Compression Research

## 1. NVIDIA Model Optimizer (`github.com/NVIDIA/Model-Optimizer`, Apache 2.0)
- **Maturity**: 5.9k+ stars, pre-1.0 (`0.48`–`0.50` late 2026).
- **Key Formats**: NVFP4 (E2M1 4-bit weights + FP8 E4M3 block-16 scales, 4.5 effective bits; vendor-reported MSE scale sweep narrows BF16 accuracy drop from 2.31 to 0.77 pts), MXFP4, FP8, AWQ, QAT/QAD, Minitron structured pruning, EAGLE-3 draft heads.
- **AI Studio Integration**: Cataloged and **hardware-gated** to CUDA GPUs; never installed or invoked on Apple Silicon.

## 2. vLLM LLM Compressor (`github.com/vllm-project/llm-compressor`, Apache 2.0)
- **Maturity**: 3.9k+ stars (Red Hat AI / vLLM Project).
- **Key Methods**: Triton GPTQ (~15x faster than legacy GPTQ), AWQ, FP8, NVFP4, MXFP4xFP8 mixed precision (~72–74% MoE size reduction), REAP MoE expert pruning (25%/50% expert removal).
- **AI Studio Integration**: Hardware-gated to NVIDIA CUDA / vLLM environments.

## 3. Intel Neural Compressor (`github.com/intel/neural-compressor`, Apache 2.0)
- **Key Methods**: RTN, GPTQ, AWQ, TEQ, HQQ, AutoRound, SmoothQuant, INT8/FP8, experimental MXFP4/NVFP4.
- **AI Studio Integration**: Hardware-gated to Intel Xeon/XPU/ONNX/CUDA targets.

## 4. Practical Apple Silicon Compression Strategy
On macOS Apple Silicon, AI Studio prioritizes:
1. Downloading verified pre-quantized GGUF K/IQ-quants (`Q4_K_M`, `Q5_K_M`, `Q6_K`, `IQ4_XS`) or MLX 4-bit/6-bit weights.
2. Local `mlx-lm` affine quantization for Hugging Face safetensors models that fit in unified RAM during conversion.
3. Quantized KV caches (`Q8_0`) to stretch context length without degrading weight precision.
