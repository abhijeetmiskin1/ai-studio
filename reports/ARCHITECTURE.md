# Architecture

## 1. Components

```
                    ┌─────────────────────────────────────────────┐
   browser  ───────► │ studio_api.py   127.0.0.1:17801             │
   (UI at /)         │  • token → HttpOnly SameSite=Strict session │
                     │  • X-Studio-Request required on mutations   │
                     │  • validated JSON, bounded bodies           │
                     │  • no shell, no outbound URLs, no writes    │
                     └───────────────┬─────────────────────────────┘
                                     │ INSERT job (bound SQL)
                                     ▼
                     ┌─────────────────────────────────────────────┐
                     │ SQLite registry (WAL)                       │
                     │ jobs · events · approvals · models          │
                     └───────────────┬─────────────────────────────┘
                                     │ poll QUEUED / WAITING_FOR_MEMORY
                     ┌───────────────▼─────────────────────────────┐
                     │ job-worker (single consumer)                │
                     │  • memory probe (vm_stat/memory_pressure)   │
                     │  • admission vs mode target                 │
                     │  • one heavy lock (atomic mkdir, stale-safe)│
                     │  • allowlisted dispatch, validated args     │
                     │  • cancel / pressure kill                   │
                     │  • receipt per job                          │
                     └───┬──────────┬──────────┬──────────┬────────┘
                         │          │          │          │
                    lms load    mflux-*    mlx_audio    rag.py
                    (GGUF/MLX)  (images)   (tts/stt)   (SQLite+FTS5)
                                     │
                     ┌───────────────▼─────────────────────────────┐
                     │ LM Studio server 127.0.0.1:1234             │
                     │ OpenAI-compatible /v1 + native /api/v0      │
                     └─────────────────────────────────────────────┘
```

The interactive UI is served by the API itself at `/`; there is a single origin,
so no CORS surface is needed.

## 2. Why a queue

LM Studio loads models just-in-time, and a 9B or an image model can consume most
of 24 GB. Independent clients (an IDE assistant, a chat app) can also load
models at any moment. A queue plus one lock is the only reliable way to keep
"one heavy workload at a time" true rather than aspirational.

## 3. Data storage

| Data | Location | Format |
|---|---|---|
| Jobs, events, approvals | `registry/studio.db` | SQLite, WAL |
| Models catalogue | `registry/MODEL_INVENTORY.json`, `models` table | JSON / rows |
| RAG documents + chunks + FTS | `registry/studio.db` | rows + FTS5 |
| Embeddings | `chunks.emb` | JSON float array blob |
| Memory samples | `logs/memory.json` | JSON |
| Receipts | `outputs/receipts/<job>.json` | JSON |
| Outputs | `outputs/{images,audio,chat,documents}` | files |
| Security audit | `logs/security.json` | JSON |
| Downloads snapshot | `logs/downloads.json` | JSON |

## 4. Trust boundaries

1. **Model output is untrusted.** It never reaches a shell. The worker runs fixed
   executables with validated arguments; generated code is written to
   `quarantine/` and only executed by a test the studio authored.
2. **API input is untrusted.** Capability must be in an allowlist; model ids must
   match `^[A-Za-z0-9._/-]{1,120}$`; payloads are typed and range-checked by the
   worker; bodies are capped at 256 KB.
3. **Filesystem is confined.** Output serving uses `O_NOFOLLOW` relative to the
   outputs directory; RAG refuses paths outside `$HOME` and refuses `.ssh`,
   `.aws`, `.gnupg`, Keychains, `.env*`, and files over 40 MB.
4. **External workloads are not ours.** The worker never unloads a model it did
   not load; `ai-studio stop` leaves LM Studio running unless
   `--unload-external` is passed.
5. **No boot persistence.** No LaunchAgent was installed.

## 5. Files

| Path | Role |
|---|---|
| `scripts/studio-lib.sh` | memory probe, lock, mode targets, helpers |
| `scripts/studio_db.py` | registry CRUD (bound SQL only) |
| `scripts/studio_schema.sql` | DDL applied once by the CLI |
| `scripts/job-worker` | queue consumer and executor |
| `scripts/studio_api.py` | HTTP API + UI host |
| `ui/index.html` | interactive dashboard (single page, vanilla JS) |
| `scripts/rag.py` | ingestion, embedding, hybrid retrieval |
| `scripts/bench_llm.py` | LLM benchmark |
| `scripts/acceptance_api.py` (tests/) | live API acceptance |
| `integrations/mcp/studio_mcp.py` | MCP stdio server |
| `integrations/vantage/vantage_adapter.py` | Vantage client |
| `config/studio.json` | modes, routing, ports |
| `config/api_token` | 0600 bearer token |
