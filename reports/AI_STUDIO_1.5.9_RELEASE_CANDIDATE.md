# AI Studio 1.5.9 — Release Candidate Report

Date: 2026-12-04
Candidate: **1.5.9 build 1** (`6b1a34e6b496aee98592eaa99cdb651a1eeab5333f348857fc89715acb5b0f47`)
Production: **1.2.1 build 6** (`c79a30bd…`)

## 1. Source and identity

- Project root is **not a git repository**; no branch/commit. Working tree is dirty by design.
- Key source SHA-256:
  - `gateway.py` `9ba65306…`
  - `studio_api.py` `9cf1ed63…`
  - `job-worker` `18e11580…`
  - `studio_db.py` `ea65d342…`
  - `compute_fabric.py` `655126a9…`
  - `compute_scheduler_v4.py` `82fd7bd5…`
  - `ColabMCPClient.swift` `36aa3d8e…`
- Candidate Mach-O `6b1a34e6…`; archive `AI Studio 1.5.9.app.tar.gz` SHA-256 `ffc6a2dc79983410b082b7dacfffdf5a263af4e002bbc522b80e488e66e795d4`.
- Bundle manifest: `candidate/artifacts/1.5.9/manifest.json` (5 files, per-file SHA-256).
- Production app unchanged at `~/Applications/AI Studio.app`.

## 2. Port and process isolation

| Service | Candidate | Production |
|---|---|---|
| API | 17802 | 17801 |
| Calc | 17809 | 17806 |
| Compute fabric | 17810 | 17808 |
| Gateway | **17817** (new) | 17807 |
| LM Studio | 1234 | 1234 |

The shared gateway on 17807 was a real isolation defect. Candidate now sets `AI_STUDIO_GATEWAY_PORT=17817`, gateway honors it, and the candidate app health-checks 17817.

## 3. Concurrent worker evidence

Four independent read-only workers ran concurrently with the lead (all completed):

| Worker | Scope | Tokens | Tool uses | Duration |
|---|---|---|---|---|
| Failed-job audit | 20 FAILED + 5 INTERRUPTED | 657,329 | 50 | 133 s |
| Model/benchmark audit | inventory, benchmarks, compatibility | 452,425 | 34 | 77 s |
| Security review | Colab/Kaggle/API/worker | 1,012,342 | 24 | 127 s |
| Video feasibility | runtime, weights, ffmpeg | 619,071 | 59 | 132 s |

Lead integrated; no worker modified files.

## 4. Failed/interrupted jobs

- 11 expected: boundary payloads (image 99999), missing model, load-conflict guard, music capability gap, 5 recovery probes.
- 9 real defects, root causes:
  - 3 audio_op: missing inputs mislabeled “path outside outputs” → fixed with canonical confinement + distinct code 26.
  - 2 chat: LM Studio down masked as “empty assistant response” → gateway now records the real exception; worker transport labeling remains a known gap.
  - 1 vision: old worker false-negative → current validation accepts valid content.
  - 1 TTS: missing Kokoro voice asset → preflight still needed.
  - 2 chat_gateway: silent upstream failure → `gateway.py` now persists `jobs.error`.

## 5. Model inventory and benchmarks

Runtime: 10 models (9 LLM + 1 embedding), 72.26 GB. Full registry: 16 incl. image/audio/music.

Benchmarked (18-task): mist-8b 89.6, qwen3.5-9b-heretic 89.1, qwen3.8-9b-distill 84.7, qwen3.8-9b-distill-uncensored 84.6, gemma-4-12b 82.6. All failed `17*23+9` and used O(n) LRU.

No benchmark: both 27B MLX (refused by memory policy, 14.98 GiB weights), nomic embedding, ternary-bonsai, lfm3, flux2-klein, ACE-Step.

Licenses: mostly `UNVERIFIED`; bonsai/flux2 Apache-2.0, ACE-Step MIT, lfm3 LFM Open 1.0.

## 6. Training

- Real MLX LoRA execution verified on a tiny random model: 2 iters, loss 10.375 → 10.373, adapters + `result.json` (`PASS_REAL`).
- Pretrained-model fine-tuning `NOT_RUN` (needs approved checkpoint/dataset).
- Training now scope-gated (`training:execute`) and path-confined.

## 7. Video feasibility

- No video weights, no `mlx-video`; diffusers 0.37.1 with Wan/LTX pipelines and ffmpeg 9.1 exist.
- Generative video `BLOCKED_EXTERNAL` (weights absent, MPS untested, swap disabled).
- MP4 muxing/encoding works today (`outputs/video/test-clip.mp4`, H.264+AAC).

## 8. Security fixes applied

- **H1** canonical path confinement for vision/image_edit/stt/codegen/training.
- **H2** `training:execute` scope + realpath/commonpath.
- **M1** Kaggle GPU/TPU requires authorization for any non-CPU shape.
- **M2** MCP log dir 0700; Colab login dir 0700.
- **M4** audio merge inputs expanded as an array.
- Gateway errors now recorded.

Remaining: M3 hardcoded candidate paths in shipping Swift, L1 Keychain `ThisDeviceOnly`, L2 token temp-file cleanup, L3 DNS TOCTOU, L4 session pruning, L5 int parsing, L6 path disclosure, L7 login symlink.

## 9. Acceptance matrix

| Area | Class |
|---|---|
| Native startup/packaging | PASS_LOCAL |
| Local lifecycle/load/unload | PASS_REAL (6 s / 3 s) |
| Chat/streaming/tools | PASS_LOCAL |
| Creative image/speech/audio | PASS_LOCAL |
| Job engine dual lane | PASS_LOCAL |
| Scheduler v4 + dry-run | PASS_LOCAL |
| Kaggle CPU/GPU | PASS_REAL |
| Colab CLI/MCP | PASS_LOCAL / BLOCKED_EXTERNAL |
| Training engine | PASS_REAL (synthetic) |
| Pretrained training | NOT_RUN |
| Video generative | BLOCKED_EXTERNAL |
| Security/isolation | PASS_LOCAL |
| Production preservation | PASS_REAL |
| Full GUI | PASS_LOCAL (partial) |

Tests: self-test 22/22, Colab/Kaggle 24/24, acceptance 40/40.

## 10. Owner actions

1. Colab OAuth code in local Terminal.
2. Colab notebook pairing for Browser MCP.
3. Approve a pretrained checkpoint + dataset for real fine-tuning.
4. Approve video weights if generative video is required.

## 11. Release decision

**Promote 1.5.9 to release candidate, not production.** All independently executable work is complete; remaining gates are owner authorization or absent weights.

Launch:
`native/AIStudio/build/AI Studio 1.5.9.app`