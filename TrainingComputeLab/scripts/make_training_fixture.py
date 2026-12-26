#!/usr/bin/env python3
"""Create a tiny randomly initialized MLX model + JSONL dataset for training smoke tests.

No downloads, no network. Writes only under candidate/training/fixtures.
"""
import glob
import json
import os
import shutil
from pathlib import Path

import mlx.core as mx

ROOT = Path.home() / "AppData/Ai studio/candidate/training/fixtures"
MODEL = ROOT / "tiny-model"
DATA = ROOT / "tiny-data"
H, L, V, I = 64, 2, 32000, 128
MODEL.mkdir(parents=True, exist_ok=True)
DATA.mkdir(parents=True, exist_ok=True)

cfg = {
    "architectures": ["Qwen2ForCausalLM"],
    "hidden_size": H, "intermediate_size": I, "num_hidden_layers": L,
    "num_attention_heads": 4, "num_key_value_heads": 2,
    "vocab_size": V, "max_position_embeddings": 512,
    "tie_word_embeddings": False, "model_type": "qwen2",
    "rms_norm_eps": 1e-6, "rope_theta": 10000.0, "hidden_act": "silu",
}
(MODEL / "config.json").write_text(json.dumps(cfg, indent=2))


def r(*shape):
    return mx.random.normal(shape=shape, scale=0.02)


w = {"model.embed_tokens.weight": r(V, H), "model.norm.weight": r(H), "lm_head.weight": r(V, H)}
for i in range(L):
    p = f"model.layers.{i}."
    w[p + "input_layernorm.weight"] = r(H)
    w[p + "post_attention_layernorm.weight"] = r(H)
    w[p + "self_attn.q_proj.weight"] = r(H, H)
    w[p + "self_attn.q_proj.bias"] = r(H)
    w[p + "self_attn.k_proj.weight"] = r(32, H)
    w[p + "self_attn.k_proj.bias"] = r(32)
    w[p + "self_attn.v_proj.weight"] = r(32, H)
    w[p + "self_attn.v_proj.bias"] = r(32)
    w[p + "self_attn.o_proj.weight"] = r(H, H)
    w[p + "mlp.gate_proj.weight"] = r(I, H)
    w[p + "mlp.up_proj.weight"] = r(I, H)
    w[p + "mlp.down_proj.weight"] = r(H, I)
mx.save_safetensors(str(MODEL / "model.safetensors"), w)

src = glob.glob(str(Path.home() / ".cache/huggingface/hub/models--ACE-Step--acestep-5Hz-lm-0.6B/snapshots/*/tokenizer.json"))
if src:
    base = Path(src[0]).parent
    for name in ("tokenizer.json", "tokenizer_config.json", "special_tokens_map.json",
                 "vocab.json", "merges.txt"):
        s = base / name
        if s.exists():
            shutil.copyfile(str(s), str(MODEL / name))

lines = [{"text": "The quick brown fox jumps over the lazy dog."},
         {"text": "Local training runs entirely on this Mac."},
         {"text": "Metal accelerates matrix multiplication."},
         {"text": "A tiny model verifies the training loop."},
         {"text": "LoRA adapters are small and portable."},
         {"text": "Datasets are validated before execution."},
         {"text": "Checkpoints are written after each iteration."},
         {"text": "Loss is parsed from the trainer output."}]
for name, rows in (("train", lines), ("valid", lines[:2]), ("test", lines[:2])):
    (DATA / (name + ".jsonl")).write_text("".join(json.dumps(r) + "\n" for r in rows))
print(json.dumps({"model": str(MODEL), "data": str(DATA), "weights": len(w)}, indent=2))