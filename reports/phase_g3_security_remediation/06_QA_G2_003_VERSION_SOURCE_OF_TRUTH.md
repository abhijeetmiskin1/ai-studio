# 06 — QA-G2-003 Version Source of Truth Remediation

**Finding:** `QA-G2-003` (Low, Release Metadata)
**Summary:** Ensure the canonical macOS packaging metadata, Swift UI fallbacks, MCP `clientInfo.version`, and Python OTLP telemetry consistently report version `1.7.0` (monotonic build `2`) without modifying the existing Phase F.2 `.app` bundle.

## Root Cause Analysis

Inspection of all historical `.app` bundles in `native/AIStudio/build/` and `native/AIStudio/Packaging/build_app.sh` revealed:
1. Prior 1.7.0 bundles (`agent-ecosystem`, `phaseD-acceptance`, `phaseD-fix1`, `phaseE-mcp-verified`) had their bundle `Info.plist` manually patched to `1.7.0` after build.
2. The canonical source file `native/AIStudio/Packaging/Info.plist` — which `build_app.sh` copies into every fresh `.app` — was still set to `CFBundleShortVersionString = 1.5.35` and `CFBundleVersion = 1`.
3. Consequently, when Phase F.2 rebuilt `AI Studio 1.7.0-phaseF2-subprocess-hardened.app` cleanly via `build_app.sh`, the app reverted to `1.5.35` (`1`).
4. Secondary version drift existed in Swift UI fallbacks (`"1.5.20"`), Swift MCP client handshakes (`"1.5.35"`), and Python OTLP telemetry (`"1.5.35"`).

## Files Updated

| File | Previous Value | Updated Value | Purpose |
|---|---|---|---|
| `native/AIStudio/Packaging/Info.plist` | `CFBundleShortVersionString = 1.5.35`, `CFBundleVersion = 1` | `CFBundleShortVersionString = 1.7.0`, `CFBundleVersion = 2` | Canonical bundle metadata read by `build_app.sh` |
| `native/AIStudio/Sources/AIStudio/DesignSystem/VisualsAndBots.swift` | Fallback `"1.5.20"` | Fallback `"1.7.0"` | UI version fallback when bundle dictionary unavailable |
| `native/AIStudio/Sources/AIStudio/App/ContentView.swift` | Fallback `"1.5.20"` | Fallback `"1.7.0"` | UI version fallback in main window |
| `native/AIStudio/Sources/AIStudio/Core/ColabMCPClient.swift` | Hardcoded `"1.5.35"` | `Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0"` | Dynamic MCP `clientInfo.version` |
| `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift` | Hardcoded `"1.5.35"` | `Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0"` | Dynamic MCP `clientInfo.version` |
| `integrations/observability/telemetry.py` | `"service.version": "1.5.35"` | `"service.version": "1.7.0"` | OTLP telemetry service version |

## Existing Bundle Policy

Per Phase G.3 preservation rules, `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app` was **not** rebuilt or patched in place; its executable SHA-256 remains `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`. The next scheduled native build via `native/AIStudio/Packaging/build_app.sh` will automatically embed `1.7.0` (`2`).
