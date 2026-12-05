# Music and Audio Setup

## 1. Music — VERIFIED (ACE-Step native MLX/torch runtime)

The V3 blocker was real: MLX-Audio 0.6.8 has no `acestep` backend. V4 did not
retry it. It used ACE-Step's own server.

| Item | Value |
|---|---|
| Repo | `ACE-Step/Ace-Step1.5` @ v1.5.0 |
| DiT | `acestep-v15-turbo` (4.79 GB) |
| VAE | `vae/diffusion_pytorch_model.safetensors` (337 MB) |
| Text encoder | `Qwen3-Embedding-0.6B` (1.19 GB) |
| Aux LM | **not used** (`thinking=false`; server started with `ACESTEP_INIT_LLM=false`) |
| Server | `127.0.0.1:8001`, own venv `environments/acestep` (Python 3.12, torch 2.x + MLX) |
| Licence | MIT (repo) |

### What was reused vs downloaded

- **Reused**: the previously cached `mlx-community/ACE-Step-1.5-turbo-bf16`
  weights (4.79 GB) were symlinked into `checkpoints/acestep-v15-turbo/`.
  After fetching the real `config.json` (`model_type: acestep`, `auto_map` with
  `trust_remote_code`), the repo's loader accepted them.
- **Downloaded**: VAE (337 MB), Qwen3 embedding (1.19 GB), turbo config/code
  (small). Total new download ≈ **1.5 GB**, under the 10 GB threshold.
- The 1.37 GB auxiliary LM was *not* required for text2music. A stray partial
  download of it is in the HF cache and can be removed.

### Verified generation

| Artifact | Detail |
|---|---|
| `outputs/music/8423df56f998.wav` | queue job, 10.0 s, 48 kHz stereo, PCM s16le, 1.92 MB |
| `outputs/music/acestep-first-instrumental.wav` | direct first success, same specs |

Measured: server start ~15 s; first request includes model load and took minutes;
subsequent 8–10 s generation completes in well under a minute. Peak process RSS
during generation ≈ 4.7 GB (log: `RSS: 4737 MB`), plus the loaded DiT on MPS.

### Lifecycle

```bash
ai-studio music start     # starts the server on 127.0.0.1:8001
ai-studio music stop
ai-studio music "lo-fi instrumental, warm piano" 15 8
```

`/api/status.services.music` reflects health; the dashboard enables the Music
Studio form only when the service is up, and otherwise shows the exact command
to start it.

### Honest limits

- The runtime is torch+MPS, not pure MLX; it is heavier than image generation.
- Music is CREATIVE/POWER-class: BALANCED may queue it if an LLM is resident.
  The worker unloads studio-owned LLMs before music and uses a 1.5 GB incremental
  estimate when the server is already up.
- Only text2music was verified. Lyrics/vocal mode (`thinking=true` or a lyrics
  payload) was not exercised; it would require the auxiliary LM.
- Generation quality is subjective and has not been human-reviewed.

## 2. Sound effects — BLOCKED (licence)

`stabilityai/stable-audio-3-small-sfx` is 3.49 GB, `gated: auto`, licence
`other`. It cannot be fetched without accepting the Stability licence while
authenticated.

To enable, you must:

1. Open https://huggingface.co/stabilityai/stable-audio-3-small-sfx and accept
   the licence while signed in.
2. Run `hf auth login` in your own terminal (never paste a token into chat).
3. Then, and only then, `hf download stabilityai/stable-audio-3-small-sfx`.

No token was requested, stored or logged. No unofficial mirror was used.

## 3. Audio processing — VERIFIED (9 operations)

All through the queue, all outputs probed:

| Op | Output | Duration |
|---|---|---|
| normalise | `…-normalised.wav` | 2.48 s |
| trim silence | `…-trimmed.wav` | 2.48 s |
| denoise (`afftdn`) | `…-denoised.wav` | 2.48 s |
| split at 2 s | `…-part1.wav` + `…-part2.wav` | 2.0 s + 0.48 s |
| resample 22 050 | `…-22050.wav` | 2.48 s |
| convert MP3 | `….mp3` | 2.50 s |
| extract from MP4 | `…-extracted.wav` | 2.48 s |
| waveform PNG | `…-waveform.png` | image |
| merge two files | `…-merged.wav` | 4.96 s |

Inputs are confined to `outputs/`; each output is checked for existence and
probed for a positive duration. DeepFilterNet was **not** installed: FFmpeg's
`afftdn` covers noise reduction without another model.

Waveform comparison (before/after) is available by running the waveform
operation on both files; it is not rendered side-by-side in the UI.
