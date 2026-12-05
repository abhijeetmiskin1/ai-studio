# Performance Report

Machine: M5 Pro, 24 GB unified memory, macOS 26.3. All numbers measured, not estimated, except where marked.

## 1. LLM (LM Studio, llama.cpp Metal 2.83.0)

Settings: context 8192, parallel predictions 1, GPU offload max, TTL 600 s, `reasoning_effort=none`.

| Model | Load | TTFT | Generation | Content tokens |
|---|---:|---:|---:|---:|
| qwen3.8-9b-distill | 1.03 s (warm) | 0.178 s | 46.96 tok/s | 340 |
| qwen3.5-9b-heretic | 3.31 s | 0.183 s | 46.15 tok/s | 334 |
| qwen3.8-9b-distill-uncensored-heretic | 3.06 s | 0.268 s | 47.89 tok/s | 297 |

Notes:
- Load times are warm-cache. Cold load of the same model was ~1.3 s after a prior unload, and ~3 s when paged out under memory pressure.
- Throughput is derived from server-reported `completion_tokens` minus reasoning tokens over first-token-to-last-token elapsed time.

### Reasoning is the dominant cost

| Setting | Output tokens for "reply with LOCAL_OK" |
|---|---:|
| default | 64+ (all reasoning, empty content) |
| `reasoning_effort: "none"` | 3 |
| `chat_template_kwargs.enable_thinking=false` | 64+ (ignored by runtime) |

`reasoning_effort: "none"` is the single most effective knob found. Without it, short-budget requests return empty content because the budget is consumed by thinking.

## 2. Image generation (MFlux 0.24.0, Z-Image Turbo Q4)

Settings: 8 steps, seed 42, `--low-ram`, context-free text-to-image.

| Resolution | Wall time | Peak MLX memory | File |
|---|---:|---:|---:|
| 512 × 512 | 4 s | 4.52 GB | 300 KB |
| 768 × 768 | 13 s | 4.45 GB | 616 KB |
| 1024 × 1024 | 21 s | 4.41 GB | 1.1 MB |

Peak memory is essentially flat with resolution (row-strip VAE decode), which is why 1024×1024 is safe here despite the 24 GB budget. All three are within the 10 GiB BALANCED target.

Validity check (512 image): 42 492 unique colours, per-channel stddev 65–71, mean horizontal neighbour difference 8.1 → detailed, non-blank, not noise. Visual aesthetic quality was **not** human-reviewed (this session has no image input); treat aesthetics as unverified.

## 3. Audio

### Text to speech (Qwen3-TTS 1.7B CustomVoice 4bit)

| Metric | Value |
|---|---|
| Wall time | 5 s |
| Output duration | 4.4 s |
| Real-time factor | ≈ 1.14 |
| Sample rate / channels | 24 000 Hz / mono |
| Codec | PCM s16le |
| Voice | serena |

### Speech to text (Whisper large-v3-turbo MLX fp16)

| Metric | Value |
|---|---|
| Audio duration | 4.4 s |
| Wall time | 4 s (includes model load) |
| Transcript | "Hello! Your private, local AI studio is ready." |
| Accuracy | correct against the locally synthesised source |

### Fast speech (Kokoro 82M)

| Metric | Value |
|---|---|
| Wall time | 7 s (includes first-run pipeline creation) |
| Output duration | 2.325 s |
| Sample rate / channels | 24 000 Hz / mono |
| Voice | af_heart |

Kokoro needed `misaki[en]` and the `en_core_web_sm` spaCy model. That install added 53 packages including torch (599 MB) to the mlx-audio venv, which grew to 1.3 GB. Qwen3-TTS was re-tested afterwards and still works.

## 4. Memory behaviour

| Observation | Value |
|---|---|
| Swap used at start | ~5.1 GB |
| Swap used after repeated model load/unload | ~10.5 GB |
| Compressed memory during tests | ~11–12 GB |
| Largest resident processes | Virtualization VM 1.7 GB, WebKit 0.8 GB, qemu emulator 0.6 GB |

The machine is not short of disk; it is short of *available* RAM because ~12 GB is compressed from idle apps (Docker VM, Android emulator, browsers). Consequence: the 27B estimate of 20.97 GiB cannot coexist with a normal macOS working set on 24 GB.

## 5. 27B POWER mode estimate

`lms load qwen3.8-27b-mlx -c 4096 --parallel 1 --gpu max --estimate-only`

```
Estimated GPU Memory:   20.97 GiB
Estimated Total Memory: 20.97 GiB
Confidence: LOW
```

Decision: **refused by policy** — insufficient headroom. This is the resource policy working as intended, not a defect.

## 6. What was not measured

- Cold-boot (page-cache-cold) load times for every model.
- MLX vs GGUF comparison for the same weights (no equivalent pair downloaded).
- Flash Attention / KV-cache quantisation / speculative decoding / MTP toggles (not exercised; availability varies by runtime).
- Sustained thermal behaviour over >10 minutes of generation.
- Concurrent-job admission under load (see REMAINING_WORK).
