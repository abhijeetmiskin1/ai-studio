#!/bin/bash
# Resumable, checksum-verified fetch for FastMetal-5B-QAD.
# The HF Xet CDN supports HTTP ranges, so every retry continues from the
# bytes already on disk instead of restarting a 5 GB shard. Each file is
# verified against the repo's SHA-256 (X-Linked-ETag) before it is moved
# into place; a mismatch discards the partial and starts that file over.
set -uo pipefail

STUDIO="${AI_STUDIO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
DEST="$STUDIO/ExternalModels/Video/FastMetal-5B-QAD"
COMMIT="5e4819ec9c8dd062443cf015bd9022c700eca458"
BASE="https://huggingface.co/FastVideo/FastMetal-5B-QAD/resolve/$COMMIT"
LOG="$STUDIO/logs/FastMetal-5B-QAD/download.log"
mkdir -p "$(dirname "$LOG")"

say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }

fetch() {
  local rel="$1" size="$2" sha="$3"
  local out="$DEST/$rel" part="$DEST/$rel.part"
  mkdir -p "$(dirname "$out")"

  if [ -f "$out" ]; then
    local have; have=$(stat -f %z "$out")
    if [ "$have" = "$size" ] && [ "$(shasum -a 256 "$out" | awk '{print $1}')" = "$sha" ]; then
      say "have   $rel"; return 0
    fi
    say "stale  $rel (size $have != $size) -> re-download"
    rm -f "$out"
  fi

  local attempt=0
  while [ "$attempt" -lt 500 ]; do
    attempt=$((attempt + 1))
    local have=0
    [ -f "$part" ] && have=$(stat -f %z "$part")
    if [ "$have" -gt "$size" ]; then
      say "oversize $rel partial ($have) -> restart"; rm -f "$part"; have=0
    fi
    if [ "$have" -lt "$size" ]; then
      say "get    $rel attempt $attempt from $have/$size"
      # Append-only ranged GET: curl's own --retry reuses the original resume
      # offset and truncates what this attempt already wrote, so retries are
      # owned by the loop above (each pass re-reads the real on-disk size).
      curl -L --fail --silent --show-error \
        --range "${have}-" --output - \
        --connect-timeout 20 --max-time 300 \
        --speed-limit 150000 --speed-time 40 \
        --retry 0 \
        "$BASE/$rel" >> "$part" || true
    fi
    have=$(stat -f %z "$part" 2>/dev/null || echo 0)
    if [ "$have" -lt "$size" ]; then sleep 3; continue; fi
    say "verify $rel"
    if [ "$(shasum -a 256 "$part" | awk '{print $1}')" = "$sha" ]; then
      mv -f "$part" "$out"; chmod 644 "$out"
      say "done   $rel"
      return 0
    fi
    say "hash mismatch $rel -> discard and restart"
    rm -f "$part"
  done
  say "FAILED $rel"
  return 1
}

fetch "text_encoder/model-00001-of-00003.safetensors" 4935812536 a8e861969c7433e707cc5a74065d795d36cca07ec96eb6763eb4083df7248f58 || exit 1
fetch "text_encoder/model-00002-of-00003.safetensors" 4983103192 d57d948ece4837d850b7a859a4415121d57cacf8b9ee1d4db200c67f592902d7 || exit 1
fetch "text_encoder/model-00003-of-00003.safetensors" 1442935480 0da9ee284e21d1406df708788db1d502d95d75f69faa25cd26151bf8829b7c5f || exit 1
fetch "vae/diffusion_pytorch_model.safetensors"      2818777808 62cd18f19438e35b32ac63020e2852f566e9b02f46b6cdbd87972a356e3c6f4b || exit 1

for small in text_encoder/model.safetensors.index.json tokenizer/tokenizer.json \
             tokenizer/tokenizer_config.json tokenizer/special_tokens_map.json \
             tokenizer/spiece.model; do
  mkdir -p "$DEST/$(dirname "$small")"
  curl -L --fail --silent --show-error --connect-timeout 20 --max-time 300 \
    --retry 8 --retry-delay 3 --retry-all-errors \
    -o "$DEST/$small" "$BASE/$small" && say "done   $small"
done

say "all files fetched"