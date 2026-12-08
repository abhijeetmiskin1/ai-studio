#!/usr/bin/env python3
"""LTX-Video 0.9.5 runner for Apple MPS (Diffusers).

Setup only: validates the local pipeline and renders a short clip when memory
allows. It does not download anything. On 24 GB unified memory this may fail
with a memory error; that is reported honestly.
"""
import argparse
import sys
from pathlib import Path

MODEL = Path.home() / "AppData/Ai studio/ExternalModels/Video/LTX-Video-0.9.5"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--prompt", default="A calm abstract gradient, subtle motion")
    p.add_argument("--output", default="ltx_out.mp4")
    p.add_argument("--frames", type=int, default=32)
    p.add_argument("--width", type=int, default=512)
    p.add_argument("--height", type=int, default=320)
    args = p.parse_args()

    import torch
    from diffusers import LTXPipeline

    if not torch.backends.mps.is_available():
        print("MPS unavailable", file=sys.stderr)
        return 2
    if MODEL.is_dir():
        pipe = LTXPipeline.from_pretrained(str(MODEL), torch_dtype=torch.bfloat16)
    else:
        pipe = LTXPipeline.from_single_file(str(MODEL), torch_dtype=torch.bfloat16)
    pipe.enable_attention_slicing()
    pipe.vae.enable_tiling()
    pipe.to("mps")
    frames = pipe(prompt=args.prompt, num_frames=args.frames,
                  width=args.width, height=args.height,
                  num_inference_steps=20).frames[0]
    import imageio
    imageio.mimsave(args.output, frames, fps=16)
    print(args.output)
    return 0


if __name__ == "__main__":
    sys.exit(main())