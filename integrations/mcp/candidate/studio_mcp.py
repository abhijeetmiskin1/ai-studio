#!/usr/bin/env python3
"""Candidate AI Studio MCP server (stdio, JSON-RPC 2.0).

Candidate-only: uses the isolated candidate API on 17802 (or AI_STUDIO_PORT),
candidate client token, and candidate compute token. It never reads the
production master token. stdout is protocol only; diagnostics go to stderr.
Supports MCP 2026-07-28 (server/discover), 2025-11-25, 2025-06-18, and 2024-11-05,
including Tools, Resources, and Prompts.
"""
import hashlib
import http.client
import json
import os
import stat
import sys
import urllib.parse
from pathlib import Path

STUDIO_ROOT = Path(__file__).resolve().parents[3]
HOST = os.environ.get("AI_STUDIO_HOST", "127.0.0.1")
PORT = int(os.environ.get("AI_STUDIO_PORT", "17802"))
COMPUTE_HOST = os.environ.get("AI_STUDIO_COMPUTE_HOST", "127.0.0.1")
COMPUTE_PORT = int(os.environ.get("AI_STUDIO_COMPUTE_PORT", "17810"))
TOKEN_FILE = str(STUDIO_ROOT / "candidate" / "config" / "mcp_client_token")
FALLBACK_TOKEN_FILE = os.path.expanduser("~/AppData/Ai studio/candidate/config/mcp_client_token")
COMPUTE_TOKEN_FILE = str(STUDIO_ROOT / "candidate" / "config" / "compute_token")
FALLBACK_COMPUTE_TOKEN_FILE = os.path.expanduser("~/AppData/Ai studio/candidate/config/compute_token")
ENV_TOKEN = "AI_STUDIO_MCP_TOKEN"
MAX_BODY = 524288
SERVER_VERSION = "1.7.0"


def log(message):
    sys.stderr.write("[ai-studio-mcp-candidate] " + str(message) + "\n")
    sys.stderr.flush()


def _read_secret_file(primary, fallback):
    for path in (primary, fallback):
        try:
            st = os.stat(path)
        except OSError:
            continue
        mode = stat.S_IMODE(st.st_mode)
        if mode & 0o077:
            log("refusing credential file with group/world permissions: " + path)
            return ""
        try:
            with open(path, "r", encoding="utf-8") as f:
                val = f.read().strip()
                if val:
                    return val
        except OSError:
            continue
    return ""


def token():
    value = os.environ.get(ENV_TOKEN, "").strip()
    if value:
        return value
    return _read_secret_file(TOKEN_FILE, FALLBACK_TOKEN_FILE)


def call(method, path, body=None, idem=None, timeout=120):
    value = token()
    if not value:
        return {"ok": False, "error": "candidate MCP credential missing"}
    conn = http.client.HTTPConnection(HOST, PORT, timeout=timeout)
    headers = {"Authorization": "Bearer " + value, "X-Client-Name": "ai-studio-mcp"}
    payload = None
    if body is not None:
        payload = json.dumps(body)
        headers["Content-Type"] = "application/json"
        headers["X-Studio-Request"] = "1"
    if idem:
        headers["Idempotency-Key"] = idem
    try:
        conn.request(method, path, body=payload, headers=headers)
        resp = conn.getresponse()
        raw = resp.read(MAX_BODY)
        status = resp.status
    except Exception as exc:
        conn.close()
        return {"ok": False, "error": "candidate studio API unreachable: " + str(exc), "unreachable": True}
    conn.close()
    try:
        data = json.loads(raw)
    except Exception:
        return {"ok": False, "error": "invalid JSON from candidate studio API", "http": status}
    if status >= 400:
        data.setdefault("http", status)
        data.setdefault("ok", False)
    return data


def compute_token():
    value = os.environ.get("AI_STUDIO_COMPUTE_TOKEN", "").strip()
    if value:
        return value
    return _read_secret_file(COMPUTE_TOKEN_FILE, FALLBACK_COMPUTE_TOKEN_FILE)


