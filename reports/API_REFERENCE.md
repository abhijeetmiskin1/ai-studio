# API Reference

Everything below is on loopback. All examples were exercised on 2026-11-28.

## 1. LM Studio (OpenAI-compatible)

Base URL: `http://127.0.0.1:1234/v1` — loopback only, no CORS, no authentication.

### List models

```bash
curl -s http://127.0.0.1:1234/v1/models | jq -r '.data[].id'
```

Returns 8 ids including `qwen3.8-9b-distill`, `qwen3.8-27b-mlx`,
`text-embedding-nomic-embed-text-v1.5`.

### Chat completion (streaming)

```bash
curl -sN http://127.0.0.1:1234/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "qwen3.8-9b-distill",
    "messages": [{"role":"user","content":"List three prime numbers below 20."}],
    "max_tokens": 120,
    "temperature": 0,
    "reasoning_effort": "none",
    "stream": true,
    "stream_options": {"include_usage": true}
  }'
```

`stream_options.include_usage` is required to receive token counts in streaming mode.

### Reasoning control (important)

| Parameter | Effect |
|---|---|
| `"reasoning_effort": "none"` | thinking disabled — **use this for routine work** |
| `"reasoning_effort": "low"` | brief thinking |
| omitted | thinking on; can consume the entire `max_tokens` budget |
| `chat_template_kwargs.enable_thinking=false` | **ignored** by this runtime |

### Structured JSON output

```bash
curl -s http://127.0.0.1:1234/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "qwen3.8-9b-distill",
    "reasoning_effort": "none",
    "messages": [{"role":"user","content":"Weather for Pune."}],
    "response_format": {"type":"json_schema","json_schema":{
      "name":"weather","strict":true,
      "schema":{"type":"object",
        "properties":{"city":{"type":"string"},"temp_c":{"type":"number"},"sunny":{"type":"boolean"}},
        "required":["city","temp_c","sunny"],"additionalProperties":false}}}
  }'
```

### Tool calling

```bash
curl -s http://127.0.0.1:1234/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "qwen3.8-9b-distill",
    "reasoning_effort": "none",
    "messages": [{"role":"user","content":"CPU temperature? Use the tool, unit C."}],
    "tools": [{"type":"function","function":{
      "name":"get_cpu_temp","description":"Return CPU temperature",
      "parameters":{"type":"object","properties":{"unit":{"type":"string","enum":["C","F"]}},"required":["unit"]}}}],
    "tool_choice": "auto"
  }'
```

Verified response: `finish_reason: "tool_calls"`, `get_cpu_temp({"unit":"C"})`. The model requests the call; executing it is the caller's responsibility and must pass the studio permission layer.

### Embeddings

```bash
curl -s http://127.0.0.1:1234/v1/embeddings \
  -H 'Content-Type: application/json' \
  -d '{"model":"text-embedding-nomic-embed-text-v1.5","input":["hello","world"]}'
```

Returns 768-dimensional vectors. Nomic models normally expect task prefixes (`search_query:` / `search_document:`); verify against the model card before building RAG on top.

## 2. Studio dashboard

| Endpoint | Description |
|---|---|
| `GET http://127.0.0.1:17800/` | HTML status page |
| `GET http://127.0.0.1:17800/healthz` | `{"ok":true,"mode":"balanced","server":"listening"}` |

Read-only. It renders `logs/status.json`, refreshed every 3 s by the CLI.

## 3. Image generation (MFlux CLI, no HTTP API)

```bash
HF_HUB_OFFLINE=1 mflux-generate-z-image-turbo \
  --model mflux-community/z-image-turbo-mflux-q4 \
  --base-model z-image-turbo \
  --prompt "your prompt" \
  --width 1024 --height 1024 --steps 8 --seed 42 --low-ram \
  --output ~/AI-Studio/outputs/images/out.png
```

No loopback image service exists yet (port 17802 is reserved but unused). Do not assume a REST endpoint.

## 4. Speech (MLX-Audio CLI, no HTTP API)

Text to speech:

```bash
~/.local/share/uv/tools/mlx-audio/bin/python -m mlx_audio.tts.generate \
  --model mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-4bit \
  --text "Hello." --voice serena --lang_code en \
  --output_path ~/AI-Studio/outputs/audio --file_prefix demo
```

Available voices: serena, vivian, uncle_fu, ryan, aiden, ono_anna, sohee, eric, dylan.

Speech to text:

```bash
~/.local/share/uv/tools/mlx-audio/bin/python -m mlx_audio.stt.generate \
  --model mlx-community/whisper-large-v3-turbo-asr-fp16 \
  --audio input.wav --output-path ~/AI-Studio/outputs/audio/transcript \
  --format txt --language en
```

Fast speech (Kokoro):

```bash
~/.local/share/uv/tools/mlx-audio/bin/python -m mlx_audio.tts.generate \
  --model mlx-community/Kokoro-82M-bf16 \
  --text "Fast local voice is ready." --voice af_heart --lang_code en \
  --output_path ~/AI-Studio/outputs/audio --file_prefix fast
```

Kokoro voice files live in the model snapshot under `voices/` (e.g. `af_heart`,
`af_bella`, `am_adam`). `misaki[en]` and `en_core_web_sm` must be installed in the
mlx-audio venv or Kokoro will refuse to start.

No loopback audio service exists yet (port 17803 reserved but unused).

## 5. Reserved ports (not yet implemented)

| Port | Intended | State |
|---|---|---|
| 17802 | image adapter | not implemented |
| 17803 | audio API | not implemented |
| 17804 | music API | not implemented |

Do not point clients at these ports; nothing is listening.
