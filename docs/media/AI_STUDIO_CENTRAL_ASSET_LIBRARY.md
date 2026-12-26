# AI Studio Central Media & Asset Library

**Backend**: `integrations/platform/media_service.py` (`MediaAssetService`)  
**Native UI**: `native/AIStudio/Sources/AIStudio/Features/LibraryView.swift`

## 1. Storage Layout & Containment
- Generated outputs remain in their canonical directories (`outputs/`, `candidate/Generated/`, `candidate/outputs/`).
- Client uploads are stored under `outputs/uploads/<client_id>/<asset_id>_<sanitized_filename>` with strict `realpath()` + `O_NOFOLLOW` containment.
- Internal server paths are never exposed in `/api/v1/assets` JSON responses.

## 2. Access Control & Sharing Scopes
- `private` (default): Visible and streamable only by the owning `client_id` or master token. Cross-client requests return `404` (preventing ID enumeration).
- `shared`: Readable and byte-range streamable by any authenticated client with `artifacts:read` or `assets:read`; mutations/deletes remain restricted to owner or master (`403`).
- `studio`: Indexed local Studio outputs accessible to authorized clients.

## 3. Native UI Enhancements (`LibraryView.swift`)
- Scans `outputs/`, `candidate/Generated/`, and `candidate/outputs/`.
- Live search bar + modality filter (`All`, `Video`, `Image`, `Audio`, `Text`) + **List / Grid** toggle.
- Inline `NSSound` audio Play/Stop controls, image preview, Copy Path, Reveal in Finder, Save to Downloads, and `CryptoKit` SHA-256 digest inspector.
