# AI Studio Connect Guide — 1.2.0

Local-only integration surface for AI Studio Native 1.2.0. Everything binds to
`127.0.0.1`; no LAN listener, tunnel, or cloud routing is created.

## Services

| Service | URL | Notes |
|---|---|---|
| Studio API | `http://127.0.0.1:17801` | management, jobs, artifacts, capabilities |
| Managed LLM gateway | `http://127.0.0.1:17807/v1` | OpenAI-compatible chat, scheduler-aware; opt-in |
| LM Studio direct | `http://127.0.0.1:1234/v1` | bypasses Studio scheduling/accounting |
| Calculator | `http://127.0.0.1:17806` | deterministic; reached through Studio `/api/calc` |
| ACE-Step | `http://127.0.0.1:8001` | on demand; started by the Studio job |

## Authentication

All `/api` calls need `Authorization: Bearer <token>`. Mutations also need
`X-Studio-Request: 1`.

- Master token: `~/AI-Studio/config/api_token` (mode 0600). Full access. Keep it
  inside AI Studio; do not give it to external agents.
- Named clients: create with `POST /api/clients` and an explicit `scopes` list.
  Only a SHA-256 digest is stored; the token is returned once.
- MCP credential: `~/AI-Studio/config/mcp_client_token` (mode 0600), read by
  `ai-studio mcp serve`. It is a named client, not the master token.

Scopes (all enforced by the API):

`status:read`, `chat:execute`, `image:generate`, `image:edit`, `music:generate`,
`speech:generate`, `audio:transcribe`, `audio:process`, `knowledge:read`,
`knowledge:write`, `calculator:execute`, `code:verify`, `jobs:read`,
`jobs:cancel`, `artifacts:read`, `models:manage`, `vision:analyze`.

Create a least-privilege client:

```bash
curl -s -X POST http://127.0.0.1:17801/api/clients \
  -H "Authorization: Bearer $AI_STUDIO_MASTER" \
  -H "X-Studio-Request: 1" -H "Content-Type: application/json" \
  -d '{"name":"My Agent","scopes":["status:read","jobs:read","artifacts:read","calculator:execute"]}'
```

Revoke with `POST /api/clients/{id}/revoke`.

## Capability registry

`GET /api/capabilities` returns the machine-readable registry
(`reports/API_CAPABILITIES.json`) filtered to the caller's scopes. It includes
the endpoint, method, models, scope, job/cancel behavior and estimate.

| Capability | Endpoint | Scope | Default model |
|---|---|---|---|
| chat | `POST /api/jobs` | `chat:execute` | `qwen3.8-9b-distill` |
| image | `POST /api/jobs` | `image:generate` | `z-image-turbo` |
| image_edit | `POST /api/jobs` | `image:edit` | `flux2-klein-4b` |
| music | `POST /api/jobs` | `music:generate` | `acestep-v15-turbo` |
| tts | `POST /api/jobs` | `speech:generate` | `qwen3-tts` / `kokoro` |
| stt | `POST /api/jobs` | `audio:transcribe` | `whisper` |
| audio_op | `POST /api/jobs` | `audio:process` | FFmpeg |
| vision | `POST /api/jobs` | `vision:analyze` | `gemma-4-12b-it-heretic` |
| rag_query | `POST /api/jobs` | `knowledge:read` | Nomic embeddings |
| rag_answer | `POST /api/jobs` | `knowledge:read` | qwen3.8-9b-distill |
| rag_ingest | `POST /api/jobs` | `knowledge:write` | Nomic embeddings |
| calc | `POST /api/calc` | `calculator:execute` | exact engine |
| codegen | `POST /api/jobs` | `code:verify` | qwen3.8-9b-distill |
| model_load | `POST /api/models/{id}/load` | `models:manage` | installed |
| model_unload | `POST /api/models/{id}/unload` | `models:manage` | installed |

## Job contract

Submit:

```json
POST /api/jobs
{"capability":"image","model":"z-image-turbo",
 "payload":{"prompt":"brass key on white paper","width":512,"height":512,"steps":4,"seed":7}}
```

Response: `id`, `status`, `submitted_at`, `resource_estimate_mb`, `poll`, `wait`.

- Inspect: `GET /api/jobs/{id}` (own jobs only for external clients)
- Wait: `GET /api/jobs/{id}/wait?timeout=20` (bounded, max 60)
- Cancel: `POST /api/jobs/{id}/cancel` (own jobs, `jobs:cancel`)
- List: `GET /api/jobs` (own jobs only)
- Artifact: `GET /api/artifacts/{id}`; file: `GET /api/artifacts/{id}/file`
- List artifacts: `GET /api/artifacts`
- Idempotency: send `Idempotency-Key: <key>`; a retry returns the same job
  instead of generating again. Keys are scoped per client.

