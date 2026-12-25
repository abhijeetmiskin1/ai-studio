# Phase G.1 — Duplicate `studio_mcp.py` Reconciliation

- **Canonical Server**: `integrations/mcp/candidate/studio_mcp.py`
  - Bumped `SERVER_VERSION = "1.7.0"`.
  - Updated `text_result()` to emit MCP `structuredContent` (and `isError: True` on `ok=False`).
  - Exposes 36 tools, 4 resources, and 3 prompts via dual-era `2026-07-28` / `2025-11-25` MCP protocol.
- **Catalogue Reconciliation (`integrations/plugins/catalogue.json`)**:
  - `local-ai-studio` command updated to `["python3", "-I", "integrations/mcp/candidate/studio_mcp.py"]`, `version: "1.7.0"`, `default_policy: "deny"`, `canonical_server_id: "mcp-local-studio"`.
- **Non-Destructive Deprecation**:
  - Legacy `integrations/mcp/studio_mcp.py` preserved intact on disk (zero deletions) with a clear Phase G.1 deprecation header pointing to `integrations/mcp/candidate/studio_mcp.py`.
