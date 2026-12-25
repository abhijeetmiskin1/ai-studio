# Features Overview

- **Model Intelligence (`ModelIntelligenceView`)**: Interactive `SwiftUI Charts` Intelligence vs. Size explorer with Pareto frontier, 2–5 model comparison matrix, live Hugging Face Hub search & variant inspector, and honest benchmark provenance badges.
- **Universal 11-Bucket Model Download Center (`SectionModelDownloader`)**: Granular size buckets (`0–2 GB` through `64 GB+`), Pause/Resume/Cancel/Retry/Verify/Remove controls, custom destination folder picker, persistent download queue, and per-section download cards across all modality tabs.
- **Hardware & Runtime Compatibility Engine (`scripts/model_discovery.py`)**: Detects chip, cores, unified memory, free disk, and 7 runtimes (LM Studio, Ollama, MLX, llama.cpp, ComfyUI, MFlux, Magnitude) with 6-state compatibility badges (`Optimal`, `Compatible`, `Tight`, `Heavy / Offload`, `Unsupported`, `Missing Runtime`).
- **Chat & Agentic Tools**: Streaming chat via Managed Gateway or Tiered Optimization engine, adaptive token budgets, live web search toggle, URL/PDF reader, calculator, local knowledge RAG, and MCP tool integration.
- **Multimodal Studios**: Image Studio (Z-Image Turbo Q4 create & FLUX.2 Klein 4B edit), Video Studio, 3D Studio, Voice Studio, Transcription, Music Studio, Audio Editor, Dataset Lab, Training Studio, and ComfyUI Experiments.
- **Universal Verified Export (`UniversalExporter`)**: Native `NSSavePanel` export with post-write existence and non-zero byte verification across Chat (`.md`, `.txt`, `.json`, `.html`) and Image Studio (`.png`, `.jpg`, `.tiff`).
- **Self-Diagnostics & Observability**: Privacy-redacted diagnostic bundles (`0600`), memory headroom & thermal monitoring, and optional Inspect AI / Promptfoo / Langfuse / MLflow / OpenTelemetry integrations.
