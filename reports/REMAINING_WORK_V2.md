# Remaining Work V2

Honest inventory after the completion pass. Nothing here is claimed as working.

## 1. Blocked

| Item | Status | Blocker | To proceed |
|---|---|---|---|
| Music generation (ACE-Step 1.5) | BLOCKED_DOWNLOAD | no weights installed; smallest Turbo config is multi-GB | approve a download; read the two `start_*_macos.sh` scripts before running |
| macOS application firewall | BLOCKED_PERMISSION | disabled at OS level (State = 0) | System Settings → Network → Firewall |
| 27B POWER mode | DEFERRED_HARDWARE | 20.97 GiB estimate vs 24 GB with ~11 GB swap in use | quit emulator/Docker/browsers; then retry |
| Video generation | DEFERRED_HARDWARE | no acceptable headroom; no weights | future hardware |
| 3D generation | OPTIONAL_NOT_INSTALLED | no Apple-Silicon-verified path installed | evaluate TRELLIS MLX port only if one exists |

## 2. Partial

| Item | What works | What does not |
|---|---|---|
| Image editing | FLUX.2 Klein Q4 (4.62 GB) downloaded and checksum-verified; edit job `ee8664e9048c` produced a 512×512 PNG with the requested white background | visual aesthetic quality needs human review; no inpainting/mask UI |
| Vantage adapter | client library + contract | not run inside the real Vantage app |
| RAG | ingest, embed, hybrid retrieve, cite, remove | no incremental re-index on file change; no PDF layout fidelity; cosine is O(n) |
| Dashboard upload | select from existing studio audio/images | no multipart upload for arbitrary files (CLI covers it) |
| Coding quality | functional pass | all three 9B models fail O(1) requirements |
| `peak_memory_mb` | child RSS sampled per second | under-reports engine memory for chat |

## 3. Not built

| Item | Note |
|---|---|
| Central approval-driven eviction of external models | schema + endpoints exist; policy deliberately never evicts others |
| Per-model success statistics / learned estimates | static estimate table today |
| Streaming token progress in UI | job states only |
| Multi-worker queue | single consumer by design |
| Music/Video HTTP adapters | ports 17804 reserved, nothing listening |
| Fine-tuning (QLoRA) | not created; needs isolated env + vetted data |
| Claw/Cloud routing | deliberately absent (strict local) |
| Keychain storage for the API token | token is a 0600 file |
| MCP resources/prompts and HTTP transport | tools over stdio only |
| Draw Things | not installed; MFlux covers generation |
| DeepFilterNet / rembg / Real-ESRGAN | optional; licence review not done |
| Voice cloning | not configured; needs Base model + authorised audio |
| Hindi/Marathi/Tamil STT accuracy | only English verified |

## 4. Recommended order

1. Enable the firewall.
2. Free memory once and record a real 27B POWER measurement.
3. Decide on ACE-Step weights (music) — currently the only major capability gap.
4. Add approval-driven eviction only if you want the queue to manage other apps.
5. Add file-watch re-indexing if RAG becomes daily-use.
