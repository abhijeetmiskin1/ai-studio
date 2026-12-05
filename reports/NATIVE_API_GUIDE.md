# Native API Connection Guide

All endpoints are loopback-only. Replace `$AI_STUDIO_TOKEN` with the token from
**API Server → Copy token** (also stored in the macOS Keychain).

| Service | Base URL | Notes |
|---|---|---|
| LM Studio | `http://127.0.0.1:1234/v1` | OpenAI-compatible; **bypasses** Studio scheduling |
| Studio API | `http://127.0.0.1:17801` | jobs, models, calculator, RAG; bearer token |
| Calculator | `http://127.0.0.1:17806` | bearer token + `X-Studio-Request: 1` |
| Managed gateway | `http://127.0.0.1:17807/v1` | chat completions with scheduling; opt-in |
| ACE-Step | `http://127.0.0.1:8001` | no auth, loopback only; start on demand |

## Authentication

```
Authorization: Bearer $AI_STUDIO_TOKEN
X-Studio-Request: 1        # required on POST/PUT mutations
```

## Studio API (management)

```bash
# status
curl -s http://127.0.0.1:17801/api/status \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" | jq .status.mode

# models
curl -s http://127.0.0.1:17801/api/models \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" | jq '.models[].id'

# submit a chat job
curl -s http://127.0.0.1:17801/api/jobs \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" \
  -H "X-Studio-Request: 1" -H "Content-Type: application/json" \
  -d '{"capability":"chat","model":"qwen3.8-9b-distill",
       "payload":{"messages":[{"role":"user","content":"hello"}],
                  "max_tokens":128,"reasoning_effort":"none"}}'

# poll, then read the output
curl -s http://127.0.0.1:17801/api/jobs/<id> -H "Authorization: Bearer $AI_STUDIO_TOKEN"
curl -s http://127.0.0.1:17801/api/job-output/<id> -H "Authorization: Bearer $AI_STUDIO_TOKEN"
```

Capabilities: `chat vision codegen image image_edit tts stt music audio_op
rag_ingest rag_query rag_answer model_load model_unload mode_set`.

## Calculator (deterministic, no model)

```bash
curl -s http://127.0.0.1:17801/api/calc \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" \
  -H "X-Studio-Request: 1" -H "Content-Type: application/json" \
  -d '{"op":"eval","expr":"17*23+9"}'
# {"ok":true,"result":"400","exact":"400"}
```

## Managed gateway

```bash
curl -N http://127.0.0.1:17807/v1/chat/completions \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen3.8-9b-distill","stream":true,
       "messages":[{"role":"user","content":"hello"}]}'
```

- Only `POST /v1/chat/completions` and `GET /v1/models` are implemented.
- `GET /v1/embeddings` is **not** provided by the gateway; use LM Studio directly
  or the Studio API.
- Returns 429 with `Retry-After` while a heavy job holds the lock.
- Holds a model lease for the request; releases on completion or disconnect.

## Python

```python
import requests
BASE = "http://127.0.0.1:17801"
H = {"Authorization": "Bearer $AI_STUDIO_TOKEN"}
r = requests.post(f"{BASE}/api/jobs",
                  headers={**H, "X-Studio-Request": "1"},
                  json={"capability": "chat", "model": "qwen3.8-9b-distill",
                        "payload": {"messages": [{"role": "user", "content": "hi"}],
                                    "max_tokens": 128, "reasoning_effort": "none"}})
print(r.json())
```

## Swift

```swift
var req = URLRequest(url: URL(string: "http://127.0.0.1:17801/api/status")!)
req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
let (data, _) = try await URLSession.shared.data(for: req)
```

## JavaScript

```javascript
const r = await fetch("http://127.0.0.1:17801/api/jobs", {
  method: "POST",
  headers: { "Authorization": `Bearer ${token}`, "X-Studio-Request": "1",
             "Content-Type": "application/json" },
  body: JSON.stringify({ capability: "chat", model: "qwen3.8-9b-distill",
    payload: { messages: [{ role: "user", content: "hi" }], max_tokens: 128 } })
});
```

## Coding agents

- **OpenCode / Cline / Codex**: add an OpenAI-compatible provider with base URL
  `http://127.0.0.1:1234/v1` (direct) or `http://127.0.0.1:17807/v1` (managed).
- **9Router / CC Switch**: add a provider entry manually in their UI; no
  configuration was modified by the installer.
- **Claude Code**: speaks the Anthropic Messages API; a translation proxy is
  required. None is installed.
- **MCP**: `python3 -I ~/AI-Studio/integrations/mcp/studio_mcp.py` (11 tools).

## Important

Direct port **1234** is not scheduled by Studio. Requests there are invisible to
admission, leases and the job queue. Use the gateway when you need those
guarantees.
