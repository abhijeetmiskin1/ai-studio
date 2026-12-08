# FastMetal-5B-QAD on Apple M5 Pro (24 GB)

Status: **Complete.** All weights downloaded and SHA-256 verified; 720p benchmark and
end-to-end AI Studio jobs pass. This document is the early progress log — see
`reports/FASTMETAL_5B_REPORT.md` for the final verified status, timings and artifact hashes.
Last updated: 2026-12-07 12:35 local.

## What is proven

| Component | Evidence |
|---|---|
| DiT weights | `mlx_dit.safetensors`, 5,314,678,720 bytes, SHA-256 `652c322e…b930a` matches the HF repo (`mlx_dit.safetensors` verified with `scripts/verify_fastmetal.py` logic). |
| MLX Metal runtime | MLX 0.32.5, `mx.metal.is_available() == True`; torch 2.12.0 MPS available. Runtime at `runtimes/FastVideo-MLX` (venv Python 3.12). |
| 3-step DMD sampling | Real `sample_wan22_dmd` ran on Metal for four grids; latents finite in every run. |
| Download integrity | Every completed file is SHA-256 verified against the repo's `X-Linked-ETag` before use. Corrupt/partial files are discarded, never renamed into place. |

## Measured DiT performance (3 DMD steps, 704×1280 native 720p grid)

Raw evidence: `logs/FastMetal-5B-QAD/dit_benchmarks.json`.

| Preset | Frames | Latent grid | 3-step time | Peak MLX memory |
|---|---|---|---|---|
| Draft (448×832) | 41 | 11×28×52 | 8.93 s | 7.08 GB |
| 720p short | 41 | 11×80×44 | 22.35 s | 8.68 GB |
| **Standard (704×1280)** | 81 | 21×80×44 | **52.3 s** | **10.25 GB** |
| **High (704×1280)** | 121 | 31×80×44 | **127.3 s** | **12.6 GB** |

All four fit comfortably in 24 GB unified memory. Full clip time adds prompt
encoding (UMT5 fp16, cached after first use) and TAEHV decode; those numbers
are recorded once the text encoder and VAE finish downloading.

## Checkpoint progress

Repo: `FastVideo/FastMetal-5B-QAD`, commit `5e4819ec9c8dd062443cf015bd9022c700eca458`.

| File | Expected | State |
|---|---|---|
| `mlx_dit.safetensors` | 5,314,678,720 | **complete, hash verified** |
| `text_encoder/model-00001-of-00003` | 4,935,812,536 | **complete, hash verified** |
| `text_encoder/model-00002-of-00003` | 4,983,103,192 | **complete, hash verified** |
| `text_encoder/model-00003-of-00003` | 1,442,935,480 | **complete, hash verified** |
| `vae/diffusion_pytorch_model` | 2,818,777,808 | **complete, hash verified** |
| tokenizer files | ~20 MB | **complete** |

Fetcher: `scripts/fastmetal_fetch.sh` — append-only HTTP range requests,
SHA-256 verification, 500 retry budget, detached via `nohup` so a session
sleep cannot kill it. Measured link ceiling on this network: ~0.4–1.2 MB/s
(4 parallel connections do not improve aggregate throughput).

## Integration

- `scripts/job-worker` capability `fastmetal_video`: validates prompt and
  grid, writes to `Generated/Videos/FastMetal-5B-QAD/<job>.mp4`, 60-minute
  deadline, and reports `engine waiting for memory` if the runner blocks.
- The runner is invoked as:
  `mlx_wan22_generate.py --mlx-checkpoint <root> --text-encoder-root <root>
  --vae-root <root>/vae --height --width --num-frames --seed --prompt
  --output-path --metrics-json`.
- App 1.5.32 shows FastMetal as READY only when all six required assets
  exist; Generate stays disabled until then.
- TAEHV decoder weights (`taew2_2.pth`) are fetched automatically by
  `fastvideo/mlx_runtime/wan_vae.py` from a pinned commit with SHA-256
  verification.

## Known constraints

- The network link caps aggregate throughput; parallel shard downloads were
  tested and do not help.
- Shuttrr (Wan 2.1) refuses 448×704 when under ~7.5 GB free and holds the job
  in `waiting_memory`; the worker now surfaces that reason. FastMetal's DiT
  peak (7–12.6 GB) is lower than Shuttrr's 9.7 GB request for a smaller grid.
- LTX-Video 0.9.5 is still missing `transformer/*.safetensors` and `vae/`
  (6.2 GB of abandoned partials present); the app marks it CHECKPOINT
  INCOMPLETE instead of failing a job.

## Next steps

1. Finish shard 2, shard 3, VAE, tokenizer; run the SHA verifier on the whole
   checkpoint.
2. Generate a real MP4 at 448×832×41 (smoke) and 704×1280×121 (quality),
   record wall time, peak RSS, and SHA-256 of the MP4s.
3. Reconcile the installed app with the revised High preset (448×704 for
   Wan; 704×1280 for FastMetal) in the next build.