def compute_call(method, path, body=None):
    value = compute_token()
    if not value:
        return {"ok": False, "error": "candidate compute credential missing"}
    conn = http.client.HTTPConnection(COMPUTE_HOST, COMPUTE_PORT, timeout=120)
    headers = {
        "Authorization": "Bearer " + value,
        "X-Compute-Client": hashlib.sha256(value.encode()).hexdigest()[:12],
    }
    payload = None
    if body is not None:
        payload = json.dumps(body)
        headers["Content-Type"] = "application/json"
    try:
        conn.request(method, path, body=payload, headers=headers)
        resp = conn.getresponse()
        raw = resp.read(MAX_BODY)
        status = resp.status
    except Exception as exc:
        conn.close()
        return {"ok": False, "error": "candidate compute service unreachable: " + str(exc)}
    conn.close()
    try:
        data = json.loads(raw)
    except Exception:
        return {"ok": False, "error": "invalid JSON from candidate compute service", "http": status}
    if status >= 400:
        data.setdefault("http", status)
        data.setdefault("ok", False)
    return data


def text_result(obj):
    out = {"content": [{"type": "text", "text": json.dumps(obj, indent=2, default=str)}]}
    if isinstance(obj, dict):
        out["structuredContent"] = obj
        if obj.get("ok") is False:
            out["isError"] = True
    return out


def error_result(message):
    return {"content": [{"type": "text", "text": str(message)}], "isError": True}


def schema(required, properties):
    return {"type": "object", "required": required, "properties": properties, "additionalProperties": False}


def job_tool(name, description, scope, capability, properties, required):
    props = {"idempotency_key": {"type": "string", "description": "Optional retry-safe key."}}
    props.update(properties)
    return {
        "name": name,
        "description": description,
        "scope": scope,
        "inputSchema": schema(required, props),
        "capability": capability,
    }


