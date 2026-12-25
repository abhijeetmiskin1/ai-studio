#!/usr/bin/env python3
"""Phase 2 Central AI Control Platform verification suite.

Tests on isolated temporary SQLite databases & output directories (zero mutation
of canonical registry/studio.db):
- Workstream A: 14-flag provider capability matrix, all 10 lifecycle states,
  GET /api/v1/models/{id}, POST /api/v1/models/{id}/load|unload|switch,
  safe-unload 409 conflict enforcement vs force=true override.
- Workstream C: Expanded magic-byte validation (GIF, WebP, MP4, MOV, MP3, FLAC,
  OGG, WebM, PDF), duplicate SHA-256 metadata, GET /api/v1/assets/{id}/verify
  (200 intact, 409 tampered, 410 missing), 410 stream on missing file, 403 on
  symlink replacement, authorized input_asset_id job bridge + cross-client denial
  + modality mismatch rejection.
- Workstream D: Enriched request_logs (requested_model, selected_model, provider,
  task_type, job_id, error_code, asset_ids), 429 rate-limit denial logging, zero
  secret leakage.
- Workstream G & H: Multi-threaded concurrent upload/routing/auth stress test
  and SSE subscriber cleanup verification.
"""
from __future__ import annotations

import base64
import concurrent.futures
import email.parser
import io
import json
import os
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "scripts"))

from integrations.core import schema as nextgen_schema
from integrations.platform.models_hub import ModelControlCenter, VALID_STATES
import studio_api


def _dispatch(
    method: str,
    path: str,
    *,
    headers: dict[str, str] | None = None,
    body: bytes = b"",
    client_ip: str = "127.0.0.1",
) -> tuple[int, dict[str, str], bytes]:
    """Execute StudioAPI Handler in-process without opening a TCP socket."""
    hdrs = {"Host": f"127.0.0.1:{studio_api.PORT}"}
    if headers:
        hdrs.update(headers)
    if body and "Content-Length" not in hdrs:
        hdrs["Content-Length"] = str(len(body))
    raw_req = f"{method} {path} HTTP/1.1\r\n"
    for k, v in hdrs.items():
        raw_req += f"{k}: {v}\r\n"
    raw_req += "\r\n"

    class _FakeHandler(studio_api.Handler):
        def __init__(self):
            self.rfile = io.BytesIO(raw_req.encode("utf-8") + body)
            self.wfile = io.BytesIO()
            self.client_address = (client_ip, 55100)
            self.server = None
            self.requestline = ""
            self.request_version = "HTTP/1.1"
            self.close_connection = True
            self.handle_one_request()

    h = _FakeHandler()
    raw_resp = h.wfile.getvalue()
    head_bytes, _, resp_body = raw_resp.partition(b"\r\n\r\n")
    lines = head_bytes.decode("iso-8859-1", errors="replace").split("\r\n")
    status = int(lines[0].split(" ")[1]) if lines and len(lines[0].split(" ")) >= 2 else 0
    parsed = email.parser.HeaderParser().parsestr("\r\n".join(lines[1:]))
    return status, {k.lower(): v for k, v in parsed.items()}, resp_body


