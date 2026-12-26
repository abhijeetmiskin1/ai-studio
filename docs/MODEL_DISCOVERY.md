# Model Discovery & Intelligence Benchmarks

AI Studio's discovery engine (`scripts/model_discovery.py`) combines a curated, research-grounded baseline catalog with live Hugging Face Hub search and variant inspection.

## Honest Benchmark Provenance
AI Studio **never fabricates benchmark scores**. Every score is tagged with its exact source, date, and provenance category:
- **Official benchmark**: Published in the model's official release report or model card.
- **Independent evaluation**: Third-party reproducible leaderboard (e.g., Hugging Face OpenEvals Local LLM Leaderboard).
- **Community evaluation**: Reproducible community benchmark run (e.g., Apple Silicon MLX tok/s measurements).
- **Vendor-reported**: Reported by the model publisher without independent replication.
- **AI Studio local benchmark**: Measured directly on your Mac.
- **Not evaluated**: Explicitly shown when a model has not been evaluated on a given metric.

## Pareto Frontier Analysis
In **Model Intelligence -> Intelligence vs Size**, AI Studio computes the Pareto frontier across the currently filtered models: a model lies on the Pareto frontier if no other model achieves a higher benchmark score at an equal or smaller resource cost (download size, estimated RAM, or parameter count).

## Live Hugging Face Hub Discovery
- `GET /api/discovery/search?q=<query>&limit=12`: Searches `huggingface.co` live and caches results locally for offline fallback.
- `GET /api/discovery/variants?repo_id=<org/repo>`: Inspects actual `.gguf` and MLX `.safetensors` files and exact byte sizes before you download.