TOOLS = [
    {"name": "list_capabilities", "scope": "status:read",
     "description": "List verified local capabilities, models, endpoints and scopes.",
     "inputSchema": schema([], {})},
    {"name": "get_model_status", "scope": "status:read",
     "description": "Loaded and available model state.",
     "inputSchema": schema([], {})},
    {"name": "get_resource_status", "scope": "status:read",
     "description": "Memory headroom, mode, active jobs, leases and service health.",
     "inputSchema": schema([], {})},
    # Phase 2 Central Platform v1 Tools
    {"name": "list_unified_models", "scope": "status:read",
     "description": "List all unified models merged across Studio registry and live LM Studio with capability matrices and lifecycle states.",
     "inputSchema": schema([], {
         "provider": {"type": "string"}, "modality": {"type": "string"},
         "state": {"type": "string"}, "refresh": {"type": "boolean"}})},
    {"name": "list_providers", "scope": "status:read",
     "description": "List all model providers (LM Studio, Studio Local, MLX, Compute Fabric) with live health and 14-flag capability matrices.",
     "inputSchema": schema([], {})},
    {"name": "model_detail", "scope": "status:read",
     "description": "Inspect full metadata, lifecycle state, active jobs, and provider capabilities for a single model.",
     "inputSchema": schema(["model_id"], {"model_id": {"type": "string"}})},
    {"name": "route_model", "scope": "status:read",
     "description": "Recommend the best model for a task/modality given current memory and provider health.",
     "inputSchema": schema(["task"], {
         "task": {"type": "string"}, "modality": {"type": "string"},
         "prefer_loaded": {"type": "boolean"}, "max_memory_gb": {"type": "number"}})},
    {"name": "switch_model", "scope": "models:manage",
     "description": "Safely switch active models (checks unload safety for active jobs unless force=true).",
     "inputSchema": schema(["target_model"], {
         "target_model": {"type": "string"}, "unload_model": {"type": "string"},
         "force": {"type": "boolean"}, "context": {"type": "integer"}, "ttl": {"type": "integer"}})},
    {"name": "list_assets", "scope": "artifacts:read",
     "description": "List media assets stored in the Central Media Library.",
     "inputSchema": schema([], {
         "media_type": {"type": "string"}, "visibility": {"type": "string"}, "limit": {"type": "integer"}})},
    {"name": "verify_asset", "scope": "artifacts:read",
     "description": "Verify on-disk SHA-256 integrity and metadata of a Central Media Library asset.",
     "inputSchema": schema(["asset_id"], {"asset_id": {"type": "string"}})},
    {"name": "list_requests", "scope": "status:read",
     "description": "List attributed Central API request logs with client, endpoint, status, and latency.",
     "inputSchema": schema([], {
         "client_id": {"type": "string"}, "limit": {"type": "integer"}})},
    {"name": "list_devices", "scope": "status:read",
     "description": "List paired remote/local client devices and their scopes.",
     "inputSchema": schema([], {})},
    # Core Inference & Media Tools
    {"name": "local_chat", "scope": "chat:execute",
     "description": "Queue a local chat completion. Returns a job; use wait_job for the answer.",
     "inputSchema": schema(["prompt"], {
         "prompt": {"type": "string"}, "model": {"type": "string"},
         "max_tokens": {"type": "integer"}, "reasoning": {"type": "string"},
         "idempotency_key": {"type": "string"}})},
    {"name": "calculate", "scope": "calculator:execute",
     "description": "Exact deterministic calculation. No language model.",
     "inputSchema": schema(["op"], {
         "op": {"type": "string", "enum": ["eval", "base", "convert", "stats", "symbolic", "solve", "matrix", "verify"]},
         "expr": {"type": "string"}, "value": {"type": "string"},
         "from": {"type": "string"}, "to": {"type": "string"},
         "from_base": {"type": "integer"}, "to_base": {"type": "integer"},
         "values": {"type": "array", "items": {"type": "number"}},
         "metrics": {"type": "array", "items": {"type": "string"}},
         "action": {"type": "string"}, "symbol": {"type": "string"},
         "a": {"type": "array"}, "b": {"type": "array"},
         "claimed": {"type": "string"}, "tolerance": {"type": "number"}})},
    {"name": "search_knowledge", "scope": "knowledge:read",
     "description": "Search an authorised local collection with cited passages.",
     "inputSchema": schema(["query"], {
         "query": {"type": "string"}, "collection": {"type": "string"},
         "k": {"type": "integer"}, "idempotency_key": {"type": "string"}})},
    job_tool("analyze_image", "Analyse a studio-authorised image or Central Media Library asset with Gemma.",
             "vision:analyze", "vision",
             {"image": {"type": "string"}, "input_asset_id": {"type": "string"},
              "prompt": {"type": "string"}, "model": {"type": "string"}}, ["prompt"]),
    job_tool("generate_image", "Generate an image with Z-Image Turbo.",
             "image:generate", "image",
             {"prompt": {"type": "string"}, "width": {"type": "integer"},
              "height": {"type": "integer"}, "steps": {"type": "integer"},
              "seed": {"type": "integer"}}, ["prompt"]),
    job_tool("edit_image", "Edit a studio-authorised image or Central Media Library asset with FLUX.2 Klein.",
             "image:edit", "image_edit",
             {"image": {"type": "string"}, "input_asset_id": {"type": "string"},
              "prompt": {"type": "string"}, "steps": {"type": "integer"},
              "seed": {"type": "integer"}}, ["prompt"]),
    job_tool("generate_music", "Generate a short instrumental with ACE-Step.",
             "music:generate", "music",
             {"caption": {"type": "string"}, "duration": {"type": "integer"},
              "steps": {"type": "integer"}}, ["caption"]),
    job_tool("generate_speech", "Generate speech with Qwen3-TTS or Kokoro.",
             "speech:generate", "tts",
             {"text": {"type": "string"}, "model": {"type": "string"},
              "voice": {"type": "string"}, "lang_code": {"type": "string"}}, ["text"]),
    job_tool("transcribe_audio", "Transcribe studio-authorised audio or Central Media Library asset with Whisper.",
             "audio:transcribe", "stt",
             {"audio": {"type": "string"}, "input_asset_id": {"type": "string"},
              "language": {"type": "string"}}, []),
    job_tool("process_audio", "Run one of the verified FFmpeg audio operations.",
             "audio:process", "audio_op",
             {"op": {"type": "string"}, "input": {"type": "string"},
              "input_asset_id": {"type": "string"},
              "inputs": {"type": "array", "items": {"type": "string"}},
              "format": {"type": "string"}, "rate": {"type": "integer"},
              "start": {"type": "number"}, "duration": {"type": "number"}},
             ["op"]),
    job_tool("verify_code", "Generate, statically verify and sandbox-test code.",
             "code:verify", "codegen",
             {"task": {"type": "string"}, "tests": {"type": "string"},
              "model": {"type": "string"}, "rounds": {"type": "integer"}}, ["task"]),
    {"name": "get_job", "scope": "jobs:read", "description": "Inspect one job.",
     "inputSchema": schema(["id"], {"id": {"type": "string"}})},
    {"name": "wait_job", "scope": "jobs:read",
     "description": "Wait for a job with a bounded timeout; returns the job state.",
     "inputSchema": schema(["id"], {"id": {"type": "string"}, "timeout": {"type": "integer"}})},
    {"name": "cancel_job", "scope": "jobs:cancel", "description": "Cancel an active job you own.",
     "inputSchema": schema(["id"], {"id": {"type": "string"}})},
    {"name": "list_jobs", "scope": "jobs:read", "description": "List jobs visible to this client.",
     "inputSchema": schema([], {})},
    {"name": "get_artifact", "scope": "artifacts:read",
     "description": "Get verified artifact metadata for a completed job.",
     "inputSchema": schema(["id"], {"id": {"type": "string"}})},
    {"name": "export_artifact", "scope": "artifacts:export",
     "description": "Export a verified artifact into an explicitly authorised export root. Never overwrites without confirmation.",
     "inputSchema": schema(["id", "destination"], {
         "id": {"type": "string"}, "destination": {"type": "string"}})},
    {"name": "load_model", "scope": "models:manage", "description": "Queue a model load.",
     "inputSchema": schema(["model"], {"model": {"type": "string"},
                                       "context": {"type": "integer"}, "ttl": {"type": "integer"}})},
    {"name": "unload_model", "scope": "models:manage",
     "description": "Safely unload a model via Central Platform v1 (checks active jobs unless force=true).",
     "inputSchema": schema(["model"], {"model": {"type": "string"}, "force": {"type": "boolean"}})},
    {"name": "compute_providers", "scope": "compute:read",
     "description": "List Compute Fabric providers and nodes. Read-only.",
     "inputSchema": schema([], {})},
    {"name": "compute_submit", "scope": "compute:execute",
     "description": "Submit a typed Compute Fabric job. Remote data requires explicit approval.",
     "inputSchema": schema(["provider_id", "node_id", "capability", "payload"], {
         "provider_id": {"type": "string"}, "node_id": {"type": "string"},
         "capability": {"type": "string"}, "payload": {"type": "object"},
         "execution_policy": {"type": "string"},
         "privacy": {"type": "string"}})},
    {"name": "compute_jobs", "scope": "compute:read",
     "description": "List Compute Fabric jobs visible to this credential.",
     "inputSchema": schema([], {})},
    {"name": "compute_quota", "scope": "compute:read",
     "description": "Read Compute Fabric quota records. Provider-described values are unverified.",
     "inputSchema": schema([], {})},
    {"name": "compute_cancel", "scope": "compute:execute",
     "description": "Cancel a Compute Fabric job owned by this credential.",
     "inputSchema": schema(["id"], {"id": {"type": "string"}})},
]

