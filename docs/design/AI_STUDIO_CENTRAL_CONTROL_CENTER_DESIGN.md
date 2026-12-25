# AI Studio Central Control Center UI/UX Design

## 1. Key Native macOS Control Center Upgrades (`AIStudio` 1.5.35)
1. **API Server & Scoped Clients (`APIServerView.swift`, `UsageModels.swift`)**:
   - **Fixed Scopes Bug**: `createClient()` now parses and transmits `$newClientScopes` to `POST /api/clients` instead of silently discarding user-entered scopes.
   - **Device Pairing Card**: Generates one-time 10-minute `ais_pair_*` codes for macOS, iOS, Linux, and Windows clients with one-click Copy and expiration display.
   - **Inline Token Rotation**: Added a **Rotate** action next to **Revoke** for active clients calling `POST /api/v1/devices/{id}/rotate` and revealing the new token once.
2. **Central Media Library (`LibraryView.swift`)**:
   - Unified scanning across `outputs/`, `candidate/Generated/`, and `candidate/outputs/`.
   - Added real-time filename/folder search, **List / Grid** view toggle with image thumbnails, inline `NSSound` audio Play/Stop controls, Copy Path, and `CryptoKit` SHA-256 digest inspection.

## 2. Owner Visual Spot-Check Checklist (Required Outside Sandbox)
Because the macOS sandbox blocks `osascript`/WindowServer GUI capture (`error -10827`), verify visually on desktop:
1. Open **API Server** -> confirm **Device pairing** card renders below **Named clients**, generate a test code, and verify **Rotate** appears on active clients.
2. Open **Library** -> confirm Search field, **List / Grid** segmented toggle, image thumbnails in Grid view, inline audio Play/Stop, and SHA-256 inspector render cleanly in dark/light appearance.
