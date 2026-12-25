# Candidate Provenance & Packaging Assessment

## Bundle Identity (`AI Studio 1.7.0-phaseE-mcp-verified.app`)
- **Path:** `native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app`
- **Bundle Identifier:** `com.abhijeet.aistudio.native`
- **Version:** `1.7.0` (`CFBundleShortVersionString` & `CFBundleVersion`), `LSMinimumSystemVersion: 14.0`
- **Architecture:** `Non-fat file ... arm64` (`lipo -info`)
- **Executable SHA-256:** `ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538` (byte-identical to `AI Studio 1.7.0-phaseD-fix1.app`)
- **Code Signature (`codesign -dv --verbose=4`):** `adhoc` (`Signature=adhoc`, `TeamIdentifier=not set`, `CDHash=687004f1235a66b7859079b6987fc43ae4ec963f`)
- **macOS Entitlements (`codesign -d --entitlements :-`):** None embedded (no macOS App Sandbox entitlements; security boundaries are enforced at the application layer in Python/Swift, NOT via macOS kernel App Sandbox).
- **NSAppTransportSecurity:** `NSAllowsLocalNetworking = true`

## Rebuild Assessment
Because zero `.py` files are bundled inside the `.app` and both Swift callers (`NextGenClient.swift` and `PluginModels.swift`) resolve `$HOME/AppData/Ai studio/integrations/nextgen_cli.py` externally, Phase E.1 Python changes (`integrations/agent/runtime.py`) are live immediately without rebuilding the native Swift binary. No packaging defect requiring an immediate rebuild was found, though a production distribution release would eventually require a Developer ID signature and notarization rather than ad-hoc signing.