RESOURCES = [
    {"uri": "studio://status", "name": "Studio Resource & Service Status",
     "description": "Live memory headroom, operating mode, leases, and daemon health.",
     "mimeType": "application/json"},
    {"uri": "studio://models", "name": "Unified Model Registry",
     "description": "All models merged across AI Studio and live LM Studio with capability flags.",
     "mimeType": "application/json"},
    {"uri": "studio://providers", "name": "Model Provider Health & Capabilities",
     "description": "Provider health status and 14-flag capability matrix.",
     "mimeType": "application/json"},
    {"uri": "studio://openapi", "name": "AI Studio OpenAPI 3.1 Specification",
     "description": "Full Central AI Control Platform REST API schema.",
     "mimeType": "application/yaml"},
]

PROMPTS = [
    {"name": "diagnose_studio",
     "description": "Inspect Studio API health, providers, loaded models, and recent request errors.",
     "arguments": []},
    {"name": "route_task",
     "description": "Choose the optimal local model for a specific task and memory budget.",
     "arguments": [
         {"name": "task", "description": "Task description (e.g. coding, vision, reasoning, fast chat)", "required": True},
         {"name": "max_memory_gb", "description": "Optional memory cap in GB", "required": False},
     ]},
    {"name": "audit_requests",
     "description": "Review recent Central API request attribution, latencies, and paired devices.",
     "arguments": [
         {"name": "limit", "description": "Number of recent requests to inspect (default 25)", "required": False},
     ]},
]

TOOL_BY_NAME = {t["name"]: t for t in TOOLS}
_SCOPES = None


