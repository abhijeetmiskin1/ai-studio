# Advanced Inference Research — AI Studio

**Hardware Verified:** Apple M5 Pro, 18 CPU cores, 24.0 GB unified memory (`25,769,803,776` bytes), macOS 26.3 (`Build 25D2125`).
**Branch:** `feat/advanced-inference-optimization` (branched from `bfbb0ea`; `main` preserved untouched at `00cf1f2`).

## 1. Executive Synthesis
Local inference in 2026 has bifurcated into two complementary execution tiers on unified-memory Apple Silicon machines:
1. **In-Memory Native Metal / GGUF Execution** (`MLX`, `LM Studio`, `llama.cpp`, `gmlx`): Optimal when active weights + KV cache fit comfortably inside unified memory (~16–18 GB usable on a 24 GB Mac).
2. **Tiered VRAM / RAM / NVMe Expert Streaming** (`Magnitude`, `gmlx` MoE streaming): Essential for large Sparse Mixture-of-Experts (MoE) models (35B–80B+ total parameters with 3B–6B active parameters) whose full weights exceed unified RAM.

## 2. Core Inference Optimizations Evaluated
- **Flash Attention & Fused Attention**: Reduces KV attention memory from $O(N^2)$ to $O(N)$ and lowers unified memory bandwidth pressure on long contexts (32K–128K).
- **Quantized KV Cache (`Q8_0`, `Q4_0`, affine MLX)**: Cuts KV cache footprint by 2x–4x with minimal quality degradation on Q8_0, enabling longer contexts on 24 GB Macs.
- **Prompt / Prefix Caching**: Reuses KV blocks across multi-turn chats and concurrent agent loops (`llama.cpp` slot persistence, `MLX` rotating/prompt cache, `Magnitude` shared prefix cache).
- **Speculative Decoding (DFlash 2, MTP, EAGLE-3)**: Pairs a small drafter (e.g., 395M 5-layer causal GQA DFlash2 drafter) or embedded Multi-Token Prediction (MTP) head with target verification to reduce memory-bandwidth-bound decode stalls.
- **Tiered MoE Expert Streaming**: Keeps shared layers and hot experts in GPU/unified memory while streaming cold experts on demand from NVMe SSD via direct uncached reads (zero flash write wear).

## 3. Architectural Decision for AI Studio
AI Studio adopts a **clean adapter architecture** (`scripts/advanced_inference.py`, exposed via `/api/advanced/*` and native SwiftUI `OptimizationLabView.swift`) that:
- Never forks or bundles third-party inference engines.
- Never forces Magnitude or any experimental backend as the default.
- Honors explicit manual backend overrides without silent switching.
- Separates verified live measurements from vendor-reported claims.
