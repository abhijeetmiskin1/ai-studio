# AI Studio Part 5 — Limitations & Long-Term Roadmap

## 1. Current Limitations (Honest Disclosure)

1. **`ProcessesPopover` Scroll Placement:** The new **Self-Diagnostics (Privacy-Redacted)** controls sit at the bottom of `ProcessesPopover` below `Memory` and `Job engine`. Moving them to the top of the popover will make one-click health checks and `0o600` JSON exports immediately visible without scrolling.
2. **Live `studio_api` Restart Required for New Endpoints:** If an older `studio_api.py` daemon process was already running before Part 5 edits, restarting the local Studio backend is required for the live `:17802` server to serve the new `GET /api/diagnostics` route and inventory-aware `GET /api/route` response.
3. **Dense Embeddings Dependency:** `scripts/rag.py` degrades cleanly to offline FTS5 BM25 when LM Studio (`:1234`) is stopped, but dense vector RRF fusion requires LM Studio (or a future local MLX embedding sidecar) to be running.
4. **Release Candidate Packaging:** Part 5 changes are packaged in `native/AIStudio/build/AI Studio 1.7.0-part5-rc.app` (ad-hoc signed). Frozen `AI Studio 1.7.0.app` was intentionally preserved untouched; promote the RC only after your own final acceptance check.

## 2. Recommended Next-Phase Roadmap

1. **Above-the-Fold Diagnostics & Routing Inspector UI (P1):** Promote Self-Diagnostics to the top of `ProcessesPopover` and surface the router's `explanation` and `resident_hit` badge in the Chat workspace model picker.
2. **MLX-Native Embedding Sidecar (P2):** Add an optional local `mlx-embeddings` provider in `scripts/rag.py` so dense hybrid RRF works even when LM Studio is stopped.
3. **OpenTelemetry GenAI Local OTLP Exporter (P2):** Emit metadata-only OTel GenAI spans (`gen_ai.operation.name`, `gen_ai.provider.name`, latency, token counts) to an optional loopback collector without ever logging prompt/completion content.
4. **Automated RAG Eval Gate in CI (P2):** Add a curated golden corpus under `tests/fixtures/` and run `rag.py eval` as a release-gating regression check (`Recall@5 >= 0.90`, `MRR >= 0.80`).
