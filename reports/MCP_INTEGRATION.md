# MCP Integration

One consolidated MCP server, not a pile of overlapping ones.

- Server: `~/AI-Studio/integrations/mcp/studio_mcp.py`
- Transport: stdio, JSON-RPC 2.0
- Client config sample: `~/AI-Studio/integrations/mcp/mcp-config.json`
- Auth: reads `~/AI-Studio/config/api_token`; calls `127.0.0.1:17801` only.

## Tools (10)

| Tool | Kind | Effect |
|---|---|---|
| `studio_status` | read | memory, mode, loader, lock |
| `list_models` | read | LM Studio catalogue with state |
| `list_jobs` | read | recent jobs |
| `job_status` | read | one job + output path |
| `submit_job` | write | queue a capability |
| `cancel_job` | write | request cancellation |
| `generate_image` | write | queue image |
| `edit_image` | write | queue image edit |
| `generate_speech` | write | queue TTS |
| `transcribe` | write | queue STT |
| `search_documents` | write | queue RAG query |

There is no tool that executes shell commands, reads arbitrary files, or changes
system settings. Write tools only enqueue; the resource manager decides whether
and when they run.

## Verified

```bash
printf '%s\n%s\n' \
 '{"jsonrpc":"2.0","id":1,"method":"initialize"}' \
 '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
 | python3 -I ~/AI-Studio/integrations/mcp/studio_mcp.py
```

Returned `protocolVersion 2024-11-05`, `serverInfo.local-ai-studio/2.0`, and the
full tool list. `tools/call` for `studio_status` was also exercised and returned
live status.

## Context efficiency

The tool list is deliberately small and each schema is flat. A client should load
only the tools it needs; nothing in this design injects all tool descriptions into
every model prompt.

## Not done

- No MCP resources or prompts (tools only).
- No SSE/HTTP transport; stdio only.
- Not registered in any application's config — `mcp-config.json` is a sample for
  you to merge deliberately.
