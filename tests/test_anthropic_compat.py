#!/usr/bin/env python3
"""End-to-end verification suite for AI Studio Gateway Anthropic/Claude compatibility.

Exercises the real scripts/gateway.py Handler (HTTP wire format, headers, SSE
streaming, SQLite jobs/leases/locks/usage) against an in-process mock upstream
HTTPConnection and a temporary SQLite DB, verifying:
- x-api-key and Bearer authentication (and 401 Anthropic error on failure)
- Automatic routing of claude-* / auto aliases to the currently loaded local model
- Clear 503 error when no local model is loaded, and live switching when a new model loads
- Non-streaming POST /v1/messages (system blocks, text, reasoning, tool_use/tool_result)
- Streaming SSE POST /v1/messages (message_start, thinking/text/input_json deltas, message_stop)
- POST /v1/messages/count_tokens and /v1/messages?beta=true + /v1/v1/messages normalization
- Job, lease, lock, and usage_events accounting in SQLite
"""
import email.parser
import importlib.util
import io
import json
import os
import sqlite3
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GATEWAY_PATH = os.path.join(ROOT, "scripts", "gateway.py")

PASS = 0
FAIL = 0


def check(name, cond, detail=""):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"  [PASS] {name}")
    else:
        FAIL += 1
        print(f"  [FAIL] {name}" + (f" -- {detail}" if detail else ""))


def init_test_db(db_path):
    c = sqlite3.connect(db_path)
    c.executescript(
        """
        CREATE TABLE api_clients (
            id TEXT PRIMARY KEY,
            name TEXT,
            token_sha256 TEXT,
            scopes TEXT,
            revoked INTEGER DEFAULT 0,
            last_used_at TEXT
        );
        CREATE TABLE jobs (
            id TEXT PRIMARY KEY,
            created_at TEXT,
            updated_at TEXT,
            capability TEXT,
            state TEXT,
            model TEXT,
            owner TEXT,
            payload_b64 TEXT,
            est_memory_mb INTEGER,
            client TEXT,
            output_path TEXT,
            error TEXT
        );
        CREATE TABLE events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            job_id TEXT,
            at TEXT,
            kind TEXT,
            detail TEXT
        );
        CREATE TABLE model_leases (
            id TEXT PRIMARY KEY,
            model TEXT,
            job_id TEXT,
            owner TEXT,
            acquired_at TEXT,
            renewed_at TEXT,
            expires_at TEXT,
            state TEXT
        );
        CREATE TABLE usage_events (
            id TEXT PRIMARY KEY,
            job_id TEXT,
            started_at TEXT,
            completed_at TEXT,
            model TEXT,
            instance TEXT,
            runtime TEXT,
            capability TEXT,
            client TEXT,
            source TEXT,
            status TEXT,
            input_tokens INTEGER,
            output_tokens INTEGER,
            reasoning_tokens INTEGER,
            cached_tokens INTEGER,
            total_tokens INTEGER,
            ttft_ms INTEGER,
            queue_ms INTEGER,
            load_ms INTEGER,
            infer_ms INTEGER,
            e2e_ms INTEGER,
            tps REAL,
            prompt_tps REAL,
            est_mem_mb INTEGER,
            peak_mem_mb INTEGER,
            error_category TEXT,
            cancelled INTEGER,
            measurement TEXT,
            meta_json TEXT
        );
        """
    )
    c.commit()
    c.close()


class MockUpstreamState:
    def __init__(self):
        self.models = [
            {"id": "nomic-embed-text-v1.5", "state": "loaded"},
            {"id": "qwen3.8-9b-distill", "state": "loaded", "loaded_context_length": 8192},
            {"id": "deepseek-r1-14b", "state": "not-loaded", "loaded_context_length": 8192},
        ]
        self.last_request = None
        self.mode = "text"  # "text", "tool", "stream_text", "stream_tool"
        self.exceed_once = False
        self.jinja_sys_once = False
        self.json_schema_err_once = False
        self.chat_attempts = 0


class FakeHTTPResponse:
    def __init__(self, status, data_bytes):
        self.status = status
        self._buf = io.BytesIO(data_bytes)

    def read(self, n=-1):
        return self._buf.read(n)

    def readline(self):
        return self._buf.readline()


