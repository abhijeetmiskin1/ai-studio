# Contributing to AI Studio

Thank you for helping improve AI Studio.

## Development Setup

1. **Prerequisites**: macOS 14+ (Apple Silicon recommended), Xcode Command Line Tools (`swift` 6.0+), Python 3.11+.
2. **Clone & Configure**:
   ```bash
   cp .env.example .env
   ```
3. **Run Python Tests**:
   ```bash
   python3 -m unittest discover -s tests
   ```
4. **Build Native SwiftUI App**:
   ```bash
   cd native/AIStudio
   swift build
   ```
5. **Package Release Bundle**:
   ```bash
   bash scripts/package_release.sh
   ```

## Standards & Guidelines

- **No Fabricated Benchmarks**: Every benchmark score added to `scripts/model_discovery.py` must cite its exact source, date, and provenance (`Official benchmark`, `Independent evaluation`, `Community evaluation`, `Vendor-reported`, `AI Studio local benchmark`, or `Not evaluated`).
- **Honest Resource Estimates**: Never present estimated RAM as measured RAM, and never conflate parameter count with download file size or active MoE parameters with total parameters.
- **Privacy & Security**: Keep all default services bound to `127.0.0.1`. Never commit `.env`, API tokens, user-specific paths, or local runtime databases.
- **Swift 6 Strict Concurrency**: Ensure all new Swift files compile cleanly under Swift 6 concurrency checking.

## Pull Requests

1. Fork the repository and create a feature branch from `main`.
2. Keep changes focused and well-tested.
3. Update relevant files in `docs/` when changing user-facing behavior.
4. Fill out the PR template checklist before requesting review.