def client_scopes():
    global _SCOPES
    if _SCOPES:
        return _SCOPES
    info = call("GET", "/api/whoami", timeout=3)
    if info.get("ok"):
        _SCOPES = set(info.get("scopes") or [])
        return _SCOPES
    # Do not permanently cache empty scopes on transient/unreachable API
    return None


def allowed_tools():
    scopes = client_scopes()
    if scopes is None:
        # Studio API temporarily unreachable during discovery: expose tool catalog;
        # tools/call still enforces live scope + bearer auth on execution.
        return list(TOOLS)
    return [t for t in TOOLS if "*" in scopes or t["scope"] in scopes]


def wait_for(job_id, timeout):
    return call(
        "GET",
        "/api/jobs/%s/wait?timeout=%d" % (urllib.parse.quote(str(job_id), safe=""), max(0, min(int(timeout), 60))),
    )


def submit(capability, model, payload, idem=None):
    body = {"capability": capability, "payload": payload}
    if model:
        body["model"] = model
    return call("POST", "/api/jobs", body, idem=idem)


def handle_resource_read(uri):
    if uri == "studio://status":
        data = call("GET", "/api/status")
        return {"contents": [{"uri": uri, "mimeType": "application/json", "text": json.dumps(data, indent=2, default=str)}]}
    if uri == "studio://models":
        data = call("GET", "/api/v1/models")
        return {"contents": [{"uri": uri, "mimeType": "application/json", "text": json.dumps(data, indent=2, default=str)}]}
    if uri == "studio://providers":
        data = call("GET", "/api/v1/models/providers")
        return {"contents": [{"uri": uri, "mimeType": "application/json", "text": json.dumps(data, indent=2, default=str)}]}
    if uri == "studio://openapi":
        spec_path = STUDIO_ROOT / "docs" / "api" / "AI_STUDIO_OPENAPI.yaml"
        text = spec_path.read_text(encoding="utf-8") if spec_path.is_file() else "# OpenAPI spec not found"
        return {"contents": [{"uri": uri, "mimeType": "application/yaml", "text": text}]}
    return {"contents": [{"uri": uri, "mimeType": "text/plain", "text": "Unknown resource URI: " + str(uri)}]}


def handle_prompt_get(name, args):
    args = args or {}
    if name == "diagnose_studio":
        return {
            "description": "Diagnose AI Studio platform health and providers",
            "messages": [{"role": "user", "content": {
                "type": "text",
                "text": "Call get_resource_status, list_providers, list_unified_models, and list_requests(limit=15), then summarize health, loaded models, memory headroom, and any failing endpoints.",
            }}],
        }
    if name == "route_task":
        task = args.get("task", "general chat")
        cap = f" within {args['max_memory_gb']} GB RAM" if args.get("max_memory_gb") else ""
        return {
            "description": "Route a task to the optimal local model",
            "messages": [{"role": "user", "content": {
                "type": "text",
                "text": f"Call route_model for task='{task}'{cap} and inspect model_detail for the top candidate. Explain why it fits current memory and provider health.",
            }}],
        }
    if name == "audit_requests":
        limit = args.get("limit", 25)
        return {
            "description": "Audit recent API requests and paired devices",
            "messages": [{"role": "user", "content": {
                "type": "text",
                "text": f"Call list_devices and list_requests(limit={limit}). Report active clients, error rates, p95 latency, and any rate-limited or unauthorized attempts.",
            }}],
        }
    return {"description": "Unknown prompt", "messages": []}


