#!/usr/bin/env python3
"""AI Studio Central Media Asset Service.

Provides:
- Stable asset IDs, SHA-256 integrity, strict MIME/extension + magic-byte
  validation across image/video/audio/document formats, and path-traversal
  and symlink-escape protection under canonical `outputs/`.
- Non-destructive indexing of existing generated files (`outputs/images`,
  `outputs/audio`, `outputs/music`, `outputs/video`, `outputs/documents`).
- Authenticated uploads stored under `outputs/uploads/<client_id>/` with
  duplicate-hash metadata detection.
- Strict per-client isolation: scoped clients see ONLY their own assets plus
  explicitly `sharing_scope='shared'` assets; master sees all.
- On-disk integrity verification (`verify_asset`) and missing-file distinction.
- Authorized asset-to-model job resolution (`resolve_authorized_asset_for_job`)
  so clients can pass `input_asset_id` safely without raw server paths.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import secrets
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from integrations.core import schema as nextgen_schema

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
MAX_UPLOAD_BYTES = 100 * 1024 * 1024  # 100 MB default safe limit

ALLOWED_EXT_MIME: dict[str, tuple[str, str]] = {
    ".png": ("image/png", "image"),
    ".jpg": ("image/jpeg", "image"),
    ".jpeg": ("image/jpeg", "image"),
    ".gif": ("image/gif", "image"),
    ".webp": ("image/webp", "image"),
    ".heic": ("image/heic", "image"),
    ".mp4": ("video/mp4", "video"),
    ".mov": ("video/quicktime", "video"),
    ".m4v": ("video/x-m4v", "video"),
    ".webm": ("video/webm", "video"),
    ".wav": ("audio/wav", "audio"),
    ".mp3": ("audio/mpeg", "audio"),
    ".m4a": ("audio/mp4", "audio"),
    ".flac": ("audio/flac", "audio"),
    ".ogg": ("audio/ogg", "audio"),
    ".txt": ("text/plain", "document"),
    ".md": ("text/markdown", "document"),
    ".json": ("application/json", "document"),
    ".csv": ("text/csv", "document"),
    ".pdf": ("application/pdf", "document"),
}

SAFE_FILENAME_RE = re.compile(r"[^A-Za-z0-9._-]+")


def _utc() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sanitize_filename(name: str) -> str:
    base = Path(name or "upload.bin").name
    cleaned = SAFE_FILENAME_RE.sub("_", base).strip("._")
    if not cleaned:
        cleaned = "asset.bin"
    return cleaned[:100]


def sha256_path(path: Path) -> str:
    h = hashlib.sha256()
    fd = os.open(str(path), os.O_RDONLY | os.O_NOFOLLOW)
    try:
        while True:
            chunk = os.read(fd, 1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    finally:
        os.close(fd)
    return h.hexdigest()


def validate_magic_bytes(ext: str, data: bytes) -> None:
    """Validate binary file signatures to block spoofed uploads."""
    if ext == ".png" and not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("File content does not match PNG signature")
    if ext in (".jpg", ".jpeg") and not data.startswith(b"\xff\xd8\xff"):
        raise ValueError("File content does not match JPEG signature")
    if ext == ".gif" and not (data.startswith(b"GIF87a") or data.startswith(b"GIF89a")):
        raise ValueError("File content does not match GIF signature")
    if ext == ".webp" and not (len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"):
        raise ValueError("File content does not match WebP signature")
    if ext == ".wav" and not (len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WAVE"):
        raise ValueError("File content does not match WAV signature")
    if ext == ".flac" and not data.startswith(b"fLaC"):
        raise ValueError("File content does not match FLAC signature")
    if ext == ".ogg" and not data.startswith(b"OggS"):
        raise ValueError("File content does not match OGG signature")
    if ext == ".mp3":
        is_id3 = data.startswith(b"ID3")
        is_sync = len(data) >= 2 and data[0] == 0xFF and (data[1] & 0xE0) == 0xE0
        if not (is_id3 or is_sync):
            raise ValueError("File content does not match MP3 signature")
    if ext in (".mp4", ".mov", ".m4v", ".m4a", ".heic"):
        box = data[4:8] if len(data) >= 8 else b""
        if box not in (b"ftyp", b"moov", b"mdat", b"wide", b"free"):
            raise ValueError(f"File content does not match ISO-BMFF/QuickTime signature for {ext}")
    if ext == ".webm" and not data.startswith(b"\x1a\x45\xdf\xa3"):
        raise ValueError("File content does not match WebM/EBML signature")
    if ext == ".pdf" and not data.startswith(b"%PDF-"):
        raise ValueError("File content does not match PDF signature")


class MediaAssetService:
    def __init__(
        self,
        studio_root: Path | str | None = None,
        db_path: Path | str | None = None,
        outputs_root: Path | str | None = None,
    ):
        self.root = Path(studio_root or os.environ.get("AI_STUDIO_ROOT", str(STUDIO_ROOT)))
        self.db_path = Path(db_path) if db_path else (self.root / "registry" / "studio.db")
        self.outputs_root = Path(outputs_root) if outputs_root else (self.root / "outputs")
        nextgen_schema.ensure_schema(self.db_path)

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    def _resolve_safe_path(self, rel_path: str) -> Path:
        base = self.outputs_root.resolve()
        raw_candidate = base / rel_path
        if raw_candidate.is_symlink():
            raise ValueError("Symlink path blocked")
        candidate = raw_candidate.resolve()
        if os.path.commonpath([str(base), str(candidate)]) != str(base):
            raise ValueError("Path traversal blocked")
        return candidate

    def store_upload(
        self,
        *,
        owner_client_id: str,
        owner_client_name: str,
        filename: str,
        data: bytes,
        declared_mime: str | None = None,
        sharing_scope: str = "private",
        collection: str = "default",
        tags: list[str] | None = None,
        model_id: str | None = None,
        provider: str | None = None,
        job_id: str | None = None,
        request_id: str | None = None,
    ) -> dict[str, Any]:
        if len(data) == 0:
            raise ValueError("Empty upload body")
        if len(data) > MAX_UPLOAD_BYTES:
            raise ValueError(f"Upload exceeds {MAX_UPLOAD_BYTES} byte limit")
        if sharing_scope not in ("private", "shared", "studio"):
            raise ValueError("sharing_scope must be private, shared, or studio")

        safe_name = sanitize_filename(filename)
        ext = Path(safe_name).suffix.lower()
        if ext not in ALLOWED_EXT_MIME:
            raise ValueError(f"Unsupported or disallowed file extension: '{ext or 'none'}'")
        mime_type, modality = ALLOWED_EXT_MIME[ext]

        validate_magic_bytes(ext, data)

        safe_owner = re.sub(r"[^A-Za-z0-9_-]+", "_", owner_client_id)[:40] or "local"
        asset_id = "ast_" + secrets.token_hex(8)
        rel_path = f"uploads/{safe_owner}/{asset_id}_{safe_name}"
        dest = self._resolve_safe_path(rel_path)
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)

        digest = hashlib.sha256(data).hexdigest()
        now = _utc()
        tags_list = [str(t).strip()[:32] for t in (tags or []) if str(t).strip()][:16]

        duplicate_of = None
        with self._conn() as c:
            dup = c.execute(
                "SELECT asset_id FROM media_assets WHERE sha256=? AND deleted=0 "
                "AND (owner_client_id=? OR sharing_scope='shared') ORDER BY created_at ASC LIMIT 1",
                (digest, owner_client_id),
            ).fetchone()
            if dup:
                duplicate_of = dup["asset_id"]
            c.execute(
                """
                INSERT INTO media_assets(
                    asset_id, owner_client_id, owner_client_name, sharing_scope,
                    filename, rel_path, modality, mime_type, size_bytes, sha256,
                    model_id, provider, job_id, request_id, tags_json, collection,
                    favorite, deleted, created_at, updated_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,0,0,?,?)
                """,
                (
                    asset_id, owner_client_id, owner_client_name, sharing_scope,
                    safe_name, rel_path, modality, mime_type, len(data), digest,
                    model_id, provider, job_id, request_id, json.dumps(tags_list),
                    (collection or "default")[:64], now, now,
                ),
            )
            c.commit()
        asset = self.get_asset(asset_id, requester_client_id=owner_client_id, is_master=True)
        if asset is not None:
            asset["duplicate_of"] = duplicate_of
        return asset

    def index_outputs(self, owner_client_id: str = "master", owner_client_name: str = "AI Studio") -> dict[str, Any]:
        """Non-destructively index existing files under outputs/ without moving or altering them."""
        indexed = 0
        skipped = 0
        now = _utc()
        subdirs = ("images", "video", "audio", "music", "documents", "chat")
        with self._conn() as c:
            for sub in subdirs:
                folder = self.outputs_root / sub
                if not folder.is_dir():
                    continue
                for p in sorted(folder.iterdir()):
                    if not p.is_file() or p.is_symlink():
                        continue
                    ext = p.suffix.lower()
                    if ext not in ALLOWED_EXT_MIME:
                        continue
                    rel = p.relative_to(self.outputs_root).as_posix()
                    exists = c.execute("SELECT asset_id FROM media_assets WHERE rel_path=?", (rel,)).fetchone()
                    if exists:
                        skipped += 1
                        continue
                    mime_type, modality = ALLOWED_EXT_MIME[ext]
                    size = p.stat().st_size
                    digest = sha256_path(p) if size <= MAX_UPLOAD_BYTES else "oversize-unhashed"
                    aid = "ast_" + hashlib.sha256(rel.encode()).hexdigest()[:16]
                    c.execute(
                        """
                        INSERT OR IGNORE INTO media_assets(
                            asset_id, owner_client_id, owner_client_name, sharing_scope,
                            filename, rel_path, modality, mime_type, size_bytes, sha256,
                            tags_json, collection, favorite, deleted, created_at, updated_at
                        ) VALUES(?,?,?,?,?,?,?,?,?,?,?, ?,0,0,?,?)
                        """,
                        (
                            aid, owner_client_id, owner_client_name, "studio",
                            p.name, rel, modality, mime_type, size, digest,
                            json.dumps([sub]), sub, now, now,
                        ),
                    )
                    indexed += 1
            c.commit()
        return {"ok": True, "indexed": indexed, "skipped": skipped}

    def _can_access(self, row: dict[str, Any], requester_client_id: str, is_master: bool) -> bool:
        if row.get("deleted"):
            return False
        if is_master:
            return True
        if row.get("owner_client_id") == requester_client_id:
            return True
        return row.get("sharing_scope") == "shared"

    def _serialize(self, row: dict[str, Any]) -> dict[str, Any]:
        return {
            "asset_id": row["asset_id"],
            "owner_client_id": row["owner_client_id"],
            "owner_client_name": row["owner_client_name"],
            "sharing_scope": row["sharing_scope"],
            "filename": row["filename"],
            "modality": row["modality"],
            "mime_type": row["mime_type"],
            "size_bytes": row["size_bytes"],
            "sha256": row["sha256"],
            "model_id": row["model_id"],
            "provider": row["provider"],
            "job_id": row["job_id"],
            "request_id": row["request_id"],
            "tags": json.loads(row.get("tags_json") or "[]"),
            "collection": row["collection"],
            "favorite": bool(row["favorite"]),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
            "stream_url": f"/api/v1/assets/{row['asset_id']}/stream",
            "download_url": f"/api/v1/assets/{row['asset_id']}/stream?download=1",
            "verify_url": f"/api/v1/assets/{row['asset_id']}/verify",
        }

    def get_asset(self, asset_id: str, *, requester_client_id: str, is_master: bool) -> dict[str, Any] | None:
        with self._conn() as c:
            row = c.execute("SELECT * FROM media_assets WHERE asset_id=?", (asset_id,)).fetchone()
        if not row:
            return None
        d = dict(row)
        if not self._can_access(d, requester_client_id, is_master):
            return None
        return self._serialize(d)

    def get_asset_file_status(
        self, asset_id: str, *, requester_client_id: str, is_master: bool
    ) -> tuple[str, Path | None, dict[str, Any] | None]:
        with self._conn() as c:
            row = c.execute("SELECT * FROM media_assets WHERE asset_id=?", (asset_id,)).fetchone()
        if not row:
            return "not_found", None, None
        d = dict(row)
        if not self._can_access(d, requester_client_id, is_master):
            return "not_found", None, None
        meta = self._serialize(d)
        try:
            p = self._resolve_safe_path(d["rel_path"])
        except ValueError:
            return "symlink_blocked", None, meta
        if not p.is_file():
            return "missing_on_disk", None, meta
        return "ok", p, meta

    def get_asset_file_info(self, asset_id: str, *, requester_client_id: str, is_master: bool) -> tuple[Path, dict[str, Any]] | None:
        status, p, meta = self.get_asset_file_status(
            asset_id, requester_client_id=requester_client_id, is_master=is_master
        )
        if status != "ok" or p is None or meta is None:
            return None
        return p, meta

    def verify_asset(self, asset_id: str, *, requester_client_id: str, is_master: bool) -> dict[str, Any] | None:
        status, p, meta = self.get_asset_file_status(
            asset_id, requester_client_id=requester_client_id, is_master=is_master
        )
        if status == "not_found" or meta is None:
            return None
        if status == "symlink_blocked":
            return {
                "ok": False,
                "asset_id": asset_id,
                "exists": False,
                "intact": False,
                "error": "symlink_blocked",
            }
        if status == "missing_on_disk" or p is None:
            return {
                "ok": False,
                "asset_id": asset_id,
                "exists": False,
                "intact": False,
                "error": "missing_on_disk",
                "expected_sha256": meta["sha256"],
            }
        actual = sha256_path(p)
        intact = (meta["sha256"] == "oversize-unhashed") or (actual == meta["sha256"])
        return {
            "ok": intact,
            "asset_id": asset_id,
            "exists": True,
            "intact": intact,
            "expected_sha256": meta["sha256"],
            "actual_sha256": actual,
            "size_bytes": p.stat().st_size,
            "error": None if intact else "sha256_mismatch",
        }

    def resolve_authorized_asset_for_job(
        self,
        asset_id: str,
        *,
        requester_client_id: str,
        is_master: bool,
        allowed_modalities: set[str],
    ) -> tuple[int, dict[str, Any]]:
        """Authorize an uploaded/indexed asset for model job execution without exposing raw paths."""
        status, p, meta = self.get_asset_file_status(
            asset_id, requester_client_id=requester_client_id, is_master=is_master
        )
        if status == "not_found" or meta is None:
            return 404, {"ok": False, "error": "input asset not found or access denied", "code": "ASSET_NOT_FOUND"}
        if status == "symlink_blocked":
            return 403, {"ok": False, "error": "input asset path blocked (symlink)", "code": "SYMLINK_BLOCKED"}
        if status == "missing_on_disk" or p is None:
            return 410, {"ok": False, "error": "input asset file is missing on disk", "code": "ASSET_MISSING"}
        if meta["modality"] not in allowed_modalities:
            return 422, {
                "ok": False,
                "error": f"asset modality '{meta['modality']}' is incompatible; expected {', '.join(sorted(allowed_modalities))}",
                "code": "ASSET_MODALITY_MISMATCH",
            }
        return 200, {"ok": True, "path": str(p), "asset": meta}

    def list_assets(
        self,
        *,
        requester_client_id: str,
        is_master: bool,
        modality: str | None = None,
        collection: str | None = None,
        search: str | None = None,
        favorite_only: bool = False,
        limit: int = 50,
        offset: int = 0,
    ) -> dict[str, Any]:
        sql = "SELECT * FROM media_assets WHERE deleted=0"
        params: list[Any] = []
        if not is_master:
            sql += " AND (owner_client_id=? OR sharing_scope='shared')"
            params.append(requester_client_id)
        if modality:
            sql += " AND modality=?"
            params.append(modality.lower())
        if collection:
            sql += " AND collection=?"
            params.append(collection)
        if favorite_only:
            sql += " AND favorite=1"
        if search:
            sql += " AND (filename LIKE ? OR tags_json LIKE ? OR model_id LIKE ?)"
            pat = f"%{search}%"
            params.extend([pat, pat, pat])
        count_sql = sql.replace("SELECT *", "SELECT COUNT(*)", 1)
        sql += " ORDER BY created_at DESC LIMIT ? OFFSET ?"
        lim = max(1, min(int(limit), 200))
        off = max(0, int(offset))
        with self._conn() as c:
            total = c.execute(count_sql, params).fetchone()[0]
            rows = c.execute(sql, params + [lim, off]).fetchall()
        return {
            "assets": [self._serialize(dict(r)) for r in rows],
            "total": total,
            "limit": lim,
            "offset": off,
        }

    def update_asset(
        self,
        asset_id: str,
        *,
        requester_client_id: str,
        is_master: bool,
        sharing_scope: str | None = None,
        tags: list[str] | None = None,
        collection: str | None = None,
        favorite: bool | None = None,
    ) -> dict[str, Any] | None:
        with self._conn() as c:
            row = c.execute("SELECT * FROM media_assets WHERE asset_id=? AND deleted=0", (asset_id,)).fetchone()
            if not row:
                return None
            if not is_master and row["owner_client_id"] != requester_client_id:
                raise PermissionError("Only the asset owner or master can modify this asset")
            new_scope = sharing_scope if sharing_scope in ("private", "shared", "studio") else row["sharing_scope"]
            new_tags = json.dumps([str(t).strip()[:32] for t in tags if str(t).strip()][:16]) if tags is not None else row["tags_json"]
            new_col = (collection or row["collection"])[:64] if collection is not None else row["collection"]
            new_fav = (1 if favorite else 0) if favorite is not None else row["favorite"]
            c.execute(
                "UPDATE media_assets SET sharing_scope=?, tags_json=?, collection=?, favorite=?, updated_at=? WHERE asset_id=?",
                (new_scope, new_tags, new_col, new_fav, _utc(), asset_id),
            )
            c.commit()
        return self.get_asset(asset_id, requester_client_id=requester_client_id, is_master=is_master)

    def delete_asset(self, asset_id: str, *, requester_client_id: str, is_master: bool) -> bool:
        with self._conn() as c:
            row = c.execute("SELECT * FROM media_assets WHERE asset_id=? AND deleted=0", (asset_id,)).fetchone()
            if not row:
                return False
            if not is_master and row["owner_client_id"] != requester_client_id:
                raise PermissionError("Only the asset owner or master can delete this asset")
            c.execute("UPDATE media_assets SET deleted=1, updated_at=? WHERE asset_id=?", (_utc(), asset_id))
            c.commit()
        return True
