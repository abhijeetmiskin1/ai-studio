#!/usr/bin/env python3
"""Versioned /api/v1/* route dispatcher for AI Studio Central Platform.

Delegated from `scripts/studio_api.py` so every request inherits host/origin
validation, authentication, rate limiting, `X-Request-Id`, and `request_logs`
attribution without creating a second competing server.
"""
from __future__ import annotations

import json
import os
import queue
import re
from pathlib import Path
from typing import Any
from urllib.parse import unquote

from integrations.platform.device_auth import DeviceAuthAndAttribution
from integrations.platform.media_service import MAX_UPLOAD_BYTES, MediaAssetService
from integrations.platform.models_hub import ModelControlCenter

ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,120}$")
MODEL_ID_RE = re.compile(r"^[A-Za-z0-9._/@:-]{1,140}$")


def _extract_model_id_and_action(path: str, prefix: str = "/api/v1/models/") -> tuple[str | None, str | None]:
    rest = unquote(path[len(prefix):]).strip("/")
    if not rest:
        return None, None
    for action in ("load", "unload", "switch"):
        suffix = "/" + action
        if rest.endswith(suffix):
            mid = rest[: -len(suffix)]
            return mid, action
    return rest, None


class CentralPlatformV1:
    def __init__(
        self,
        studio_root: str | Path,
        db_path: str | Path,
        outputs_root: str | Path,
        valid_scopes: set[str],
        probe_live: bool = True,
    ):
        self.root = Path(studio_root)
        self.db_path = Path(db_path)
        self.outputs_root = Path(outputs_root)
        self.valid_scopes = valid_scopes
        self.models = ModelControlCenter(studio_root=self.root, db_path=self.db_path, probe_live=probe_live)
        self.media = MediaAssetService(studio_root=self.root, db_path=self.db_path, outputs_root=self.outputs_root)
        self.auth = DeviceAuthAndAttribution(db_path=self.db_path)
        self._plugins = None
        self._gateway = None

    def _get_plugins(self):
        if self._plugins is None:
            from integrations.plugins.registry import PluginRegistry
            self._plugins = PluginRegistry(db_path=self.db_path)
        return self._plugins

    def _get_gateway(self):
        if self._gateway is None:
            from integrations.agent.gateway import ToolGateway
            self._gateway = ToolGateway(db_path=self.db_path)
        return self._gateway

    # ------------------------------------------------------------------
    # GET /api/v1/*
    # ------------------------------------------------------------------
    def handle_get(self, h: Any, path: str) -> bool:
        if path == "/api/v1/openapi.yaml":
            spec = self.root / "docs" / "api" / "AI_STUDIO_OPENAPI.yaml"
            if not spec.is_file():
                h.send_json(404, {"ok": False, "error": "openapi spec not found"})
                return True
            raw = spec.read_bytes()
            h.send_response(200)
            h.send_header("Content-Type", "application/yaml; charset=utf-8")
            h.send_header("Content-Length", str(len(raw)))
            h.send_header("X-Request-Id", getattr(h, "request_id", ""))
            h.end_headers()
            h.wfile.write(raw)
            return True

        if path == "/api/v1/models":
            if not (h.has_scope("status:read") or h.has_scope("models:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read or models:read"})
                return True
            items = self.models.list_models(
                modality=h.param("modality") or None,
                provider=h.param("provider") or None,
                state_filter=h.param("state") or None,
                search=h.param("q") or None,
            )
            h.send_json(200, {"ok": True, "count": len(items), "models": items})
            return True

        if path in ("/api/v1/models/providers", "/api/v1/providers"):
            if not (h.has_scope("status:read") or h.has_scope("models:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read or models:read"})
                return True
            provs = self.models.providers()
            h.send_json(200, {"ok": True, "providers": provs})
            return True

        if path.startswith("/api/v1/models/"):
            if not (h.has_scope("status:read") or h.has_scope("models:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read or models:read"})
                return True
            mid, action = _extract_model_id_and_action(path)
            if action is not None or not mid or ".." in mid or not MODEL_ID_RE.match(mid):
                h.send_json(400, {"ok": False, "error": "bad model id"})
                return True
            detail = self.models.get_model(mid)
            if not detail:
                h.send_json(404, {"ok": False, "error": "model not found", "code": "MODEL_NOT_FOUND"})
                return True
            h._logged_requested_model = mid
            h._logged_selected_model = mid
            h._logged_provider = detail.get("provider")
            h.send_json(200, {"ok": True, "model": detail})
            return True

        if path == "/api/v1/devices":
            if not (h.is_master() or h.has_scope("devices:manage") or h.has_scope("status:read")):
                h.send_json(403, {"ok": False, "error": "master, devices:manage, or status:read scope required"})
                return True
            h.send_json(200, {"ok": True, "devices": self.auth.list_devices()})
            return True

        if path == "/api/v1/assets":
            if not (h.has_scope("artifacts:read") or h.has_scope("assets:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: artifacts:read or assets:read"})
                return True
            res = self.media.list_assets(
                requester_client_id=getattr(h, "client_id", "master"),
                is_master=h.is_master(),
                modality=h.param("modality") or None,
                collection=h.param("collection") or None,
                search=h.param("q") or None,
                favorite_only=(h.param("favorite") == "1"),
                limit=h.int_param("limit", 50, 1, 200),
                offset=h.int_param("offset", 0, 0, 100000),
            )
            h.send_json(200, {"ok": True, **res})
            return True

        if path.startswith("/api/v1/assets/") and path.endswith("/verify"):
            if not (h.has_scope("artifacts:read") or h.has_scope("assets:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: artifacts:read or assets:read"})
                return True
            aid = path.split("/")[4]
            if not ID_RE.match(aid or ""):
                h.send_json(400, {"ok": False, "error": "bad asset id"})
                return True
            res = self.media.verify_asset(
                aid,
                requester_client_id=getattr(h, "client_id", "master"),
                is_master=h.is_master(),
            )
            if res is None:
                h.send_json(404, {"ok": False, "error": "asset not found or access denied"})
                return True
            code = 200 if res.get("intact") else (410 if not res.get("exists") else 409)
            h._logged_asset_ids = [aid]
            h.send_json(code, res)
            return True

        if path.startswith("/api/v1/assets/") and path.endswith("/stream"):
            if not (h.has_scope("artifacts:read") or h.has_scope("assets:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: artifacts:read or assets:read"})
                return True
            aid = path.split("/")[4]
            if not ID_RE.match(aid or ""):
                h.send_json(400, {"ok": False, "error": "bad asset id"})
                return True
            status, file_path, meta = self.media.get_asset_file_status(
                aid,
                requester_client_id=getattr(h, "client_id", "master"),
                is_master=h.is_master(),
            )
            if status == "not_found" or meta is None:
                h.send_json(404, {"ok": False, "error": "asset not found or access denied"})
                return True
            if status == "symlink_blocked":
                h._logged_error_code = "SYMLINK_BLOCKED"
                h.send_json(403, {"ok": False, "error": "asset path blocked (symlink)", "code": "SYMLINK_BLOCKED"})
                return True
            if status == "missing_on_disk" or file_path is None:
                h._logged_error_code = "ASSET_MISSING"
                h.send_json(410, {"ok": False, "error": "asset file missing on disk", "code": "ASSET_MISSING"})
                return True
            h._logged_asset_ids = [aid]
            self._stream_file(h, file_path, meta, download=(h.param("download") == "1"))
            return True

        if path.startswith("/api/v1/assets/"):
            if not (h.has_scope("artifacts:read") or h.has_scope("assets:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: artifacts:read or assets:read"})
                return True
            aid = path.split("/")[4]
            if not ID_RE.match(aid or ""):
                h.send_json(400, {"ok": False, "error": "bad asset id"})
                return True
            asset = self.media.get_asset(
                aid,
                requester_client_id=getattr(h, "client_id", "master"),
                is_master=h.is_master(),
            )
            if not asset:
                h.send_json(404, {"ok": False, "error": "asset not found or access denied"})
                return True
            h._logged_asset_ids = [aid]
            h.send_json(200, {"ok": True, "asset": asset})
            return True

        if path == "/api/v1/requests":
            if not (h.has_scope("status:read") or h.has_scope("requests:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read or requests:read"})
                return True
            res = self.auth.query_requests(
                requester_client_id=getattr(h, "client_id", "master"),
                is_master=h.is_master(),
                client_id=h.param("client_id") or None,
                device_id=h.param("device_id") or None,
                app_name=h.param("app_name") or None,
                model=h.param("model") or None,
                provider=h.param("provider") or None,
                status=h.param("status") or None,
                request_id=h.param("request_id") or None,
                limit=h.int_param("limit", 50, 1, 200),
                offset=h.int_param("offset", 0, 0, 100000),
            )
            h.send_json(200, {"ok": True, **res})
            return True

        if path == "/api/v1/activity/stream":
            if not h.is_master() and not h.has_scope("status:read"):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read"})
                return True
            self._serve_sse(h)
            return True

        if path == "/api/v1/plugins":
            if not (h.is_master() or h.has_scope("status:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read"})
                return True
            cat = self._get_plugins().list_catalogue(
                category=h.param("category") or None,
                search=h.param("q") or None,
            )
            h.send_json(200, {"ok": True, **cat})
            return True

        if path == "/api/v1/tools":
            if not (h.is_master() or h.has_scope("status:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read"})
                return True
            only_en = h.param("all") != "1"
            tools = self._get_gateway().discover_tools(only_enabled=only_en)
            h.send_json(200, {"ok": True, "count": len(tools), "tools": tools})
            return True

        if path == "/api/v1/agent/activity":
            if not (h.is_master() or h.has_scope("status:read") or h.has_scope("requests:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: status:read"})
                return True
            items = self._get_gateway().list_activity(
                limit=h.int_param("limit", 50, 1, 200),
                plugin_id=h.param("plugin_id") or None,
                request_id=h.param("request_id") or None,
            )
            h.send_json(200, {"ok": True, "count": len(items), "activity": items})
            return True

        return False

    # ------------------------------------------------------------------
    # POST /api/v1/*
    # ------------------------------------------------------------------
    def handle_post(self, h: Any, path: str) -> bool:
        if path == "/api/v1/models/route":
            if not (h.has_scope("status:read") or h.has_scope("models:read") or h.has_scope("models:use")):
                h.send_json(403, {"ok": False, "error": "missing scope: models:read"})
                return True
            body = h.body() or {}
            raw_task = str(body.get("task_type") or body.get("task") or "text_generation").strip().lower()
            task_aliases = {
                "chat": "text_generation",
                "general": "text_generation",
                "general_chat": "text_generation",
                "code": "coding",
                "math": "reasoning",
                "logic": "reasoning",
                "image_analysis": "vision",
                "tts": "speech",
                "stt": "audio",
            }
            task_type = task_aliases.get(raw_task, raw_task or "text_generation")
            req_model = body.get("model")
            res = self.models.route_request(
                task_type=task_type,
                requested_model=req_model,
                require_capabilities=body.get("require_capabilities"),
            )
            h._logged_task_type = task_type
            h._logged_requested_model = req_model
            h._logged_selected_model = res.get("model")
            h._logged_provider = res.get("provider")
            if not res.get("ok"):
                h._logged_error_code = res.get("code")
            code = 200 if res.get("ok") else (
                404 if res.get("code") == "MODEL_NOT_FOUND" else (
                    503 if res.get("code") == "MODEL_UNAVAILABLE" else 422
                )
            )
            h.send_json(code, res)
            return True

        if path == "/api/v1/models/switch":
            if not h.has_scope("models:manage"):
                h._logged_error_code = "MISSING_SCOPE"
                h.send_json(403, {"ok": False, "error": "missing scope: models:manage", "required_scope": "models:manage"})
                return True
            body = h.body() or {}
            mid = str(body.get("target_model") or body.get("model") or "").strip()
            if not mid or ".." in mid or not MODEL_ID_RE.match(mid):
                h._logged_error_code = "BAD_PARAMS"
                h.send_json(400, {"ok": False, "error": "target_model is required and must be a valid model id"})
                return True
            return self._handle_model_switch(h, mid, body)

        if path.startswith("/api/v1/models/"):
            mid, action = _extract_model_id_and_action(path)
            if action not in ("load", "unload", "switch") or not mid or ".." in mid or not MODEL_ID_RE.match(mid):
                return False
            if not h.has_scope("models:manage"):
                h._logged_error_code = "MISSING_SCOPE"
                h.send_json(403, {"ok": False, "error": "missing scope: models:manage", "required_scope": "models:manage"})
                return True
            body = h.body() or {}
            h._logged_requested_model = mid
            h._logged_task_type = f"model_{action}"

            if action == "load":
                detail = self.models.get_model(mid)
                if not detail:
                    h._logged_error_code = "MODEL_NOT_FOUND"
                    h.send_json(404, {"ok": False, "error": f"Model '{mid}' not found", "code": "MODEL_NOT_FOUND"})
                    return True
                h._logged_selected_model = mid
                h._logged_provider = detail.get("provider")
                if not detail.get("supports_load"):
                    h._logged_error_code = "UNSUPPORTED_LIFECYCLE"
                    h.send_json(422, {
                        "ok": False,
                        "error": f"Provider '{detail['provider']}' runs on-demand and does not support explicit load",
                        "code": "UNSUPPORTED_LIFECYCLE",
                    })
                    return True
                try:
                    payload = {
                        "context": int(body.get("context", 8192)),
                        "parallel": int(body.get("parallel", 1)),
                        "ttl": int(body.get("ttl", 600)),
                    }
                except (TypeError, ValueError):
                    h._logged_error_code = "BAD_PARAMS"
                    h.send_json(400, {"ok": False, "error": "invalid load parameters"})
                    return True
                h.insert_job("model_load", mid, payload, None)
                return True

            if action == "unload":
                detail = self.models.get_model(mid)
                if not detail:
                    h._logged_error_code = "MODEL_NOT_FOUND"
                    h.send_json(404, {"ok": False, "error": f"Model '{mid}' not found", "code": "MODEL_NOT_FOUND"})
                    return True
                h._logged_selected_model = mid
                h._logged_provider = detail.get("provider")
                if not detail.get("supports_unload"):
                    h._logged_error_code = "UNSUPPORTED_LIFECYCLE"
                    h.send_json(422, {
                        "ok": False,
                        "error": f"Provider '{detail['provider']}' does not support explicit unload",
                        "code": "UNSUPPORTED_LIFECYCLE",
                    })
                    return True
                force = bool(body.get("force", False))
                safety = self.models.check_unload_safety(mid)
                if not safety["safe"] and not force:
                    h._logged_error_code = "ACTIVE_WORKLOAD_CONFLICT"
                    h.send_json(409, {
                        "ok": False,
                        "error": safety["reason"],
                        "code": "ACTIVE_WORKLOAD_CONFLICT",
                        "model": mid,
                        "active_leases": safety["active_leases"],
                        "active_jobs": safety["active_jobs"],
                    })
                    return True
                h.insert_job("model_unload", mid, {"model": mid, "force": force}, 10)
                return True

            if action == "switch":
                return self._handle_model_switch(h, mid, body)

        if path == "/api/v1/pairing/create":
            if not h.is_master() and not h.has_scope("devices:manage"):
                h.send_json(403, {"ok": False, "error": "master or devices:manage scope required"})
                return True
            body = h.body() or {}
            device_name = str(body.get("device_name") or body.get("name") or "").strip()
            if not device_name:
                h.send_json(400, {"ok": False, "error": "device_name required"})
                return True
            requested = body.get("scopes") or ["status:read", "models:read", "chat:execute", "jobs:read", "artifacts:read", "assets:upload"]
            if isinstance(requested, str):
                requested = [x.strip() for x in requested.split(",") if x.strip()]
            bad = [x for x in requested if x not in self.valid_scopes]
            if bad:
                h.send_json(400, {"ok": False, "error": "unknown scopes: " + ", ".join(bad)})
                return True
            res = self.auth.create_pairing(
                device_name=device_name,
                platform=str(body.get("platform") or "macos"),
                app_name=str(body.get("app_name") or "client"),
                scopes=requested,
                rate_limit_rpm=int(body.get("rate_limit_rpm") or 60),
                ttl_seconds=int(body.get("ttl_seconds") or 600),
            )
            h.send_json(201, {"ok": True, **res})
            return True

        if path.startswith("/api/v1/devices/") and path.endswith("/rotate"):
            if not h.is_master() and not h.has_scope("devices:manage"):
                h.send_json(403, {"ok": False, "error": "master or devices:manage scope required"})
                return True
            cid = path.split("/")[4]
            if not ID_RE.match(cid or ""):
                h.send_json(400, {"ok": False, "error": "bad device/client id"})
                return True
            try:
                res = self.auth.rotate_token(cid)
                h.send_json(200, {"ok": True, **res})
            except KeyError:
                h.send_json(404, {"ok": False, "error": "client not found"})
            except ValueError as exc:
                h.send_json(409, {"ok": False, "error": str(exc)})
            return True

        if path == "/api/v1/assets":
            if not h.has_scope("assets:upload"):
                h.send_json(403, {"ok": False, "error": "missing scope: assets:upload"})
                return True
            try:
                n = int(h.headers.get("Content-Length") or 0)
            except (TypeError, ValueError):
                h.send_json(400, {"ok": False, "error": "invalid Content-Length"})
                return True
            if n <= 0 or n > MAX_UPLOAD_BYTES:
                h.send_json(413 if n > MAX_UPLOAD_BYTES else 400, {"ok": False, "error": f"upload size must be 1..{MAX_UPLOAD_BYTES} bytes"})
                return True
            raw = h.rfile.read(n)
            filename = h.headers.get("X-Asset-Filename") or "upload.bin"
            sharing = h.headers.get("X-Asset-Sharing") or "private"
            collection = h.headers.get("X-Asset-Collection") or "default"
            tags_raw = h.headers.get("X-Asset-Tags") or ""
            tags = [t.strip() for t in tags_raw.split(",") if t.strip()]
            try:
                asset = self.media.store_upload(
                    owner_client_id=getattr(h, "client_id", "master"),
                    owner_client_name=getattr(h, "client_name", "AI Studio"),
                    filename=filename,
                    data=raw,
                    declared_mime=h.headers.get("Content-Type"),
                    sharing_scope=sharing,
                    collection=collection,
                    tags=tags,
                    model_id=h.headers.get("X-Asset-Model") or None,
                    provider=h.headers.get("X-Asset-Provider") or None,
                    job_id=h.headers.get("X-Asset-Job-Id") or None,
                    request_id=getattr(h, "request_id", None),
                )
                h._logged_asset_ids = [asset["asset_id"]]
                h._logged_task_type = "asset_upload"
                h.send_json(201, {"ok": True, "asset": asset})
            except ValueError as exc:
                h._logged_error_code = "INVALID_UPLOAD"
                h.send_json(400, {"ok": False, "error": str(exc)})
            return True

        if path == "/api/v1/assets/reindex":
            if not h.is_master():
                h.send_json(403, {"ok": False, "error": "master token required"})
                return True
            res = self.media.index_outputs()
            h.send_json(200, res)
            return True

        if path.startswith("/api/v1/assets/") and path.endswith("/verify"):
            if not (h.has_scope("artifacts:read") or h.has_scope("assets:read")):
                h.send_json(403, {"ok": False, "error": "missing scope: artifacts:read or assets:read"})
                return True
            aid = path.split("/")[4]
            if not ID_RE.match(aid or ""):
                h.send_json(400, {"ok": False, "error": "bad asset id"})
                return True
            res = self.media.verify_asset(
                aid,
                requester_client_id=getattr(h, "client_id", "master"),
                is_master=h.is_master(),
            )
            if res is None:
                h.send_json(404, {"ok": False, "error": "asset not found or access denied"})
                return True
            code = 200 if res.get("intact") else (410 if not res.get("exists") else 409)
            h._logged_asset_ids = [aid]
            h.send_json(code, res)
            return True

        if path == "/api/v1/tools/execute":
            if not (h.is_master() or h.has_scope("chat:execute")):
                h._logged_error_code = "MISSING_SCOPE"
                h.send_json(403, {"ok": False, "error": "missing scope: chat:execute", "code": "MISSING_SCOPE"})
                return True
            body = h.body() or {}
            tool_name = str(body.get("tool_name") or "").strip()
            if not tool_name:
                h._logged_error_code = "INVALID_TOOL_IDENTITY"
                h.send_json(400, {"ok": False, "code": "INVALID_TOOL_IDENTITY", "error": "tool_name is required"})
                return True
            arguments = body.get("arguments")
            if arguments is None:
                arguments = {}
            if not isinstance(arguments, dict):
                h._logged_error_code = "INVALID_ARGUMENTS"
                h.send_json(400, {"ok": False, "code": "INVALID_ARGUMENTS", "error": "arguments must be a JSON object"})
                return True
            timeout_s = body.get("timeout_s")
            if timeout_s is not None:
                try:
                    timeout_s = max(0.5, min(float(timeout_s), 120.0))
                except (TypeError, ValueError):
                    h._logged_error_code = "INVALID_ARGUMENTS"
                    h.send_json(400, {"ok": False, "code": "INVALID_ARGUMENTS", "error": "timeout_s must be numeric"})
                    return True
            req_id = getattr(h, "request_id", None) or None
            model_id = str(body.get("model_id") or "")
            h._logged_task_type = "tool_execute"
            h._logged_requested_model = model_id or None
            # Security invariant (PK-SEC-001): NEVER accept approved_once=True over HTTP.
            res = self._get_gateway().execute_tool(
                tool_name=tool_name,
                arguments=arguments,
                conversation_id=str(body.get("conversation_id") or ""),
                model_id=model_id,
                compat_mode=str(body.get("compat_mode") or "native"),
                approved_once=False,
                approval_id=(str(body.get("approval_id")) if body.get("approval_id") else None),
                approval_token=(str(body.get("approval_token")) if body.get("approval_token") else None),
                request_id=req_id,
                timeout_s=timeout_s,
                fail_closed_on_audit_error=True,
            )
            if isinstance(res, dict):
                app_req = res.get("approval_request")
                if isinstance(app_req, dict):
                    if app_req.get("approval_id") and not res.get("approval_id"):
                        res["approval_id"] = app_req["approval_id"]
                    if app_req.get("approval_token") and not res.get("approval_token"):
                        res["approval_token"] = app_req["approval_token"]
                if res.get("execution_id") and not res.get("activity_id"):
                    res["activity_id"] = res["execution_id"]
            if not res.get("ok"):
                h._logged_error_code = res.get("code") or res.get("status")
            status_code = self._tool_execute_http_status(res)
            h.send_json(status_code, res)
            return True

        if path == "/api/v1/plugins/install":
            if not h.is_master():
                h.send_json(403, {"ok": False, "error": "master token required to install plugins"})
                return True
            body = h.body() or {}
            res = self._get_plugins().install_plugin(
                plugin_id=body.get("plugin_id"),
                manifest=body.get("manifest"),
                approved_roots=body.get("approved_roots"),
                enable=bool(body.get("enable", True)),
            )
            h.send_json(200 if res.get("ok") else 400, res)
            return True

        if path == "/api/v1/plugins/permissions":
            if not h.is_master():
                h.send_json(403, {"ok": False, "error": "master token required to modify plugin permissions"})
                return True
            body = h.body() or {}
            res = self._get_plugins().set_permission(
                plugin_id=str(body.get("plugin_id") or ""),
                category=str(body.get("category") or ""),
                decision=str(body.get("decision") or "denied"),
                conversation_id=str(body.get("conversation_id") or ""),
                updated_by="owner",
            )
            h.send_json(200 if res.get("ok") else 400, res)
            return True

        if path == "/api/v1/agent/route":
            if not (h.is_master() or h.has_scope("status:read") or h.has_scope("chat:execute")):
                h.send_json(403, {"ok": False, "error": "missing scope: chat:execute or status:read"})
                return True
            from integrations.agent.runtime import classify_intent_and_route, resolve_model_capabilities
            body = h.body() or {}
            caps = resolve_model_capabilities(str(body.get("model_id") or "qwen2.5-coder"))
            tools = self._get_gateway().discover_tools(only_enabled=bool(body.get("only_enabled", True)))
            route = classify_intent_and_route(str(body.get("query") or ""), tools, max_tools=int(caps["max_tools"]))
            h.send_json(200, {"ok": True, "model_capabilities": caps, "routing": route})
            return True

        return False

    def _handle_model_switch(self, h: Any, mid: str, body: dict[str, Any]) -> bool:
        force = bool(body.get("force", False))
        h._logged_requested_model = mid
        h._logged_task_type = "model_switch"
        plan = self.models.prepare_switch(mid, force=force)
        if not plan.get("ok"):
            h._logged_error_code = plan.get("code")
            h.send_json(int(plan.get("status") or 409), plan)
            return True
        target = plan["target"]
        h._logged_selected_model = mid
        h._logged_provider = target.get("provider")
        unload_jobs: list[dict[str, Any]] = []
        for um in plan["unload_models"]:
            jid = h.create_job_record("model_unload", um, {"model": um, "force": force}, 10)
            unload_jobs.append({"model": um, "job_id": jid})
        try:
            load_payload = {
                "context": int(body.get("context", 8192)),
                "parallel": int(body.get("parallel", 1)),
                "ttl": int(body.get("ttl", 600)),
            }
        except (TypeError, ValueError):
            h._logged_error_code = "BAD_PARAMS"
            h.send_json(400, {"ok": False, "error": "invalid load parameters"})
            return True
        load_jid = h.create_job_record("model_load", mid, load_payload, None)
        h._logged_job_id = load_jid
        h.send_json(202, {
            "ok": True,
            "action": "switch",
            "target_model": mid,
            "provider": target.get("provider"),
            "unload_jobs": unload_jobs,
            "load_job_id": load_jid,
            "poll": "/api/jobs/" + load_jid,
        })
        return True

    @staticmethod
    def _tool_execute_http_status(res: dict[str, Any]) -> int:
        if res.get("ok"):
            return 200
        code = str(res.get("code") or "")
        status = str(res.get("status") or "")
        if code == "APPROVAL_REQUIRED" or status == "pending_approval":
            return 202
        if code == "RATE_LIMIT_EXCEEDED" or res.get("http_status") == 429:
            return 429
        if code in ("PERMISSION_DENIED", "SERVER_DISABLED", "PLUGIN_DISABLED", "PLUGIN_NOT_INSTALLED", "PERMISSION_REAPPROVAL_REQUIRED"):
            return 403
        if code.startswith("APPROVAL_") or res.get("http_status") == 409:
            return 409
        if code in ("INVALID_TOOL_IDENTITY", "INVALID_ARGUMENTS", "UNKNOWN_TOOL", "UNKNOWN_SERVER"):
            return 400
        if code == "TIMEOUT" or status == "timeout":
            return 504
        if code == "AUDIT_WRITE_FAILURE":
            return 500
        explicit = res.get("http_status")
        if isinstance(explicit, int) and 400 <= explicit <= 599:
            return explicit
        return 500

    # ------------------------------------------------------------------
    # PATCH & DELETE /api/v1/assets/{id}
    # ------------------------------------------------------------------
    def handle_patch(self, h: Any, path: str) -> bool:
        if path.startswith("/api/v1/assets/"):
            aid = path.split("/")[4]
            if not ID_RE.match(aid or ""):
                h.send_json(400, {"ok": False, "error": "bad asset id"})
                return True
            body = h.body() or {}
            try:
                updated = self.media.update_asset(
                    aid,
                    requester_client_id=getattr(h, "client_id", "master"),
                    is_master=h.is_master(),
                    sharing_scope=body.get("sharing_scope"),
                    tags=body.get("tags"),
                    collection=body.get("collection"),
                    favorite=body.get("favorite"),
                )
            except PermissionError as exc:
                h.send_json(403, {"ok": False, "error": str(exc)})
                return True
            if not updated:
                h.send_json(404, {"ok": False, "error": "asset not found"})
                return True
            h._logged_asset_ids = [aid]
            h.send_json(200, {"ok": True, "asset": updated})
            return True
        return False

    def handle_delete(self, h: Any, path: str) -> bool:
        if path.startswith("/api/v1/assets/"):
            if not h.has_scope("assets:delete"):
                h.send_json(403, {"ok": False, "error": "missing scope: assets:delete"})
                return True
            aid = path.split("/")[4]
            if not ID_RE.match(aid or ""):
                h.send_json(400, {"ok": False, "error": "bad asset id"})
                return True
            try:
                deleted = self.media.delete_asset(
                    aid,
                    requester_client_id=getattr(h, "client_id", "master"),
                    is_master=h.is_master(),
                )
            except PermissionError as exc:
                h.send_json(403, {"ok": False, "error": str(exc)})
                return True
            if not deleted:
                h.send_json(404, {"ok": False, "error": "asset not found"})
                return True
            h._logged_asset_ids = [aid]
            h.send_json(200, {"ok": True, "deleted": aid})
            return True
        return False

    # ------------------------------------------------------------------
    # Streaming Helpers (Zero-Copy Range Video/Audio & Live SSE)
    # ------------------------------------------------------------------
    def _stream_file(self, h: Any, file_path: Path, meta: dict[str, Any], download: bool = False) -> None:
        fd = os.open(str(file_path), os.O_RDONLY | os.O_NOFOLLOW)
        try:
            size = os.fstat(fd).st_size
            start = 0
            end = size - 1
            status = 200
            rng = h.headers.get("Range", "")
            if rng.startswith("bytes=") and "," not in rng:
                try:
                    a, _, b = rng[6:].partition("-")
                    if a:
                        start = int(a)
                    if b:
                        end = min(int(b), size - 1)
                    if not a and b:
                        start = max(0, size - int(b))
                        end = size - 1
                    if start < 0 or start > end or start >= size:
                        raise ValueError()
                    status = 206
                except Exception:
                    start, end, status = 0, size - 1, 200
            length = max(0, end - start + 1)
            h._last_status = status
            h.send_response(status)
            h.send_header("Content-Type", meta["mime_type"])
            h.send_header("Content-Length", str(length))
            h.send_header("Accept-Ranges", "bytes")
            h.send_header("X-Asset-Sha256", meta["sha256"])
            h.send_header("X-Content-Type-Options", "nosniff")
            h.send_header("X-Request-Id", getattr(h, "request_id", ""))
            if download:
                h.send_header("Content-Disposition", f'attachment; filename="{meta["filename"]}"')
            if status == 206:
                h.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            h.end_headers()
            os.lseek(fd, start, os.SEEK_SET)
            remaining = length
            while remaining > 0:
                chunk = os.read(fd, min(1024 * 1024, remaining))
                if not chunk:
                    break
                h.wfile.write(chunk)
                remaining -= len(chunk)
        finally:
            os.close(fd)

    def _serve_sse(self, h: Any) -> None:
        h.send_response(200)
        h.send_header("Content-Type", "text/event-stream")
        h.send_header("Cache-Control", "no-cache")
        h.send_header("Connection", "close")
        h.send_header("X-Request-Id", getattr(h, "request_id", ""))
        h.end_headers()
        h.close_connection = True
        max_events = h.int_param("max_events", 0, 0, 500)
        sub = self.auth.bus.subscribe()
        sent = 0
        try:
            hello = json.dumps({"type": "connected", "request_id": getattr(h, "request_id", "")})
            h.wfile.write(f"event: connected\ndata: {hello}\n\n".encode("utf-8"))
            h.wfile.flush()
            while True:
                try:
                    msg = sub.get(timeout=15.0)
                    data = json.dumps(msg, default=str)
                    h.wfile.write(f"event: {msg['type']}\ndata: {data}\n\n".encode("utf-8"))
                    h.wfile.flush()
                    sent += 1
                    if max_events and sent >= max_events:
                        break
                except queue.Empty:
                    h.wfile.write(b": keepalive\n\n")
                    h.wfile.flush()
                    if max_events:
                        break
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            self.auth.bus.unsubscribe(sub)
