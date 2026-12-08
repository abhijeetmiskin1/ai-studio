#!/usr/bin/env python3
"""AI Studio Dataset Lab: Hugging Face Hub metadata/preview + Local Import & Provenance.

- Zero-download HF Hub inspection via HfApi/REST + Dataset Viewer API.
- Local import for JSONL, CSV, JSON, and Parquet (when pyarrow is available).
- Streaming 1 MiB SHA-256 provenance, modality classification, split detection,
  20-row sanitized preview, and pre-launch tamper detection (`DATASET_CHECKSUM_MISMATCH`).
- Strictly prohibits `trust_remote_code=True` and `pickle`.
"""
from __future__ import annotations

import csv
import hashlib
import json
import sys
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(STUDIO_ROOT))
from integrations.core import schema as nextgen_schema  # noqa: E402


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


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
                        obj = json.loads(line)
                        if isinstance(obj, dict):
                            rows.append(_sanitize_row(obj))
            return "jsonl", total, _infer_schema(rows), rows
        if ext == "csv":
            with path.open("r", encoding="utf-8", errors="replace", newline="") as f:
                reader = csv.DictReader(f)
                for r in reader:
                    total += 1
                    if len(rows) < 20:
                        rows.append(_sanitize_row(dict(r)))
            return "csv", total, _infer_schema(rows), rows
        if ext == "json":
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, list):
                total = len(data)
                rows = [_sanitize_row(x) for x in data[:20] if isinstance(x, dict)]
            elif isinstance(data, dict):
                total = 1
                rows = [_sanitize_row(data)]
            return "json", total, _infer_schema(rows), rows
        if ext == "parquet":
            try:
                import pyarrow.parquet as pq  # type: ignore
            except ImportError as exc:
                raise RuntimeError("Parquet import requires pyarrow (pip install pyarrow)") from exc
            pf = pq.ParquetFile(str(path))
            total = pf.metadata.num_rows
            table = pf.read_row_group(0) if pf.num_row_groups > 0 else pf.read()
            pylist = table.slice(0, 20).to_pylist()
            rows = [_sanitize_row(r) for r in pylist]
            schema = {field.name: str(field.type) for field in pf.schema_arrow}
            return "parquet", total, schema, rows
        raise ValueError(f"Unsupported dataset format '.{ext}' (supported: jsonl, csv, json, parquet)")

    def import_local(self, file_path: str | Path, name: str | None = None, split_name: str = "train") -> dict:
        p = Path(file_path).expanduser().resolve()
        if not p.exists():
            raise FileNotFoundError(f"Dataset path not found: {p}")
        if p.is_dir():
            return self._import_local_dir(p, name or p.name)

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
                (did, ds_name, "local_file", str(p), digest, fmt, modality, json.dumps(schema), num_rows, size_bytes, str(p), _now_iso()),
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

    def _import_local_dir(self, directory: Path, name: str) -> dict:
        supported = {".jsonl", ".ndjson", ".csv", ".json", ".parquet"}
        files = sorted(f for f in directory.iterdir() if f.is_file() and f.suffix.lower() in supported)
        if not files:
            raise ValueError(f"No supported dataset files found in {directory}")
        manifest = []
        splits = []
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
            if not schema:
                schema = f_schema
                first_preview = preview
            total_rows += n_rows
            total_bytes += f_size
            split = f.stem.lower()
            if "val" in split:
                split = "validation"
            elif "test" in split:
                split = "test"
            elif "train" in split:
                split = "train"
            manifest.append([f.name, f_size, f_sha])
            splits.append((split, n_rows, f_size, f_sha, preview))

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
                (did, name, "local_dir", str(directory), content_sha, fmt, modality, json.dumps(schema), total_rows, total_bytes, str(directory), _now_iso()),
            )
            for split_name, n_rows, f_size, f_sha, preview in splits:
                c.execute(
                    """
                    INSERT OR REPLACE INTO dataset_splits(dataset_id, split_name, num_rows, num_bytes, file_sha256, preview_json)
                    VALUES(?,?,?,?,?,?)
                    """,
                    (did, split_name, n_rows, f_size, f_sha, json.dumps(preview)),
                )
            c.commit()
        return self.get_dataset(did)

    def inspect_hf_dataset(self, repo_id: str, config: str | None = None, split: str = "train", timeout_s: float = 8.0) -> dict:
        """Zero-download HF Hub metadata & first-rows preview via official public REST APIs."""
        repo_q = urllib.parse.quote(repo_id, safe="")
        info_url = f"https://huggingface.co/api/datasets/{repo_id}"
        splits_url = f"https://datasets-server.huggingface.co/splits?dataset={repo_q}"
        try:
            with urllib.request.urlopen(info_url, timeout=timeout_s) as r:
                info = json.loads(r.read().decode("utf-8"))
            with urllib.request.urlopen(splits_url, timeout=timeout_s) as r:
                splits_data = json.loads(r.read().decode("utf-8"))
        except Exception as exc:
            return {
                "ok": False,
                "repo_id": repo_id,
                "error": f"Unable to reach Hugging Face Hub ({exc}). Local dataset import remains available offline.",
            }

        splits_list = splits_data.get("splits") or []
        chosen_cfg = config or (splits_list[0]["config"] if splits_list else "default")
        chosen_split = split or (splits_list[0]["split"] if splits_list else "train")
        rows_url = (
            f"https://datasets-server.huggingface.co/first-rows?dataset={repo_q}"
            f"&config={urllib.parse.quote(chosen_cfg, safe='')}&split={urllib.parse.quote(chosen_split, safe='')}"
        )
        preview_rows: list[dict] = []
        schema: dict[str, str] = {}
        try:
            with urllib.request.urlopen(rows_url, timeout=timeout_s) as r:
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

    def verify_integrity(self, dataset_id: str) -> dict:
        ds = self.get_dataset(dataset_id)
        if ds["source_type"] == "local_file":
            p = Path(ds["source_uri"])
            if not p.is_file():
                return {"ok": False, "code": "DATASET_MISSING", "error": f"File missing: {p}"}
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
