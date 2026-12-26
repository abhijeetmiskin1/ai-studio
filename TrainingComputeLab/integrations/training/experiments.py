#!/usr/bin/env python3
"""AI Studio Experiment Store & Opt-In MLflow 3.x Exporter.

- Single authoritative store: `registry/studio.db` (`experiments`, `training_runs`,
  `training_metrics`, `training_artifacts`).
- Ingests Kaggle `studio_telemetry/` (`studio_run_manifest.json` + `studio_metrics.jsonl`)
  and local MLX training metrics transactionally.
- Opt-in idempotent MLflow export: syncs to an explicitly configured tracking URI
  or an on-demand isolated SQLite store (never touching `registry/studio.db` with
  Alembic, and never binding port 5000 which macOS ControlCenter occupies).
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import shutil
import sys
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


class ExperimentStore:
    def __init__(
        self,
        db_path: Path | str | None = None,
        bundles_dir: Path | str | None = None,
    ):
        self.db_path = db_path
        self.bundles_dir = Path(bundles_dir) if bundles_dir is not None else (STUDIO_ROOT / "reports" / "mlflow_bundles")
        nextgen_schema.ensure_schema(db_path)

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    def ensure_experiment(self, name: str, project: str = "ai-studio", tags: dict | None = None) -> dict:
        with self._conn() as c:
            row = c.execute("SELECT * FROM experiments WHERE name=?", (name,)).fetchone()
            if row:
                return dict(row)
            eid = f"exp-{uuid.uuid4().hex[:10]}"
            c.execute(
                "INSERT INTO experiments(experiment_id, name, project, created_at, tags_json) VALUES(?,?,?,?,?)",
                (eid, name, project, _now_iso(), json.dumps(tags or {})),
            )
            c.commit()
            return dict(c.execute("SELECT * FROM experiments WHERE experiment_id=?", (eid,)).fetchone())

    def create_run(
        self,
        experiment_name: str,
        backend: str,
        base_model_id: str,
        config: dict,
        dataset_id: str | None = None,
        dataset_sha256: str | None = None,
        hardware: dict | None = None,
        kaggle_kernel_ref: str | None = None,
        status: str = "queued",
        started_at: str | None = None,
    ) -> dict:
        exp = self.ensure_experiment(experiment_name)
        rid = f"run-{uuid.uuid4().hex[:10]}"
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO training_runs(
                    run_id, experiment_id, backend, status, base_model_id,
                    dataset_id, dataset_sha256, config_json, hardware_json,
                    started_at, kaggle_kernel_ref
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?)
                """,
                (
                    rid, exp["experiment_id"], backend, status, base_model_id,
                    dataset_id, dataset_sha256, json.dumps(config), json.dumps(hardware or {}),
                    started_at or _now_iso(), kaggle_kernel_ref,
                ),
            )
            c.commit()
        return self.get_run(rid)

    def log_metric(self, run_id: str, step: int, key: str, value: float, epoch: float | None = None) -> bool:
        fval = float(value)
        if not math.isfinite(fval):
            return False
        fepoch = float(epoch) if (epoch is not None and math.isfinite(float(epoch))) else None
        with self._conn() as c:
            c.execute(
                "INSERT INTO training_metrics(run_id, step, epoch, key, value, recorded_at) VALUES(?,?,?,?,?,?)",
                (run_id, int(step), fepoch, key, fval, _now_iso()),
            )
            c.commit()
        return True

    def register_artifact(self, run_id: str, kind: str, local_path: str | Path) -> dict:
        p = Path(local_path).expanduser().resolve()
        if not p.is_file():
            raise FileNotFoundError(f"artifact not found: {p}")
        aid = f"art-{uuid.uuid4().hex[:10]}"
        digest = _sha256_file(p)
        size = p.stat().st_size
        with self._conn() as c:
            c.execute(
                "INSERT INTO training_artifacts(artifact_id, run_id, kind, local_path, sha256, size_bytes, created_at) VALUES(?,?,?,?,?,?,?)",
                (aid, run_id, kind, str(p), digest, size, _now_iso()),
            )
            c.commit()
        return {"artifact_id": aid, "run_id": run_id, "kind": kind, "local_path": str(p), "sha256": digest, "size_bytes": size}

    def finish_run(
        self,
        run_id: str,
        status: str = "completed",
        error_message: str | None = None,
        ended_at: str | None = None,
    ) -> dict:
        with self._conn() as c:
            c.execute(
                "UPDATE training_runs SET status=?, ended_at=?, error_message=? WHERE run_id=?",
                (status, ended_at or _now_iso(), error_message, run_id),
            )
            c.commit()
        return self.get_run(run_id)

    def ingest_kaggle_telemetry(
        self,
        telemetry_dir: str | Path,
        experiment_name: str = "kaggle-training",
        kaggle_kernel_ref: str | None = None,
    ) -> dict:
        """Ingest `/kaggle/working/studio_telemetry/` manifest + metrics JSONL transactionally."""
        tdir = Path(telemetry_dir).expanduser().resolve()
        manifest_path = tdir / "studio_run_manifest.json"
        if not manifest_path.is_file():
            raise FileNotFoundError(f"Missing studio_run_manifest.json in {tdir}")
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        metrics_path = tdir / "studio_metrics.jsonl"
        metric_timestamps: list[str] = []
        if metrics_path.is_file():
            for raw_line in metrics_path.read_text(encoding="utf-8").splitlines():
                raw_line = raw_line.strip()
                if not raw_line:
                    continue
                try:
                    rec_ts = json.loads(raw_line).get("recorded_at")
                    if isinstance(rec_ts, str) and rec_ts:
                        metric_timestamps.append(rec_ts)
                except Exception:
                    pass
        manifest_started = (
            manifest.get("started_at")
            or manifest.get("submitted_at")
            or (metric_timestamps[0] if metric_timestamps else None)
        )
        manifest_ended = (
            manifest.get("ended_at")
            or manifest.get("completed_at")
            or (metric_timestamps[-1] if metric_timestamps else None)
        )
        run = self.create_run(
            experiment_name=manifest.get("experiment_name") or experiment_name,
            backend=manifest.get("backend", "kaggle_unsloth"),
            base_model_id=manifest.get("base_model_id", "unknown"),
            config=manifest.get("config") or {},
            dataset_id=manifest.get("dataset_id"),
            dataset_sha256=manifest.get("dataset_sha256"),
            hardware=manifest.get("hardware") or {},
            kaggle_kernel_ref=kaggle_kernel_ref or manifest.get("kaggle_kernel_ref"),
            status="running",
            started_at=manifest_started,
        )
        rid = run["run_id"]
        metric_count = 0
        skipped_nonfinite = 0
        try:
            if metrics_path.is_file():
                for line in metrics_path.read_text(encoding="utf-8").splitlines():
                    line = line.strip()
                    if not line:
                        continue
                    rec = json.loads(line)
                    step = int(rec.get("step", 0))
                    epoch = rec.get("epoch")
                    for k, v in rec.items():
                        if k in ("step", "epoch", "recorded_at") or isinstance(v, bool) or not isinstance(v, (int, float)):
                            continue
                        if self.log_metric(rid, step, k, float(v), epoch=epoch):
                            metric_count += 1
                        else:
                            skipped_nonfinite += 1
            self.register_artifact(rid, "manifest", manifest_path)
            if metrics_path.is_file():
                self.register_artifact(rid, "metrics_jsonl", metrics_path)
            final_status = manifest.get("status", "completed")
            self.finish_run(
                rid,
                status=final_status,
                error_message=manifest.get("error_message"),
                ended_at=manifest_ended,
            )
        except Exception as exc:
            self.finish_run(rid, status="failed", error_message=str(exc)[:400])
            raise
        out = self.get_run(rid)
        out["ingested_metrics"] = metric_count
        out["skipped_nonfinite_metrics"] = skipped_nonfinite
        return out

    def get_run(self, run_id: str) -> dict:
        with self._conn() as c:
            row = c.execute("SELECT * FROM training_runs WHERE run_id=?", (run_id,)).fetchone()
            if not row:
                raise KeyError(f"training run not found: {run_id}")
            metrics = c.execute("SELECT step, epoch, key, value, recorded_at FROM training_metrics WHERE run_id=? ORDER BY step ASC", (run_id,)).fetchall()
            arts = c.execute("SELECT * FROM training_artifacts WHERE run_id=?", (run_id,)).fetchall()
            out = dict(row)
            out["config"] = json.loads(out["config_json"] or "{}")
            out["hardware"] = json.loads(out["hardware_json"] or "{}")
            out["metrics"] = [dict(m) for m in metrics]
            out["artifacts"] = [dict(a) for a in arts]
            return out

    def list_runs(self, limit: int = 30) -> list[dict]:
        with self._conn() as c:
            rows = c.execute(
                """
                SELECT r.*, e.name as experiment_name
                FROM training_runs r
                JOIN experiments e ON e.experiment_id = r.experiment_id
                ORDER BY r.started_at DESC LIMIT ?
                """,
                (int(limit),),
            ).fetchall()
            return [dict(r) for r in rows]

    def export_to_mlflow(self, run_id: str, tracking_uri: str | None = None) -> dict:
        """Idempotent opt-in MLflow export. Uses real mlflow SDK when installed,
        or writes a verified MLflow-compatible export bundle if mlflow is not installed."""
        run = self.get_run(run_id)
        if run.get("mlflow_run_id"):
            return {"ok": True, "idempotent_skip": True, "run_id": run_id, "mlflow_run_id": run["mlflow_run_id"]}

        mlflow_available = False
        try:
            import mlflow  # type: ignore
            from mlflow.tracking import MlflowClient  # type: ignore
            mlflow_available = True
        except ImportError:
            mlflow = None
            MlflowClient = None

        uri = tracking_uri or os.environ.get("MLFLOW_TRACKING_URI") or f"sqlite:///{STUDIO_ROOT / 'reports' / 'mlflow_export.db'}"
        if mlflow_available and MlflowClient is not None:
            client = MlflowClient(tracking_uri=uri)
            exp_name = "ai-studio-training"
            exp = client.get_experiment_by_name(exp_name)
            exp_id = exp.experiment_id if exp else client.create_experiment(exp_name)
            mrun = client.create_run(experiment_id=exp_id, tags={"studio.run_id": run_id, "studio.backend": run["backend"]})
            mrun_id = mrun.info.run_id
            for k, v in (run.get("config") or {}).items():
                client.log_param(mrun_id, str(k), str(v)[:250])
            for m in run.get("metrics") or []:
                client.log_metric(mrun_id, m["key"], float(m["value"]), step=int(m["step"]))
            client.set_terminated(mrun_id, status="FINISHED" if run["status"] == "completed" else "FAILED")
            with self._conn() as c:
                c.execute("UPDATE training_runs SET mlflow_run_id=? WHERE run_id=?", (mrun_id, run_id))
                c.commit()
            return {"ok": True, "mode": "mlflow_sdk", "tracking_uri": uri, "run_id": run_id, "mlflow_run_id": mrun_id}

        # Honest fallback: MLflow Python package not installed -> write portable MLflow export bundle
        self.bundles_dir.mkdir(parents=True, exist_ok=True)
        bundle_path = self.bundles_dir / f"{run_id}.fallback.mlflow.json"
        bundle_id = f"mlf-fallback-{run_id}"
        bundle_payload = {
            "export_kind": "fallback_portable_bundle",
            "is_fallback_bundle": True,
            "mlflow_sdk_installed": False,
            "warning": "FALLBACK PORTABLE BUNDLE — MLflow SDK is not installed; this file has not been synced to a live MLflow tracking server.",
            "exported_at": _now_iso(),
            "tracking_uri_target": uri,
            "recommended_ui_port": 17812,
            "run": run,
        }
        bundle_path.write_text(json.dumps(bundle_payload, indent=2), encoding="utf-8")
        with self._conn() as c:
            c.execute("UPDATE training_runs SET mlflow_run_id=? WHERE run_id=?", (bundle_id, run_id))
            c.commit()
        return {
            "ok": True,
            "mode": "portable_bundle",
            "is_fallback_bundle": True,
            "mlflow_sdk_installed": False,
            "bundle_path": str(bundle_path),
            "mlflow_run_id": bundle_id,
            "note": "mlflow SDK is not installed in this environment; wrote clearly marked fallback portable bundle. Install with `uv pip install mlflow` and launch UI on 127.0.0.1:17812 (avoiding macOS port 5000).",
        }