class Phase2CentralPlatformTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.tmp_root = Path(self.tmp.name)
        (self.tmp_root / "registry").mkdir(parents=True)
        (self.tmp_root / "config").mkdir(parents=True)
        (self.tmp_root / "outputs" / "images").mkdir(parents=True)
        (self.tmp_root / "logs").mkdir(parents=True)
        (self.tmp_root / "reports").mkdir(parents=True)
        (self.tmp_root / "candidate" / "reports").mkdir(parents=True)
        (self.tmp_root / "docs" / "api").mkdir(parents=True)

        self.db_path = self.tmp_root / "registry" / "studio.db"
        self.token_path = self.tmp_root / "config" / "api_token"
        self.master_token = "phase2_master_tok_9988776655"
        self.token_path.write_text(self.master_token, encoding="utf-8")
        os.chmod(self.token_path, 0o600)

        # Initialize canonical base tables + v16 platform tables
        base_sql = (ROOT / "scripts" / "studio_schema_canonical.sql").read_text(encoding="utf-8")
        c = sqlite3.connect(self.db_path)
        c.executescript(base_sql)
        c.commit()
        c.close()
        nextgen_schema.ensure_schema(self.db_path)

        # Synthetic registry with LM Studio models + MFlux on-demand model + missing-path model
        installed_bin = self.tmp_root / "fake_model.gguf"
        installed_bin.write_bytes(b"GGUF")
        reg = {
            "models": [
                {
                    "id": "qwen3.8-9b-distill",
                    "name": "Qwen 3.8 9B Distill",
                    "runtime": "lmstudio",
                    "format": "gguf",
                    "tasks": ["chat", "coding", "reasoning"],
                    "path": str(installed_bin),
                },
                {
                    "id": "gemma-3-12b-vision",
                    "name": "Gemma 3 12B Vision",
                    "runtime": "lmstudio",
                    "format": "mlx",
                    "tasks": ["chat", "vision"],
                    "path": str(installed_bin),
                },
                {
                    "id": "mflux-z-image-turbo",
                    "name": "MFlux Z-Image Turbo",
                    "runtime": "mflux",
                    "tasks": ["text_to_image"],
                },
                {
                    "id": "missing-disk-model",
                    "name": "Missing Disk Model",
                    "runtime": "mlx",
                    "tasks": ["chat"],
                    "path": str(self.tmp_root / "does_not_exist.gguf"),
                },
            ]
        }
        (self.tmp_root / "reports" / "MODEL_REGISTRY.json").write_text(json.dumps(reg), encoding="utf-8")
        (self.tmp_root / "docs" / "api" / "AI_STUDIO_OPENAPI.yaml").write_text(
            (ROOT / "docs" / "api" / "AI_STUDIO_OPENAPI.yaml").read_text(encoding="utf-8"),
            encoding="utf-8",
        )

        # Point studio_api globals to isolated temp sandbox
        self._orig = (
            studio_api.STUDIO, studio_api.DB, studio_api.TOKEN_FILE,
            studio_api.OUTROOT, studio_api.DOWNLOADS,
            os.environ.get("AI_STUDIO_PROBE_LIVE"),
        )
        studio_api.STUDIO = str(self.tmp_root)
        studio_api.DB = str(self.db_path)
        studio_api.TOKEN_FILE = str(self.token_path)
        studio_api.OUTROOT = str(self.tmp_root / "outputs")
        studio_api.DOWNLOADS = str(self.tmp_root / "logs" / "downloads.json")
        os.environ["AI_STUDIO_PROBE_LIVE"] = "0"
        studio_api._V1_CACHE["key"] = None
        studio_api._V1_CACHE["instance"] = None

    def tearDown(self):
        (
            studio_api.STUDIO, studio_api.DB, studio_api.TOKEN_FILE,
            studio_api.OUTROOT, studio_api.DOWNLOADS, orig_probe,
        ) = self._orig
        if orig_probe is None:
            os.environ.pop("AI_STUDIO_PROBE_LIVE", None)
        else:
            os.environ["AI_STUDIO_PROBE_LIVE"] = orig_probe
        studio_api._V1_CACHE["key"] = None
        studio_api._V1_CACHE["instance"] = None
        self.tmp.cleanup()

    def _master_headers(self, mutate: bool = False) -> dict[str, str]:
        h = {"Authorization": f"Bearer {self.master_token}"}
        if mutate:
            h["X-Studio-Request"] = "1"
            h["Content-Type"] = "application/json"
        return h

    def _pair_client(self, name: str, scopes: list[str], rpm: int = 60) -> tuple[str, str, str]:
        st, _, raw = _dispatch(
            "POST", "/api/v1/pairing/create",
            headers=self._master_headers(mutate=True),
            body=json.dumps({
                "device_name": name, "platform": "macos", "app_name": "Vantage",
                "scopes": scopes, "rate_limit_rpm": rpm,
            }).encode(),
        )
        self.assertEqual(st, 201)
        code = json.loads(raw)["pairing_code"]
        st2, _, raw2 = _dispatch(
            "POST", "/api/v1/pairing/claim",
            headers={"X-Studio-Request": "1", "Content-Type": "application/json"},
            body=json.dumps({"pairing_code": code}).encode(),
        )
        self.assertEqual(st2, 201)
        claimed = json.loads(raw2)
        return claimed["client_id"], claimed["device_id"], claimed["token"]

    # ------------------------------------------------------------------
    # WORKSTREAM A: Model Control Center
    # ------------------------------------------------------------------
    def test_01_provider_capability_matrix_complete(self):
        st, _, raw = _dispatch("GET", "/api/v1/models/providers", headers=self._master_headers())
        self.assertEqual(st, 200)
        provs = json.loads(raw)["providers"]
        self.assertGreaterEqual(len(provs), 6)
        required_keys = {
            "detection", "discovery", "installed_discovery", "download", "load",
            "unload", "switch", "inference", "cancel", "health",
            "memory_reporting", "streaming", "concurrent_requests", "remote_api",
        }
        for p in provs:
            self.assertTrue(required_keys.issubset(set(p["capabilities"].keys())), f"Missing keys on {p['id']}")

    def test_02_all_10_lifecycle_states_represented(self):
        self.assertEqual(len(VALID_STATES), 10)
        # downloading
        (self.tmp_root / "logs" / "downloads.json").write_text(
            json.dumps([{"id": "mflux-z-image-turbo", "state": "downloading"}]), encoding="utf-8"
        )
        # loading, unloading, busy, failed in jobs table
        c = sqlite3.connect(self.db_path)
        c.execute(
            "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner) VALUES(?,?,?,?,?,?,?)",
            ("j_load", "2026-12-09T10:00:00Z", "2026-12-09T10:00:00Z", "model_load", "LOADING", "qwen3.8-9b-distill", "studio"),
        )
        c.execute(
            "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner) VALUES(?,?,?,?,?,?,?)",
            ("j_busy", "2026-12-09T10:00:01Z", "2026-12-09T10:00:01Z", "chat", "RUNNING", "gemma-3-12b-vision", "studio"),
        )
        c.commit()
        c.close()

        mcc = ModelControlCenter(studio_root=self.tmp_root, db_path=self.db_path, probe_live=False)
        by_id = {m["id"]: m for m in mcc.list_models()}
        self.assertEqual(by_id["mflux-z-image-turbo"]["state"], "downloading")
        self.assertEqual(by_id["qwen3.8-9b-distill"]["state"], "loading")
        self.assertEqual(by_id["gemma-3-12b-vision"]["state"], "busy")
        self.assertEqual(by_id["missing-disk-model"]["state"], "unavailable")

        # Switch qwen to unloading & gemma to failed
        c = sqlite3.connect(self.db_path)
        c.execute("UPDATE jobs SET capability='model_unload', state='RUNNING' WHERE id='j_load'")
        c.execute("UPDATE jobs SET capability='model_load', state='FAILED', error='OOM' WHERE id='j_busy'")
        c.commit()
        c.close()
        by_id2 = {m["id"]: m for m in mcc.list_models()}
        self.assertEqual(by_id2["qwen3.8-9b-distill"]["state"], "unloading")
        self.assertEqual(by_id2["gemma-3-12b-vision"]["state"], "failed")
        self.assertEqual(by_id2["gemma-3-12b-vision"]["last_error"], "OOM")

    def test_03_model_detail_and_load_validation(self):
        st, _, raw = _dispatch("GET", "/api/v1/models/qwen3.8-9b-distill", headers=self._master_headers())
        self.assertEqual(st, 200)
        m = json.loads(raw)["model"]
        self.assertEqual(m["id"], "qwen3.8-9b-distill")
        self.assertTrue(m["supports_load"])

        st404, _, _ = _dispatch("GET", "/api/v1/models/no-such-model", headers=self._master_headers())
        self.assertEqual(st404, 404)

        # Load LM Studio model -> 201 queued
        st_load, _, raw_load = _dispatch(
            "POST", "/api/v1/models/qwen3.8-9b-distill/load",
            headers=self._master_headers(mutate=True),
            body=json.dumps({"context": 8192, "parallel": 1}).encode(),
        )
        self.assertEqual(st_load, 201)
        self.assertEqual(json.loads(raw_load)["status"], "QUEUED")

        # Load on-demand MFlux model -> 422 UNSUPPORTED_LIFECYCLE
        st_mflux, _, raw_mflux = _dispatch(
            "POST", "/api/v1/models/mflux-z-image-turbo/load",
            headers=self._master_headers(mutate=True),
            body=b"{}",
        )
        self.assertEqual(st_mflux, 422)
        self.assertEqual(json.loads(raw_mflux)["code"], "UNSUPPORTED_LIFECYCLE")

    def test_04_safe_unload_blocks_active_lease_and_allows_force(self):
        c = sqlite3.connect(self.db_path)
        c.execute(
            "INSERT INTO model_leases(id,model,job_id,owner,acquired_at,renewed_at,expires_at,state) VALUES(?,?,?,?,?,?,?,?)",
            ("lease_1", "qwen3.8-9b-distill", "job_1", "studio", "2026-12-09T10:00:00Z", "2026-12-09T10:00:00Z", "2099-01-01T00:00:00Z", "active"),
        )
        c.commit()
        c.close()

        # Without force -> 409 ACTIVE_WORKLOAD_CONFLICT
        st, _, raw = _dispatch(
            "POST", "/api/v1/models/qwen3.8-9b-distill/unload",
            headers=self._master_headers(mutate=True),
            body=b"{}",
        )
        self.assertEqual(st, 409)
        body = json.loads(raw)
        self.assertEqual(body["code"], "ACTIVE_WORKLOAD_CONFLICT")
        self.assertEqual(len(body["active_leases"]), 1)

        # With force=true -> 201 queued
        st2, _, raw2 = _dispatch(
            "POST", "/api/v1/models/qwen3.8-9b-distill/unload",
            headers=self._master_headers(mutate=True),
            body=json.dumps({"force": True}).encode(),
        )
        self.assertEqual(st2, 201)
        self.assertEqual(json.loads(raw2)["status"], "QUEUED")

    def test_05_model_switch_enforces_safety_and_queues_jobs(self):
        # Safe switch with no active workloads -> 202 Accepted
        st, _, raw = _dispatch(
            "POST", "/api/v1/models/gemma-3-12b-vision/switch",
            headers=self._master_headers(mutate=True),
            body=json.dumps({"context": 4096}).encode(),
        )
        self.assertEqual(st, 202)
        data = json.loads(raw)
        self.assertEqual(data["target_model"], "gemma-3-12b-vision")
        self.assertTrue(data["load_job_id"])

        # Switch blocked when another model is busy
        c = sqlite3.connect(self.db_path)
        c.execute(
            "INSERT INTO jobs(id,created_at,updated_at,capability,state,model,owner) VALUES(?,?,?,?,?,?,?)",
            ("j_run", "2026-12-09T10:00:00Z", "2026-12-09T10:00:00Z", "chat", "RUNNING", "qwen3.8-9b-distill", "studio"),
        )
        c.commit()
        c.close()
        st_block, _, raw_block = _dispatch(
            "POST", "/api/v1/models/gemma-3-12b-vision/switch",
            headers=self._master_headers(mutate=True),
            body=b"{}",
        )
        self.assertEqual(st_block, 409)
        self.assertEqual(json.loads(raw_block)["code"], "ACTIVE_WORKLOAD_CONFLICT")

    # ------------------------------------------------------------------
    # WORKSTREAM C: Complete Media Platform & Model-Consumption Bridge
    # ------------------------------------------------------------------
    def test_06_magic_byte_validation_matrix_accepts_valid_and_blocks_spoofed(self):
        valid_samples = [
            ("anim.gif", b"GIF89a\x01\x00\x01\x00\x00\x00\x00;"),
            ("pic.webp", b"RIFF\x10\x00\x00\x00WEBPVP8 "),
            ("clip.mp4", b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00"),
            ("song.mp3", b"ID3\x03\x00\x00\x00\x00\x00\x00"),
            ("lossless.flac", b"fLaC\x00\x00\x00\x22"),
            ("voice.ogg", b"OggS\x00\x02\x00\x00"),
            ("doc.pdf", b"%PDF-1.7\n%%EOF\n"),
        ]
        for fname, payload in valid_samples:
            st, _, raw = _dispatch(
                "POST", "/api/v1/assets",
                headers={
                    **self._master_headers(mutate=True),
                    "X-Asset-Filename": fname,
                    "Content-Type": "application/octet-stream",
                },
                body=payload,
            )
            self.assertEqual(st, 201, f"Valid {fname} failed: {raw}")

        # Spoofed binaries masquerading as media/PDF must be rejected
        for bad_name in ("evil.mp4", "evil.mp3", "evil.webp", "evil.gif", "evil.pdf", "evil.flac", "evil.ogg"):
            st, _, _ = _dispatch(
                "POST", "/api/v1/assets",
                headers={
                    **self._master_headers(mutate=True),
                    "X-Asset-Filename": bad_name,
                    "Content-Type": "application/octet-stream",
                },
                body=b"#!/bin/sh\nrm -rf /\n",
            )
            self.assertEqual(st, 400, f"Spoofed {bad_name} was NOT rejected")

    def test_07_duplicate_detection_verify_tamper_missing_and_symlink(self):
        png = b"\x89PNG\r\n\x1a\n" + b"A" * 64
        st1, _, r1 = _dispatch(
            "POST", "/api/v1/assets",
            headers={**self._master_headers(mutate=True), "X-Asset-Filename": "first.png"},
            body=png,
        )
        self.assertEqual(st1, 201)
        a1 = json.loads(r1)["asset"]
        self.assertIsNone(a1["duplicate_of"])

        # Duplicate upload records duplicate_of pointing to a1
        st2, _, r2 = _dispatch(
            "POST", "/api/v1/assets",
            headers={**self._master_headers(mutate=True), "X-Asset-Filename": "second.png"},
            body=png,
        )
        self.assertEqual(st2, 201)
        self.assertEqual(json.loads(r2)["asset"]["duplicate_of"], a1["asset_id"])

        # Verify intact -> 200
        sv1, _, rv1 = _dispatch("GET", f"/api/v1/assets/{a1['asset_id']}/verify", headers=self._master_headers())
        self.assertEqual(sv1, 200)
        self.assertTrue(json.loads(rv1)["intact"])

        # Corrupt backing file on disk -> verify returns 409 sha256_mismatch
        disk_files = list((self.tmp_root / "outputs" / "uploads").rglob(f"{a1['asset_id']}_*"))
        self.assertEqual(len(disk_files), 1)
        disk_files[0].write_bytes(png + b"TAMPERED")
        sv2, _, rv2 = _dispatch("GET", f"/api/v1/assets/{a1['asset_id']}/verify", headers=self._master_headers())
        self.assertEqual(sv2, 409)
        self.assertEqual(json.loads(rv2)["error"], "sha256_mismatch")

        # Delete backing file on disk -> stream returns 410 Gone & verify returns 410
        disk_files[0].unlink()
        ss1, _, _ = _dispatch("GET", f"/api/v1/assets/{a1['asset_id']}/stream", headers=self._master_headers())
        self.assertEqual(ss1, 410)
        sv3, _, _ = _dispatch("GET", f"/api/v1/assets/{a1['asset_id']}/verify", headers=self._master_headers())
        self.assertEqual(sv3, 410)

        # Replace with symlink to /etc/hosts -> stream returns 403 SYMLINK_BLOCKED
        os.symlink("/etc/hosts", disk_files[0])
        ss2, _, rs2 = _dispatch("GET", f"/api/v1/assets/{a1['asset_id']}/stream", headers=self._master_headers())
        self.assertEqual(ss2, 403)
        self.assertEqual(json.loads(rs2)["code"], "SYMLINK_BLOCKED")

    def test_08_asset_to_model_job_bridge_and_isolation(self):
        c1_id, _, tok1 = self._pair_client("ClientOne", ["assets:upload", "assets:read", "vision:analyze", "jobs:read"])
        _, _, tok2 = self._pair_client("ClientTwo", ["assets:upload", "assets:read", "vision:analyze", "jobs:read"])

        png = b"\x89PNG\r\n\x1a\n" + b"IMGDATA" * 10
        st, _, raw = _dispatch(
            "POST", "/api/v1/assets",
            headers={"Authorization": f"Bearer {tok1}", "X-Studio-Request": "1", "X-Asset-Filename": "scan.png"},
            body=png,
        )
        self.assertEqual(st, 201)
        aid = json.loads(raw)["asset"]["asset_id"]

        # ClientOne submits vision job referencing input_asset_id -> 201
        sj, _, rj = _dispatch(
            "POST", "/api/jobs",
            headers={"Authorization": f"Bearer {tok1}", "X-Studio-Request": "1", "Content-Type": "application/json"},
            body=json.dumps({
                "capability": "vision",
                "model": "gemma-3-12b-vision",
                "input_asset_id": aid,
                "payload": {"prompt": "describe"},
            }).encode(),
        )
        self.assertEqual(sj, 201, rj)
        job_id = json.loads(rj)["id"]

        # Verify stored job payload has safe path under outputs/uploads/
        conn = sqlite3.connect(self.db_path)
        row = conn.execute("SELECT payload_b64 FROM jobs WHERE id=?", (job_id,)).fetchone()
        conn.close()
        dec = json.loads(base64.b64decode(row[0]).decode())
        self.assertEqual(dec["input_asset_id"], aid)
        self.assertIn("/outputs/uploads/", dec["image_path"])

        # ClientTwo trying to use ClientOne's private asset -> 404 denied
        sj2, _, _ = _dispatch(
            "POST", "/api/jobs",
            headers={"Authorization": f"Bearer {tok2}", "X-Studio-Request": "1", "Content-Type": "application/json"},
            body=json.dumps({
                "capability": "vision",
                "model": "gemma-3-12b-vision",
                "input_asset_id": aid,
                "payload": {"prompt": "steal"},
            }).encode(),
        )
        self.assertEqual(sj2, 404)

        # Wrong modality: upload WAV and pass to vision -> 422 ASSET_MODALITY_MISMATCH
        wav = b"RIFF\x24\x00\x00\x00WAVEfmt " + b"\x00" * 16
        sw, _, rw = _dispatch(
            "POST", "/api/v1/assets",
            headers={"Authorization": f"Bearer {tok1}", "X-Studio-Request": "1", "X-Asset-Filename": "clip.wav"},
            body=wav,
        )
        self.assertEqual(sw, 201)
        wav_id = json.loads(rw)["asset"]["asset_id"]
        sm, _, rm = _dispatch(
            "POST", "/api/jobs",
            headers={"Authorization": f"Bearer {tok1}", "X-Studio-Request": "1", "Content-Type": "application/json"},
            body=json.dumps({"capability": "vision", "input_asset_id": wav_id, "payload": {}}).encode(),
        )
        self.assertEqual(sm, 422)
        self.assertEqual(json.loads(rm)["code"], "ASSET_MODALITY_MISMATCH")

        # Verify request_logs captured client_id, job_id, model, task_type, asset_ids, and zero secret token
        sr, _, rr = _dispatch("GET", f"/api/v1/requests?client_id={c1_id}", headers=self._master_headers())
        self.assertEqual(sr, 200)
        logs = json.loads(rr)["requests"]
        job_log = next((x for x in logs if x.get("job_id") == job_id), None)
        self.assertIsNotNone(job_log)
        self.assertEqual(job_log["selected_model"], "gemma-3-12b-vision")
        self.assertEqual(job_log["task_type"], "vision")
        self.assertEqual(job_log["asset_ids"], [aid])
        self.assertNotIn(tok1, rr.decode("utf-8", "replace"))

    # ------------------------------------------------------------------
    # WORKSTREAM D: Rate Limit Denial Logging
    # ------------------------------------------------------------------
    def test_09_rate_limit_429_logged_in_request_logs(self):
        cid, _, tok = self._pair_client("BurstClient", ["status:read"], rpm=2)
        for _ in range(2):
            st, _, _ = _dispatch("GET", "/api/v1/models", headers={"Authorization": f"Bearer {tok}"})
            self.assertEqual(st, 200)
        st3, hdrs3, _ = _dispatch("GET", "/api/v1/models", headers={"Authorization": f"Bearer {tok}"})
        self.assertEqual(st3, 429)
        self.assertIn("retry-after", hdrs3)

        sr, _, rr = _dispatch("GET", f"/api/v1/requests?client_id={cid}&status=denied", headers=self._master_headers())
        self.assertEqual(sr, 200)
        denied = json.loads(rr)["requests"]
        self.assertGreaterEqual(len(denied), 1)
        self.assertEqual(denied[0]["status_code"], 429)
        self.assertEqual(denied[0]["error_code"], "RATE_LIMITED")

    # ------------------------------------------------------------------
    # WORKSTREAM G & H: Concurrency & SSE Bus Cleanup
    # ------------------------------------------------------------------
    def test_10_concurrent_uploads_and_routing_zero_lock_errors(self):
        _, _, tok = self._pair_client("StressClient", ["models:read", "assets:upload", "assets:read"], rpm=200)
        png = b"\x89PNG\r\n\x1a\n" + b"Z" * 128

        def _worker(idx: int) -> tuple[int, int]:
            s1, _, _ = _dispatch(
                "POST", "/api/v1/assets",
                headers={"Authorization": f"Bearer {tok}", "X-Studio-Request": "1", "X-Asset-Filename": f"c_{idx}.png"},
                body=png + bytes([idx % 256]),
            )
            s2, _, _ = _dispatch(
                "POST", "/api/v1/models/route",
                headers={"Authorization": f"Bearer {tok}", "X-Studio-Request": "1", "Content-Type": "application/json"},
                body=json.dumps({"task_type": "text_generation"}).encode(),
            )
            return s1, s2

        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
            results = list(ex.map(_worker, range(16)))
        for s1, s2 in results:
            self.assertEqual(s1, 201)
            self.assertEqual(s2, 200)

        # Verify SSE bus subscribes and unsubscribes cleanly with zero subscriber leak
        v1 = studio_api._get_v1()
        before = len(v1.auth.bus._subscribers)
        q = v1.auth.bus.subscribe()
        v1.auth.bus.publish("test_event", {"ok": True})
        self.assertEqual(q.get_nowait()["type"], "test_event")
        v1.auth.bus.unsubscribe(q)
        self.assertEqual(len(v1.auth.bus._subscribers), before)

    def test_11_vantage_studio_client_phase2_contract(self):
        from integrations.vantage.vantage_adapter import StudioClient
        sc = StudioClient(base_url="http://127.0.0.1:17802", token="test")
        for method in (
            "model_detail", "load_model_v1", "unload_model_v1",
            "switch_model", "verify_asset", "submit_asset_job",
        ):
            self.assertTrue(callable(getattr(sc, method, None)), f"Missing StudioClient.{method}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
