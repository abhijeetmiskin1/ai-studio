# M3 Backend Performance Results

**Hardware Verified:** Apple M5 Pro, 18 CPU cores, 24.0 GB unified memory (`25,769,803,776` bytes), macOS 26.3 (`Build 25D2125`).

## 1. Installed Engine Inventory (Live Check)
| Engine | Installed on Host? | Live Benchmark Status | Notes |
| :--- | :--- | :--- | :--- |
| LM Studio (`127.0.0.1:1234`) | Yes (listening via `lsof`) | **BLOCKED** (Sandbox TCP block) | Non-networked CLI sandbox blocks loopback TCP sockets; runnable live from `AI Studio.app -> Optimization Lab` |
| MLX (`mlx_lm.generate`) | No (`NOT_INSTALLED` on PATH) | **NOT TESTED** | Optional Apple Silicon Python runtime |
| `llama.cpp` (`llama-cli` / `llama-server`) | No (`NOT_INSTALLED`) | **NOT TESTED** | Optional Metal GGUF engine |
| `gmlx` | No (`NOT_INSTALLED`) | **NOT TESTED** | Optional macOS 26.2+ zero-copy GGUF + DFlash 2 engine |
| `Magnitude` | No (`NOT_INSTALLED`) | **NOT TESTED** | Optional Apache 2.0 tiered MoE engine |
| `Ollama` | No (`NOT_INSTALLED`) | **NOT TESTED** | Optional GGUF runner |

## 2. Empirical Integrity Policy
No performance figures were fabricated or copied from vendor marketing into local measured columns. Vendor-reported benchmarks (e.g., Magnitude DFlash2 acceptance lengths, gmlx Qwen3.8-27B 3x decode claim) remain strictly labeled as vendor-reported in `docs/ADVANCED_INFERENCE_RESEARCH.md`.
