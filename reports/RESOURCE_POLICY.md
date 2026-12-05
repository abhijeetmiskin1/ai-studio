# Resource Policy

Hardware: 24 GB unified memory, shared by CPU and GPU. This is the binding constraint.

## 1. Modes

Defined in `config/studio.json`; applied with `ai-studio mode <name>`.

| Mode | Context | Parallel | Reasoning | Output cap | Heavy jobs |
|---|---:|---:|---|---:|---:|
| eco | 4096 | 1 | none | 1024 | 0 |
| **balanced** (default) | 8192 | 1 | none | 2048 | 1 |
| power | 4096 | 1 | low | 2048 | 1 |
| creative | — | 1 | — | — | 1 (media) |

`ai-studio mode` records the selection and prints the effective parameters. It does not itself load a model.

## 2. Mode intent

- **ECO** — maximum daily responsiveness. Small models only, short context, no reasoning. Suitable for voice interaction and light editing.
- **BALANCED** — default. One significant GPU workload at a time, quantised weights, 8K context, 10 GiB incremental memory target. Keep room for macOS and IDEs.
- **POWER** — explicit user selection. Permits the 27B MLX model. Must unload idle competitors first, start at 4096 context with one prediction slot, and **refuse to start if headroom is insufficient**.
- **CREATIVE** — unload LLMs before image/music/video, batch size 1, release memory after the job or an idle timeout.

## 3. Admission rules

1. Check memory pressure and swap growth before a heavy job.
2. Pause admission of new heavy jobs at yellow pressure.
3. Never terminate an unrelated process to recover memory.
4. Do not promise a hard RAM cap: LM Studio's guardrails advise, they do not enforce a hard limit. The 10 GiB figure is a measured acceptance target, not a cgroup.
5. Keep at least 100 GB free on the data volume. Current free: ~1.5 TB.
6. Limit simultaneous downloads to one. Prefer resume-capable `hf download`.
7. Request explicit approval before any single download above 10 GB.
8. Do not download full-precision weights to quantise them locally.

## 4. Measured envelope on this machine

| Workload | Incremental memory | Fits BALANCED? |
|---|---:|---|
| 9B GGUF, 8K ctx | ~5.4–6.5 GiB | yes |
| Z-Image Turbo Q4, any resolution tested | ~4.4–4.5 GiB | yes |
| Qwen3-TTS 1.7B 4-bit | ~2.3–3 GiB | yes |
| Kokoro 82M | ~0.3–0.5 GiB | yes |
| Whisper large-v3-turbo fp16 | ~1.5–2 GiB | yes |
| 27B MLX, 4K ctx | 20.97 GiB (estimated, LOW confidence) | **no** |

## 5. Current memory reality

At inspection ~12 GB of the 24 GB was compressed memory belonging to idle apps (Docker VM, Android emulator, browsers, Java). Swap grew from 5.1 GB to ~10.5 GB during model load/unload cycles. This is why POWER mode is refused today.

If you need POWER mode, quit the emulator/Docker/browser workloads first. The studio will not quit them for you.

## 6. Enforcement today vs not yet

**Enforced by this setup**
- Fixed model/context/parallel/TTL settings applied on load.
- `--estimate-only` gate before a POWER load, with refusal.
- Loopback binding for all owned services.
- `stop` restricted to owned services unless explicitly overridden.

**Not yet enforced (see REMAINING_WORK)**
- A central job queue with a real lock.
- Automatic unload of idle competing models.
- Pressure-triggered cancellation of a running job.
- Per-job memory accounting.

Until those exist, "one heavy job at a time" is a discipline, not an enforced invariant. Do not run image generation and a 27B load concurrently.

## 7. Externally loaded models

LM Studio loads models on demand (JIT) when any local client calls the API. During setup, `mist-8b` was loaded this way without the studio's involvement. These loads are outside the studio's control:

- `ai-studio stop` will **not** unload them by default.
- Use `ai-studio stop --unload-external` to clear everything, knowing it affects other apps.
- If an app you use (an IDE assistant, a chat client) points at `127.0.0.1:1234`, it is competing for the same 24 GB. Check `lms ps` before starting a heavy job.
