#!/usr/bin/env python3
"""Candidate AI Studio MCP server (stdio, JSON-RPC 2.0).

Candidate-only: uses the isolated candidate API on 17802, candidate client token,
and candidate compute token. It never reads the production master token.
stdout is protocol only; diagnostics go to stderr.
"""
import json
import os
import stat
import sys
import hashlib
import http.client
import urllib.parse

HOST = "127.0.0.1"
PORT = 17802
COMPUTE_HOST = "127.0.0.1"
COMPUTE_PORT = 17810
TOKEN_FILE = os.path.expanduser("~/AppData/Ai studio/candidate/config/mcp_client_token")
COMPUTE_TOKEN_FILE = os.path.expanduser("~/AppData/Ai studio/candidate/config/compute_token")
ENV_TOKEN = "AI_STUDIO_MCP_TOKEN"
MAX_BODY = 262144


def log(message):
    sys.stderr.write("[ai-studio-mcp-candidate] " + str(message) + "\n")
    sys.stderr.flush()


def token():
    value = os.environ.get(ENV_TOKEN, "").strip()
    if value:
        return value
    try:
        mode = stat.S_IMODE(os.stat(TOKEN_FILE).st_mode)
        if mode & 0o077:
            log("refusing credential file with group/world permissions")
            return ""
        with open(TOKEN_FILE, "r", encoding="utf-8") as f:
            return f.read().strip()
    except Exception:
        return ""


def call(method, path, body=None, idem=None):
    value = token()
    if not value:
        return {"ok": False, "error": "candidate MCP credential missing"}
    conn = http.client.HTTPConnection(HOST, PORT, timeout=120)
    headers = {"Authorization": "Bearer " + value}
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
        return {"ok": False, "error": "candidate studio API unreachable: " + str(exc)}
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
    try:
        mode = stat.S_IMODE(os.stat(COMPUTE_TOKEN_FILE).st_mode)
        if mode & 0o077:
            log("refusing compute credential file with group/world permissions")
            return ""
        with open(COMPUTE_TOKEN_FILE, "r", encoding="utf-8") as f:
            return f.read().strip()
    except Exception:
        return ""


def compute_call(method, path, body=None):
    value = compute_token()
    if not value:
        return {"ok": False, "error": "candidate compute credential missing"}
    conn = http.client.HTTPConnection(COMPUTE_HOST, COMPUTE_PORT, timeout=120)
    headers = {"Authorization": "Bearer " + value,
               "X-Compute-Client": hashlib.sha256(value.encode()).hexdigest()[:12]}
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
    return {"content": [{"type": "text", "text": json.dumps(obj, indent=2, default=str)}]}


def error_result(message):
    return {"content": [{"type": "text", "text": str(message)}], "isError": True}


def schema(required, properties):
    return {"type": "object", "required": required, "properties": properties,
            "additionalProperties": False}


def job_tool(name, description, scope, capability, properties, required):
    props = {"idempotency_key": {"type": "string", "description": "Optional retry-safe key."}}
    props.update(properties)
    return {"name": name, "description": description, "scope": scope,
            "inputSchema": schema(required, props), "capability": capability}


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
    job_tool("analyze_image", "Analyse a studio-authorised image with Gemma.", "vision:analyze",
             "vision", {"image": {"type": "string"}, "prompt": {"type": "string"},
                        "model": {"type": "string"}}, ["image", "prompt"]),
    job_tool("generate_image", "Generate an image with Z-Image Turbo.",
             "image:generate", "image",
             {"prompt": {"type": "string"}, "width": {"type": "integer"},
              "height": {"type": "integer"}, "steps": {"type": "integer"},
              "seed": {"type": "integer"}}, ["prompt"]),
    job_tool("edit_image", "Edit a studio-authorised image with FLUX.2 Klein.",
             "image:edit", "image_edit",
             {"image": {"type": "string"}, "prompt": {"type": "string"},
              "steps": {"type": "integer"}, "seed": {"type": "integer"}},
             ["image", "prompt"]),
    job_tool("generate_music", "Generate a short instrumental with ACE-Step.",
             "music:generate", "music",
             {"caption": {"type": "string"}, "duration": {"type": "integer"},
              "steps": {"type": "integer"}}, ["caption"]),
    job_tool("generate_speech", "Generate speech with Qwen3-TTS or Kokoro.",
             "speech:generate", "tts",
             {"text": {"type": "string"}, "model": {"type": "string"},
              "voice": {"type": "string"}, "lang_code": {"type": "string"}}, ["text"]),
    job_tool("transcribe_audio", "Transcribe studio-authorised audio with Whisper.",
             "audio:transcribe", "stt",
             {"audio": {"type": "string"}, "language": {"type": "string"}}, ["audio"]),
    job_tool("process_audio", "Run one of the verified FFmpeg audio operations.",
             "audio:process", "audio_op",
             {"op": {"type": "string"}, "input": {"type": "string"},
              "inputs": {"type": "array", "items": {"type": "string"}},
              "format": {"type": "string"}, "rate": {"type": "integer"},
              "start": {"type": "number"}, "duration": {"type": "number"}},
             ["op", "input"]),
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
    {"name": "unload_model", "scope": "models:manage", "description": "Queue an unload of a studio-owned model.",
     "inputSchema": schema(["model"], {"model": {"type": "string"}})},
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

