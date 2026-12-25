# 03 — Real Application Startup & UI Acceptance

- **GUI Launch & Inspection**: `BLOCKED BY ENVIRONMENT` — WindowServer is unavailable (`screencapture_rc=1`). No GUI window, MCP/plugin management UI, permission modal, or audit view could be visually inspected or captured.
- **Native Binary Headless Verification**: `PASS` — `"AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio" --unit-tests` executed cleanly on Apple Silicon (`arm64`) with **`42/42 passed`** (including all 18 Phase F.2 `SWIFT-12a..12r` subprocess-hardening tests).
- **Bundle Metadata Observation (`QA-G2-003`)**: `Info.plist` reports `CFBundleShortVersionString = "1.5.35"` rather than `"1.7.0"`.
