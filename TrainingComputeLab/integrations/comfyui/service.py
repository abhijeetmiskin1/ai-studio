#!/usr/bin/env python3
"""ComfyUI Optional External Visual Generation Engine.

Communicates strictly over local HTTP (port 8188) — keeps AI Studio cleanly
separated from ComfyUI's GPL-3.0 / AGPL-3.0 runtime. Never assumes ComfyUI is
installed or running; auto-detects within 500ms and provides clear setup steps.
"""
from __future__ import annotations

import copy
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

LOOPBACK = "127.0.0.1"
DEFAULT_COMFY_URL = f"http://{LOOPBACK}:8188"

SETUP_GUIDE = [
    "Option 1 (Recommended on Apple Silicon): Install Comfy Desktop (macOS 13+, M1+, ~4.85 GB disk) from https://www.comfy.org/ and launch it — AI Studio auto-detects local port 8188.",
    "Option 2 (Manual PyTorch MPS): Clone ComfyUI, install PyTorch nightly for Apple Silicon, and launch with `--listen 127.0.0.1 --port 8188 --disable-all-custom-nodes`.",
    "Note: ComfyUI runs as an external local process; AI Studio never auto-installs or executes unverified custom nodes.",
]

BUILTIN_TEMPLATES: list[dict[str, Any]] = [
    {
        "id": "flux-schnell-txt2img",
        "modality": "image",
        "name": "Flux Schnell Text-to-Image",
        "description": "Fast 4-step local text-to-image workflow for Apple Silicon MPS.",
        "required_nodes": ["CheckpointLoaderSimple", "CLIPTextEncode", "KSampler", "VAEDecode", "SaveImage"],
        "required_models": ["checkpoints"],
        "min_unified_mem_gb": 16,
        "parameters_schema": [
            {"key": "prompt", "node_id": "6", "input": "text", "type": "string", "default": "A minimalist studio render of a glass prism"},
            {"key": "steps", "node_id": "3", "input": "steps", "type": "int", "default": 4},
            {"key": "seed", "node_id": "3", "input": "seed", "type": "int", "default": 42},
        ],
        "workflow_api": {
            "3": {"class_type": "KSampler", "inputs": {"seed": 42, "steps": 4, "cfg": 1.0, "sampler_name": "euler", "scheduler": "simple", "denoise": 1.0}},
            "6": {"class_type": "CLIPTextEncode", "inputs": {"text": "A minimalist studio render of a glass prism"}},
            "8": {"class_type": "VAEDecode", "inputs": {}},
            "9": {"class_type": "SaveImage", "inputs": {"filename_prefix": "aistudio_img"}},
        },
    },
    {
        "id": "wan21-t2v",
        "modality": "video",
        "name": "Wan 2.1 Text-to-Video",
        "description": "Reusable video generation graph targeting SaveWEBM / VHS_VideoCombine.",
        "required_nodes": ["CLIPTextEncode", "KSampler", "VAEDecode", "SaveWEBM"],
        "required_models": ["diffusion_models"],
        "min_unified_mem_gb": 24,
        "parameters_schema": [
            {"key": "prompt", "node_id": "6", "input": "text", "type": "string", "default": "A cinematic drone shot over misty pine mountains"},
            {"key": "steps", "node_id": "3", "input": "steps", "type": "int", "default": 20},
        ],
        "workflow_api": {
            "3": {"class_type": "KSampler", "inputs": {"seed": 101, "steps": 20, "cfg": 6.0}},
            "6": {"class_type": "CLIPTextEncode", "inputs": {"text": "A cinematic drone shot over misty pine mountains"}},
            "9": {"class_type": "SaveWEBM", "inputs": {"filename_prefix": "aistudio_vid", "fps": 16}},
        },
    },
    {
        "id": "stable-audio-open",
        "modality": "audio",
        "name": "Stable Audio Open",
        "description": "Instrumental & soundscape generation via ComfyUI SaveAudio.",
        "required_nodes": ["CLIPTextEncode", "KSampler", "SaveAudio"],
        "required_models": ["checkpoints"],
        "min_unified_mem_gb": 16,
        "parameters_schema": [
            {"key": "prompt", "node_id": "6", "input": "text", "type": "string", "default": "Warm analog synthesizer ambient pad, 90 bpm"},
        ],
        "workflow_api": {
            "3": {"class_type": "KSampler", "inputs": {"seed": 7, "steps": 30}},
            "6": {"class_type": "CLIPTextEncode", "inputs": {"text": "Warm analog synthesizer ambient pad, 90 bpm"}},
            "9": {"class_type": "SaveAudio", "inputs": {"filename_prefix": "aistudio_audio"}},
        },
    },
    {
        "id": "hunyuan3d-img2mesh",
        "modality": "3d",
        "name": "Hunyuan3D Image-to-Mesh",
        "description": "Image-to-3D GLB mesh generation workflow when 3D nodes are installed.",
        "required_nodes": ["LoadImage", "SaveGLB"],
        "required_models": ["diffusion_models"],
        "min_unified_mem_gb": 24,
        "parameters_schema": [
            {"key": "image", "node_id": "1", "input": "image", "type": "string", "default": "input.png"},
        ],
        "workflow_api": {
            "1": {"class_type": "LoadImage", "inputs": {"image": "input.png"}},
            "9": {"class_type": "SaveGLB", "inputs": {"filename_prefix": "aistudio_3d"}},
        },
    },
]


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _validate_comfy_url(url: str, allow_remote: bool = False) -> str:
    parsed = urllib.parse.urlparse(url)
    host = (parsed.hostname or "").lower()
    if parsed.scheme not in ("http", "https"):
        raise ValueError("ComfyUI URL must use http or https")
    if host not in (LOOPBACK, "localhost", "::1"):
        if not allow_remote or parsed.scheme != "https":
            raise ValueError("Remote ComfyUI endpoints require allow_remote=True and HTTPS")
    return url.rstrip("/")


