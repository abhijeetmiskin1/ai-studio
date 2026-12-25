# Phase G.1 — Plugin Catalogue Cleanup & Unhardened Install Guard

- **Updated `integrations/plugins/catalogue.json`**:
  - `local-ai-studio`: Reconciled to `integrations/mcp/candidate/studio_mcp.py` (`v1.7.0`, `default_policy: "deny"`, `canonical_server_id: "mcp-local-studio"`).
  - `studio-browser`: Marked `engine_wired: false`.
  - `brave-search-official`: Marked `optional_alternative_to: "studio-web-search"`.
  - `mcp-fetch-reference`: Marked `deprecated: true`, `disabled_by_default: true`, `recommended_replacement: "studio-web-fetch"`.
  - `studio-web-fetch`: Preserved at `1.6.0` baseline so Phase B upgrade/rollback test (`B3`) remains 100% compatible.
- **Install Guard (`integrations/plugins/registry.py`)**:
  - `PluginRegistry.install_plugin()` rejects plugins with `trust_tier == "reference_unhardened"` or `deprecated == True` with `code: "UNHARDENED_OR_DEPRECATED_PLUGIN"` unless `allow_unhardened=True` is explicitly passed.
