# Phase F.2 Build & Bundle Verification

## Build Command & Outcome
- **Command**: `cd native/AIStudio && swift build --disable-sandbox --cache-path /tmp/swiftpm-cache --config-path /tmp/swiftpm-config --security-path /tmp/swiftpm-sec -c release --arch arm64`
- **Exit Code**: `0` (`Build complete! (47.46s)`)
- **Compiler Diagnostics**: **0 errors, 0 warnings** in `NextGenClient.swift` and all new `SWIFT-12a..12r` tests.

## Candidate Bundle Identity
- **New Candidate Path**: `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app`
- **Bundle Identifier**: `com.abhijeet.aistudio.native`
- **Version / Minimum macOS**: `1.7.0` / `14.0`
- **Architecture (`lipo -info`)**: `Non-fat file ... arm64`
- **Code Signature (`codesign --verify --verbose=2`)**: `valid on disk`, `satisfies its Designated Requirement`, `Signature=adhoc`, `TeamIdentifier=not set`, `CDHash=25c4900a7ebb29eadb413b1dfc85e01f5bb4fbbe`
- **Entitlements (`codesign -d --entitlements :-`)**: None (application-level controls; not macOS App Sandbox).
- **New Executable SHA-256**: `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`
- **Previous Phase E Candidate**: `native/AIStudio/build/AI Studio 1.7.0-phaseE-mcp-verified.app` preserved untouched (`ed6c2ce9193759b4075c05b2c798f5ac1c71ffac590419db8a14c7026f2b8538`).