def handle_tool(name, args):
    spec = TOOL_BY_NAME.get(name)
    if spec is None:
        return error_result("unknown tool: " + name)
    scopes = client_scopes()
    if scopes is None:
        return error_result("candidate studio API unreachable or MCP credential invalid")
    if "*" not in scopes and spec["scope"] not in scopes:
        return error_result("tool not permitted for this client: " + spec["scope"])
    idem = args.get("idempotency_key")

    if name == "list_capabilities":
        return text_result(call("GET", "/api/capabilities"))
    if name == "get_model_status":
        return text_result(call("GET", "/api/models"))
    if name == "get_resource_status":
        return text_result(call("GET", "/api/status"))
    if name == "list_unified_models":
        qs = urllib.parse.urlencode({k: v for k, v in args.items() if v is not None})
        return text_result(call("GET", "/api/v1/models" + ("?" + qs if qs else "")))
    if name == "list_providers":
        return text_result(call("GET", "/api/v1/models/providers"))
    if name == "model_detail":
        mid = urllib.parse.quote(str(args.get("model_id", "")), safe="")
        return text_result(call("GET", "/api/v1/models/" + mid))
    if name == "route_model":
        body = dict(args)
        if "task_type" not in body and body.get("task"):
            body["task_type"] = body["task"]
        return text_result(call("POST", "/api/v1/models/route", body))
    if name == "switch_model":
        target = str(args.get("target_model") or args.get("model") or "").strip()
        if not target:
            return error_result("target_model is required")
        mid = urllib.parse.quote(target, safe="")
        return text_result(call("POST", f"/api/v1/models/{mid}/switch", args))
    if name == "list_assets":
        qs = urllib.parse.urlencode({k: v for k, v in args.items() if v is not None})
        return text_result(call("GET", "/api/v1/assets" + ("?" + qs if qs else "")))
    if name == "verify_asset":
        aid = urllib.parse.quote(str(args.get("asset_id", "")), safe="")
        return text_result(call("GET", f"/api/v1/assets/{aid}/verify"))
    if name == "list_requests":
        qs = urllib.parse.urlencode({k: v for k, v in args.items() if v is not None})
        return text_result(call("GET", "/api/v1/requests" + ("?" + qs if qs else "")))
    if name == "list_devices":
        return text_result(call("GET", "/api/v1/devices"))
    if name == "local_chat":
        return text_result(submit("chat", args.get("model", "qwen3.8-9b-distill"), {
            "messages": [{"role": "user", "content": args.get("prompt", "")}],
            "max_tokens": args.get("max_tokens", 512),
            "reasoning_effort": args.get("reasoning", "none")}, idem))
    if name == "calculate":
        return text_result(call("POST", "/api/calc", args))
    if name == "search_knowledge":
        return text_result(submit("rag_query", "", {
            "query": args.get("query", ""),
            "collection": args.get("collection", "studio"),
            "k": args.get("k", 4),
            "tool_execution": True}, idem))
    if name == "analyze_image":
        payload = {"prompt": args.get("prompt")}
        if args.get("image"):
            payload["image"] = args["image"]
        if args.get("input_asset_id"):
            payload["input_asset_id"] = args["input_asset_id"]
        return text_result(submit("vision", args.get("model", "gemma-4-12b-it-heretic"), payload, idem))
    if name == "generate_image":
        return text_result(submit("image", "z-image-turbo", {
            "prompt": args.get("prompt"), "width": args.get("width", 768),
            "height": args.get("height", 768), "steps": args.get("steps", 8),
            "seed": args.get("seed", 42)}, idem))
    if name == "edit_image":
        payload = {"prompt": args.get("prompt"), "steps": args.get("steps", 8), "seed": args.get("seed", 42)}
        if args.get("image"):
            payload["image"] = args["image"]
        if args.get("input_asset_id"):
            payload["input_asset_id"] = args["input_asset_id"]
        return text_result(submit("image_edit", "flux2-klein-4b", payload, idem))
    if name == "generate_music":
        return text_result(submit("music", "acestep-v15-turbo", {
            "caption": args.get("caption"), "duration": args.get("duration", 10),
            "steps": args.get("steps", 8)}, idem))
    if name == "generate_speech":
        model = args.get("model", "qwen3-tts")
        return text_result(submit("tts", model, {
            "text": args.get("text"), "voice": args.get("voice", "serena"),
            "lang_code": args.get("lang_code", "en")}, idem))
    if name == "transcribe_audio":
        payload = {"language": args.get("language", "en")}
        if args.get("audio"):
            payload["audio"] = args["audio"]
        if args.get("input_asset_id"):
            payload["input_asset_id"] = args["input_asset_id"]
        return text_result(submit("stt", "whisper", payload, idem))
    if name == "process_audio":
        payload = {"op": args.get("op")}
        for key in ("input", "input_asset_id", "inputs", "format", "rate", "start", "duration"):
            if args.get(key) is not None:
                payload[key] = args[key]
        return text_result(submit("audio_op", "", payload, idem))
    if name == "verify_code":
        return text_result(submit("codegen", args.get("model", "qwen3.8-9b-distill"), {
            "task": args.get("task"), "tests": args.get("tests", ""),
            "rounds": args.get("rounds", 2)}, idem))
    if name == "get_job":
        return text_result(call("GET", "/api/jobs/" + urllib.parse.quote(str(args.get("id", "")), safe="")))
    if name == "wait_job":
        return text_result(wait_for(args.get("id", ""), args.get("timeout", 20)))
    if name == "cancel_job":
        return text_result(call("POST", "/api/jobs/%s/cancel" % urllib.parse.quote(str(args.get("id", "")), safe=""), {}))
    if name == "list_jobs":
        return text_result(call("GET", "/api/jobs"))
    if name == "get_artifact":
        return text_result(call("GET", "/api/artifacts/" + urllib.parse.quote(str(args.get("id", "")), safe="")))
    if name == "export_artifact":
        return text_result(call("POST", "/api/artifacts/%s/export" % urllib.parse.quote(str(args.get("id", "")), safe=""), {
            "destination": args.get("destination"),
            "overwrite": False,
            "confirm_overwrite": False}))
    if name == "load_model":
        return text_result(call("POST", "/api/models/%s/load" % urllib.parse.quote(str(args.get("model", "")), safe=""),
                                {"context": args.get("context", 8192),
                                 "ttl": args.get("ttl", 600)}))
    if name == "unload_model":
        mid = urllib.parse.quote(str(args.get("model", "")), safe="")
        return text_result(call("POST", f"/api/v1/models/{mid}/unload", {"force": bool(args.get("force", False))}))
    if name == "compute_providers":
        return text_result(compute_call("GET", "/api/compute/providers"))
    if name == "compute_submit":
        body = {"provider_id": args.get("provider_id"), "node_id": args.get("node_id"),
                "capability": args.get("capability"), "payload": args.get("payload") or {},
                "execution_policy": args.get("execution_policy", "local_only"),
                "privacy": args.get("privacy", "local")}
        return text_result(compute_call("POST", "/api/compute/jobs", body))
    if name == "compute_jobs":
        return text_result(compute_call("GET", "/api/compute/jobs"))
    if name == "compute_quota":
        return text_result(compute_call("GET", "/api/compute/quota"))
    if name == "compute_cancel":
        return text_result(compute_call("POST", "/api/compute/jobs/%s/cancel" % urllib.parse.quote(str(args.get("id", "")), safe=""), {}))
    return error_result("tool not implemented: " + name)


