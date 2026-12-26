# Apple Silicon Optimization Guide

**Verified Machine:** Apple M5 Pro · 18 CPU cores · 24.0 GB unified memory · macOS 26.3 (`Build 25D2125`).

## 1. Evaluated Apple Silicon Repositories
1. **MLX (`github.com/ml-explore/mlx`, MIT)**: Native Metal unified-memory array framework; affine 2/3/4/6/8-bit quantization, rotating/quantized KV cache, zero-copy unified memory sharing between CPU and GPU.
2. **gmlx (`github.com/asher/gmlx`, Apache 2.0 / MIT parts)**: Requires Apple Silicon + macOS 26.2+ (compatible with our macOS 26.3). Loads 56 GGUF architectures via zero-copy `mmap` without conversion (K-quants, IQ-quants, MXFP4, NVFP4, ternary), fused attention, quantized KV caches, prompt caching, DFlash 2 speculative decoding (vendor-reported up to 3x decode speedup on Qwen3.8-27B Q6_K), disk-based MoE expert streaming, and LoRA/RLVR (GRPO/Dr. GRPO/DAPO) on quantized GGUFs. Install via `brew install asher/gmlx/gmlx`.
3. **mlx-kquant (`github.com/asher/mlx-kquant`, MIT)**: Dedicated native Metal K-quant kernel package for MLX.
4. **llama.cpp (`github.com/ggml-org/llama.cpp`, MIT)**: Mature Metal backend with Flash Attention, independent K/V cache quantization (`q8_0`/`q4_0`), prompt caching, slot persistence, continuous batching, and draft/MTP/EAGLE/n-gram speculative decoding.

## 2. 24 GB Unified Memory Operating Envelope
- **Comfortable Resident Ceiling**: ~16–18 GB (leaving 6–8 GB for macOS, WindowServer, and KV cache headroom).
- **Optimal Dense Range**: 4B–14B models at Q4_K_M / Q6_K or MLX 4-bit/6-bit.
- **Optimal Sparse MoE Range**: 30B–35B total / 3B active models (e.g., Qwen4-35B-A3B) via tiered VRAM/RAM/NVMe streaming (`AI Studio Native Optimization Engine` or `gmlx`).
