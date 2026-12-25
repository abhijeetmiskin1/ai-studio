# Third-Party Security & License Audit

All evaluated repositories were audited for license compatibility, supply-chain safety, and isolation requirements before any integration:

| Repository | License | Copyleft Risk | Bundled in AI Studio? | Auto-Install? | Security Posture |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `magnitudedev/magnitude` | Apache 2.0 | None | No (clean external adapter) | **No** | Loopback-only (`127.0.0.1:10100`), optional user install |
| `ml-explore/mlx` | MIT | None | No (isolated Python env) | **No** | First-party Apple research org |
| `ggml-org/llama.cpp` | MIT | None | No | **No** | Industry-standard C++/Metal inference |
| `asher/gmlx` | Apache 2.0 / MIT | None | No | **No** | Verify Homebrew formula & binary checksums before user install |
| `asher/mlx-kquant` | MIT | None | No | **No** | Native Metal kernels; pin version in isolated venv |
| `NVIDIA/Model-Optimizer` | Apache 2.0 | None | No (metadata-only on Mac) | **No** | Hardware-gated to CUDA |
| `vllm-project/llm-compressor` | Apache 2.0 | None | No (metadata-only on Mac) | **No** | Hardware-gated to CUDA |
| `intel/neural-compressor` | Apache 2.0 | None | No (metadata-only on Mac) | **No** | Hardware-gated to Intel/ONNX/CUDA |

## Security Controls Enforced in Code
1. **No Auto-Installation**: Trending Repo Radar (`TRENDING_REPOS`) enforces `auto_install: false` on every entry.
2. **No Shell Injection**: All subprocess calls use argument arrays (`list[str]`), never `shell=True`.
3. **Loopback Only**: All local inference probes bind strictly to `127.0.0.1`.
4. **Non-Destructive Profiles**: Optimization Lab saves JSON profiles without touching original model weights.
