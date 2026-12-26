#!/usr/bin/env python3
"""Verify the local FastMetal-5B-QAD checkpoint against pinned sizes/SHA-256."""
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path.home() / "AppData/Ai studio/ExternalModels/Video/FastMetal-5B-QAD"
FILES = {
    "mlx_dit.safetensors":
        (5314678720, "652c322e954046dfea2fe5e5e239c2284ee5d8bcd18d40ed57d9c6cdf95b930a"),
    "text_encoder/model-00001-of-00003.safetensors":
        (4935812536, "a8e861969c7433e707cc5a74065d795d36cca07ec96eb6763eb4083df7248f58"),
    "text_encoder/model-00002-of-00003.safetensors":
        (4983103192, "d57d948ece4837d850b7a859a4415121d57cacf8b9ee1d4db200c67f592902d7"),
    "text_encoder/model-00003-of-00003.safetensors":
        (1442935480, "0da9ee284e21d1406df708788db1d502d95d75f69faa25cd26151bf8829b7c5f"),
    "vae/diffusion_pytorch_model.safetensors":
        (2818777808, "62cd18f19438e35b32ac63020e2852f566e9b02f46b6cdbd87972a356e3c6f4b"),
}
SMALL = ["mlx_dit.json", "model_index.json", "vae/config.json",
         "tokenizer/tokenizer.json", "tokenizer/spiece.model"]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(8 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ok = True
    for rel, (size, digest) in FILES.items():
        p = ROOT / rel
        if not p.is_file():
            print("MISSING", rel); ok = False; continue
        actual = p.stat().st_size
        if actual != size:
            print("SIZE   %s %d != %d" % (rel, actual, size)); ok = False; continue
        if digest:
            got = sha256(p)
            if got != digest:
                print("SHA    %s %s != %s" % (rel, got[:16], digest[:16])); ok = False; continue
            print("OK     %s (%d bytes, sha256 verified)" % (rel, actual))
        else:
            print("OK     %s (%d bytes, size only)" % (rel, actual))
    for rel in SMALL:
        p = ROOT / rel
        print(("OK     " if p.is_file() else "MISSING") + " " + rel)
        ok = ok and p.is_file()
    for cfg in ("mlx_dit.json", "model_index.json"):
        p = ROOT / cfg
        if p.is_file():
            try:
                json.loads(p.read_text())
            except Exception as exc:
                print("JSON   %s %s" % (cfg, exc)); ok = False
    print("RESULT", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())