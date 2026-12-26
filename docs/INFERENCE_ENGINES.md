# Inference Engines

AI Studio detects and coordinates **7 local inference runtimes** without locking you into a single backend:

| Engine | Best For | Formats | Default Endpoint / Detection |
| --- | --- | --- | --- |
| **LM Studio** | Managed GGUF/MLX LLMs & VLMs | GGUF, MLX | `127.0.0.1:1234` / `lms` CLI |
| **Ollama** | Simple local LLM pull & serve | GGUF | `127.0.0.1:11434` / `ollama` CLI |
| **MLX (`mlx-lm` / `mlx-vlm`)** | Highest Apple Silicon throughput | MLX safetensors | Python `mlx_lm` / `mlx_vlm` |
| **llama.cpp** | Cross-platform GGUF & custom quants | GGUF | `llama-server` / `llama-cli` |
| **AI Studio Native Optimization Engine (Model Optimization)** | Tiered VRAM / RAM / NVMe offloading | GGUF / MoE | `127.0.0.1:<configured>` |
| **MFlux** | Native Apple Silicon diffusion | MLX diffusion | Local Python MFlux worker |
| **ComfyUI** | Node-based image & video pipelines | Safetensors / GGUF | `127.0.0.1:8188` |

You can view live runtime status inside **Model Intelligence -> Detected Hardware & Local Runtimes**, **Runtimes**, and **Processes & Services**.
