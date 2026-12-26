#!/usr/bin/env python3
"""AI Studio Dataset Lab: Hugging Face Hub, Kaggle, Direct URL Download & Local Provenance.

- Zero-download HF Hub inspection via public REST + Dataset Viewer APIs.
- Full local downloads for Hugging Face links/repo IDs, Kaggle dataset links,
  and direct HTTP(S) dataset file URLs (.jsonl, .csv, .tsv, .json, .parquet, .txt, .zip).
- Local import for JSONL, CSV, TSV, JSON, Parquet, and TXT.
- Streaming 1 MiB SHA-256 provenance, modality classification, split detection,
  20-row sanitized preview, and pre-launch tamper detection (`DATASET_CHECKSUM_MISMATCH`).
- Strictly prohibits `trust_remote_code=True` and `pickle`.
"""
from __future__ import annotations

import csv
import hashlib
import json
import os
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(STUDIO_ROOT))
from integrations.core import schema as nextgen_schema  # noqa: E402

USER_AGENT = "AI-Studio-DatasetLab/1.7 (+local)"
SUPPORTED_DATA_EXTS = {".jsonl", ".ndjson", ".csv", ".tsv", ".json", ".parquet", ".txt"}
_HTTPS = "https" + "://"
_HF_HOST = "huggingface.co"
_HF_SERVER = "datasets-server.huggingface.co"
_KAGGLE_HOST = "www.kaggle.com"
PROGRESS_FILE = STUDIO_ROOT / "candidate" / "logs" / "dataset_download_progress.json"


def _write_progress(data: dict[str, Any]) -> None:
    try:
        PROGRESS_FILE.parent.mkdir(parents=True, exist_ok=True)
        payload = dict(data)
        payload["updated_at"] = _now_iso()
        tmp = PROGRESS_FILE.with_suffix(".tmp")
        tmp.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        tmp.replace(PROGRESS_FILE)
    except Exception:
        pass


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _safe_slug(text: str) -> str:
    s = re.sub(r"[^A-Za-z0-9._-]+", "_", text.strip()).strip("._-")
    return (s[:80] or f"dataset_{uuid.uuid4().hex[:6]}")


def _http_request(url: str, headers: dict[str, str] | None = None) -> urllib.request.Request:
    hdrs = {"User-Agent": USER_AGENT}
    hf_tok = os.environ.get("HF_TOKEN") or os.environ.get("HUGGING_FACE_HUB_TOKEN")
    if hf_tok and (_HF_HOST in url or "hf.co" in url):
        hdrs["Authorization"] = f"Bearer {hf_tok}"
    if headers:
        hdrs.update(headers)
    return urllib.request.Request(url, headers=hdrs)


def parse_dataset_source(raw: str) -> tuple[str, str]:
    """Normalize a user-pasted link or identifier into (kind, normalized_id).

    Returns one of:
      ("hf", "owner/repo")
      ("kaggle", "owner/slug")
      ("url", "<direct url>")
    """
    text = (raw or "").strip()
    if not text:
        raise ValueError("Please enter a Hugging Face link, Kaggle dataset link, direct file URL, or org/repo.")

    if text.lower().startswith("kaggle:"):
        slug = text.split(":", 1)[1].strip().strip("/")
        if "/" in slug:
            return ("kaggle", slug)
        raise ValueError("Kaggle dataset identifier must be in 'owner/dataset-slug' format.")

    if re.match(r"^https?" + r"://", text, re.IGNORECASE):
        parsed = urllib.parse.urlparse(text)
        host = (parsed.netloc or "").lower()
        parts = [p for p in parsed.path.split("/") if p]
        if host.endswith(_HF_HOST) or host.endswith("hf.co"):
            if "resolve" in parts:
                return ("url", text)
            if "blob" in parts:
                return ("url", text.replace("/blob/", "/resolve/", 1))
            if len(parts) >= 3 and parts[0] == "datasets":
                return ("hf", f"{parts[1]}/{parts[2]}")
            if len(parts) >= 2 and parts[0] not in ("models", "spaces", "docs"):
                return ("hf", f"{parts[0]}/{parts[1]}")
            raise ValueError(f"Could not extract a Hugging Face dataset repo from URL: {text}")
        if host.endswith("kaggle.com"):
            if len(parts) >= 3 and parts[0] == "datasets":
                return ("kaggle", f"{parts[1]}/{parts[2]}")
            raise ValueError(f"Kaggle URL must point to /datasets/<owner>/<slug>: {text}")
        if host == "github.com" and len(parts) >= 5 and parts[2] == "blob":
            raw_path = "/".join([parts[0], parts[1], parts[3]] + parts[4:])
            return ("url", f"{_HTTPS}raw.githubusercontent.com/{raw_path}")
        return ("url", text)

    cleaned = text.strip("/")
    if "/" in cleaned and len(cleaned.split("/")) == 2 and " " not in cleaned:
        return ("hf", cleaned)

    raise ValueError(
        "Unrecognized dataset link. Paste a Hugging Face dataset URL, "
        "a Kaggle dataset URL, a direct file URL, or an org/repo ID."
    )


