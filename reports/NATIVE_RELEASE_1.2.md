# AI Studio Native 1.2.0 — Universal API and MCP Connect

Installed: `~/Applications/AI Studio.app` · **1.2.0 (build 5)** · arm64 · ad-hoc signed · self-test **18/18** · idle ~134 MB RSS.

## What shipped

**One capability registry** at `GET /api/capabilities` (backed by
`reports/API_CAPABILITIES.json`): 16 capabilities with endpoint, method, scope,
models, job/cancel behavior, resource estimate and verification status.

**Universal REST contract**
- Existing `/api/jobs` covers chat, image, image-edit, music, TTS, STT, audio
  ops, vision, RAG, codegen and model load/unload.
- Standard submit response includes id/status/timestamp/estimate/poll/wait.
- `GET /api/jobs/{id}`, `GET /api/jobs/{id}/wait?timeout=20` (bounded 60),
  `POST /api/jobs/{id}/cancel`, `GET /api/jobs`.
- `Idempotency-Key` returns the same job on retry; one row per client/key.
- `GET /api/artifacts`, `GET /api/artifacts/{id}`, `GET /api/artifacts/{id}/file`
  return content type, size, local path, SHA-256, owner and a scoped URL.
- External clients see only their own jobs/artifacts; master sees all.

**Scoped credentials**
- Additive schema: `api_clients.scopes`, `jobs.idempotency_key`.
- Enforced scopes: status, chat, image, image-edit, music, speech, transcription,
  audio processing, knowledge read/write, calculator, code verify, jobs
  read/cancel, artifacts read, vision, model management.
- Revocation works; master-only client administration; least-privilege defaults.
- No arbitrary name header is trusted; identity is only the bearer token digest.

**Consolidated MCP**
`~/.local/bin/ai-studio mcp serve` (stdio JSON-RPC 2.0), credential from
`AI_STUDIO_MCP_TOKEN` or the 0600 `config/mcp_client_token` — never the master.
No model loads at startup; diagnostics on stderr only; tools filtered by scopes.
19 tools for the current MCP client (20 with `artifacts:export`): `list_capabilities`, `get_model_status`, `get_resource_status`,
`local_chat`, `calculate`, `search_knowledge`, `analyze_image`,
`generate_image`, `edit_image`, `generate_music`, `generate_speech`,
`transcribe_audio`, `process_audio`, `verify_code`, `get_job`, `wait_job`,
`cancel_job`, `list_jobs`, `get_artifact`. Model load/unload appear only with
`models:manage`.

**Native Connect UI**
- API Server: live capability registry grouped with scope/model/endpoint,
  copyable curl examples, calculator test, scoped client creation and scope list.
- Integrations: MCP command, credential presence/mode, Claude Code command,
  Claude Desktop JSON, and detected applications (Claude Desktop, Cursor,
  ZCode). Configs are preview/copy only; no external file is written.
- Existing themes, chat fixes and layout preserved.

## Verification evidence

| Check | Result |
|---|---|
| 14 models preserved | PASS |
| Capability registry vs routes | PASS (16 entries) |
| Scoped client + least privilege | PASS |
| Revoked credential | 200 → 401 |
| Unauthorized model unload | 403 `models:manage` |
| Foreign artifact | 404 |
| Cross-client job/artifact isolation | 0 jobs / 0 artifacts |
| Image generation | PASS — job `57e25ec40c32`, 512×512 PNG, 243 KB, peak 3186 MB |
| Image editing | PASS — job `540280034c65`, 334 KB PNG, peak 2203 MB |
| Speech | PASS — job `f9db56328eea`, Kokoro WAV 143 KB |
| Transcription | PASS — job `e920a129d6f8`, “AI Studio Speech Integration Test” |
| Music | PASS — job `2f9b8a54fafc`, 5.12 s / 48 kHz / 2 ch / Int16, 983 KB; engine stopped |
| Audio processing | PASS — normalize job `111630e1dbfd` |
| Vision | PASS — job `fce24423cf62`, correctly described the key image |
| RAG with citations | PASS — job `f9caeb96015a`, 3 passages, port 17800 |
| Calculator | PASS — 17*23+9 = 400 |
| Unknown/malformed tool | PASS — self-test fixtures |
| Idempotent image retry | PASS — same job id, one row |
| Job wait | PASS — MCP waits completed all creative jobs |
| Cancellation | PASS — `088986cb7948` CANCELLED; fixed a queue-selector defect that stranded cancelled jobs |
| Usage attribution | PASS — every creative job attributed to `MCP Local 1.2`; tool RAG job excluded from LLM request count |
| Analytics consistency | PASS — summary 140 = day series 140 |
| Installed self-test | 18/18 |

