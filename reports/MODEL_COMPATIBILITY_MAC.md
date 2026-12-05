# Model Compatibility — macOS / Apple Silicon

Machine: M5 Pro, 24 GB unified, macOS 26.3, arm64. Free disk at preflight: 1.4 TiB.

| Asset | Runtime available today | macOS status | Notes |
|---|---|---|---|
| Inkling-2-Mini AD-IQ3_S | LM Studio llama.cpp 2.83.0 | runtime_pending | Needs llama.cpp b12600+ with merged Inkling 2 loop layout. Do not replace bundled runtime. |
| Ternary-Bonsai PTQ1_0 | None verified | runtime_pending | PrismML-specific PTQ1_0; stock llama.cpp/LM Studio not assumed. Metal-capable PrismML runtime unverified. |
| Wan2.1 T2V 1.3B MLX LowMem | MLX 0.32.5 present | runtime_pending | Shuttrr-specific package; no Shuttrr integration in AI Studio. Preserve structure. |
| LTX-Video 0.9.5 | diffusers 0.37.1 + torch 2.15 MPS | runtime_pending | Full pipeline ~25.6 GB; 24 GB unified memory insufficient for comfortable generation. No generation test. |
| Hunyuan3D-2mini Turbo | torch 2.15 MPS available | runtime_pending | Safetensors only; official deps target CUDA. No MPS inference demonstrated. Shape only, no texture. |
| TRELLIS-image-large | None (CUDA-only official) | macOS_unsupported | Requires NVIDIA 16 GB+; stage for remote GPU. Do not install CUDA. |

Smoke tests: all `NOT_RUN` until runtime compatibility is proven. No model is reported as inference-tested by download alone.