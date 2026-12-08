# FastMetal-5B-QAD — Verified Status

Date: 2026-12-07
Hardware: Apple M5 Pro, 18 cores, 24 GB unified memory
Runtime: `runtimes/FastVideo-MLX` (Python 3.12 venv, MLX 0.32.5, Metal available)
Checkpoint: `ExternalModels/Video/FastMetal-5B-QAD` (commit `5e4819ec9c8dd062443cf015bd9022c700eca458`)

## Checkpoint integrity

SHA-256 verified against the pinned repo:

| File | Bytes | SHA-256 (prefix) |
|---|---|---|
| `mlx_dit.safetensors` | 5,314,678,720 | `652c322e…b930a` |
| `text_encoder/model-00001-of-00003.safetensors` | 4,935,812,536 | `a8e86196…24f58` |
| `text_encoder/model-00002-of-00003.safetensors` | 4,983,103,192 | `d57d948e…2902d7` |
| `text_encoder/model-00003-of-00003.safetensors` | 1,442,935,480 | `0da9ee28…9b7c7b5f` |
| `vae/diffusion_pytorch_model.safetensors` | 2,818,777,808 | `62cd18f1…3c6f4b` |

All five weight files plus `mlx_dit.json`, `model_index.json`, `vae/config.json`, and the
tokenizer files were re-verified after the final download and report **PASS**
(`scripts/verify_fastmetal.py`). The VAE is only needed for `--decode-backend wan-vae`;
the default TAEHV path does not load it, but it is now complete and verified.

## Measured runs

All runs use the packed INT8 DiT, 3-step DMD (`1000,757,522`), flow shift 5,
TAEHV decoder, and RIFE 4.25 frame interpolation (`--fast`). Prompt encoding
runs on CPU at fp16.

| Run | Output | Frames | Wall | Encode | Denoise | Decode | RIFE | Peak |
|---|---|---|---|---|---|---|---|---|
| First smoke (cold) | 832×448, 1.71 s | 41 | 140.3 s | 38.2 s | 4.7 s | 45.4 s | 50.3 s | 6.20 GiB |
| Warm smoke (all assets local) | 832×448, 1.71 s | 41 | 54.9 s | 39.9 s | 4.6 s | 0.4 s | 9.4 s | 6.20 GiB |
| 720p benchmark | 1280×704, 5.04 s | 121 | 94.5 s | 38.8 s | 39.2 s | 3.3 s | 8.9 s | 9.50 GiB |
| API pipeline, cached prompt | 832×448, 1.71 s | 41 | 12.3 s | 0.003 s | 4.1 s | 0.4 s | 7.4 s | 6.20 GiB |

Notes:
- The cold smoke included the one-time TAEHV/RIFE download and compile, which is why
  its decode/RIFE times are much larger; the warm rows are the steady state.
- Prompt embeddings are content-addressed in `~/.cache/fastvideo/prompt_embeds`,
  so repeat prompts skip the ~39 s UMT5 encode entirely (0.003 s on the cached run).
- Peak memory stays under the balanced-mode admission target of 10,240 MB,
  which is why the estimate is pinned at 10,000 MB (measured 9.5 GiB + margin).
  Both the API and the worker use 10,000 MB for `fastmetal_video`.

Artifacts:
- `Generated/Videos/FastMetal-5B-QAD/smoke_448x832_41f.mp4`
  `a9b0b17b44a97cf9cc7567ba4c5a502cce3b92000bde01aae7965259d473ac91`
- `Generated/Videos/FastMetal-5B-QAD/bench_704x1280_121f.mp4`
  `aca91c7851d2caaacc3e6b12b7dda6f2d95c9723c1bbb98f6fb9dc4656b54403`
- `candidate/Generated/Videos/FastMetal-5B-QAD/d5a0582f8331.mp4` (end-to-end job,
  byte-identical to the warm smoke)
  `a9b0b17b44a97cf9cc7567ba4c5a502cce3b92000bde01aae7965259d473ac91`
- `candidate/Generated/Videos/FastMetal-5B-QAD/14b20d19d1b9.mp4` (first pipeline test)
  `c0659d57493ed362b6abfca0f62d4ec039e38e363720bf0741ed9c1262548f32`
- Metrics: `logs/FastMetal-5B-QAD/smoke_metrics.json`, `bench_metrics.json`

## AI Studio integration

- Capability `fastmetal_video`, model id `fastmetal-5b-mlx`, scope `video:generate`.
- Worker resolves the runner at `<root>/runtimes/FastVideo-MLX/.venv/bin/python`
  and the checkpoint at `<root>/ExternalModels/Video/FastMetal-5B-QAD`.
  Candidate links both into its root (`candidate/runtimes`, `candidate/ExternalModels`).
- Output: `<root>/Generated/Videos/FastMetal-5B-QAD/<job>.mp4`.
- Video Studio defaults to FastMetal when its assets are present, presets are
  832×448/41 (Draft), 704×1280/81 (Standard), 704×1280/121 (High); 3-step DMD
  is fixed, and the RIFE toggle maps to `fast`.
- Enforced deadline: 3,600 s (`AI_STUDIO_FASTMETAL_TIMEOUT`).

## Known limits

- T2V only. No image-to-video path in this runner.
- Frames follow 4n+1; 121 frames = 5.04 s at 24 fps.
- `--decode-backend wan-vae` additionally needs the VAE file; TAEHV (default)
  does not.
- LTX-Video is still incomplete (`transformer/` has config only, `vae/` absent),
  so its Generate button remains disabled with an explicit status.