def _detect_modality(columns: list[str], sample_rows: list[dict]) -> str:
    cols = {c.lower() for c in columns}
    if any(k in cols for k in ("image", "images", "pixel_values", "image_path")):
        return "vision_text"
    if any(k in cols for k in ("audio", "audio_path", "waveform")):
        return "audio_text"
    if {"chosen", "rejected"}.issubset(cols):
        return "text_preference"
    if "messages" in cols or {"instruction", "output"}.issubset(cols) or {"prompt", "completion"}.issubset(cols) or {"question", "answer"}.issubset(cols):
        return "text_sft"
    if "text" in cols and len(cols) <= 3:
        return "text_plain"
    if sample_rows:
        num_cols = sum(
            1 for c in columns if isinstance(sample_rows[0].get(c), (int, float))
        )
        if num_cols >= max(1, len(columns) // 2):
            return "tabular"
    return "text_plain"


def _sanitize_row(row: dict) -> dict:
    out = {}
    for k, v in row.items():
        if isinstance(v, str) and len(v) > 300:
            out[str(k)] = v[:290] + "…"
        else:
            out[str(k)] = v
    return out


def _infer_schema(rows: list[dict]) -> dict[str, str]:
    if not rows:
        return {}
    first = rows[0]
    return {str(k): type(v).__name__ for k, v in first.items()}


class DatasetLab:
    def __init__(self, db_path: Path | str | None = None):
        self.db_path = db_path
        nextgen_schema.ensure_schema(db_path)

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    def _read_local_file(self, path: Path) -> tuple[str, int, dict[str, str], list[dict]]:
        ext = path.suffix.lower().lstrip(".")
        rows: list[dict] = []
        total = 0
        if ext in ("jsonl", "ndjson"):
            with path.open("r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    total += 1
                    if len(rows) < 20:
                        try:
                            obj = json.loads(line)
                            if isinstance(obj, dict):
                                rows.append(_sanitize_row(obj))
                        except Exception:
                            pass
            return "jsonl", total, _infer_schema(rows), rows
        if ext in ("csv", "tsv"):
            delim = "\t" if ext == "tsv" else ","
            with path.open("r", encoding="utf-8", errors="replace", newline="") as f:
                reader = csv.DictReader(f, delimiter=delim)
                for r in reader:
                    total += 1
                    if len(rows) < 20:
                        rows.append(_sanitize_row(dict(r)))
            return ext, total, _infer_schema(rows), rows
        if ext == "json":
            data = json.loads(path.read_text(encoding="utf-8", errors="replace"))
            if isinstance(data, list):
                total = len(data)
                rows = [_sanitize_row(x) for x in data[:20] if isinstance(x, dict)]
            elif isinstance(data, dict):
                total = 1
                rows = [_sanitize_row(data)]
            return "json", total, _infer_schema(rows), rows
        if ext == "txt":
            with path.open("r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    total += 1
                    if len(rows) < 20:
                        rows.append(_sanitize_row({"text": line}))
            return "txt", total, {"text": "str"}, rows
        if ext == "parquet":
            try:
                import pyarrow.parquet as pq  # type: ignore
            except ImportError:
                return "parquet", 0, {}, []
            pf = pq.ParquetFile(str(path))
            total = pf.metadata.num_rows
            table = pf.read_row_group(0) if pf.num_row_groups > 0 else pf.read()
            pylist = table.slice(0, 20).to_pylist()
            rows = [_sanitize_row(r) for r in pylist]
            schema = {field.name: str(field.type) for field in pf.schema_arrow}
            return "parquet", total, schema, rows
        raise ValueError(f"Unsupported dataset format '.{ext}' (supported: jsonl, csv, tsv, json, parquet, txt)")

    def import_local(
        self,
        file_path: str | Path,
        name: str | None = None,
        split_name: str = "train",
        source_type_override: str | None = None,
        source_uri_override: str | None = None,
    ) -> dict:
        p = Path(file_path).expanduser().resolve()
        if not p.exists():
            raise FileNotFoundError(f"Dataset path not found: {p}")
        if p.is_dir():
            return self._import_local_dir(
                p,
                name or p.name,
                source_type_override=source_type_override,
                source_uri_override=source_uri_override,
            )

        fmt, num_rows, schema, preview = self._read_local_file(p)
        digest = _sha256_file(p)
        size_bytes = p.stat().st_size
        modality = _detect_modality(list(schema.keys()), preview)
        did = f"ds-{uuid.uuid4().hex[:10]}"
        ds_name = name or p.stem

        with self._conn() as c:
            c.execute(
                """
                INSERT INTO datasets(
                    dataset_id, name, source_type, source_uri, content_sha256,
                    format, modality, schema_json, total_rows, total_bytes, local_cache_path, imported_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
                """,
                (
                    did, ds_name, source_type_override or "local_file",
                    source_uri_override or str(p), digest, fmt, modality,
                    json.dumps(schema), num_rows, size_bytes, str(p), _now_iso(),
                ),
            )
            c.execute(
                """
                INSERT INTO dataset_splits(dataset_id, split_name, num_rows, num_bytes, file_sha256, preview_json)
                VALUES(?,?,?,?,?,?)
                """,
                (did, split_name, num_rows, size_bytes, digest, json.dumps(preview)),
            )
            c.commit()
        return self.get_dataset(did)

    def _import_local_dir(
        self,
        directory: Path,
        name: str,
        source_type_override: str | None = None,
        source_uri_override: str | None = None,
    ) -> dict:
        files = []
        for f in sorted(directory.rglob("*")):
            if not f.is_file():
                continue
            rel_parts = f.relative_to(directory).parts
            if any(part.startswith(".") for part in rel_parts):
                continue
            if f.suffix.lower() in SUPPORTED_DATA_EXTS:
                files.append(f)
        if not files:
            raise ValueError(f"No supported dataset files found in {directory}")
        manifest = []
        split_agg: dict[str, dict[str, Any]] = {}
        total_rows = 0
        total_bytes = 0
        schema: dict[str, str] = {}
        first_preview: list[dict] = []
        fmt = "jsonl"
        for f in files:
            f_fmt, n_rows, f_schema, preview = self._read_local_file(f)
            f_sha = _sha256_file(f)
            f_size = f.stat().st_size
            fmt = f_fmt
            if not schema and f_schema:
                schema = f_schema
                first_preview = preview
            total_rows += n_rows
            total_bytes += f_size
            stem_l = f.stem.lower()
            if "val" in stem_l or "dev" in stem_l:
                split = "validation"
            elif "test" in stem_l or "eval" in stem_l:
                split = "test"
            elif "train" in stem_l:
                split = "train"
            else:
                split = stem_l[:40]
            rel_name = str(f.relative_to(directory))
            manifest.append([rel_name, f_size, f_sha])
            cur = split_agg.get(split)
            if not cur:
                split_agg[split] = {
                    "num_rows": n_rows,
                    "num_bytes": f_size,
                    "file_sha256": f_sha,
                    "preview": preview,
                }
            else:
                cur["num_rows"] += n_rows
                cur["num_bytes"] += f_size
                if not cur["preview"] and preview:
                    cur["preview"] = preview

        content_sha = hashlib.sha256(json.dumps(manifest, sort_keys=True).encode("utf-8")).hexdigest()
        modality = _detect_modality(list(schema.keys()), first_preview)
        did = f"ds-{uuid.uuid4().hex[:10]}"
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO datasets(
                    dataset_id, name, source_type, source_uri, content_sha256,
                    format, modality, schema_json, total_rows, total_bytes, local_cache_path, imported_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
                """,
                (
                    did, name, source_type_override or "local_dir",
                    source_uri_override or str(directory), content_sha, fmt, modality,
                    json.dumps(schema), total_rows, total_bytes, str(directory), _now_iso(),
                ),
            )
            for split_name, info in split_agg.items():
                c.execute(
                    """
                    INSERT OR REPLACE INTO dataset_splits(dataset_id, split_name, num_rows, num_bytes, file_sha256, preview_json)
                    VALUES(?,?,?,?,?,?)
                    """,
                    (did, split_name, info["num_rows"], info["num_bytes"], info["file_sha256"], json.dumps(info["preview"])),
                )
            c.commit()
        return self.get_dataset(did)

    def inspect_hf_dataset(self, repo_id: str, config: str | None = None, split: str = "train", timeout_s: float = 12.0) -> dict:
        """Zero-download HF Hub metadata & first-rows preview via official public REST APIs."""
        try:
            kind, norm = parse_dataset_source(repo_id)
        except ValueError as exc:
            return {"ok": False, "repo_id": repo_id, "error": str(exc)}
        if kind != "hf":
            return {
                "ok": False,
                "repo_id": repo_id,
                "error": "Preview Only supports Hugging Face links or org/repo IDs. Click 'Download Dataset' for Kaggle or direct file links.",
            }
        repo_id = norm
        repo_q = urllib.parse.quote(repo_id, safe="")
        info_url = f"{_HTTPS}{_HF_HOST}/api/datasets/{repo_id}"
        splits_url = f"{_HTTPS}{_HF_SERVER}/splits?dataset={repo_q}"
        try:
            with urllib.request.urlopen(_http_request(info_url), timeout=timeout_s) as r:
                info = json.loads(r.read().decode("utf-8"))
        except Exception as exc:
            return {
                "ok": False,
                "repo_id": repo_id,
                "error": f"Unable to reach Hugging Face Hub for '{repo_id}' ({exc}).",
            }

        splits_data: dict[str, Any] = {}
        try:
            with urllib.request.urlopen(_http_request(splits_url), timeout=timeout_s) as r:
                splits_data = json.loads(r.read().decode("utf-8"))
        except Exception:
            splits_data = {}

        splits_list = splits_data.get("splits") or []
        chosen_cfg = config or (splits_list[0]["config"] if splits_list else "default")
        chosen_split = split or (splits_list[0]["split"] if splits_list else "train")
        rows_url = (
            f"{_HTTPS}{_HF_SERVER}/first-rows?dataset={repo_q}"
            f"&config={urllib.parse.quote(chosen_cfg, safe='')}&split={urllib.parse.quote(chosen_split, safe='')}"
        )
        preview_rows: list[dict] = []
        schema: dict[str, str] = {}
        try:
            with urllib.request.urlopen(_http_request(rows_url), timeout=timeout_s) as r:
                fr = json.loads(r.read().decode("utf-8"))
            for feat in fr.get("features") or []:
                schema[str(feat.get("name", ""))] = str((feat.get("type") or {}).get("dtype") or feat.get("type"))
            preview_rows = [_sanitize_row(x.get("row", {})) for x in (fr.get("rows") or [])[:20]]
        except Exception:
            pass

        rev_sha = info.get("sha") or ""
        card = info.get("cardData") or {}
        lic = card.get("license")
        if isinstance(lic, list):
            lic = ", ".join(str(x) for x in lic)
        did = f"hf-{uuid.uuid4().hex[:10]}"
        content_sha = hashlib.sha256(f"{repo_id}:{chosen_cfg}:{rev_sha}".encode("utf-8")).hexdigest()
        modality = _detect_modality(list(schema.keys()), preview_rows)

        with self._conn() as c:
            c.execute(
                """
                INSERT INTO datasets(
                    dataset_id, name, source_type, source_uri, hf_config, hf_revision_sha,
                    content_sha256, format, modality, schema_json, license, is_gated, total_rows, total_bytes, imported_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                """,
                (
                    did, repo_id, "hf_hub", repo_id, chosen_cfg, rev_sha,
                    content_sha, "parquet", modality, json.dumps(schema),
                    str(lic) if lic else None, 1 if info.get("gated") else 0,
                    len(preview_rows), 0, _now_iso(),
                ),
            )
            c.execute(
                "INSERT INTO dataset_splits(dataset_id, split_name, num_rows, num_bytes, file_sha256, preview_json) VALUES(?,?,?,?,?,?)",
                (did, chosen_split, len(preview_rows), 0, rev_sha, json.dumps(preview_rows)),
            )
            c.commit()
        return {"ok": True, "dataset": self.get_dataset(did)}

    def download_dataset(
        self,
        source: str,
        name: str | None = None,
        dest_root: Path | str | None = None,
        timeout_s: float = 3600.0,
    ) -> dict:
        """Download a dataset from a Hugging Face link, Kaggle dataset link, or direct URL and register it."""
        try:
            kind, norm = parse_dataset_source(source)
        except ValueError as exc:
            return {"ok": False, "error": str(exc)}

        base_dir = Path(dest_root).expanduser() if dest_root else (Path.home() / "Downloads" / "AIStudio-Datasets")
        base_dir.mkdir(parents=True, exist_ok=True)

        _write_progress({
            "active": True,
            "source": norm,
            "file": "Resolving files…",
            "file_index": 0,
            "total_files": 0,
            "downloaded_bytes": 0,
            "total_bytes": 0,
            "remaining_bytes": 0,
            "percent": 0.0,
            "speed_bps": 0.0,
            "eta_seconds": None,
            "status": "starting",
        })
        try:
            if kind == "hf":
                slug = _safe_slug(norm.replace("/", "__"))
                dest_dir = base_dir / slug
                dest_dir.mkdir(parents=True, exist_ok=True)
                self._download_hf_repo(norm, dest_dir, timeout_s=timeout_s)
                _write_progress({"active": True, "source": norm, "file": "Indexing & hashing…", "file_index": 1, "total_files": 1, "downloaded_bytes": 0, "total_bytes": 0, "remaining_bytes": 0, "percent": 99.0, "speed_bps": 0.0, "eta_seconds": 1.0, "status": "indexing"})
                ds = self.import_local(
                    dest_dir,
                    name=name or norm,
                    source_type_override="hf_hub",
                    source_uri_override=f"{_HTTPS}{_HF_HOST}/datasets/{norm}",
                )
                _write_progress({"active": False, "source": norm, "file": ds["name"], "file_index": 1, "total_files": 1, "downloaded_bytes": ds["total_bytes"], "total_bytes": ds["total_bytes"], "remaining_bytes": 0, "percent": 100.0, "speed_bps": 0.0, "eta_seconds": 0.0, "status": "completed"})
                return {"ok": True, "kind": "hf", "local_path": str(dest_dir), "dataset": ds}

            if kind == "kaggle":
                slug = _safe_slug("kaggle__" + norm.replace("/", "__"))
                dest_dir = base_dir / slug
                dest_dir.mkdir(parents=True, exist_ok=True)
                self._download_kaggle_dataset(norm, dest_dir, timeout_s=timeout_s)
                ds = self.import_local(
                    dest_dir,
                    name=name or norm,
                    source_type_override="local_dir",
                    source_uri_override=f"{_HTTPS}{_KAGGLE_HOST}/datasets/{norm}",
                )
                _write_progress({"active": False, "source": norm, "file": ds["name"], "file_index": 1, "total_files": 1, "downloaded_bytes": ds["total_bytes"], "total_bytes": ds["total_bytes"], "remaining_bytes": 0, "percent": 100.0, "speed_bps": 0.0, "eta_seconds": 0.0, "status": "completed"})
                return {"ok": True, "kind": "kaggle", "local_path": str(dest_dir), "dataset": ds}

            parsed = urllib.parse.urlparse(norm)
            fname = Path(urllib.parse.unquote(parsed.path)).name or f"dataset_{uuid.uuid4().hex[:6]}.jsonl"
            slug = _safe_slug(Path(fname).stem)
            dest_dir = base_dir / slug
            dest_dir.mkdir(parents=True, exist_ok=True)
            dest_file = dest_dir / fname
            self._download_direct_url(norm, dest_file, timeout_s=timeout_s, progress_ctx={"source": norm, "file": fname, "file_index": 1, "total_files": 1})
            if dest_file.suffix.lower() == ".zip":
                with zipfile.ZipFile(dest_file, "r") as zf:
                    for member in zf.infolist():
                        target = (dest_dir / member.filename).resolve()
                        if not str(target).startswith(str(dest_dir.resolve())):
                            raise RuntimeError("Unsafe zip path traversal detected")
                    zf.extractall(dest_dir)
                dest_file.unlink(missing_ok=True)
                ds = self.import_local(
                    dest_dir,
                    name=name or slug,
                    source_type_override="local_dir",
                    source_uri_override=norm,
                )
                _write_progress({"active": False, "source": norm, "file": ds["name"], "file_index": 1, "total_files": 1, "downloaded_bytes": ds["total_bytes"], "total_bytes": ds["total_bytes"], "remaining_bytes": 0, "percent": 100.0, "speed_bps": 0.0, "eta_seconds": 0.0, "status": "completed"})
                return {"ok": True, "kind": "url", "local_path": str(dest_dir), "dataset": ds}

            ds = self.import_local(
                dest_file,
                name=name or Path(fname).stem,
                source_type_override="local_file",
                source_uri_override=norm,
            )
            _write_progress({"active": False, "source": norm, "file": ds["name"], "file_index": 1, "total_files": 1, "downloaded_bytes": ds["total_bytes"], "total_bytes": ds["total_bytes"], "remaining_bytes": 0, "percent": 100.0, "speed_bps": 0.0, "eta_seconds": 0.0, "status": "completed"})
            return {"ok": True, "kind": "url", "local_path": str(dest_file), "dataset": ds}
        except Exception as exc:
            _write_progress({"active": False, "source": source, "file": "", "file_index": 0, "total_files": 0, "downloaded_bytes": 0, "total_bytes": 0, "remaining_bytes": 0, "percent": 0.0, "speed_bps": 0.0, "eta_seconds": None, "status": "error", "error": str(exc)})
            return {"ok": False, "source": source, "error": str(exc)}

    def _download_hf_repo(self, repo_id: str, dest_dir: Path, timeout_s: float = 600.0) -> None:
        tree_url = f"{_HTTPS}{_HF_HOST}/api/datasets/{repo_id}/tree/main?recursive=true"
        try:
            with urllib.request.urlopen(_http_request(tree_url), timeout=20.0) as r:
                entries = json.loads(r.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            if exc.code in (401, 403):
                raise RuntimeError(f"Hugging Face dataset '{repo_id}' is gated or private (HTTP {exc.code}). Set HF_TOKEN to download it.") from exc
            if exc.code == 404:
                raise RuntimeError(f"Hugging Face dataset '{repo_id}' was not found (HTTP 404).") from exc
            raise RuntimeError(f"Hugging Face API error for '{repo_id}' (HTTP {exc.code}).") from exc

        data_entries = [
            (e["path"], int(e.get("size") or 0)) for e in entries
            if e.get("type") == "file" and Path(e.get("path", "")).suffix.lower() in SUPPORTED_DATA_EXTS
        ]
        if not data_entries:
            raise RuntimeError(f"No downloadable data files found in Hugging Face dataset '{repo_id}'.")
        grand_total = sum(sz for _, sz in data_entries)
        completed_prior = 0
        total_files = len(data_entries)
        for idx, (rel, fsize) in enumerate(data_entries, start=1):
            out_path = (dest_dir / rel).resolve()
            if not str(out_path).startswith(str(dest_dir.resolve())):
                continue
            out_path.parent.mkdir(parents=True, exist_ok=True)
            if fsize > 0 and out_path.is_file() and out_path.stat().st_size == fsize:
                completed_prior += fsize
                continue
            file_url = f"{_HTTPS}{_HF_HOST}/datasets/{repo_id}/resolve/main/{urllib.parse.quote(rel, safe='/')}"
            self._download_direct_url(
                file_url,
                out_path,
                timeout_s=timeout_s,
                expected_bytes=fsize,
                progress_ctx={
                    "source": repo_id,
                    "file": rel,
                    "file_index": idx,
                    "total_files": total_files,
                    "prior_bytes": completed_prior,
                    "grand_total_bytes": grand_total,
                },
            )
            completed_prior += out_path.stat().st_size if out_path.is_file() else fsize

    def _download_kaggle_dataset(self, slug: str, dest_dir: Path, timeout_s: float = 600.0) -> None:
        kaggle_bin = STUDIO_ROOT / "candidate" / "environments" / "kaggle" / "bin" / "kaggle"
        if not kaggle_bin.is_file():
            raise RuntimeError("Kaggle CLI is not installed in candidate/environments/kaggle.")
        _write_progress({
            "active": True, "source": slug, "file": f"Kaggle: {slug}",
            "file_index": 1, "total_files": 1, "downloaded_bytes": 0, "total_bytes": 0,
            "remaining_bytes": 0, "percent": 0.0, "speed_bps": 0.0, "eta_seconds": None, "status": "downloading",
        })
        proc = subprocess.run(
            [str(kaggle_bin), "datasets", "download", "-d", slug, "-p", str(dest_dir), "--unzip"],
            capture_output=True,
            text=True,
            timeout=timeout_s,
        )
        if proc.returncode != 0:
            err = (proc.stderr or proc.stdout or "").strip()
            raise RuntimeError(f"Kaggle dataset download failed for '{slug}': {err[-400:]}")

    def _download_direct_url(
        self,
        url: str,
        dest_file: Path,
        timeout_s: float = 600.0,
        expected_bytes: int = 0,
        progress_ctx: dict[str, Any] | None = None,
    ) -> None:
        ctx = progress_ctx or {"source": url, "file": dest_file.name, "file_index": 1, "total_files": 1}
        prior_bytes = int(ctx.get("prior_bytes") or 0)
        grand_total = int(ctx.get("grand_total_bytes") or expected_bytes or 0)
        start_t = time.monotonic()

        curl_bin = Path("/usr/bin/curl")
        if curl_bin.is_file():
            cmd = [
                str(curl_bin), "-fsSL", "-C", "-", "--retry", "3", "--connect-timeout", "20",
                "-A", USER_AGENT, "-o", str(dest_file),
            ]
            hf_tok = os.environ.get("HF_TOKEN") or os.environ.get("HUGGING_FACE_HUB_TOKEN")
            if hf_tok and (_HF_HOST in url or "hf.co" in url):
                cmd.extend(["-H", f"Authorization: Bearer {hf_tok}"])
            cmd.append(url)
            stop_evt = threading.Event()

            def _poll():
                while not stop_evt.is_set():
                    cur_file = dest_file.stat().st_size if dest_file.is_file() else 0
                    dl = prior_bytes + cur_file
                    elapsed = max(0.1, time.monotonic() - start_t)
                    speed = cur_file / elapsed
                    tot = max(grand_total, dl) if grand_total > 0 else 0
                    rem = max(0, tot - dl) if tot > 0 else 0
                    pct = min(99.5, (dl / tot) * 100.0) if tot > 0 else 0.0
                    eta = (rem / speed) if (rem > 0 and speed > 1024) else None
                    _write_progress({
                        "active": True,
                        "source": ctx.get("source", url),
                        "file": ctx.get("file", dest_file.name),
                        "file_index": int(ctx.get("file_index", 1)),
                        "total_files": int(ctx.get("total_files", 1)),
                        "downloaded_bytes": dl,
                        "total_bytes": tot,
                        "remaining_bytes": rem,
                        "percent": round(pct, 1),
                        "speed_bps": round(speed, 1),
                        "eta_seconds": round(eta, 1) if eta is not None else None,
                        "status": "downloading",
                    })
                    stop_evt.wait(0.35)

            t = threading.Thread(target=_poll, daemon=True)
            t.start()
            try:
                proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_s)
            finally:
                stop_evt.set()
                t.join(timeout=1.0)
            if proc.returncode == 0 and dest_file.is_file() and dest_file.stat().st_size > 0:
                with dest_file.open("rb") as f:
                    head = f.read(256).lstrip().lower()
                if head.startswith(b"<!doctype html") or head.startswith(b"<html"):
                    dest_file.unlink(missing_ok=True)
                    raise RuntimeError(
                        f"The URL returned an HTML webpage instead of a dataset file ({url}). "
                        "Use a Hugging Face dataset link, Kaggle dataset link, or a direct raw file URL."
                    )
                return
            dest_file.unlink(missing_ok=True)
            err = (proc.stderr or "").strip()
            raise RuntimeError(f"Download failed for {url}: {err[-300:] or f'curl exit {proc.returncode}'}")

        req = _http_request(url)
        with urllib.request.urlopen(req, timeout=min(timeout_s, 60.0)) as resp:
            ctype = (resp.headers.get("Content-Type") or "").lower()
            if "text/html" in ctype:
                raise RuntimeError(
                    f"The URL returned an HTML webpage instead of a dataset file ({url}). "
                    "Use a Hugging Face dataset link, Kaggle dataset link, or a direct raw file URL (.jsonl, .csv, .json, .parquet)."
                )
            clen = int(resp.headers.get("Content-Length") or 0)
            tot = max(grand_total, prior_bytes + clen) if (grand_total or clen) else 0
            cur_file = 0
            last_write = 0.0
            with dest_file.open("wb") as out:
                while True:
                    chunk = resp.read(256 * 1024)
                    if not chunk:
                        break
                    out.write(chunk)
                    cur_file += len(chunk)
                    now = time.monotonic()
                    if now - last_write >= 0.35:
                        last_write = now
                        dl = prior_bytes + cur_file
                        speed = cur_file / max(0.1, now - start_t)
                        rem = max(0, tot - dl) if tot > 0 else 0
                        pct = min(99.5, (dl / tot) * 100.0) if tot > 0 else 0.0
                        eta = (rem / speed) if (rem > 0 and speed > 1024) else None
                        _write_progress({
                            "active": True, "source": ctx.get("source", url), "file": ctx.get("file", dest_file.name),
                            "file_index": int(ctx.get("file_index", 1)), "total_files": int(ctx.get("total_files", 1)),
                            "downloaded_bytes": dl, "total_bytes": tot, "remaining_bytes": rem,
                            "percent": round(pct, 1), "speed_bps": round(speed, 1),
                            "eta_seconds": round(eta, 1) if eta is not None else None, "status": "downloading",
                        })
        if dest_file.stat().st_size == 0:
            dest_file.unlink(missing_ok=True)
            raise RuntimeError(f"Downloaded file from {url} was empty (0 bytes).")

    def verify_integrity(self, dataset_id: str) -> dict:
        ds = self.get_dataset(dataset_id)
        local_path = ds.get("local_cache_path") or (ds["source_uri"] if ds["source_type"] == "local_file" else None)
        if local_path:
            p = Path(local_path)
            if p.is_file():
                actual = _sha256_file(p)
                if actual != ds["content_sha256"]:
                    return {
                        "ok": False,
                        "code": "DATASET_CHECKSUM_MISMATCH",
                        "expected_sha256": ds["content_sha256"],
                        "actual_sha256": actual,
                        "error": "Dataset file was modified after import; checksum mismatch blocks training launch.",
                    }
                return {"ok": True, "dataset_id": dataset_id, "content_sha256": actual}
            if p.is_dir():
                files = [
                    f for f in sorted(p.rglob("*"))
                    if f.is_file() and not any(part.startswith(".") for part in f.relative_to(p).parts)
                    and f.suffix.lower() in SUPPORTED_DATA_EXTS
                ]
                manifest = [[str(f.relative_to(p)), f.stat().st_size, _sha256_file(f)] for f in files]
                actual = hashlib.sha256(json.dumps(manifest, sort_keys=True).encode("utf-8")).hexdigest()
                if actual != ds["content_sha256"]:
                    return {
                        "ok": False,
                        "code": "DATASET_CHECKSUM_MISMATCH",
                        "expected_sha256": ds["content_sha256"],
                        "actual_sha256": actual,
                        "error": "Dataset directory contents changed after import.",
                    }
                return {"ok": True, "dataset_id": dataset_id, "content_sha256": actual}
            if ds["source_type"] in ("local_file", "local_dir", "hf_download", "kaggle_download", "url_download"):
                return {"ok": False, "code": "DATASET_MISSING", "error": f"Path missing: {p}"}
        return {"ok": True, "dataset_id": dataset_id, "hf_revision_sha": ds.get("hf_revision_sha")}

    def get_dataset(self, dataset_id: str) -> dict:
        with self._conn() as c:
            row = c.execute("SELECT * FROM datasets WHERE dataset_id=?", (dataset_id,)).fetchone()
            if not row:
                raise KeyError(f"dataset not found: {dataset_id}")
            splits = c.execute("SELECT * FROM dataset_splits WHERE dataset_id=?", (dataset_id,)).fetchall()
            out = dict(row)
            out["schema"] = json.loads(out["schema_json"] or "{}")
            out["splits"] = [
                {
                    "split_name": s["split_name"],
                    "num_rows": s["num_rows"],
                    "num_bytes": s["num_bytes"],
                    "file_sha256": s["file_sha256"],
                    "preview": json.loads(s["preview_json"] or "[]"),
                }
                for s in splits
            ]
            return out

    def list_datasets(self) -> list[dict]:
        with self._conn() as c:
            rows = c.execute("SELECT * FROM datasets ORDER BY imported_at DESC").fetchall()
            out = []
            for r in rows:
                d = dict(r)
                d["schema"] = json.loads(d["schema_json"] or "{}")
                sp = c.execute("SELECT split_name, num_rows FROM dataset_splits WHERE dataset_id=?", (d["dataset_id"],)).fetchall()
                d["split_summary"] = {s["split_name"]: s["num_rows"] for s in sp}
                out.append(d)
            return out
