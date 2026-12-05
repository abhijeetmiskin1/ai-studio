# Studio Integrations

All adapters are **external** to the studio API. They never modify another
application's configuration; they only call `http://127.0.0.1:17801` with the
local bearer token from `~/AI-Studio/config/api_token`.

## Contents

| Path | Purpose |
|---|---|
| `mcp/studio_mcp.py` | Consolidated MCP server (stdio, JSON-RPC 2.0) |
| `mcp/mcp-config.json` | Example client configuration |
| `vantage/vantage_adapter.py` | Python client for Vantage |
| `actionmesh/receipt.schema.json` | Execution receipt JSON Schema |
| `providers/` | Provider samples for coding tools |

## MCP

The server exposes 10 typed tools. Destructive actions (unload, cancel) are
explicit tools, not side effects; every generative tool only queues a job.

```bash
# smoke test
printf '%s\n' \
 '{"jsonrpc":"2.0","id":1,"method":"initialize"}' \
 '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
 | python3 -I ~/AI-Studio/integrations/mcp/studio_mcp.py
```

## Vantage contract

`StudioClient` provides: `status`, `capabilities`, `models`, `submit`, `job`,
`cancel`, `wait`, `chat`, `generate_image`, `edit_image`, `speak`, `transcribe`,
`ingest`, `search`, `load_model`, `unload_models`, `receipt`.

Every generative method returns `{"ok": true, "id": "<job>"}`. The caller must
poll `job(id)` or call `wait(id)`. Output paths are absolute and inside
`~/AI-Studio/outputs/`.

## ActionMesh

Every completed job writes `~/AI-Studio/outputs/receipts/<job>.json`, validated
against `actionmesh/receipt.schema.json`. Receipts contain no secrets.

## Provider samples

Most coding tools accept an OpenAI-compatible base URL. The values that work
here are:

```
OPENAI_BASE_URL=http://127.0.0.1:1234/v1
OPENAI_API_KEY=loopback            # LM Studio ignores the value
```

Notes and honest limits:

- **ZCode / Cline / OpenCode / Codex** — use the OpenAI-compatible variables
  above in the tool's own project-scoped config. Do not edit a global provider
  file without backing it up first.
- **Claude Code** speaks the Anthropic Messages API, not OpenAI chat. Pointing
  it directly at `:1234` will not work. A translation proxy (for example a
  router that exposes an Anthropic-compatible endpoint) is required. None was
  installed or configured here.
- **9Router / CC Switch** — these route between providers; their schemas were
  not modified. Add a provider entry named "AI Studio (local)" using the base
  URL above, in the app's UI, so the change is reversible.

No provider configuration on this machine was changed by the studio.
