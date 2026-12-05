# Applications and Engines

## 1. Reused (existing, not modified)

| App / tool | Version | Role | Changes made |
|---|---|---|---|
| LM Studio | app + `lms` CLI | primary LLM engine | none to app; server started on loopback |
| llama.cpp Metal runtime | 2.83.0 (2.67.0 also installed) | GGUF inference | none — left as selected |
| MLX NAX runtime | 1.14.0 (1.13.1 also installed) | MLX inference | none — left as selected |
| MFlux | 0.24.0 (uv tool) | image generation | none |
| MLX-Audio | uv tool, mlx 0.32.5 | TTS + STT | none |
| Hugging Face CLI | 2.4.0 | model cache | none |
| uv | 0.13.10 | tool/venv management | none |
| Homebrew | present, 57 formulae / 3 casks | package manager | none (no global upgrade) |
| ffmpeg | 9.1 | media conversion | none |
| Node | v23.9.0 (user) / 26.13.0 (brew) | not used by studio | none |
| Git | system | version control | none |
| Python | 3.15.2 arm64 (+ 3.11.18) | scripts | none |

## 2. Installed by this setup

| Item | Size | Purpose |
|---|---:|---|
| `mlx-community/whisper-large-v3-turbo-asr-fp16` | 1.3 GB | speech recognition |
| `mlx-community/Kokoro-82M-bf16` + `misaki[en]` + `en_core_web_sm` | 82 M model; +53 packages (torch 599 MB) in the mlx-audio venv | fast speech |
| `~/.local/bin/ai-studio` (symlink) | — | management CLI |
| `~/AI-Studio/*` scripts, config, registry, reports | < 1 MB | studio layer |

## 3. In progress

None. (Kokoro completed and verified.)

## 4. Present but not integrated

| Item | Why |
|---|---|
| `ACE-Step-1.5` clone (v0.1.8-21-gca1e85f) | source is clean; model weights not downloaded |
| Draw Things | not installed; MFlux covers generation |
| Ollama | not installed |
| Docker | running for other work; not used by the studio (native preferred) |

## 5. Not installed (optional)

| Item | Reason |
|---|---|
| Open WebUI | would need a container or Node stack; the lightweight built-in dashboard was chosen instead |
| MLX-Serve | not evaluated as a primary UI; would not reuse LM Studio models without duplication |
| Real-ESRGAN / rembg | licence and dependency review not completed; not required for the verified core |
| DeepFilterNet | optional audio enhancement; not needed for TTS/STT |
| Demucs | optional stem separation; not needed |
| FLUX.2 Klein 4B weights | mflux supports it; weights not downloaded |
| Video (Wan 2.1) and 3D (TRELLIS) | out of memory budget; deferred |

## 6. Existing developer tools (untouched)

Claude Code, CC Switch, 9Router, OpenCode, ZCode, Vantage, ActionMesh and their configurations were **not modified**. No provider configuration was overwritten and no repositories were merged. If any of these should point at the local API, use the samples below rather than editing live configs.

### Provider sample (for any OpenAI-compatible client)

```json
{
  "name": "AI Studio (local)",
  "baseURL": "http://127.0.0.1:1234/v1",
  "apiKey": "not-required-loopback",
  "model": "qwen3.8-9b-distill",
  "extra": { "reasoning_effort": "none" }
}
```

Do not commit this into a global provider file without a backup; place it in the tool's own project-scoped config instead.
