# 02 — System Architecture

- Native SwiftUI macOS App (`AI Studio 1.7.0.app`, 33 workspaces)
- Studio API (`127.0.0.1:17802`, `scripts/studio_api.py`)
- Managed Gateway (`127.0.0.1:17817`, `scripts/gateway.py`)
- Optimization Engine / Magnitude (`127.0.0.1:10100`)
- Compute Fabric (`127.0.0.1:17810`, `scripts/compute_fabric.py`)
- SQLite Registries (`candidate/registry/studio.db`, `candidate/registry/compute.db`)
