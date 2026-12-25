# Magnitude Integration Audit

**Repository:** `github.com/magnitudedev/magnitude` | **Docs:** `magnitude.dev` | **Models:** `magnitude.dev/models`
**License:** Apache 2.0 (permissive; compatible with open-source integration without copyleft contamination).
**Adoption Stats:** 25k+ GitHub stars, 2.1k+ forks.

## 1. Architecture & Capabilities Verified
- **3-Tier Execution**: GPU VRAM (shared layers + hot experts) -> System RAM (warm tier) -> NVMe SSD (cold experts via read-only direct uncached reads, avoiding SSD write wear).
- **Predictive Expert Prefetching**: Prefetches next-layer MoE experts while current layer executes.
- **Hardware-Specific Kernel Compilation**: Compiles chip-tuned kernels upon model download.
- **Speculative Decoding**: Auto-pairs DFlash2 drafters (e.g., `Qwen4-35B-A3B-DFlash2-BF16.gguf`, 395M 5-layer causal GQA, verification width 8; vendor-reported 4.66 greedy / 4.35 T=1.0 pooled acceptance length across 6 benchmarks including 4.93 HumanEval, 5.80 GSM8K, 3.91 SPEED-Bench coding) or embedded MTP head (`blk.40`).
- **Local Serving API**: `magnitude serve` listens on `127.0.0.1:10100` exposing OpenAI-compatible `/inference/v1` and Anthropic-compatible `/inference/anthropic`.
- **CLI Surface**: `magnitude models pull`, `load`, `stop`, `show`, `status`, `hardware`, `folders enable`.

## 2. Live Local Detection on Apple M5 Pro
- **OS & Hardware Compatibility**: Supported (macOS 26.3, Apple Silicon arm64, 24 GB unified RAM).
- **Installation Status**: Not currently installed on PATH or `/Applications/Magnitude.app` (verified live by `MagnitudeAdapter().detect_installation()`).
- **Integration Pattern**: Optional external adapter (`MagnitudeAdapter` in `scripts/advanced_inference.py`) — zero source code copied or bundled; gracefully reports `installed: false` and remains strictly opt-in.

## 3. Explicit Caveats & Non-Assumptions
- Not all GGUF models work with Magnitude; dense models that already fit in unified RAM gain little or no benefit from SSD streaming and can incur tiering overhead.
- Magnitude is **not** set as the default backend; it is recommended only when a Sparse MoE model exceeds comfortable unified RAM (~16–18 GB on a 24 GB Mac).
