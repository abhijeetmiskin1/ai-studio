# Installation Log

Chronological record of actions on 2026-11-28. Read-only inspection is summarised; mutations are itemised. The authoritative append-only record is `logs/transaction.log`.

## Phase A — Inspection (read-only)

1. `sw_vers`, `uname -m`, `system_profiler SPHardwareDataType`, `sysctl hw.memsize` → macOS 26.3, M5 Pro, 18 cores, 24 GB.
2. `df -h` → data volume 302 GiB used, 1.5 TiB free.
3. `memory_pressure`, `sysctl vm.swapusage` → 33–37 % free, 5.1 GB swap used.
4. Tool survey → brew, git, uv 0.13.10, python 3.15.2 arm64, ffmpeg 9.1, jq 1.7.1, hf 2.4.0, rg (ZCode-bundled), lms present; ollama and bun absent.
5. AI binaries → `mflux-generate*` present (v0.24.0), `mlx_audio` present as a uv tool, `mflux-generate-flux2-klein` absent (superseded by `mflux-generate-flux2-edit`).
6. `lms ls` → 8 models, 63.49 GB, none loaded. `lms runtime ls` → llama.cpp 2.83.0 selected, MLX NAX 1.14.0 selected.
7. `lms server status` → not running. Nothing listening on :1234.
8. `lsof -nP -iTCP -sTCP:LISTEN` → captured baseline into `registry/listening_ports_baseline.txt`.
9. `hf cache ls` → 3 repos, 8.3 GB, 2 incomplete downloads (1.4 GB).
10. `du` on LM Studio models, HF cache, ACE-Step clone.

## Phase B — Workspace (mutations)

11. Created `~/AI-Studio/{apps,config,scripts,environments,integrations,registry,reports,benchmarks,logs,backups,quarantine,tests}`.
12. Created `~/AI-Studio/outputs/{images,audio,music,video,documents}`.
13. Symlinked `apps/ace-step-1.5 → ../ACE-Step-1.5` (clone not moved).
14. Saved raw evidence: `registry/lmstudio_models_raw.json`, `registry/lmstudio_runtimes.txt`, `registry/hf_cache_raw.*`, `registry/listening_ports_baseline.txt`.
15. Wrote `registry/MODEL_INVENTORY.json` and started `logs/transaction.log`.

## Phase C — Duplicate analysis (read-only)

16. Compared the two 27B directories: identical shard sizes, tokenizer/chat-template/index hashes, distinct inodes.
17. Computed SHA-256 of `model-00001-of-00003.safetensors` for both → **different** (`3e9046…` vs `471a9a…`).
18. Verdict: NOT duplicates. No deletion.
19. `hf cache prune --dry-run` → 1.5 GB prunable. `hf cache rm … --dry-run` → 115.6 MB. Nothing deleted.
20. `hf cache verify mflux-community/z-image-turbo-mflux-q4` → 11 files OK; only `.gitattributes`/`README.md` absent locally (metadata only).

## Phase D — Infrastructure

21. Verified all required tools present. No installs needed except models.

## Phase E — LM Studio

22. `lms server start --port 1234 --bind 127.0.0.1` → server up, loopback only.
23. `/v1/models` → 8 ids.
24. JIT-loaded `qwen3.8-9b-distill` via chat completion; measured 16.5 s cold, then unloaded.
25. Reloaded with `-c 8192 --parallel 1 --gpu max --ttl 600` → 5.38 GiB, 1.28 s warm.
26. Wrote `scripts/acceptance_api.py`; initial run showed empty content (reasoning consumed the budget).
27. Discovered `reasoning_effort:"none"` works; `enable_thinking` does not.
28. Re-ran acceptance → streaming, JSON-schema, tool-calling, embeddings all PASS.
29. Wrote `scripts/bench_llm.py`; benchmarked all three 9B models sequentially, unloading between.
30. Generated code captured for the LRU task; reviewed, then tested; functional pass but not O(1).

## Phase F — Image

31. `mflux-generate-z-image-turbo` offline (`HF_HUB_OFFLINE=1`) with the cached Q4 model, 512².
32. Verified PNG dimensions and content statistics.
33. Benchmarked 768² and 1024²; recorded time and peak MLX memory.

## Phase G — Audio

34. `mlx_audio.tts.generate` first failed (CustomVoice requires a named voice).
35. Retried with `--voice serena` → 4.4 s 24 kHz mono WAV.
36. `hf download mlx-community/whisper-large-v3-turbo-asr-fp16` (1.3 GB).
37. `mlx_audio.stt.generate` on the TTS output → correct transcript.
38. Started `hf download mlx-community/Kokoro-82M-bf16` (122 files).
39. Kokoro first run failed: `misaki` optional package missing. Installed `misaki[en]` into the mlx-audio venv (added 53 packages, incl. spacy and torch 599 MB). Freeze saved to `logs/mlx_audio_freeze_before.txt` / `_after.txt`.
40. Kokoro still failed: misaki tried to invoke `uv` for `en_core_web_sm`. Installed the spaCy wheel explicitly.
41. Kokoro then produced a 2.325 s WAV. Qwen3-TTS re-tested for regression → still passes.

## Phase J/K/Q — Management layer

39. Wrote `config/studio.json` (modes, ports, routing).
40. Wrote `scripts/ai-studio` CLI; `chmod +x`; symlinked to `~/.local/bin/ai-studio`.
41. Wrote `scripts/dashboard_server.py` (file-reading only).
42. `ai-studio doctor` → all pass except application firewall (pre-existing disabled).
43. `ai-studio dashboard` → listening on 127.0.0.1:17800; `/healthz` OK.

## Phase R — 27B gate

44. `lms load qwen3.8-27b-mlx -c 4096 --parallel 1 --gpu max --estimate-only` → 20.97 GiB, LOW confidence.
45. Decision: refuse the load (insufficient headroom). No 27B was loaded.

## Security-hook notes

46. Two script drafts were blocked by the host security scanner (SSRF via dynamic URL; subprocess/command-injection patterns). Both were rewritten: fixed loopback host, path allowlist, no dynamic command construction, dashboard made command-free.
