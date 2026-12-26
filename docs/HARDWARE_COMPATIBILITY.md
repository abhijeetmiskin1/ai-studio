# Hardware Compatibility

AI Studio automatically profiles your Mac at runtime (`GET /api/hardware/profile`) to detect:
- Chip & architecture (`arm64` Apple Silicon vs. Intel)
- Physical/logical CPU cores & macOS version
- Total & available unified memory (GB)
- Free disk space (GB)
- Hardware tier label (e.g., `8 GB Entry Mac`, `16 GB Standard Mac`, `24 GB Creator Mac`, `32–48 GB Pro Mac`, `64 GB+ Studio Mac`)

## 6-State Compatibility Classification
Every model variant in the catalog and Live HF Discovery is classified honestly against your detected machine:
1. **Optimal**: Comfortably fits in unified memory with generous KV-cache and OS headroom, and the required runtime is installed.
2. **Compatible**: Fits safely in memory for standard context lengths; required runtime is installed.
3. **Tight**: Close to available memory; reduce context window or close background apps to avoid swap thrashing.
4. **Heavy / Offload**: Exceeds comfortable unified memory; requires aggressive quantization or tiered VRAM/RAM/NVMe offloading (Model Optimization).
5. **Unsupported**: Architecturally incompatible (for example, an MLX-only checkpoint on a non-Apple-Silicon CPU).
6. **Missing Runtime**: Hardware can run the model, but the required inference engine (e.g., MLX, Ollama, LM Studio, ComfyUI) is not currently detected.

Estimated runtime memory (`download_size * overhead + KV cache`) is always clearly labeled as **estimated**, never measured.
