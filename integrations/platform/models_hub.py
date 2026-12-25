#!/usr/bin/env python3
"""AI Studio Central Model Control Center.

Unifies model discovery, provider capability reporting, live runtime state
across all 10 lifecycle states, active lease/job awareness, safe unload and
switch verification, and modality-aware routing across supported AI Studio
providers without corrupting canonical registries.
"""
from __future__ import annotations

import http.client
import json
import os
import sqlite3
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent

VALID_STATES = (
    "listed",
    "installed",
    "available",
    "loaded",
    "busy",
    "unavailable",
    "downloading",
    "loading",
    "unloading",
    "failed",
)


def _utc() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _read_json(path: Path, default: Any) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return default


def _probe_json(port: int, path: str, timeout: float = 1.5) -> tuple[bool, Any]:
    conn = None
    try:
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
        conn.request("GET", path)
        resp = conn.getresponse()
        raw = resp.read()
        if resp.status == 200:
            return True, json.loads(raw)
        return False, None
    except Exception:
        return False, None
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def _probe_marker(port: int, path: str, marker: str, timeout: float = 1.2) -> bool:
    conn = None
    try:
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
        conn.request("GET", path)
        raw = conn.getresponse().read().decode("utf-8", "replace")
        return marker in raw
    except Exception:
        return False
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def _infer_provider(entry: dict[str, Any], in_lmstudio: bool) -> str:
    rt = str(entry.get("runtime") or entry.get("engine") or "").lower()
    tasks = [str(t).lower() for t in (entry.get("tasks") or [])]
    fmt = str(entry.get("format") or "").lower()
    if in_lmstudio or "lmstudio" in rt or "lms" in rt:
        return "lmstudio_mlx" if ("mlx" in rt or "mlx" in fmt) else "lmstudio_llamacpp"
    if "comfy" in rt:
        return "comfyui"
    if "ace" in rt or "music" in tasks or "text_to_music" in tasks:
        return "acestep_mlx"
    if "mflux" in rt or "text_to_image" in tasks or "image_edit" in tasks:
        return "mflux"
    if "whisper" in rt or "speech_to_text" in tasks or "stt" in tasks:
        return "whisper_mlx"
    if "tts" in rt or "kokoro" in rt or "text_to_speech" in tasks:
        return "local_tts"
    if "mlx" in rt or "mlx" in fmt:
        return "mlx_local"
    if "video" in rt or "text_to_video" in tasks or "fastmetal" in rt:
        return "local_video"
    return "local_registry"


def _infer_capabilities(entry: dict[str, Any], lms_item: dict[str, Any] | None) -> list[str]:
    caps: set[str] = set()
    tasks = [str(t).lower() for t in (entry.get("tasks") or [])]
    modality = str(entry.get("modality") or "").lower()
    mtype = str((lms_item or {}).get("type") or "").lower()
    mid = str(entry.get("id") or (lms_item or {}).get("id") or "").lower()

    if mtype == "vlm" or "vision" in tasks or "ocr" in tasks or "vision" in modality:
        caps.update({"vision", "image_understanding", "text_generation"})
    if mtype == "embeddings" or "embedding" in tasks or "embeddings" in tasks or "embed" in mid:
        caps.add("embeddings")
    if mtype in ("llm", "") and (
        lms_item is not None
        or "chat" in tasks
        or "text" in modality
        or "reasoning" in tasks
        or "coding" in tasks
    ):
        caps.add("text_generation")
    if "coding" in tasks or "code" in tasks:
        caps.add("coding")
    if "reasoning" in tasks:
        caps.add("reasoning")
    if "tool_calling" in tasks or "tools" in tasks:
        caps.add("tool_calling")
    if "structured_output" in tasks or "json" in tasks:
        caps.add("structured_output")
    if "text_to_image" in tasks or "image_generation" in tasks:
        caps.add("image_generation")
    if "image_edit" in tasks:
        caps.add("image_edit")
    if "text_to_speech" in tasks or "tts" in tasks:
        caps.add("tts")
    if "speech_to_text" in tasks or "stt" in tasks or "transcription" in tasks:
        caps.add("stt")
    if "text_to_music" in tasks or "music" in tasks:
        caps.add("audio_generation")
    if "text_to_video" in tasks or "video" in tasks:
        caps.add("video_generation")
    if "image_to_3d" in tasks or "3d" in tasks:
        caps.add("3d_generation")
    if not caps:
        caps.add("text_generation")
    return sorted(caps)


