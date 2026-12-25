# AI Studio Part 5 — Authoritative Research Findings (2026)

**Audit Date:** 2026-12-15  
**Target Platform:** Apple Silicon macOS (`Mac17,9`, Apple M5 Pro, 18 cores, 24.0 GB unified memory, macOS 26.3)

## 1. Local LLM Inference on Apple Silicon (MLX vs. llama.cpp)

- **Key Findings:**
  - Unified memory bandwidth is the primary bottleneck for local LLM decode on Apple Silicon. Keeping resident models warm in memory avoids multi-second cold-load penalties and swap thrashing.
  - On Apple Silicon (especially 14B+ parameter models), **MLX** is typically **5–10% more memory-efficient** and **10–20% faster** than `llama.cpp`, while **GGUF / `llama.cpp`** retains the broadest cross-architecture model and quantization compatibility.
- **Architectural Implication for AI Studio:**
  - Maintain dual runtime support (`llama.cpp` / MLX via LM Studio + tiered VRAM/RAM/NVMe Model Optimization) while making the capability router **resident-aware** in `eco`/`balanced` modes so everyday prompts reuse an already-loaded model instead of triggering unnecessary model swaps.
- **Sources:**
  - MacFax, *Apple Silicon for Local LLM Inference: The Complete 2026 Guide* (June 5, 2026): https://macfax.com/blog/apple-silicon-for-local-llm-inference-the-complete-2026-guide
  - Local-LLM.net, *llama.cpp vs MLX on Apple Silicon* (June 29, 2026): https://www.local-llm.net/compare/llama-cpp-vs-mlx/

## 2. Zero-Cloud Hybrid RAG (SQLite FTS5 BM25 + Dense Vector RRF)

- **Key Findings:**
  - Combining lexical **SQLite FTS5 `bm25()`** ranking with dense semantic cosine similarity via **Reciprocal Rank Fusion (RRF, $k = 60$)** consistently outperforms single-modality retrieval and flat boolean keyword bonuses, with zero external vector database daemons required.
  - Local-first RAG pipelines must degrade gracefully to pure FTS5 BM25 when the local embedding server is offline rather than failing outright, and must include a quantitative retrieval evaluation harness (`Recall@k`, `MRR`, `p50_ms`) to prevent silent retrieval regressions.
- **Architectural Implication for AI Studio:**
  - Upgraded `scripts/rag.py` to WAL + `synchronous=NORMAL`, unified `retrieve()` using FTS5 `bm25(chunks_fts)` + dense cosine fused via RRF ($k=60$), automatic offline `bm25_fallback` for both `ingest` and `query`/`answer`, and `rag.py eval` CLI benchmarking.
- **Sources:**
  - JoinLoop, *Local-First RAG with SQLite-vec and FTS5 Hybrid Search* (Oct 1, 2026): https://joinloop.co.in/blog/local-first-rag-sqlite-vec-fts5-hybrid-search
  - daily.dev, *Deep Dive into Zero-Cloud Hybrid RAG Combining SQLite FTS5 BM25 with Dense Vector Embeddings via RRF* (Oct 22, 2026): https://daily.dev/posts/deep-dive-into-zero-cloud-hybrid-rag-combining-sqlite-fts5-bm25-with-dense-vector-embeddings-via--wm80pyzkd
  - TrustGraph Issue #875, *Hybrid RRF k=60 Retrieval* (May 7, 2026): https://github.com/trustgraph-ai/trustgraph/issues/875
  - Alex Garcia, *Hybrid Search with sqlite-vec and FTS5* (Oct 2, 2024): https://alexgarcia.xyz/blog/2024/sqlite-vec-hybrid-search/index.html

## 3. Privacy-First GenAI Observability & Self-Diagnostics

- **Key Findings:**
  - OpenTelemetry GenAI semantic conventions (`gen_ai.operation.name`, `gen_ai.provider.name`, latency/error metadata) default to **metadata-only telemetry** to prevent prompt, completion, or credential leakage.
  - Local AI desktop platforms need a single privacy-redacted self-diagnostics bundle (hardware, DB integrity, service health, governance counts, redacted failure snippets) exportable with strict file permissions (`0o600`).
- **Architectural Implication for AI Studio:**
  - Created `scripts/studio_diagnostics.py`, exposed authenticated `GET /api/diagnostics` (`status:read` scope, optional `?export=1`), and wired a live **Self-Diagnostics (Privacy-Redacted)** panel directly into the native SwiftUI `ProcessesPopover`.
- **Sources:**
  - OpenTelemetry Blog, *GenAI Observability in 2026* (May 14, 2026): https://opentelemetry.io/blog/2026/genai-observability/
  - Dash0, *OpenTelemetry GenAI Semantic Conventions Explained* (Sept 15, 2026): https://www.dash0.com/knowledge/opentelemetry-genai-semantic-conventions-explained
  - Lyzr, *OpenTelemetry GenAI Semantic Conventions* (Oct 4, 2026): https://www.lyzr.ai/blog/opentelemetry-genai-semantic-conventions/

## 4. MCP 2026-07-28 Architecture & Security Governance

- **Key Findings:**
  - MCP `2026-07-28` formalizes stateless discovery (`server/discover`), explicit `_meta` capability envelopes (`io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities`), strict server approval registries, and defense-in-depth tool gateways.
- **Architectural Implication for AI Studio:**
  - Preserved Part 3's `BUG-012` `_meta` envelope compliance and fail-closed `ToolGateway` routing, and surfaced live MCP server approval governance (`12/12 approved`, `0 unapproved`) inside the unified self-diagnostics bundle and native UI.
- **Sources:**
  - Model Context Protocol Docs, *Architecture (2026-07-28)* (July 28, 2026): https://modelcontextprotocol.io/docs/2026-07-28/learn/architecture
  - Checkmarx, *Building an MCP Security Architecture: 18 Key Security Controls* (Sept 9, 2026): https://checkmarx.com/learn/ai-security/building-an-mcp-security-architecture-18-key-security-controls/