Artifacts:
- image `outputs/images/57e25ec40c32.png` (SHA-256 cb621c7f…)
- edit `outputs/images/540280034c65-edited.png`
- speech `outputs/audio/f9db56328eea_000.wav`
- transcript `outputs/audio/e920a129d6f8-transcript.txt`
- music `outputs/music/2f9b8a54fafc.wav` (SHA-256 9151eb34…)
- audio `outputs/audio/111630e1dbfd-normalised.wav`
- vision `outputs/chat/fce24423cf62.json`
- RAG `outputs/documents/f9caeb96015a.json`

Screenshots: [API Server](/Users/abhijeetmiskin/AI-Studio/reports/native12/api-server.png) · [installed API Server](/Users/abhijeetmiskin/AI-Studio/reports/native12/api-server-installed.png) · [Integrations](/Users/abhijeetmiskin/AI-Studio/reports/native12/integrations.png)

## Client configuration

MCP launcher:

```bash
~/.local/bin/ai-studio mcp serve
```

Claude Code (CLI was not installed, so not registered):

```bash
claude mcp add --transport stdio --scope user ai-studio \
  -- /Users/abhijeetmiskin/.local/bin/ai-studio mcp serve
```

Claude Desktop — merge into
`~/Library/Application Support/Claude/claude_desktop_config.json` (present, not
modified):

```json
{"mcpServers":{"ai-studio":{"command":"/Users/abhijeetmiskin/.local/bin/ai-studio","args":["mcp","serve"]}}}
```

Cursor/ZCode: stdio MCP with the same command/args. Codex, Cline, OpenCode, Pi,
9Router, Vantage and ActionMesh remain unverified; use MCP where supported or the
REST/gateway contract. Full guide: `reports/AI_STUDIO_CONNECT_GUIDE.md`.

## Limits and blockers

- **Claude Code** is not installed; no real Claude session was run.
- **Claude Desktop** config was not written without explicit approval; preview
  and command are provided.
- **Semantic memory** (optional P1) is not implemented.
- **Native chat creative tools** are deferred; calculator/RAG remain integrated,
  while all creative tools are available through MCP/REST.
- **Artifact export** to arbitrary project folders is not enabled; agents get a
  verified local path/URL. Safe allowlist export awaits approval design.
- Context tokens remain estimated (chars/4); runtime exposes no tokenizer.
- MCP exposes a scope-filtered 19-tool catalog; per-prompt dynamic selection is
  native-chat behavior, not a protocol feature of MCP `tools/list`.
- Multi-agent execution was unavailable in this harness; implementation and
  verification were performed by the Lead. No concurrency is claimed.
- Direct LM Studio :1234 still bypasses scheduling/accounting.

## Security

Loopback only; no LAN/tunnel. Bearer tokens, SHA-256 storage, scopes enforced on
execution, ownership checks on jobs/artifacts, idempotency, revocation, no
shell/MCP arbitrary command execution, no external config writes. Creative jobs
continue through the existing scheduler/admission/lease/receipt path.

## Rollback

- Previous app: `~/AI-Studio/backups/AI Studio.app.1.1.2.replaced-20261201_011215`
- Preinstall app: `~/AI-Studio/backups/AI Studio.app.1.1.2.pre-1.2.0.20261201_011215`
- Database: `~/AI-Studio/backups/studio.db.pre-1.2.0.20261201_011215`
- Native source: `~/AI-Studio/backups/native-source-1.1.2.20261201_011215.tar.gz`
- Config/scripts: `~/AI-Studio/backups/studio-config_20261201_011215.tar.gz`

Additive migration only (`api_clients.scopes`, `jobs.idempotency_key`); existing
records remain valid.
