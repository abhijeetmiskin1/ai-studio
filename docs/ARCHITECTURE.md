# Architecture

AI Studio uses a two-tier local-only architecture on macOS:

## 1. Native macOS Frontend (`native/AIStudio/`)
- Built with **Swift 6** and **SwiftUI** (`AppKit` interop for `NSSavePanel`, `NSOpenPanel`, `NSWorkspace`, and `Process`).
- **Core State (`Core/AppState.swift`)**: Centralized observable state managing backend polling (thermal- and low-power-aware), loaded models, active jobs, leases, experience mode, and onboarding state.
- **Model Discovery & Intelligence (`Features/ModelIntelligenceView.swift`)**: Consumes `/api/hardware/profile`, `/api/discovery/catalog`, `/api/discovery/search`, and `/api/discovery/variants` to render `SwiftUI Charts` with Pareto frontiers, side-by-side comparisons, and live HF variant inspection.
- **Download Manager (`Core/SectionModelDownloader.swift`)**: Persistent queue (`~/Library/Application Support/AIStudio/download_queue.json`) supporting 11 size buckets, resumable Hugging Face transfers, integrity verification, and custom storage paths.
- **Verified Exporter (`Core/UniversalExporter.swift`)**: Unified export pipeline verifying non-zero output files on disk before confirming success.

## 2. Loopback Python Backend (`scripts/`)
- **Studio API (`scripts/studio_api.py`)**: Binds to `127.0.0.1:17802`. Handles job scheduling, memory admission gating, model leases, diagnostics, and discovery endpoints.
- **Model Discovery & Compatibility Engine (`scripts/model_discovery.py`)**: Hardware profiler, 7-runtime detector, 38-model research-grounded catalog, 6-state compatibility classifier, Pareto frontier calculator, and live Hugging Face Hub client with offline JSON caching.
- **Managed Gateway (`127.0.0.1:17817`)**: OpenAI-compatible local streaming gateway for Chat and external local apps.
- **SQLite State**: WAL-mode local database for job history, usage metrics, and MCP governance.
