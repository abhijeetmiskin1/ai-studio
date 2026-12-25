# Packaging & Runtime Resolution Architecture

## Native App -> Python Backend Resolution
- **Swift Callers**: `NextGenClient.swift` (line 10) and `PluginModels.swift` (line 159) construct the backend entrypoint path via `NSHomeDirectory() + "/AppData/Ai studio/integrations/nextgen_cli.py"` and execute it via `/usr/bin/python3`.
- **Bundle Contents**: `AI Studio 1.7.0-phaseE-mcp-verified.app` contains only compiled Swift/UI resources (`Info.plist`, `AIStudio`, `PkgInfo`, `AppIcon.icns`, `CodeResources`)—no embedded Python interpreter or `.py` modules.
- **Implication for Updates & Verification**:
  - Python-layer fixes (`integrations/agent/runtime.py`, `integrations/agent/gateway.py`, `scripts/run_phase_e_regression.py`) are live immediately on the host without recompiling Swift.
  - Native Swift unit tests (`AIStudio --unit-tests`, `24/24` pass) remain valid because zero Swift files were altered in Phase E.1.