Artifact metadata includes job/capability/model/client/status/content type/size/
created time/local path/SHA-256/URL. Files are served with path confinement and
owner checks. Export into arbitrary project folders is not enabled; use the
returned `local_path` from a local agent.

## MCP

```bash
~/.local/bin/ai-studio mcp serve
```

- stdio JSON-RPC 2.0 only; diagnostics go to stderr.
- Reads `AI_STUDIO_MCP_TOKEN` or the 0600 `config/mcp_client_token`.
- Loads no model at startup, writes no config, and inherits the scheduler.
- `ai-studio mcp status` shows the credential and scopes.
- Tools are filtered by the client's scopes. Current catalog (19 tools):
  `list_capabilities`, `get_model_status`, `get_resource_status`, `local_chat`,
  `calculate`, `search_knowledge`, `analyze_image`, `generate_image`,
  `edit_image`, `generate_music`, `generate_speech`, `transcribe_audio`,
  `process_audio`, `verify_code`, `get_job`, `wait_job`, `cancel_job`,
  `list_jobs`, `get_artifact`, `export_artifact`. Model load/unload tools appear
  only with `models:manage`; export appears only with `artifacts:export`.

### Claude Code

The Claude Code CLI was not installed on this machine, so registration was not
executed. After installing/authorizing Claude Code, the command is:

```bash
claude mcp add --transport stdio --scope user ai-studio \
  -- /Users/abhijeetmiskin/.local/bin/ai-studio mcp serve
```

No secret is placed in the command; the server reads the 0600 credential file.
Use `--scope project` if desired. Remove with `claude mcp remove ai-studio`.

### Claude Desktop

Config path on this machine:
`~/Library/Application Support/Claude/claude_desktop_config.json` (present,
not modified). Merge this entry under `mcpServers`, preserving existing servers:

```json
{
  "mcpServers": {
    "ai-studio": {
      "command": "/Users/abhijeetmiskin/.local/bin/ai-studio",
      "args": ["mcp", "serve"]
    }
  }
}
```

Restart Claude Desktop to pick it up. A local MCP connection is not the same as
Claude web/cloud access.

### Cursor / ZCode / other MCP clients

Choose “add MCP server”, transport **stdio**, command
`/Users/abhijeetmiskin/.local/bin/ai-studio`, args `mcp`, `serve`. Cursor and
ZCode were detected as installed; their configs were not modified. Codex,
Cline, OpenCode, Pi, 9Router, Vantage and ActionMesh were not verified for MCP;
use the same stdio command where MCP is supported, and the OpenAI-compatible
gateway/REST otherwise.

## Examples

```bash
# Calculate exactly
curl -s -X POST http://127.0.0.1:17801/api/calc \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" \
  -H "X-Studio-Request: 1" -H "Content-Type: application/json" \
  -d '{"op":"eval","expr":"17*23+9"}'

# Queue an image and wait
JOB=$(curl -s -X POST http://127.0.0.1:17801/api/jobs \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN" \
  -H "X-Studio-Request: 1" -H "Content-Type: application/json" \
  -H "Idempotency-Key: demo-image-001" \
  -d '{"capability":"image","model":"z-image-turbo","payload":{"prompt":"brass key","width":512,"height":512,"steps":4,"seed":7}}' | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')
curl -s "http://127.0.0.1:17801/api/jobs/$JOB/wait?timeout=30" \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN"
curl -s "http://127.0.0.1:17801/api/artifacts/$JOB" \
  -H "Authorization: Bearer $AI_STUDIO_TOKEN"
```

Python/Swift/JavaScript examples are generated from the live registry in the
native API Server workspace (“Copy curl” per capability).

## Privacy

A local model does not make the whole agent workflow offline. Claude Code or
another cloud-assisted client may send tool arguments/results to its provider.
Keep the master token local, grant narrow scopes, prefer local paths over
base64 payloads, and do not expose Studio publicly.

## Verified model mappings

`z-image-turbo` (image), `flux2-klein-4b` (edit), `acestep-v15-turbo` (music),
`kokoro`/`qwen3-tts` (speech), `whisper` (STT), `gemma-4-12b-it-heretic`
(vision), `text-embedding-nomic-embed-text-v1.5` + qwen (knowledge),
`sympy+pint` (calculator), qwen3.8-9b-distill (chat/codegen).