def main():
    if not token():
        log("no candidate MCP credential found")
    log(f"starting ai-studio-candidate v{SERVER_VERSION} on {HOST}:{PORT}")
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except Exception:
            continue
        mid = req.get("id")
        method = req.get("method", "")
        params = req.get("params") or {}
        if method in ("notifications/initialized", "initialized"):
            continue
        if mid is None:
            continue
        if method == "server/discover":
            result = {
                "protocolVersion": "2026-07-28",
                "capabilities": {"tools": {}, "resources": {}, "prompts": {}},
                "serverInfo": {"name": "ai-studio-candidate", "version": SERVER_VERSION},
            }
        elif method == "initialize":
            want = params.get("protocolVersion")
            ver = want if want in ("2026-07-28", "2025-11-25", "2025-06-18", "2024-11-05") else "2025-06-18"
            result = {
                "protocolVersion": ver,
                "capabilities": {"tools": {}, "resources": {}, "prompts": {}},
                "serverInfo": {"name": "ai-studio-candidate", "version": SERVER_VERSION},
            }
        elif method == "tools/list":
            result = {"tools": [{"name": t["name"], "description": t["description"],
                                 "inputSchema": t["inputSchema"]} for t in allowed_tools()]}
        elif method == "tools/call":
            result = handle_tool(params.get("name", ""), params.get("arguments") or {})
        elif method == "resources/list":
            result = {"resources": RESOURCES}
        elif method == "resources/read":
            result = handle_resource_read(params.get("uri", ""))
        elif method == "prompts/list":
            result = {"prompts": PROMPTS}
        elif method == "prompts/get":
            result = handle_prompt_get(params.get("name", ""), params.get("arguments") or {})
        elif method == "ping":
            result = {}
        else:
            out = {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"method not found: {method}"}}
            sys.stdout.write(json.dumps(out) + "\n")
            sys.stdout.flush()
            continue
        out = {"jsonrpc": "2.0", "id": mid, "result": result}
        sys.stdout.write(json.dumps(out) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
