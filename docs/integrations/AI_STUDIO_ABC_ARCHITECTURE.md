# AI Studio 1.7 — Phase A + B + C Unified Architecture

## Central Product Principle
**ONE MODEL INTERFACE, ONE CENTRAL TOOL RUNTIME, MANY SECURE INTEGRATIONS.**

## Before vs. After
- **Before (1.5.35 Phase 4)**: Local AI model scheduler, Central API (`StudioAPI/3`), 3 stdio MCP servers (`mcp-local-studio`, `mcp-shuttrr`, `mcp-colab`), and basic `IntegrationsView`. No curated plugin marketplace, no macOS Keychain plugin credential vault, no SSRF-hardened web research stack, no 19-category/5-level gateway permission engine, and no model-agnostic multi-step agent runtime with 3-tier compatibility adaptation.
- **After (1.7.0-agent-ecosystem)**:
  1. **Layer 1 — Plugin & Integration Layer (`integrations/plugins/` + `KeychainStore.swift` + `PluginMarketplaceView.swift`)**: Versioned (`schema_version: "1.0"`) local-first catalogue (`catalogue.json`), strict manifest validation, install/upgrade/reapproval/rollback/uninstall lifecycle, macOS Security.framework Keychain credential store, and 19-category / 5-level deny-by-default permissions.
  2. **Layer 2 — Unified Tool Gateway (`integrations/agent/gateway.py`)**: Single enforcement choke point (`DISCOVER -> NORMALIZE -> VALIDATE -> AUTHORIZE -> EXECUTE -> VERIFY -> RECORD -> RETURN`) unifying 7 native zero-dependency hardened MCP servers (`integrations/mcp/servers/`) with `integrations/mcp/hub.py`.
  3. **Layer 3 — Central Local Agent Runtime (`integrations/agent/runtime.py`)**: Model-agnostic orchestrator with 3-tier compatibility (`native_tool_calling`, `json_compat_adapter`, `safe_chat_fallback`), context-bounded dynamic tool discovery, intelligent intent routing, bounded multi-step loops, safe parallel read-only dispatch, cancellation propagation, loop prevention, and verified source provenance/citations.
  4. **Central API & Native UI**: Loopback-only authenticated `/api/v1/plugins`, `/api/v1/tools`, `/api/v1/plugins/install`, `/api/v1/plugins/permissions`, `/api/v1/agent/activity`, `/api/v1/agent/route` (`integrations/platform/v1_routes.py`) and 7-tab **Plugins & Integrations** native macOS UI (`IntegrationsView` + `PluginMarketplaceView.swift`) reusing `MCPRegistry` with zero duplication.