def make_fake_http_connection(state: MockUpstreamState):
    class FakeHTTPConnection:
        def __init__(self, host, port, timeout=None):
            self.host = host
            self.port = port
            self._resp = None

        def request(self, method, path, body=None, headers=None):
            if method == "GET" and path == "/api/v0/models":
                self._resp = FakeHTTPResponse(200, json.dumps({"data": state.models}).encode("utf-8"))
                return
            if method == "GET" and path == "/v1/models":
                self._resp = FakeHTTPResponse(
                    200,
                    json.dumps({"object": "list", "data": [{"id": m["id"]} for m in state.models]}).encode("utf-8"),
                )
                return
            if method == "POST" and path == "/v1/chat/completions":
                req = json.loads(body if isinstance(body, str) else body.decode("utf-8"))
                state.last_request = req
                state.chat_attempts += 1
                if state.exceed_once:
                    state.exceed_once = False
                    err_body = {
                        "error": {
                            "code": 400,
                            "message": "request (184256 tokens) exceeds the available context size (8192 tokens), try increasing it",
                            "type": "exceed_context_size_error",
                            "n_prompt_tokens": 184256,
                            "n_ctx": 8192,
                        }
                    }
                    self._resp = FakeHTTPResponse(400, json.dumps(err_body).encode("utf-8"))
                    return
                if state.jinja_sys_once:
                    state.jinja_sys_once = False
                    err_body = {"error": {"code": 500, "message": "Error: Jinja Exception: System role not supported"}}
                    self._resp = FakeHTTPResponse(500, json.dumps(err_body).encode("utf-8"))
                    return
                if state.json_schema_err_once:
                    state.json_schema_err_once = False
                    err_body = {"error": {"code": 500, "message": "JSON schema error at #/$defs/FeedbackExample/properties/id: minLength must be a non-negative integer"}}
                    self._resp = FakeHTTPResponse(500, json.dumps(err_body).encode("utf-8"))
                    return
                if state.mode == "reasoning_only":
                    payload = {
                        "id": "chatcmpl_reas",
                        "model": req["model"],
                        "choices": [{
                            "index": 0,
                            "message": {"role": "assistant", "content": "", "reasoning_content": "Final reasoned answer."},
                            "finish_reason": "stop",
                        }],
                        "usage": {"prompt_tokens": 10, "completion_tokens": 8},
                    }
                    self._resp = FakeHTTPResponse(200, json.dumps(payload).encode("utf-8"))
                    return
                if req.get("stream"):
                    if state.mode == "stream_tool":
                        chunks = [
                            {"choices": [{"index": 0, "delta": {"tool_calls": [{"index": 0, "id": "call_abc1", "type": "function", "function": {"name": "read_file", "arguments": "{\"path\":"}}]}}]},
                            {"choices": [{"index": 0, "delta": {"tool_calls": [{"index": 0, "function": {"arguments": "\"README.md\"}"}}]}}]},
                            {"choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}], "usage": {"prompt_tokens": 22, "completion_tokens": 11}},
                        ]
                    else:
                        chunks = [
                            {"choices": [{"index": 0, "delta": {"reasoning_content": "Let me think. "}}]},
                            {"choices": [{"index": 0, "delta": {"content": "Hello "}}]},
                            {"choices": [{"index": 0, "delta": {"content": "local Claude!"}}]},
                            {"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}], "usage": {"prompt_tokens": 15, "completion_tokens": 9}},
                        ]
                    sse = "".join("data: " + json.dumps(ch) + "\n\n" for ch in chunks) + "data: [DONE]\n\n"
                    self._resp = FakeHTTPResponse(200, sse.encode("utf-8"))
                    return
                if state.mode == "tool":
                    payload = {
                        "id": "chatcmpl_tool",
                        "model": req["model"],
                        "choices": [{
                            "index": 0,
                            "message": {
                                "role": "assistant",
                                "content": "Checking that file.",
                                "tool_calls": [{
                                    "id": "call_xyz",
                                    "type": "function",
                                    "function": {"name": "read_file", "arguments": "{\"path\":\"app.py\"}"},
                                }],
                            },
                            "finish_reason": "tool_calls",
                        }],
                        "usage": {"prompt_tokens": 40, "completion_tokens": 18},
                    }
                    self._resp = FakeHTTPResponse(200, json.dumps(payload).encode("utf-8"))
                    return
                payload = {
                    "id": "chatcmpl_ok",
                    "model": req["model"],
                    "choices": [{
                        "index": 0,
                        "message": {"role": "assistant", "content": f"Reply from {req['model']}"},
                        "finish_reason": "stop",
                    }],
                    "usage": {"prompt_tokens": 12, "completion_tokens": 7},
                }
                self._resp = FakeHTTPResponse(200, json.dumps(payload).encode("utf-8"))
                return
            self._resp = FakeHTTPResponse(404, b'{"error":"not found"}')

        def getresponse(self):
            return self._resp

        def close(self):
            pass

    return FakeHTTPConnection


def invoke_handler(gw_mod, method, path, headers=None, body=None):
    raw_body = b""
    hdr_lines = [f"Host: 127.0.0.1:{gw_mod.PORT}"]
    for k, v in (headers or {}).items():
        hdr_lines.append(f"{k}: {v}")
    if body is not None:
        raw_body = json.dumps(body).encode("utf-8")
        hdr_lines.append("Content-Type: application/json")
        hdr_lines.append(f"Content-Length: {len(raw_body)}")

    h = gw_mod.Handler.__new__(gw_mod.Handler)
    h.command = method
    h.path = path
    h.request_version = "HTTP/1.1"
    h.requestline = f"{method} {path} HTTP/1.1"
    h.headers = email.parser.Parser().parsestr("\r\n".join(hdr_lines))
    h.rfile = io.BytesIO(raw_body)
    h.wfile = io.BytesIO()
    h.close_connection = True
    h.client_address = ("127.0.0.1", 55555)
    h.server = None

    if method == "GET":
        h.do_GET()
    elif method == "POST":
        h.do_POST()
    elif method == "OPTIONS":
        h.do_OPTIONS()
    else:
        raise ValueError(f"Unsupported method {method}")

    raw_resp = h.wfile.getvalue()
    head, _, resp_body = raw_resp.partition(b"\r\n\r\n")
    lines = head.decode("iso-8859-1").split("\r\n")
    status = int(lines[0].split(" ", 2)[1])
    resp_headers = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            resp_headers[k.strip().lower()] = v.strip()
    return status, resp_headers, resp_body


def parse_sse_events(raw_bytes):
    events = []
    cur_event = None
    for line in raw_bytes.decode("utf-8", "replace").splitlines():
        if line.startswith("event: "):
            cur_event = line[7:].strip()
        elif line.startswith("data: "):
            events.append((cur_event, json.loads(line[6:])))
    return events


def main():
    tmp = tempfile.mkdtemp(prefix="aistudio_anth_test_")
    os.makedirs(os.path.join(tmp, "registry"), exist_ok=True)
    os.makedirs(os.path.join(tmp, "config"), exist_ok=True)
    os.makedirs(os.path.join(tmp, "logs"), exist_ok=True)

    test_token = "test-studio-secret-token-12345"
    with open(os.path.join(tmp, "config", "api_token"), "w", encoding="utf-8") as f:
        f.write(test_token)
    with open(os.path.join(tmp, "config", "studio.json"), "w", encoding="utf-8") as f:
        json.dump({"mode": "balanced"}, f)
    with open(os.path.join(tmp, "logs", "memory.json"), "w", encoding="utf-8") as f:
        json.dump({"free_pct": 60, "admission_mb": 16000}, f)

    db_path = os.path.join(tmp, "registry", "studio.db")
    init_test_db(db_path)

    os.environ["AI_STUDIO_ROOT"] = tmp
    os.environ["AI_STUDIO_GATEWAY_PORT"] = "17817"

    spec = importlib.util.spec_from_file_location("studio_gateway_mod", GATEWAY_PATH)
    gw_mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gw_mod)
    gw_mod.init_db()

    up_state = MockUpstreamState()
    gw_mod.http.client.HTTPConnection = make_fake_http_connection(up_state)

    print("=== AI STUDIO ANTHROPIC / CLAUDE GATEWAY TESTS ===")

    # 1. Healthz reports anthropic support + loaded models (excluding embedding model)
    st, _, raw = invoke_handler(gw_mod, "GET", "/healthz")
    hz = json.loads(raw)
    check("GET /healthz reports anthropic_messages=True and loaded LLM",
          st == 200 and hz.get("anthropic_messages") is True and hz.get("loaded_models") == ["qwen3.8-9b-distill"],
          str(hz))

    # 2. Unauthorized returns Anthropic authentication_error
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        body={"model": "claude-sonnet-4-5", "messages": [{"role": "user", "content": "hi"}]},
    )
    err_obj = json.loads(raw)
    check("POST /v1/messages rejects missing auth with Anthropic 401 envelope",
          st == 401 and err_obj.get("type") == "error" and err_obj["error"]["type"] == "authentication_error",
          f"status={st} body={err_obj}")

    # 3. GET /v1/models works with x-api-key and puts 'local' + loaded model first
    st, _, raw = invoke_handler(gw_mod, "GET", "/v1/models", headers={"x-api-key": test_token})
    mdata = json.loads(raw).get("data", [])
    check("GET /v1/models accepts x-api-key and lists 'local' + loaded model first",
          st == 200 and len(mdata) == 4 and mdata[0]["id"] == "local" and mdata[1]["id"] == "qwen3.8-9b-distill",
          str(mdata))

    # 3b. OPTIONS CORS preflight succeeds for ZCode/Desktop webviews
    st, hdrs, _ = invoke_handler(gw_mod, "OPTIONS", "/v1/messages", headers={"Origin": "http://localhost:3000"})
    check("OPTIONS CORS preflight returns 204 with allow headers",
          st == 204 and hdrs.get("access-control-allow-origin") == "http://localhost:3000" and "x-api-key" in hdrs.get("access-control-allow-headers", ""),
          f"st={st} hdrs={hdrs}")

    # 4. Non-streaming /v1/messages?beta=true with claude-* alias auto-routes to loaded model
    st, hdrs, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages?beta=true",
        headers={"x-api-key": test_token, "anthropic-version": "2023-06-01"},
        body={
            "model": "claude-sonnet-4-5-20250929",
            "max_tokens": 256,
            "system": [{"type": "text", "text": "You are concise."}],
            "messages": [{"role": "user", "content": [{"type": "text", "text": "Say hi"}]}],
        },
    )
    msg = json.loads(raw)
    check(
        "POST /v1/messages?beta=true auto-routes claude-sonnet-* to loaded local model",
        st == 200
        and hdrs.get("x-studio-resolved-model") == "qwen3.8-9b-distill"
        and msg.get("type") == "message"
        and msg.get("stop_reason") == "end_turn"
        and msg["content"][0]["text"] == "Reply from qwen3.8-9b-distill"
        and msg["usage"]["input_tokens"] == 12
        and msg["usage"]["output_tokens"] == 7
        and up_state.last_request["messages"][0]["role"] == "system",
        f"st={st} hdrs={hdrs} msg={msg}",
    )

    # 5. Authorization: Bearer + /v1/v1/messages path normalization
    st, hdrs, raw = invoke_handler(
        gw_mod, "POST", "/v1/v1/messages",
        headers={"Authorization": f"Bearer {test_token}"},
        body={"model": "claude-opus-4-6", "max_tokens": 128, "messages": [{"role": "user", "content": "ping"}]},
    )
    check("POST /v1/v1/messages accepts Bearer token and normalizes double /v1",
          st == 200 and hdrs.get("x-studio-resolved-model") == "qwen3.8-9b-distill")

    # 6. Tool calling round-trip (tools -> tool_use -> tool_result)
    up_state.mode = "tool"
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        headers={"x-api-key": test_token},
        body={
            "model": "claude-sonnet-4-5",
            "max_tokens": 256,
            "tools": [{
                "name": "read_file",
                "description": "Read a file",
                "input_schema": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]},
            }],
            "tool_choice": {"type": "auto"},
            "messages": [{"role": "user", "content": "Read app.py"}],
        },
    )
    tmsg = json.loads(raw)
    tool_blocks = [b for b in tmsg.get("content", []) if b.get("type") == "tool_use"]
    check(
        "Non-streaming tool_use translation & stop_reason='tool_use'",
        st == 200
        and tmsg.get("stop_reason") == "tool_use"
        and len(tool_blocks) == 1
        and tool_blocks[0]["name"] == "read_file"
        and tool_blocks[0]["input"] == {"path": "app.py"}
        and up_state.last_request["tools"][0]["function"]["name"] == "read_file",
        str(tmsg),
    )

    # Follow-up turn with assistant tool_use + user tool_result
    up_state.mode = "text"
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        headers={"x-api-key": test_token},
        body={
            "model": "claude-sonnet-4-5",
            "max_tokens": 256,
            "messages": [
                {"role": "user", "content": "Read app.py"},
                {"role": "assistant", "content": [
                    {"type": "text", "text": "Checking that file."},
                    {"type": "tool_use", "id": "call_xyz", "name": "read_file", "input": {"path": "app.py"}},
                ]},
                {"role": "user", "content": [
                    {"type": "tool_result", "tool_use_id": "call_xyz", "content": "print('ok')"},
                ]},
            ],
        },
    )
    oai_msgs = up_state.last_request["messages"]
    check(
        "Multi-turn tool_use + tool_result translated to OpenAI tool_calls + role=tool",
        st == 200
        and oai_msgs[1]["role"] == "assistant"
        and oai_msgs[1]["tool_calls"][0]["id"] == "call_xyz"
        and oai_msgs[2]["role"] == "tool"
        and oai_msgs[2]["tool_call_id"] == "call_xyz"
        and oai_msgs[2]["content"] == "print('ok')",
        str(oai_msgs),
    )

    # 7. Streaming SSE (thinking + text)
    up_state.mode = "stream_text"
    st, hdrs, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        headers={"x-api-key": test_token},
        body={
            "model": "claude-sonnet-4-5",
            "max_tokens": 256,
            "stream": True,
            "messages": [{"role": "user", "content": "Stream hello"}],
        },
    )
    evts = parse_sse_events(raw)
    evt_names = [e[0] for e in evts]
    text_deltas = "".join(
        e[1]["delta"]["text"] for e in evts
        if e[0] == "content_block_delta" and e[1]["delta"]["type"] == "text_delta"
    )
    think_deltas = "".join(
        e[1]["delta"]["thinking"] for e in evts
        if e[0] == "content_block_delta" and e[1]["delta"]["type"] == "thinking_delta"
    )
    check(
        "Streaming SSE emits valid Anthropic thinking + text event sequence",
        st == 200
        and evt_names[0] == "message_start"
        and evt_names[-1] == "message_stop"
        and "message_delta" in evt_names
        and think_deltas == "Let me think. "
        and text_deltas == "Hello local Claude!",
        f"events={evt_names} think={think_deltas!r} text={text_deltas!r}",
    )

    # 8. Streaming SSE (tool_use)
    up_state.mode = "stream_tool"
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        headers={"x-api-key": test_token},
        body={
            "model": "claude-sonnet-4-5",
            "max_tokens": 256,
            "stream": True,
            "messages": [{"role": "user", "content": "Read README"}],
        },
    )
    evts = parse_sse_events(raw)
    partial_json = "".join(
        e[1]["delta"]["partial_json"] for e in evts
        if e[0] == "content_block_delta" and e[1]["delta"]["type"] == "input_json_delta"
    )
    msg_deltas = [e[1] for e in evts if e[0] == "message_delta"]
    check(
        "Streaming SSE emits tool_use input_json_delta and stop_reason='tool_use'",
        st == 200
        and json.loads(partial_json) == {"path": "README.md"}
        and msg_deltas[-1]["delta"]["stop_reason"] == "tool_use",
        f"partial={partial_json!r} deltas={msg_deltas}",
    )

    # 9. /v1/messages/count_tokens
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages/count_tokens",
        headers={"x-api-key": test_token},
        body={"model": "claude-sonnet-4-5", "messages": [{"role": "user", "content": "Hello world from AI Studio"}]},
    )
    ct = json.loads(raw)
    check("POST /v1/messages/count_tokens returns positive input_tokens",
          st == 200 and isinstance(ct.get("input_tokens"), int) and ct["input_tokens"] > 0, str(ct))

    # 10. Live model switch: load deepseek-r1-14b and unload qwen3.8-9b-distill
    up_state.mode = "text"
    up_state.models = [
        {"id": "qwen3.8-9b-distill", "state": "not-loaded", "loaded_context_length": 8192},
        {"id": "deepseek-r1-14b", "state": "loaded", "loaded_context_length": 8192},
    ]
    st, hdrs, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        headers={"x-api-key": test_token},
        body={"model": "claude-sonnet-4-5", "max_tokens": 64, "messages": [{"role": "user", "content": "hi"}]},
    )
    check("Switching loaded model automatically routes next Claude request to new model",
          st == 200 and hdrs.get("x-studio-resolved-model") == "deepseek-r1-14b", str(hdrs))

    # 11. OpenAI /v1/chat/completions with model="auto" and ZCode "glm-5.4" / "gpt-4o" route to loaded model
    for alias in ("auto", "local", "glm-5.4", "gpt-4o"):
        st, hdrs, raw = invoke_handler(
            gw_mod, "POST", "/v1/chat/completions",
            headers={"Authorization": f"Bearer {test_token}"},
            body={"model": alias, "messages": [{"role": "user", "content": "hi"}]},
        )
        check(f"POST /v1/chat/completions with model='{alias}' routes to loaded local model",
              st == 200 and hdrs.get("x-studio-resolved-model") == "deepseek-r1-14b", str(hdrs))

    # 11b. ZCode dangling $ref (#/definitions/GraphOsKeyType) & resolvable $defs are sanitized
    st, _, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={
            "model": "local",
            "messages": [{"role": "user", "content": "hi"}],
            "tools": [{
                "type": "function",
                "function": {
                    "name": "graph_tool",
                    "parameters": {
                        "$schema": "http://json-schema.org/draft-07/schema#",
                        "type": "object",
                        "$defs": {
                            "NodeId": {"type": "string", "minLength": 1},
                            "SelfRef": {"type": "object", "properties": {"next": {"$ref": "#/$defs/SelfRef"}}},
                        },
                        "properties": {
                            "type": {"$ref": "#/definitions/GraphOsKeyType", "description": "key type"},
                            "id": {"$ref": "#/$defs/NodeId"},
                            "chain": {"$ref": "#/$defs/SelfRef"},
                        },
                    },
                },
            }],
        },
    )
    sanitized_params = up_state.last_request["tools"][0]["function"]["parameters"]
    raw_dump = json.dumps(sanitized_params)
    check(
        "Dangling $ref (GraphOsKeyType), resolvable $defs, and cyclic $ref are sanitized cleanly",
        st == 200
        and "$ref" not in raw_dump
        and "$defs" not in raw_dump
        and "$schema" not in raw_dump
        and sanitized_params["properties"]["type"].get("description") == "key type"
        and sanitized_params["properties"]["id"].get("type") == "string",
        raw_dump,
    )

    # 11c. Proactive context-window fitting for oversized ZCode requests (184k-style tools + history -> 8192 ctx)
    huge_tools = [
        {
            "type": "function",
            "function": {
                "name": "read_file",
                "description": "Read a local file. " + ("Detailed docs. " * 40),
                "parameters": {"type": "object", "properties": {"path": {"type": "string", "description": "Path " * 25}}},
            },
        },
        {
            "type": "function",
            "function": {
                "name": "bash_exec",
                "description": "Run a shell command. " + ("Detailed docs. " * 40),
                "parameters": {"type": "object", "properties": {"cmd": {"type": "string"}}},
            },
        },
    ]
    for idx in range(54):
        huge_tools.append({
            "type": "function",
            "function": {
                "name": f"mcp_extra_plugin_tool_{idx}",
                "description": f"Auxiliary MCP plugin tool {idx}. " + ("Long verbose schema description text. " * 60),
                "parameters": {
                    "type": "object",
                    "properties": {
                        f"arg_{j}": {"type": "string", "description": "Verbose parameter explanation. " * 15}
                        for j in range(6)
                    },
                },
            },
        })
    huge_msgs = [{"role": "system", "content": "System instructions. " * 2000}]
    for idx in range(20):
        huge_msgs.append({"role": "user", "content": f"Old turn {idx}: " + ("code context " * 300)})
        huge_msgs.append({"role": "assistant", "content": f"Old reply {idx}: " + ("analysis " * 300)})
    huge_msgs.append({"role": "user", "content": "FINAL_USER_PROMPT: fix the bug in app.py"})

    st, _, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={"model": "local", "messages": huge_msgs, "tools": huge_tools, "max_tokens": 4096},
    )
    fitted_req = up_state.last_request
    fitted_tokens = gw_mod._est_tokens_obj(fitted_req)
    fitted_tool_names = [t["function"]["name"] for t in fitted_req.get("tools", [])]
    check(
        "Proactive context fitting compacts 56 tools + huge history into 8192 ctx while keeping core tools & latest turn",
        st == 200
        and fitted_tokens < 8192
        and "FINAL_USER_PROMPT" in fitted_req["messages"][-1]["content"]
        and (not fitted_tool_names or "read_file" in fitted_tool_names),
        f"st={st} est_tokens={fitted_tokens} tools={len(fitted_tool_names)} msgs={len(fitted_req['messages'])}",
    )

    # 11d. HTTP 400 exceed_context_size_error triggers automatic aggressive retry and succeeds
    up_state.exceed_once = True
    attempts_before = up_state.chat_attempts
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={
            "model": "local",
            "messages": [
                {"role": "system", "content": "You are a coding assistant. " * 400},
                {"role": "user", "content": "First question " * 400},
                {"role": "assistant", "content": "First answer " * 400},
                {"role": "user", "content": "RETRY_TARGET_PROMPT"},
            ],
            "tools": huge_tools[:8],
        },
    )
    check(
        "HTTP 400 exceed_context_size_error automatically retries with aggressive compaction and succeeds",
        st == 200
        and up_state.chat_attempts == attempts_before + 2
        and "RETRY_TARGET_PROMPT" in up_state.last_request["messages"][-1]["content"],
        f"st={st} attempts={up_state.chat_attempts - attempts_before} body={raw[:200]!r}",
    )

    # 11e. ZCode developer role + list-of-text-blocks user content is flattened to plain string (Qwen3 Jinja compat)
    st, _, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={
            "model": "local",
            "messages": [
                {"role": "developer", "content": [{"type": "text", "text": "You are ZCode."}]},
                {"role": "user", "content": [{"type": "text", "text": "Explain main.py"}]},
            ],
        },
    )
    norm_msgs = up_state.last_request["messages"]
    check(
        "Developer role normalized to system and text-array user content flattened to string for Qwen3 Jinja",
        st == 200
        and norm_msgs[0]["role"] == "system"
        and isinstance(norm_msgs[0]["content"], str)
        and norm_msgs[1]["role"] == "user"
        and isinstance(norm_msgs[1]["content"], str)
        and norm_msgs[1]["content"] == "Explain main.py",
        str(norm_msgs),
    )

    # 11f. Oversized conversation ending in [assistant(tool_calls), tool(huge)] preserves a string user query after compaction
    st, _, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={
            "model": "local",
            "messages": [
                {"role": "system", "content": "System rules. " * 500},
                {"role": "user", "content": [{"type": "text", "text": "ORIGINAL_USER_TASK: fix auth bug"}]},
                {
                    "role": "assistant",
                    "content": None,
                    "tool_calls": [{"id": "tc1", "type": "function", "function": {"name": "read_file", "arguments": "{\"path\":\"auth.py\"}"}}],
                },
                {"role": "tool", "tool_call_id": "tc1", "content": "def auth(): pass\n" * 4000},
            ],
        },
    )
    compacted_msgs = up_state.last_request["messages"]
    has_string_user = any(
        m.get("role") == "user" and isinstance(m.get("content"), str) and "ORIGINAL_USER_TASK" in m["content"]
        for m in compacted_msgs
    )
    check(
        "Compacting oversized trailing tool-result turn preserves string user query (prevents Qwen3 Jinja 500)",
        st == 200 and has_string_user,
        str([(m.get("role"), type(m.get("content")).__name__, str(m.get("content"))[:40]) for m in compacted_msgs]),
    )

    # 11g. max_completion_tokens promoted to max_tokens + consecutive user messages merged + mid-convo system coalesced
    st, hdrs, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}", "Origin": "http://localhost:3000"},
        body={
            "model": "local",
            "max_completion_tokens": 320,
            "messages": [
                {"role": "system", "content": "Rule 1"},
                {"role": "user", "content": "Part A"},
                {"role": "user", "content": "Part B"},
                {"role": "system", "content": "Rule 2"},
            ],
        },
    )
    m11g = up_state.last_request
    check(
        "max_completion_tokens normalized, consecutive user turns merged, system coalesced, and CORS header sent",
        st == 200
        and hdrs.get("access-control-allow-origin") == "http://localhost:3000"
        and m11g.get("max_tokens") == 320
        and "max_completion_tokens" not in m11g
        and len(m11g["messages"]) == 2
        and m11g["messages"][0]["role"] == "system"
        and "Rule 2" in m11g["messages"][0]["content"]
        and m11g["messages"][1]["content"] == "Part A\n\nPart B",
        f"hdrs={hdrs} req={m11g}",
    )

    # 11h. Jinja 'System role not supported' HTTP 500 auto-recovers by folding system into user message
    up_state.jinja_sys_once = True
    attempts_before = up_state.chat_attempts
    st, _, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={
            "model": "local",
            "messages": [
                {"role": "system", "content": "Be brief."},
                {"role": "user", "content": "Say ok"},
            ],
        },
    )
    m11h = up_state.last_request["messages"]
    check(
        "Jinja 'System role not supported' auto-recovers by folding system into user message",
        st == 200
        and up_state.chat_attempts == attempts_before + 2
        and len(m11h) == 1
        and m11h[0]["role"] == "user"
        and "Be brief." in m11h[0]["content"]
        and "Say ok" in m11h[0]["content"],
        f"st={st} msgs={m11h}",
    )

    # 11i. Reasoning-only non-streaming OpenAI reply promotes reasoning_content into content
    up_state.mode = "reasoning_only"
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={"model": "local", "messages": [{"role": "user", "content": "think"}]},
    )
    up_state.mode = "text"
    r11i = json.loads(raw)
    check(
        "Reasoning-only OpenAI response promotes reasoning_content into content instead of blank reply",
        st == 200 and r11i["choices"][0]["message"]["content"] == "Final reasoned answer.",
        str(r11i),
    )

    # 11j. BUG-008: sanitize_json_schema normalizes/drops invalid minLength/maxLength and retries on JSON schema error
    bad_schema = {
        "type": "object",
        "properties": {
            "a": {"type": "string", "minLength": 1.0, "maxLength": -5},
            "b": {"type": "string", "minLength": "2", "maxLength": 1.5},
            "c": {"type": "array", "minItems": True, "maxItems": 3},
        },
    }
    san = gw_mod.sanitize_json_schema(bad_schema, is_tool_root=True)
    check(
        "BUG-008: sanitize_json_schema coerces valid non-negative ints and drops negative/float/bool constraints",
        san["properties"]["a"].get("minLength") == 1
        and "maxLength" not in san["properties"]["a"]
        and san["properties"]["b"].get("minLength") == 2
        and "maxLength" not in san["properties"]["b"]
        and "minItems" not in san["properties"]["c"]
        and san["properties"]["c"].get("maxItems") == 3,
        str(san),
    )

    up_state.json_schema_err_once = True
    attempts_before = up_state.chat_attempts
    st, _, _ = invoke_handler(
        gw_mod, "POST", "/v1/chat/completions",
        headers={"Authorization": f"Bearer {test_token}"},
        body={
            "model": "local",
            "messages": [{"role": "user", "content": "Compute 17 * 23"}],
            "tools": [{"type": "function", "function": {"name": "web_search", "parameters": {"type": "object", "properties": {}}}}],
        },
    )
    check(
        "BUG-008: Upstream HTTP 500 JSON schema error auto-retries without tools and succeeds",
        st == 200 and up_state.chat_attempts == attempts_before + 2 and "tools" not in up_state.last_request,
        f"st={st} attempts={up_state.chat_attempts - attempts_before}",
    )

    # 11k. BUG-009: Magnitude status CLI fallback uses opt_info without NameError
    class _FakeProc:
        def __init__(self, rc, out):
            self.returncode = rc
            self.stdout = out
    orig_mbin = gw_mod._magnitude_bin
    orig_run = gw_mod.subprocess.run
    try:
        gw_mod._magnitude_bin = lambda: "/fake/magnitude"
        def _fake_run(args, **kwargs):
            if args == ["/fake/magnitude", "status"]:
                return _FakeProc(0, "\x1b[1mCurrent model\x1b[0m\n  LFM3 1.7B (Q4_K_M) — Ready\n")
            return _FakeProc(1, "")
        gw_mod.subprocess.run = _fake_run
        opt_res = gw_mod.optimized_loaded_model_ids(
            force=True,
            opt_info=[{"id": "local:lfm3-1.7b-q4_k_m:e75705dc4878"}],
        )
    finally:
        gw_mod._magnitude_bin = orig_mbin
        gw_mod.subprocess.run = orig_run
        gw_mod._OPT_LOADED_CACHE["at"] = 0.0
        gw_mod._OPT_LOADED_CACHE["data"] = []
    check(
        "BUG-009: optimized_loaded_model_ids CLI fallback resolves two-line ANSI status against opt_info",
        opt_res == ["local:lfm3-1.7b-q4_k_m:e75705dc4878"],
        str(opt_res),
    )

    # 12. No loaded model returns clear 503 Anthropic error
    up_state.models = [{"id": "deepseek-r1-14b", "state": "not-loaded"}]
    st, _, raw = invoke_handler(
        gw_mod, "POST", "/v1/messages",
        headers={"x-api-key": test_token},
        body={"model": "claude-sonnet-4-5", "max_tokens": 64, "messages": [{"role": "user", "content": "hi"}]},
    )
    err503 = json.loads(raw)
    check("No loaded model returns clear 503 Anthropic overloaded_error",
          st == 503 and "No local model is currently loaded" in err503["error"]["message"],
          f"st={st} body={err503}")

    # 13. SQLite accounting check (jobs completed, leases released, lock free, usage recorded)
    c = sqlite3.connect(db_path)
    jobs_done = c.execute("SELECT COUNT(*) FROM jobs WHERE state='COMPLETED'").fetchone()[0]
    active_leases = c.execute("SELECT COUNT(*) FROM model_leases WHERE state='active'").fetchone()[0]
    locks_held = c.execute("SELECT COUNT(*) FROM gw_lock").fetchone()[0]
    usage_rows = c.execute("SELECT COUNT(*) FROM usage_events WHERE status='COMPLETED' AND input_tokens > 0").fetchone()[0]
    c.close()
    check(
        "SQLite jobs, leases, gw_lock, and usage_events properly finalized",
        jobs_done >= 6 and active_leases == 0 and locks_held == 0 and usage_rows >= 6,
        f"jobs={jobs_done} active_leases={active_leases} locks={locks_held} usage={usage_rows}",
    )

    print(f"\nRESULT: {PASS}/{PASS + FAIL} passed")
    sys.exit(0 if FAIL == 0 else 1)


if __name__ == "__main__":
    main()
