# Local AI Studio — Final Setup Report

Date: 2026-11-28
Machine: MacBook Pro 14" (Mac17,9), Apple M5 Pro, 18 cores (6 super + 12 performance), 24 GB unified memory, macOS 26.3 (build 25D2125, Darwin 25.3.0, arm64)

This report records what was inspected, what was changed, what was verified with evidence, and what remains. Nothing is marked VERIFIED without a reproduced command result.

---

## 1. Initial state (Phase A, measured)

| Item | Value |
|---|---|
| Data volume | 302 GiB used / 1.5 TiB free |
| Swap in use at inspection | 5.1–5.4 GB (grew to ~10 GB under load) |
| System-wide memory free | 33–37 % |
| LM Studio models | 8 entries, 63.49 GB, none loaded |
| LM Studio server | not running (nothing on :1234) |
| HF cache | 3 repos, 8.3 GB logical, plus 1.5 GB incomplete/prunable |
| MFlux | v0.24.0, uv tool, supports `z-image-turbo` and `flux2-klein-4b` built in |
| MLX-Audio | installed as uv tool, mlx 0.32.5 |
| `~/AI-Studio` | already existed, containing only a clean `ACE-Step-1.5` clone (v0.1.8-21-gca1e85f, 36 MB source, no weights) |
| Python | 3.15.2 arm64 (Homebrew); 3.11.18 also present |
| ffmpeg / hf / uv / jq | 9.1 / 2.4.0 / 0.13.10 / 1.7.1 |
| macOS protections | SIP enabled, FileVault on, **application firewall disabled (State = 0)** |

## 2. Final state (measured)

| Item | Value |
|---|---|
| Workspace | `~/AI-Studio/{apps,config,scripts,environments,integrations,registry,reports,benchmarks,logs,backups,quarantine,tests,outputs/*}` |
| LM Studio server | running, **127.0.0.1:1234 only** |
| Dashboard | running, **127.0.0.1:17800 only** (read-only status) |
| Management CLI | `~/.local/bin/ai-studio` → `~/AI-Studio/scripts/ai-studio` |
| Models downloaded | `mlx-community/whisper-large-v3-turbo-asr-fp16` (1.3 GB), `mlx-community/Kokoro-82M-bf16` (82 M) |
| Models reused | 8 LM Studio models; Z-Image Turbo Q4; Qwen3-TTS |
| Duplicate models confirmed | **none** |
| Disk | 305 GiB used / 1.5 TiB free (still ≥ 100 GB reserve) |
| Existing apps modified | none (ACE-Step linked, not moved; no repo merged) |

## 3. Capability status

| Capability | Status | Evidence |
|---|---|---|
| Local LLM chat (OpenAI-compatible) | **VERIFIED** | streaming, JSON-schema, tools, embeddings all passed (`scripts/acceptance_api.py`) |
| LLM throughput benchmark | **VERIFIED** | 46–48 tok/s across three 9B models (`benchmarks/summary.json`) |
| Coding correctness | **PARTIAL** | functional LRU passed 8/8; explicit O(1) requirement not met by any 9B model |
| Image generation | **VERIFIED** | Z-Image Turbo Q4, 512/768/1024 PNGs, 4/13/21 s, ~4.4 GB peak |
| Image editing (FLUX.2 Klein 4B) | **OPTIONAL_NOT_INSTALLED** | mflux supports the model; weights not downloaded (approval/bandwidth) |
| Speech synthesis (Qwen3-TTS) | **VERIFIED** | 4.4 s 24 kHz mono WAV in 5 s |
| Fast speech (Kokoro 82M) | **VERIFIED** | 2.3 s WAV in 7 s; needed `misaki[en]` + `en_core_web_sm` |
| Speech recognition (Whisper turbo) | **VERIFIED** | correct transcript of locally generated audio |
| Embeddings (Nomic) | **VERIFIED** | 768-dim vectors |
| Duplicate analysis (27B pair) | **VERIFIED** | first shard SHA-256 differs → NOT duplicates |
| 27B POWER mode | **DEFERRED_HARDWARE** | estimate 20.97 GiB (LOW confidence) vs 24 GB; refused by policy |
| Music (ACE-Step 1.5) | **PARTIAL** | source verified clean; weights not downloaded |
| Video / 3D | **DEFERRED_HARDWARE** | not attempted; documented in REMAINING_WORK |
| Dashboard | **VERIFIED** | `http://127.0.0.1:17800`, `/healthz` OK |
| Management CLI | **VERIFIED** | `doctor`, `status`, `dashboard`, `apps`, `models`, `storage`, `cleanup`, `mode` exercised |
| RAG / document intelligence | **PARTIAL** | embeddings verified; document ingestion not built |
| macOS firewall | **BLOCKED_PERMISSION** | disabled at OS level; requires the user to enable it |

## 4. What changed on the machine

See `logs/transaction.log` for the append-only record. Summary:

1. Created the `~/AI-Studio` directory skeleton and output folders.
2. Added a symlink `apps/ace-step-1.5 → ../ACE-Step-1.5` (clone left in place).
3. Wrote registry, config, scripts, tests, benchmarks (no existing app config touched).
4. Started the LM Studio server on loopback.
5. Downloaded one model (Whisper turbo, 1.3 GB) and started one more (Kokoro).
6. Started the studio dashboard and its status refresher on loopback.

No system settings, no SIP/Gatekeeper/FileVault/XProtect changes, no sudo, no global Homebrew upgrade, no model deletion, no repo merge.

## 5. Key technical findings

- **The 9B models reason by default and will burn the whole output budget thinking.** `reasoning_effort: "none"` disables it (3 tokens vs 64). `chat_template_kwargs.enable_thinking=false` is ignored by this runtime. This single setting is the largest practical optimisation found.
- **All three 9B models are equivalent on speed** (46–48 tok/s) and on the coding task; none produced an O(1) LRU despite being asked. Do not route complexity-sensitive code to them without verification.
- **The 27B files are not duplicates.** Identical byte sizes are an artefact of fixed 4-bit group-64 quantisation; SHA-256 of the first shard differs.
- **Memory is the real constraint, not disk.** ~12 GB of the 24 GB is compressed/swap from the emulator, Docker, Java and browsers. This is why POWER mode is refused.
- **Another local app auto-loaded a model.** During the session `mist-8b` appeared loaded (8K ctx, parallel 4, 1 h TTL) without the studio loading it — something on the machine sent a request to `127.0.0.1:1234` and triggered LM Studio's just-in-time load. Per policy, externally loaded models are **not** unloaded automatically; `ai-studio stop` leaves them alone unless `--unload-external` is given. Be aware that any local client can consume the LLM server.

## 6. Paths

| Artefact | Path |
|---|---|
| Dashboard | http://127.0.0.1:17800 |
| CLI | `~/.local/bin/ai-studio` |
| Config | `~/AI-Studio/config/studio.json` |
| Registry | `~/AI-Studio/registry/MODEL_INVENTORY.json` |
| Benchmarks | `~/AI-Studio/benchmarks/` |
| Images | `~/AI-Studio/outputs/images/` |
| Audio | `~/AI-Studio/outputs/audio/` |
| Music | `~/AI-Studio/outputs/music/` (empty) |
| Integrations | `~/AI-Studio/integrations/` |
| Backups | `~/AI-Studio/backups/` |
| Logs | `~/AI-Studio/logs/` |
