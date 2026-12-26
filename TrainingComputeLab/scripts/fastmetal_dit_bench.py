#!/usr/bin/env python3
"""Benchmark the FastMetal-5B-QAD INT8 DiT on Metal without text encoder/VAE.

Loads the verified mlx_dit.safetensors, runs the real 3-step DMD sampler with
synthetic prompt embeddings and noise latents, and reports timings plus MLX
peak memory. This isolates the heaviest component so download time and
pipeline debugging stay separate concerns.
"""
import json
import sys
import time
from pathlib import Path

HOME = Path.home()
RUNTIME = HOME / "AppData/Ai studio/runtimes/FastVideo-MLX"
CKPT = HOME / "AppData/Ai studio/ExternalModels/Video/FastMetal-5B-QAD"
sys.path.insert(0, str(RUNTIME))


def main() -> int:
    import argparse
    import mlx.core as mx
    import torch
    from fastvideo.mlx_runtime.wan22 import mlx_wan22_dit_from_mlx_checkpoint
    from fastvideo.mlx_runtime.wan22_sample import sample_wan22_dmd
    from examples.inference.basic.mlx_wan_prompt_to_video import make_rotary_embeddings

    p = argparse.ArgumentParser()
    p.add_argument("--height", type=int, default=448)
    p.add_argument("--width", type=int, default=832)
    p.add_argument("--frames", type=int, default=41)
    args = p.parse_args()
    if args.height % 16 or args.width % 16 or (args.frames - 1) % 4:
        print("height/width must be /16 and frames must be 4n+1", file=sys.stderr)
        return 2

    # VAE stride: 16 spatial, 4 temporal.
    lat_t = (args.frames - 1) // 4 + 1
    lat_h, lat_w = args.height // 16, args.width // 16

    t0 = time.perf_counter()
    dit = mlx_wan22_dit_from_mlx_checkpoint(str(CKPT))
    config = dit.config
    # Force weights through the graph so the load timing is real.
    mx.eval(list(dit.weights.values()))
    load_s = time.perf_counter() - t0

    freqs = make_rotary_embeddings(
        config, latent_frames=lat_t, latent_height=lat_h, latent_width=lat_w
    )
    gen = torch.Generator().manual_seed(1234)
    noise = mx.array(
        torch.randn(1, 48, lat_t, lat_h, lat_w, generator=gen, dtype=torch.float32).numpy()
    ).astype(mx.float16)
    embeds = mx.random.normal((1, 512, 4096)).astype(mx.float16)

    mx.reset_peak_memory()
    t1 = time.perf_counter()
    latents = sample_wan22_dmd(dit, embeds, noise, freqs, seed=0)
    mx.eval(latents)
    sample_s = time.perf_counter() - t1

    print(json.dumps({
        "ok": True,
        "checkpoint": str(CKPT / "mlx_dit.safetensors"),
        "grid": {"latent_frames": lat_t, "latent_h": lat_h, "latent_w": lat_w,
                 "pixels": "%dx%d" % (args.width, args.height), "frames": args.frames},
        "load_s": round(load_s, 2),
        "sample_3step_s": round(sample_s, 2),
        "peak_memory_gb": round(mx.get_peak_memory() / 1e9, 2),
        "latents_shape": list(latents.shape),
        "latents_finite": bool(mx.all(mx.isfinite(latents)).item()),
    }, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())