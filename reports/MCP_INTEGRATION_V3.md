# MCP Integration V3

One consolidated stdio server: `integrations/mcp/studio_mcp.py`
Config sample: `integrations/mcp/mcp-config.json`
Transport: JSON-RPC 2.0 over stdio · Auth: bearer token read locally.

## 1. Tools (11)

| Group | Tools | Effect |
|---|---|---|
| Status | `studio_status`, `list_models`, `list_jobs` | read only |
| Jobs | `job_status`, `cancel_job` | read / request cancel |
| Submit | `submit_job` | queue any allowlisted capability |
| Creative | `generate_image`, `edit_image`, `generate_speech`, `transcribe` | queue jobs |
| Knowledge | `search_documents` | queue retrieval |

There is **no** tool for shell execution, arbitrary file access, model deletion
or settings changes. Write tools only enqueue; the resource manager decides
whether a job may run.

## 2. Verified execution

A real stdio session was run (not a source inspection):

```
→ {"jsonrpc":"2.0","id":1,"method":"initialize"}
← protocolVersion 2024-11-05, serverInfo local-ai-studio/2.0
→ {"jsonrpc":"2.0","id":2,"method":"tools/list"}
← 11 tools with input schemas
→ {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"studio_status","arguments":{}}}
← live status payload
```

Acceptance check 1011: PASS — "3 responses, 11 tools, tools/call returned status".

## 3. Context discipline

- Flat schemas, short descriptions; no registry dump.
- Clients should load only the groups they need. The server does not push tool
  definitions into any model prompt.
- Responses are compact JSON, not full job tables.

## 4. Permission model

- Every mutating tool goes through the same API validation as the UI
  (capability allowlist, model-id checks, CSRF header, token).
- `cancel_job` cannot kill an arbitrary process; it sets a flag the worker acts
  on for its own child only.
- An MCP client cannot unload a leased model; the request is deferred.

## 5. Opt-in configuration

`mcp-config.json` is a sample only. It was not merged into Claude Code, Codex,
OpenCode, Cline or ZCode configurations. Add it deliberately, per client, and
keep a backup of the original.

Anthropic-native clients need a translation proxy; this server speaks MCP, not
the Anthropic Messages API, and the model endpoint speaks OpenAI chat.

## 6. Limits

- stdio transport only (no SSE/HTTP).
- No MCP resources or prompts.
- Tested with a scripted client, not with a vendor application.
