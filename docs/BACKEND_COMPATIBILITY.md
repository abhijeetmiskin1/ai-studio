# Backend Compatibility Matrix

Generated from `scripts/advanced_inference.py:get_backend_capability_matrix()` on **Apple M5 Pro (24 GB, macOS 26.3)**.

| Backend | License | Installed (Live) | Running (Live) | Quantization Formats | KV Cache Quant | Prompt Cache | Speculative | MoE Disk Streaming | Vision |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| LM Studio (`127.0.0.1:1234`) | Proprietary GUI / llama.cpp+MLX | Yes | Yes (verified via `lsof`) | GGUF K/IQ, MLX 4/6/8-bit | Q8_0 / Q4_0 | Yes | Draft model | No | Yes |
| MLX (`ml-explore/mlx`) | MIT | Optional Python | On-demand | Affine 2/3/4/6/8-bit | Rotating / Quantized | Yes | Draft model | Partial | Yes (`mlx-vlm`) |
| llama.cpp (`ggml-org/llama.cpp`) | MIT | Not on PATH | No | GGUF Q2–Q8, K/IQ | Independent K/V Q8_0/Q4_0 | Yes (slots) | Draft / MTP / EAGLE / n-gram | mmap only | Yes (`llava`/`mtmd`) |
| gmlx (`asher/gmlx`) | Apache 2.0 / MIT | Not on PATH | No | Zero-copy GGUF K/IQ, MXFP4, NVFP4, Ternary | Quantized KV | Yes | DFlash 2 | Yes | Limited |
| AI Studio Native Optimization Engine (`studio_native_enginedev/studio_native_engine`) | Apache 2.0 | Not on PATH | No | GGUF (tiered) | Flexing KV | Shared prefix | DFlash 2 / MTP | Yes (VRAM/RAM/NVMe) | Model-dependent |
| Ollama | MIT | Not on PATH | No | GGUF | Q8_0 / Q4_0 | Yes | No | No | Yes |