class ComfyUIService:
    def __init__(self, db_path: Path | str | None = None, base_url: str = DEFAULT_COMFY_URL, allow_remote: bool = False):
        self.db_path = db_path
        self.base_url = _validate_comfy_url(base_url, allow_remote=allow_remote)
        self.allow_remote = allow_remote
        nextgen_schema.ensure_schema(db_path)
        self._seed_defaults()

    def _conn(self):
        return nextgen_schema.get_conn(self.db_path)

    def _seed_defaults(self) -> None:
        with self._conn() as c:
            c.execute(
                "INSERT OR IGNORE INTO comfy_engines(id, base_url, status, allow_remote) VALUES('local-default', ?, 'offline', ?)",
                (self.base_url, 1 if self.allow_remote else 0),
            )
            for t in BUILTIN_TEMPLATES:
                c.execute(
                    """
                    INSERT OR IGNORE INTO comfy_templates(
                        id, modality, name, description, workflow_api_json, parameters_schema_json,
                        required_nodes_json, required_models_json, min_unified_mem_gb, is_builtin, updated_at
                    ) VALUES(?,?,?,?,?,?,?,?,?,1,?)
                    """,
                    (
                        t["id"], t["modality"], t["name"], t["description"],
                        json.dumps(t["workflow_api"]), json.dumps(t["parameters_schema"]),
                        json.dumps(t["required_nodes"]), json.dumps(t["required_models"]),
                        t["min_unified_mem_gb"], _now_iso(),
                    ),
                )
            c.commit()

    def _get_json(self, path: str, timeout_s: float = 0.5) -> dict | list:
        with urllib.request.urlopen(f"{self.base_url}{path}", timeout=timeout_s) as r:
            return json.loads(r.read().decode("utf-8"))

    def _post_json(self, path: str, payload: dict, timeout_s: float = 5.0) -> dict:
        req = urllib.request.Request(
            f"{self.base_url}{path}",
            data=json.dumps(payload).encode("utf-8"),
            method="POST",
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=timeout_s) as r:
            raw = r.read().decode("utf-8").strip()
            return json.loads(raw) if raw else {"ok": True}

    def status(self, timeout_s: float = 0.5) -> dict:
        now = _now_iso()
        try:
            stats = self._get_json("/system_stats", timeout_s=timeout_s)
            queue = self._get_json("/queue", timeout_s=timeout_s)
            sys_info = stats.get("system", {}) if isinstance(stats, dict) else {}
            devs = stats.get("devices", []) if isinstance(stats, dict) else []
            dev = devs[0] if devs else {}
            vram_total = int(dev.get("vram_total", 0) // (1024 * 1024)) if dev.get("vram_total") else None
            vram_free = int(dev.get("vram_free", 0) // (1024 * 1024)) if dev.get("vram_free") else None
            with self._conn() as c:
                c.execute(
                    "UPDATE comfy_engines SET status='online', device_name=?, vram_total_mb=?, vram_free_mb=?, comfy_version=?, python_version=?, last_probe_at=? WHERE id='local-default'",
                    (dev.get("name"), vram_total, vram_free, sys_info.get("comfyui_version"), sys_info.get("python_version"), now),
                )
                c.commit()
            return {
                "online": True,
                "base_url": self.base_url,
                "device_name": dev.get("name"),
                "vram_total_mb": vram_total,
                "vram_free_mb": vram_free,
                "comfy_version": sys_info.get("comfyui_version"),
                "queue_running": len(queue.get("queue_running", [])) if isinstance(queue, dict) else 0,
                "queue_pending": len(queue.get("queue_pending", [])) if isinstance(queue, dict) else 0,
            }
        except Exception as exc:
            with self._conn() as c:
                c.execute("UPDATE comfy_engines SET status='offline', last_probe_at=? WHERE id='local-default'", (now,))
                c.commit()
            return {
                "online": False,
                "base_url": self.base_url,
                "error": str(exc),
                "setup_guide": SETUP_GUIDE,
            }

    def list_templates(self, modality: str | None = None, check_live: bool = False) -> list[dict]:
        object_info: dict = {}
        if check_live:
            try:
                oi = self._get_json("/object_info", timeout_s=1.0)
                if isinstance(oi, dict):
                    object_info = oi
            except Exception:
                object_info = {}
        with self._conn() as c:
            if modality:
                rows = c.execute("SELECT * FROM comfy_templates WHERE modality=? ORDER BY name", (modality,)).fetchall()
            else:
                rows = c.execute("SELECT * FROM comfy_templates ORDER BY modality, name").fetchall()
        out = []
        for r in rows:
            d = dict(r)
            req_nodes = json.loads(d["required_nodes_json"] or "[]")
            missing_nodes = [n for n in req_nodes if object_info and n not in object_info]
            d["required_nodes"] = req_nodes
            d["parameters_schema"] = json.loads(d["parameters_schema_json"] or "[]")
            d["compatibility"] = {
                "checked": bool(object_info),
                "ready": bool(object_info) and not missing_nodes,
                "missing_nodes": missing_nodes,
            }
            out.append(d)
        return out

    def submit_job(self, template_id: str, params: dict | None = None) -> dict:
        with self._conn() as c:
            row = c.execute("SELECT * FROM comfy_templates WHERE id=?", (template_id,)).fetchone()
            if not row:
                raise KeyError(f"ComfyUI template not found: {template_id}")
        graph = copy.deepcopy(json.loads(row["workflow_api_json"]))
        schema = json.loads(row["parameters_schema_json"] or "[]")
        user_params = params or {}
        for spec in schema:
            key = spec["key"]
            if key in user_params:
                nid = str(spec["node_id"])
                if nid in graph and "inputs" in graph[nid]:
                    graph[nid]["inputs"][spec["input"]] = user_params[key]

        client_id = uuid.uuid4().hex
        job_id = f"comfy-{uuid.uuid4().hex[:10]}"
        res = self._post_json("/prompt", {"prompt": graph, "client_id": client_id})
        prompt_id = res.get("prompt_id")
        with self._conn() as c:
            c.execute(
                """
                INSERT INTO comfy_jobs(id, engine_id, template_id, modality, comfy_prompt_id, client_id, status, progress_pct, params_json, created_at)
                VALUES(?, 'local-default', ?, ?, ?, ?, 'queued', 0.0, ?, ?)
                """,
                (job_id, template_id, row["modality"], prompt_id, client_id, json.dumps(user_params), _now_iso()),
            )
            c.commit()
        return {"ok": True, "job_id": job_id, "comfy_prompt_id": prompt_id, "status": "queued"}

    def cancel_job(self, job_id: str) -> dict:
        with self._conn() as c:
            row = c.execute("SELECT * FROM comfy_jobs WHERE id=?", (job_id,)).fetchone()
            if not row:
                raise KeyError(f"ComfyUI job not found: {job_id}")
        try:
            self._post_json("/interrupt", {})
        except Exception:
            pass
        with self._conn() as c:
            c.execute("UPDATE comfy_jobs SET status='interrupted', completed_at=? WHERE id=?", (_now_iso(), job_id))
            c.commit()
        return {"ok": True, "job_id": job_id, "status": "interrupted"}

    def free_memory(self) -> dict:
        try:
            res = self._post_json("/free", {"unload_models": True, "free_memory": True})
            return {"ok": True, "result": res}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
