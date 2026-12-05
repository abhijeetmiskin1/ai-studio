# Creative Capabilities

## 1. Image generation — VERIFIED

Engine MFlux 0.24.0, model `mflux-community/z-image-turbo-mflux-q4` (5.9 GB, rev
`f427e257…`).

| Resolution | Time | Peak (MLX) | Output |
|---|---:|---:|---|
| 512² | 4 s | 4.52 GB | `outputs/images/zimage-smoke.png` |
| 768² | 13 s | 4.45 GB | `outputs/images/zimage-768.png` |
| 1024² | 21 s | 4.41 GB | `outputs/images/zimage-1024.png` |

UI: prompt, width/height, steps, seed, progress, cancel, gallery, download via
`/api/outputs/<name>`. Queue job `a86caa608289` produced a 274 KB PNG.

## 2. Image editing — VERIFIED

Model `mflux-community/flux2-klein-4b-mflux-q4` (4.6 GB, rev `794cd159…`,
Apache-2.0 per repo metadata), 13 files checksum-verified.

Job `ee8664e9048c`: source `a86caa608289.png` + "change the background to a clean
white laboratory, keep the robot unchanged" → 512×512 PNG.

Programmatic validation (not aesthetic judgement):

| Metric | Before | After |
|---|---:|---:|
| Size | 512×512 | 512×512 |
| Border brightness | 180.7 | 235.0 |
| Mean abs pixel difference | — | 62.9 / 52.3 / 47.0 (R/G/B) |
| Unique colours | — | 12 616 |

UI: source picker, instruction, steps/seed, before/after, result download.

## 3. Speech synthesis — VERIFIED

| Engine | Model | Result |
|---|---|---|
| Qwen3-TTS CustomVoice 4bit | 2.3 GB | 4.4 s WAV in 5 s, 24 kHz mono |
| Kokoro 82M bf16 | 389 MB | 2.325 s WAV in 7 s |

Voices: serena, vivian, ryan, aiden, uncle_fu, ono_anna, sohee, eric, dylan
(Qwen3-TTS); af_heart and the Kokoro voice set.

Kokoro requires `misaki[en]` + `en_core_web_sm`, which added 53 packages
(including torch 599 MB) to the mlx-audio venv. Freeze snapshots exist.

## 4. Transcription — VERIFIED

Whisper large-v3-turbo MLX fp16 (1.6 GB). Closed loop: local TTS → local STT
produced "Hello! Your private, local AI studio is ready." in 7 s.

Language selector exposes en/hi/mr/ta, but **only English was verified**.

## 5. Audio processing — VERIFIED (FFmpeg)

`scripts/audio_tools.sh`, dispatched as the `audio_op` capability, confined to
`outputs/`.

| Operation | Verified |
|---|---|
| Normalise (loudnorm) | YES — `outputs/audio/b77dad69a3c5-normalised.wav` |
| Convert format | YES — MP3 `outputs/audio/d0484c315dd6.mp3` |
| Waveform image | YES — `outputs/audio/3ddda33d80f8-waveform.png` |
| Trim silence | implemented (`silenceremove` both ends) |
| Resample | implemented (8–96 kHz) |
| Extract audio from video | implemented |
| Merge two files | implemented (`concat` filter) |

UI: operation, input picker, format, run, inline player or waveform preview.

## 6. Music — BLOCKED_DOWNLOAD

Two independent blockers, both requiring your decision:

1. **Runtime**: MLX-Audio 0.6.8 (latest on PyPI) registers music types
   `stable_audio_3` and `minimax_music3` only. `acestep` is unsupported, so the
   4.8 GB MLX conversion cannot be used by the installed audio stack. The worker
   now fails `music` jobs with that exact reason instead of pretending.
2. **Alternative weights**:
   - ACE-Step official MLX server (`ACE-Step/Ace-Step1.5`): **10.09 GB** plus
     `torch>=2.9.1`, `torchaudio`, `torchvision` on arm64. Over the 10 GB
     approval line.
   - `stabilityai/stable-audio-3-small-music`: **3.49 GB**, but `gated: auto`
     with licence `other` — requires accepting the licence on Hugging Face while
     authenticated.

**Approval request (one, complete):** authorise either
(a) 10.09 GB ACE-Step download + ~2–3 GB torch stack, run as its own loopback
server on 8001 and integrate; or
(b) accept the Stability licence and provide an HF token so the 3.49 GB
Stable Audio 3 small music + SFX pair can be fetched and run through MLX-Audio.

Sound effects share the same blocker. FFmpeg audio operations remain available.

## 7. Video / 3D — DEFERRED

No weights downloaded. Wan 2.1 1.3B video would add several GB and a second
runtime; measured headroom is already the constraint. No Apple-Silicon-verified
3D path was installed.