class ModelControlCenter:
    """Unified multi-provider model catalog, lifecycle verifier, and modality-aware router."""

    def __init__(
        self,
        studio_root: Path | str | None = None,
        db_path: Path | str | None = None,
        lmstudio_port: int = 1234,
        music_port: int = 8001,
        comfy_port: int = 8188,
        probe_live: bool = True,
    ):
        self.root = Path(studio_root or os.environ.get("AI_STUDIO_ROOT", str(STUDIO_ROOT)))
        self.db_path = Path(db_path) if db_path else (self.root / "registry" / "studio.db")
        self.lmstudio_port = lmstudio_port
        self.music_port = music_port
        self.comfy_port = comfy_port
        self.probe_live = probe_live

    def _load_registries(self) -> dict[str, dict[str, Any]]:
        primary_path = self.root / "reports" / "MODEL_REGISTRY.json"
        overlay_path = self.root / "candidate" / "reports" / "MODEL_REGISTRY.local.json"
        merged: dict[str, dict[str, Any]] = {}

        overlay = _read_json(overlay_path, {})
        for m in (overlay.get("models") if isinstance(overlay, dict) else []) or []:
            mid = m.get("id")
            if mid:
                item = dict(m)
                item["_registry_source"] = "local_overlay"
                merged[mid] = item

        primary = _read_json(primary_path, {})
        for m in (primary.get("models") if isinstance(primary, dict) else []) or []:
            mid = m.get("id")
            if mid:
                item = dict(m)
                item["_registry_source"] = "primary"
                merged[mid] = item
        return merged

    def _active_downloads(self) -> set[str]:
        dl_path = self.root / "logs" / "downloads.json"
        data = _read_json(dl_path, [])
        active: set[str] = set()
        if isinstance(data, list):
            for item in data:
                if not isinstance(item, dict):
                    continue
                st = str(item.get("state") or item.get("status") or "").lower()
                if st in ("downloading", "running", "in_progress", "active"):
                    mid = item.get("model") or item.get("id")
                    if mid:
                        active.add(str(mid))
        return active

    def _db_runtime_state(
        self,
    ) -> tuple[dict[str, list[dict]], dict[str, list[dict]], dict[str, dict], dict[str, dict]]:
        leases_by_model: dict[str, list[dict]] = {}
        jobs_by_model: dict[str, list[dict]] = {}
        usage_by_model: dict[str, dict] = {}
        recent_failed_lifecycle: dict[str, dict] = {}
        if not self.db_path.is_file():
            return leases_by_model, jobs_by_model, usage_by_model, recent_failed_lifecycle
        conn: sqlite3.Connection | None = None
        try:
            conn = sqlite3.connect(f"file:{self.db_path}?mode=ro", uri=True, timeout=5)
            conn.row_factory = sqlite3.Row
            now = _utc()
            for r in conn.execute(
                "SELECT id, model, job_id, owner, acquired_at, expires_at FROM model_leases "
                "WHERE state='active' AND expires_at>?",
                (now,),
            ):
                leases_by_model.setdefault(r["model"], []).append(dict(r))
            for r in conn.execute(
                "SELECT id, capability, state, model, client, created_at FROM jobs "
                "WHERE model IS NOT NULL AND state IN ('RUNNING','QUEUED','LOADING','VALIDATING')"
            ):
                jobs_by_model.setdefault(r["model"], []).append(dict(r))
            for r in conn.execute(
                "SELECT model, last_used_at, peak_memory_mb, load_count FROM model_usage"
            ):
                usage_by_model[r["model"]] = dict(r)
            for r in conn.execute(
                "SELECT id, capability, state, model, error, updated_at FROM jobs "
                "WHERE model IS NOT NULL AND capability IN ('model_load','model_unload') "
                "ORDER BY updated_at DESC LIMIT 50"
            ):
                mid = r["model"]
                if mid not in recent_failed_lifecycle:
                    recent_failed_lifecycle[mid] = dict(r)
        except Exception:
            pass
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass
        return leases_by_model, jobs_by_model, usage_by_model, recent_failed_lifecycle

    def providers(self) -> list[dict[str, Any]]:
        lms_ok, lms_data = (
            _probe_json(self.lmstudio_port, "/api/v0/models", timeout=1.5)
            if self.probe_live else (False, None)
        )
        lms_models = (lms_data or {}).get("data", []) if isinstance(lms_data, dict) else []
        lms_loaded = sum(1 for m in lms_models if m.get("state") == "loaded")
        music_ok = _probe_marker(self.music_port, "/health", '"status":"ok"') if self.probe_live else False
        comfy_ok, _ = _probe_json(self.comfy_port, "/system_stats", timeout=0.6) if self.probe_live else (False, None)

        return [
            {
                "id": "lmstudio",
                "name": "LM Studio (llama.cpp / MLX)",
                "endpoint": f"http://127.0.0.1:{self.lmstudio_port}",
                "status": "online" if lms_ok else "offline",
                "models_discovered": len(lms_models),
                "models_loaded": lms_loaded,
                "capabilities": {
                    "detection": True,
                    "discovery": True,
                    "installed_discovery": True,
                    "download": False,
                    "load": True,
                    "unload": True,
                    "switch": True,
                    "inference": True,
                    "cancel": True,
                    "health": True,
                    "memory_reporting": True,
                    "streaming": True,
                    "concurrent_requests": True,
                    "remote_api": True,
                },
                "notes": "Supports real load/unload/switch via lms CLI + Studio lease protection; downloads managed via LM Studio UI/CLI.",
            },
            {
                "id": "mflux",
                "name": "MFlux (On-Demand Image / Edit)",
                "endpoint": "local-subprocess",
                "status": "on_demand",
                "capabilities": {
                    "detection": True,
                    "discovery": True,
                    "installed_discovery": True,
                    "download": False,
                    "load": False,
                    "unload": False,
                    "switch": False,
                    "inference": True,
                    "cancel": True,
                    "health": True,
                    "memory_reporting": True,
                    "streaming": False,
                    "concurrent_requests": False,
                    "remote_api": True,
                },
                "notes": "Runs per-job in isolated subprocess; releases unified memory automatically.",
            },
            {
                "id": "whisper_mlx",
                "name": "Whisper Large V3 Turbo (MLX ASR)",
                "endpoint": "local-subprocess",
                "status": "on_demand",
                "capabilities": {
                    "detection": True,
                    "discovery": True,
                    "installed_discovery": True,
                    "download": False,
                    "load": False,
                    "unload": False,
                    "switch": False,
                    "inference": True,
                    "cancel": True,
                    "health": True,
                    "memory_reporting": False,
                    "streaming": False,
                    "concurrent_requests": False,
                    "remote_api": True,
                },
                "notes": "On-demand speech-to-text.",
            },
            {
                "id": "local_tts",
                "name": "Qwen3-TTS & Kokoro 82M",
                "endpoint": "local-subprocess",
                "status": "on_demand",
                "capabilities": {
                    "detection": True,
                    "discovery": True,
                    "installed_discovery": True,
                    "download": False,
                    "load": False,
                    "unload": False,
                    "switch": False,
                    "inference": True,
                    "cancel": True,
                    "health": True,
                    "memory_reporting": False,
                    "streaming": False,
                    "concurrent_requests": False,
                    "remote_api": True,
                },
                "notes": "On-demand neural speech synthesis.",
            },
            {
                "id": "acestep_mlx",
                "name": "ACE-Step 1.5 Turbo (Music)",
                "endpoint": f"http://127.0.0.1:{self.music_port}",
                "status": "online" if music_ok else "standby",
                "capabilities": {
                    "detection": True,
                    "discovery": True,
                    "installed_discovery": True,
                    "download": False,
                    "load": True,
                    "unload": True,
                    "switch": False,
                    "inference": True,
                    "cancel": True,
                    "health": True,
                    "memory_reporting": False,
                    "streaming": False,
                    "concurrent_requests": False,
                    "remote_api": True,
                },
                "notes": "Explicit start/stop via Studio service manager; never auto-started.",
            },
            {
                "id": "comfyui",
                "name": "ComfyUI Visual AI Engine (Optional)",
                "endpoint": f"http://127.0.0.1:{self.comfy_port}",
                "status": "online" if comfy_ok else "offline",
                "capabilities": {
                    "detection": True,
                    "discovery": comfy_ok,
                    "installed_discovery": comfy_ok,
                    "download": False,
                    "load": False,
                    "unload": comfy_ok,
                    "switch": False,
                    "inference": comfy_ok,
                    "cancel": comfy_ok,
                    "health": True,
                    "memory_reporting": comfy_ok,
                    "streaming": False,
                    "concurrent_requests": False,
                    "remote_api": False,
                },
                "notes": "Optional local visual workflow engine.",
            },
        ]

    def list_models(
        self,
        modality: str | None = None,
        provider: str | None = None,
        state_filter: str | None = None,
        search: str | None = None,
    ) -> list[dict[str, Any]]:
        reg = self._load_registries()
        lms_ok, lms_data = (
            _probe_json(self.lmstudio_port, "/api/v0/models", timeout=1.5)
            if self.probe_live else (False, None)
        )
        lms_by_id: dict[str, dict[str, Any]] = {}
        if lms_ok and isinstance(lms_data, dict):
            for item in lms_data.get("data", []) or []:
                if item.get("id"):
                    lms_by_id[item["id"]] = item

        leases_by_model, jobs_by_model, usage_by_model, recent_lifecycle = self._db_runtime_state()
        downloading_ids = self._active_downloads()
        all_ids = sorted(set(reg.keys()) | set(lms_by_id.keys()))
        results: list[dict[str, Any]] = []

        for mid in all_ids:
            entry = reg.get(mid, {})
            lms_item = lms_by_id.get(mid)
            prov = _infer_provider(entry, lms_item is not None)
            caps = _infer_capabilities(entry, lms_item)
            active_jobs = jobs_by_model.get(mid, [])
            active_leases = leases_by_model.get(mid, [])
            usage = usage_by_model.get(mid, {})
            last_lc = recent_lifecycle.get(mid)

            has_loading_job = any(
                j.get("capability") == "model_load" or j.get("state") == "LOADING"
                for j in active_jobs
            )
            has_unloading_job = any(j.get("capability") == "model_unload" for j in active_jobs)
            has_running_inference = any(
                j.get("state") == "RUNNING" and j.get("capability") not in ("model_load", "model_unload")
                for j in active_jobs
            )

            path_val = entry.get("path")
            path_exists = bool(path_val and Path(str(path_val)).exists())

            if mid in downloading_ids:
                runtime_state = "downloading"
            elif has_unloading_job:
                runtime_state = "unloading"
            elif has_loading_job:
                runtime_state = "loading"
            elif has_running_inference:
                runtime_state = "busy"
            elif lms_item and lms_item.get("state") == "loaded":
                runtime_state = "loaded"
            elif lms_item is not None:
                runtime_state = "available"
            elif last_lc and last_lc.get("state") == "FAILED":
                runtime_state = "failed"
            elif path_exists:
                runtime_state = "installed"
            elif path_val and not path_exists:
                runtime_state = "unavailable"
            elif prov.startswith("lmstudio") and self.probe_live and not lms_ok:
                runtime_state = "unavailable"
            else:
                runtime_state = "listed"

            supports_load_unload = prov.startswith("lmstudio")
            can_unload = (
                supports_load_unload
                and runtime_state == "loaded"
                and not active_leases
                and not active_jobs
            )

            health = "healthy"
            if runtime_state == "failed":
                health = "failed"
            elif runtime_state == "unavailable":
                health = "offline"
            elif runtime_state in ("loading", "unloading", "downloading"):
                health = "transitioning"

            record = {
                "id": mid,
                "name": entry.get("name") or mid,
                "provider": prov,
                "registry_source": entry.get("_registry_source", "lmstudio_live"),
                "architecture": (lms_item or {}).get("arch") or entry.get("arch") or entry.get("family"),
                "format": entry.get("format") or ("mlx" if "mlx" in prov else "gguf" if lms_item else None),
                "quantization": (lms_item or {}).get("quantization") or entry.get("quant"),
                "size_bytes": entry.get("size_bytes"),
                "max_context": (lms_item or {}).get("max_context_length") or entry.get("max_context"),
                "publisher": (lms_item or {}).get("publisher") or entry.get("publisher"),
                "capabilities": caps,
                "state": runtime_state,
                "loaded": runtime_state in ("loaded", "busy"),
                "active_requests": len(active_jobs),
                "active_leases": len(active_leases),
                "supports_load": supports_load_unload,
                "supports_unload": supports_load_unload,
                "supports_switch": supports_load_unload,
                "can_unload_safely": can_unload,
                "last_used_at": usage.get("last_used_at"),
                "peak_memory_mb": usage.get("peak_memory_mb"),
                "load_count": usage.get("load_count", 0),
                "last_error": (last_lc.get("error") if (last_lc and last_lc.get("state") == "FAILED") else None),
                "health": health,
            }

            if modality and modality.lower() not in caps:
                continue
            if provider and provider.lower() not in prov.lower():
                continue
            if state_filter and runtime_state != state_filter.lower():
                continue
            if search:
                q = search.lower()
                hay = f"{mid} {record['name']} {prov} {' '.join(caps)}".lower()
                if q not in hay:
                    continue
            results.append(record)

        order = {
            "busy": 0, "loaded": 1, "loading": 2, "unloading": 3, "downloading": 4,
            "available": 5, "installed": 6, "listed": 7, "failed": 8, "unavailable": 9,
        }
        results.sort(key=lambda r: (order.get(r["state"], 99), r["id"]))
        return results

    def get_model(self, model_id: str) -> dict[str, Any] | None:
        models = self.list_models()
        target = next((m for m in models if m["id"] == model_id), None)
        if not target:
            return None
        leases_by_model, jobs_by_model, _, _ = self._db_runtime_state()
        detail = dict(target)
        detail["active_job_details"] = jobs_by_model.get(model_id, [])
        detail["active_lease_details"] = leases_by_model.get(model_id, [])
        return detail

    def check_unload_safety(self, model_id: str) -> dict[str, Any]:
        leases_by_model, jobs_by_model, _, _ = self._db_runtime_state()
        active_leases = leases_by_model.get(model_id, [])
        active_jobs = [
            j for j in jobs_by_model.get(model_id, [])
            if j.get("capability") != "model_unload"
        ]
        safe = (len(active_leases) == 0 and len(active_jobs) == 0)
        reason = "safe to unload" if safe else (
            f"blocked by {len(active_leases)} active lease(s) and {len(active_jobs)} active job(s); pass force=true to override"
        )
        return {
            "model": model_id,
            "safe": safe,
            "active_leases": active_leases,
            "active_jobs": active_jobs,
            "reason": reason,
        }

    def prepare_switch(self, target_model_id: str, *, force: bool = False) -> dict[str, Any]:
        models = self.list_models()
        by_id = {m["id"]: m for m in models}
        target = by_id.get(target_model_id)
        if not target:
            return {"ok": False, "code": "MODEL_NOT_FOUND", "status": 404,
                    "error": f"Model '{target_model_id}' not found in unified registry"}
        if not target.get("supports_load"):
            return {"ok": False, "code": "UNSUPPORTED_LIFECYCLE", "status": 422,
                    "error": f"Provider '{target['provider']}' runs on-demand and does not support explicit model switch"}

        to_unload: list[str] = []
        blockers: list[dict[str, Any]] = []
        for m in models:
            if m["id"] == target_model_id:
                continue
            if m["state"] in ("loaded", "busy") and m.get("supports_unload"):
                safety = self.check_unload_safety(m["id"])
                if not safety["safe"] and not force:
                    blockers.append(safety)
                else:
                    to_unload.append(m["id"])

        if blockers:
            return {
                "ok": False,
                "code": "ACTIVE_WORKLOAD_CONFLICT",
                "status": 409,
                "error": "Cannot switch models while another loaded model has active leases or jobs (pass force=true to override)",
                "blockers": blockers,
            }

        return {
            "ok": True,
            "target": target,
            "unload_models": to_unload,
            "force": force,
        }

    def route_request(
        self,
        task_type: str = "text_generation",
        requested_model: str | None = None,
        require_capabilities: list[str] | None = None,
    ) -> dict[str, Any]:
        models = self.list_models()
        by_id = {m["id"]: m for m in models}
        needed = set(require_capabilities or [])
        if task_type:
            needed.add(task_type.lower())

        if requested_model:
            m = by_id.get(requested_model)
            if not m:
                return {
                    "ok": False,
                    "error": f"Requested model '{requested_model}' not found in unified registry",
                    "code": "MODEL_NOT_FOUND",
                }
            if m["state"] in ("unavailable", "failed"):
                return {
                    "ok": False,
                    "error": f"Requested model '{requested_model}' is currently {m['state']}",
                    "code": "MODEL_UNAVAILABLE",
                    "model": requested_model,
                    "state": m["state"],
                }
            missing = sorted(needed - set(m["capabilities"]))
            if missing:
                return {
                    "ok": False,
                    "error": f"Model '{requested_model}' does not support required capabilities: {', '.join(missing)}",
                    "code": "CAPABILITY_MISMATCH",
                    "model": requested_model,
                    "model_capabilities": m["capabilities"],
                    "missing_capabilities": missing,
                }
            return {
                "ok": True,
                "model": m["id"],
                "provider": m["provider"],
                "state": m["state"],
                "capabilities": m["capabilities"],
                "reason": "explicit user selection verified compatible",
                "fallback": False,
            }

        compatible = [
            m for m in models
            if needed.issubset(set(m["capabilities"])) and m["state"] not in ("unavailable", "failed")
        ]
        if not compatible:
            return {
                "ok": False,
                "error": f"No available model supports required capabilities: {', '.join(sorted(needed))}",
                "code": "NO_COMPATIBLE_MODEL",
                "required_capabilities": sorted(needed),
            }

        chosen = compatible[0]
        return {
            "ok": True,
            "model": chosen["id"],
            "provider": chosen["provider"],
            "state": chosen["state"],
            "capabilities": chosen["capabilities"],
            "reason": f"selected highest-readiness compatible model ({chosen['state']}) for {', '.join(sorted(needed))}",
            "fallback": len(compatible) > 1 and chosen["state"] != "loaded",
            "alternatives": [m["id"] for m in compatible[1:4]],
        }