TOOL_BY_NAME = {t["name"]: t for t in TOOLS}
_SCOPES = None


def client_scopes():
    global _SCOPES
    if _SCOPES is not None:
        return _SCOPES
    info = call("GET", "/api/whoami")
    if info.get("ok"):
        _SCOPES = set(info.get("scopes") or [])
    else:
        _SCOPES = set()
    return _SCOPES


def allowed_tools():
    scopes = client_scopes()
    return [t for t in TOOLS if "*" in scopes or t["scope"] in scopes]


def wait_for(job_id, timeout):
    return call("GET", "/api/jobs/%s/wait?timeout=%d" % (urllib.parse.quote(str(job_id), safe=""), max(0, min(int(timeout), 60))))


def submit(capability, model, payload, idem=None):
    body = {"capability": capability, "payload": payload}
    if model:
        body["model"] = model
    return call("POST", "/api/jobs", body, idem=idem)


def handle_tool(name, args):
    spec = TOOL_BY_NAME.get(name)
    if spec is None:
        return error_result("unknown tool: " + name)
    scopes = client_scopes()
    if "*" not in scopes and spec["scope"] not in scopes:
        return error_result("tool not permitted for this client: " + spec["scope"])
    idem = args.get("idempotency_key")

    if name == "list_capabilities":
        return text_result(call("GET", "/api/capabilities"))
    if name == "get_model_status":
        return text_result(call("GET", "/api/models"))
    if name == "get_resource_status":
        return text_result(call("GET", "/api/status"))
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
        return text_result(submit("vision", args.get("model", "gemma-4-12b-it-heretic"), {
            "image": args.get("image"), "prompt": args.get("prompt")}, idem))
    if name == "generate_image":
        return text_result(submit("image", "z-image-turbo", {
            "prompt": args.get("prompt"), "width": args.get("width", 768),
            "height": args.get("height", 768), "steps": args.get("steps", 8),
            "seed": args.get("seed", 42)}, idem))
    if name == "edit_image":
        return text_result(submit("image_edit", "flux2-klein-4b", {
            "image": args.get("image"), "prompt": args.get("prompt"),
            "steps": args.get("steps", 8), "seed": args.get("seed", 42)}, idem))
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
        return text_result(submit("stt", "whisper", {
            "audio": args.get("audio"), "language": args.get("language", "en")}, idem))
    if name == "process_audio":
        payload = {"op": args.get("op"), "input": args.get("input")}
        for key in ("inputs", "format", "rate", "start", "duration"):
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
        return text_result(call("POST", "/api/models/%s/unload" % urllib.parse.quote(str(args.get("model", "")), safe=""), {}))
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
        log("no candidate MCP credential")
    log("starting candidate; tools are filtered by the token's scopes")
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
        if method == "initialize":
            result = {"protocolVersion": "2024-11-05",
                      "capabilities": {"tools": {}},
                      "serverInfo": {"name": "ai-studio-candidate", "version": "1.3.0"}}
        elif method == "tools/list":
            result = {"tools": [{"name": t["name"], "description": t["description"],
                                 "inputSchema": t["inputSchema"]} for t in allowed_tools()]}
        elif method == "tools/call":
            params = req.get("params") or {}
            result = handle_tool(params.get("name", ""), params.get("arguments") or {})
        elif method in ("notifications/initialized", "initialized"):
            continue
        elif method == "ping":
            result = {}
        elif method in ("resources/list", "prompts/list"):
            result = {method.split("/")[0]: []}
        else:
            result = {}
        out = {"jsonrpc": "2.0", "id": mid, "result": result}
        sys.stdout.write(json.dumps(out) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()