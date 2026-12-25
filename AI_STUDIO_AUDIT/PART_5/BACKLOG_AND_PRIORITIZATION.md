# AI Studio Part 5 — Backlog & Prioritization

| Priority | Item | Root Gap | Scope (Backend + API + UI + Tests) | Status |
|---|---|---|---|---|
| **P0** | **Zero-Cloud Hybrid RAG (FTS5 BM25 + Cosine RRF `k=60`) + Offline Fallback + Eval Harness** | `GAP-P5-01` | `scripts/rag.py`, `tests/test_part5_intelligence.py` | **Implemented & Verified** |
| **P0** | **Inventory- & Resident-Aware Explainable Capability Router** | `GAP-P5-02` | `scripts/router.py`, `scripts/studio_api.py` (`/api/route`), `Models.swift` (`RouteDecision`), `RemediationUnitTests.swift` (`SWIFT-21`), `tests/test_part5_intelligence.py` | **Implemented & Verified** |
| **P0** | **Unified Privacy-Redacted Self-Diagnostics Engine & Native UI Panel** | `GAP-P5-03` | `scripts/studio_diagnostics.py`, `scripts/studio_api.py` (`GET /api/diagnostics`), `APIClient.swift`, `Models.swift` (`DiagnosticsBundle`), `ContentView.swift` (`ProcessesPopover`), `RemediationUnitTests.swift` (`SWIFT-21`), `tests/test_part5_intelligence.py` | **Implemented & Verified** |
| **P1** | **Move Self-Diagnostics Controls Above Fold in `ProcessesPopover`** | UX polish observed in real-Mac GUI test | `ContentView.swift` (`ProcessesPopover` section ordering) | Deferred to next minor polish pass (popover currently scrolls to bottom for Self-Diagnostics) |
| **P2** | **OpenTelemetry OTLP Local Exporter (Metadata-Only)** | Future observability interoperability | Optional local OTLP loopback exporter matching OTel GenAI semantic conventions | Roadmap |
| **P2** | **MLX-Native Embedding Backend** | Eliminate LM Studio dependency for RAG embeddings | Local `mlx-embeddings` sidecar fallback before BM25-only mode | Roadmap |
