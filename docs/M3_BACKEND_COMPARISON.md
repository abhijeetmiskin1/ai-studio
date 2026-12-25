# AI Studio — M3 Backend Comparison (Apple Silicon 24 GB M5 Pro)

| Backend | License | Format | Prompt Caching | KV Cache Quant | MoE SSD Streaming | Host Status | Recommended Use Case |
|---|---|---|---|---|---|---|---|
| **LM Studio** | Proprietary (free local) | GGUF / MLX | Yes | Supported (llama.cpp engine) | No | Installed (GUI app; port 1234 loopback blocked in offline CLI sandbox) | Default local GGUF/MLX runtime integrated with Studio API scheduler (`127.0.0.1:17802`). |
| **MLX / mlx-lm** | MIT | MLX 4-bit/8-bit | Yes | Supported | No | Not Installed (`pip3 install mlx-lm`) | Fastest native Apple Silicon Metal unified-memory decode for 4–24 GB models (e.g., Gemma 4, Qwen 3.5, Muse Glimmer 1.5 MLX). |
| **llama.cpp** | MIT | GGUF (Q2–Q8, IQ, UD) | Yes | Q8_0 / Q4_0 KV | No | Not Installed (`brew install llama.cpp`) | Broadest cross-platform GGUF quantization and speculative decoding support. |
| **Magnitude** | Apache 2.0 / Source-available (check repo) | GGUF | Yes (shared prefix) | Managed | **Yes (VRAM/RAM/SSD tiered)** | Not Installed (Optional adapter) | Sparse MoE models exceeding 24 GB unified RAM (e.g., 35B–80B MoE) via expert streaming & prefetching. |
| **Ollama** | MIT | GGUF | Yes | Supported | No | Not Installed (`brew install ollama`) | Simple CLI/daemon model pull & OpenAI-compatible serving. |
| **gmlx** | Apache 2.0 | MLX | Yes | Supported | No | Not Installed (Optional) | Experimental MLX graph/kernel optimizations on Apple Silicon. |

*All host installation statuses were verified directly via `scripts/model_discovery.py` and `scripts/advanced_inference.py`. No unverified throughput numbers are claimed.*
