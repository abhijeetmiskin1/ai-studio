# M3 Model Catalogue Validation

**Audit Date:** 2026-12-25
**Scope:** Live Hugging Face verification of `scripts/model_discovery.py` (38 models across 11 size buckets).

## 1. Live Defects Caught & Fixed
1. **Muse Glimmer 1.5 NVFP4 Repo Mismatch (FIXED)**: `muse-glimmer-1.5-30b-nvfp4` previously pointed to `meta-models/Muse-Glimmer-1.5-30B`. Live Hugging Face verification confirmed the exact NVFP4 repository is `meta-models/Muse-Glimmer-1.5-30B-NVFP4` (Apache 2.0, Meta Superintelligence Labs, Dec 2026, paired with DFlash-2 drafters; Meta also ships `meta-models/Muse-Glimmer-1.5-30B-INT4` for Apple M5+ Neural Accelerators and AtomicChat provides GGUF builds). Updated in `scripts/model_discovery.py`.
2. **Qwen3.5-35B-A3B Naming Mismatch (FIXED)**: `qwen3.6-35b-a3b-q4` pointed to `unsloth/Qwen3.5-35B-A3B-GGUF`. Normalized ID to `qwen3.5-35b-a3b-q4` so model ID and repository match cleanly.
3. **Missing Top-Level `benchmark_source` (FIXED)**: All 38 models previously returned `benchmark_source: None` at top level. Enriched `get_catalog_payload()` so 100% of models populate `benchmark_source` and `last_verified: "2026-12-25"`.

## 2. Verified Live Model Families
- **Gemma 4**: `google/gemma-4-E2B-it`, `E4B-it`, `12B-it`, `26B-A4B-it`, `31B-it` (Apache 2.0, Google DeepMind).
- **Qwen 3 / 3.5**: `Qwen/Qwen3-4B-Instruct-2507`, `Qwen/Qwen3.5-9B`, `Qwen/Qwen3.5-35B-A3B` (Apache 2.0).
- **DeepSeek R1**: `deepseek-ai/DeepSeek-R1`, `DeepSeek-R1-0528-Qwen3-8B`, distilled 7B/14B/70B variants (MIT).
- **Regression Coverage**: Locked in `tests/test_m3_acceptance.py` (**PASS**).
