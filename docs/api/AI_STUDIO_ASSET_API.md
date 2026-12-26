# AI Studio Central Media & Asset API

## Endpoints
- `POST /api/v1/assets` (`assets:upload`): Raw binary body up to **100 MB**. Headers: `Content-Type`, `X-Asset-Filename`, optional `X-Asset-Sharing` (`private`/`shared`/`studio`), `X-Asset-Collection`, `X-Asset-Tags`, `X-Asset-Model`, `X-Asset-Job-Id`. Validates both extension/MIME and magic bytes (PNG, JPEG, WEBP, GIF, MP4/MOV `ftyp`, WAV `RIFF`, MP3 `ID3`/sync, FLAC, OGG, PDF). Rejects spoofed payloads with `400`.
- `GET /api/v1/assets` (`artifacts:read` or `assets:read`): Paginated listing filtered by `modality`, `collection`, `q`, `favorite=1`. Non-master clients see only their own assets plus `shared`/`studio` assets.
- `GET /api/v1/assets/{id}`: Metadata including `sha256`, `size_bytes`, `mime_type`, `modality`, `sharing_scope`, `tags`, and provenance. Internal filesystem `storage_path` is never exposed.
- `GET /api/v1/assets/{id}/stream`: Zero-copy `os.open(..., O_NOFOLLOW)` streaming with `Accept-Ranges: bytes`, `Range: bytes=start-end` (`206 Partial Content`), `X-Asset-Sha256`, and optional `?download=1`.
- `PATCH /api/v1/assets/{id}`: Owner/master updates `sharing_scope`, `tags`, `collection`, or `favorite`.
- `DELETE /api/v1/assets/{id}` (`assets:delete`): Owner/master permanently removes file and catalog row.
