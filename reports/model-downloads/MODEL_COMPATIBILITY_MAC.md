# macOS Compatibility — Six Requested Assets

| Model | Runtime present | Weights | Verdict |
|---|---|---|---|
| Inkling-2-Mini AD-IQ3_S | LM Studio llama.cpp 2.84.0 (b12877) and 2.83.0 (b12720), both ≥ b12600, `inkling2_loop` symbols present | Incomplete | runtime_compatible; inference NOT_RUN |
| Ternary-Bonsai PTQ1_0 | No PrismML Metal runtime installed; stock llama.cpp has no PTQ1_0 type | Incomplete | runtime_pending |
| Wan2.1 T2V 1.3B MLX LowMem | No Shuttrr loader/engine in AI Studio or tools | Absent | runtime_pending (dual blocker) |
| LTX-Video 0.9.5 | diffusers 0.37.1, torch 2.15.0 MPS, transformers 4.57.6 | Absent | runtime_pending; 24 GB memory unproven (node budget 18,176 MB) |
| Hunyuan3D-2mini Turbo | No hunyuan3d/trimesh/rasterizer; CUDA-only custom ops | Absent | runtime_pending; no MPS path |
| TRELLIS-image-large | No native runtime; official needs NVIDIA 16 GB+ | Absent | macOS_unsupported; remote GPU path exists but no nodes connected |

Notes:
- Inkling runtime support is confirmed by shipped `libllama.dylib` symbols, not a load test.
- Ternary Q2_0 is present and stock-loadable, but PTQ1_0 is a different format and must not be substituted.
- LTX 0.9.5 is a single-file checkpoint layout; use `LTXPipeline.from_single_file`.
- No CUDA/NVIDIA packages were installed.