# AI Studio Model Control Center

**Implementation**: `integrations/platform/models_hub.py` (`ModelControlCenter`)  
**Endpoints**: `GET /api/v1/models`, `GET /api/v1/models/providers`, `POST /api/v1/models/route`, `POST /api/models/{id}/load|unload|activity|benchmark`

## 1. Unified Model Catalog
`ModelControlCenter` merges three sources in strict precedence order:
1. **Primary Registry** (`reports/MODEL_REGISTRY.json`) — canonical verified entries.
2. **Local Overlay** (`candidate/reports/MODEL_REGISTRY.local.json`) — locally installed MLX and GGUF additions without overwriting primary entries.
3. **Live Local Runtime Probe** (LM Studio loopback API on port `1234`) — live loaded/unloaded status when reachable, gracefully degraded when offline.

## 2. Explicit Lifecycle States
- `busy`: Loaded and referenced by an active job (`RUNNING`/`LOADING`/`QUEUED`) or active lease in `studio.db` (`can_unload_safely: false`).
- `loaded`: Loaded in runtime memory with zero active leases (`can_unload_safely: true`).
- `available` / `installed`: Present on disk and eligible for loading.
- `listed`: Cataloged in registry metadata without confirmed local weights.

## 3. Modality-Safe Routing (`POST /api/v1/models/route`)
- Explicit `model` requests **never** silently fall back to another model; unknown IDs return `404` (`MODEL_NOT_FOUND`).
- Incompatible capabilities (e.g., `vision_understanding` sent to a text-only LLM) return `422` (`CAPABILITY_MISMATCH`) with exact `missing_capabilities`.
- Automatic routing ranks capability-matched models preferring `loaded` -> `available`/`installed` -> `listed`.
