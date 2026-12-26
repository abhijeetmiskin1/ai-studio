#!/bin/bash
# Resumable, checksum-verified fetch for the two missing LTX-Video weights.
set -uo pipefail

STUDIO="${AI_STUDIO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
DEST="$STUDIO/ExternalModels/Video/LTX-Video-0.9.5"
COMMIT="e58e28c39631af4d1468ee57a853764e11c1d37e"
BASE="https://huggingface.co/Lightricks/LTX-Video-0.9.5/resolve/$COMMIT"
LOG="$STUDIO/logs/LTX/download.log"
mkdir -p "$(dirname "$LOG")"

say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }

fetch() {
  local rel="$1" size="$2" sha="$3"
  local out="$DEST/$rel" part="$DEST/$rel.part"
  mkdir -p "$(dirname "$out")"
  if [ -f "$out" ] && [ "$(stat -f %z "$out")" = "$size" ] \
     && [ "$(shasum -a 256 "$out" | awk '{print $1}')" = "$sha" ]; then
    say "have   $rel"; return 0
  fi
  local attempt=0
  while [ "$attempt" -lt 500 ]; do
    attempt=$((attempt + 1))
    local have=0; [ -f "$part" ] && have=$(stat -f %z "$part")
    if [ "$have" -gt "$size" ]; then say "oversize $rel -> restart"; rm -f "$part"; have=0; fi
    if [ "$have" -lt "$size" ]; then
      say "get    $rel attempt $attempt from $have/$size"
      curl -L --fail --silent --show-error \
        --range "${have}-" --output - \
        --connect-timeout 20 --max-time 300 \
        --speed-limit 150000 --speed-time 40 \
        --retry 0 "$BASE/$rel" >> "$part" || true
    fi
    have=$(stat -f %z "$part" 2>/dev/null || echo 0)
    [ "$have" -lt "$size" ] && { sleep 3; continue; }
    say "verify $rel"
    if [ "$(shasum -a 256 "$part" | awk '{print $1}')" = "$sha" ]; then
      mv -f "$part" "$out"; chmod 644 "$out"; say "done   $rel"; return 0
    fi
    say "hash mismatch $rel -> restart"; rm -f "$part"
  done
  say "FAILED $rel"; return 1
}

fetch "transformer/diffusion_pytorch_model.safetensors" 3846852608 b4ccc1b4c4e85ba6881072ed3f26c8d94fe046fe99b2df7c462ce421abfe331f || exit 1
fetch "vae/diffusion_pytorch_model.safetensors" 2493855612 7eb65b16cf8ddfd70ccb1c541384ae49ffd6639d754c6b713a11cb72d097233f || exit 1

for small in vae/config.json transformer/config.json; do
  mkdir -p "$DEST/$(dirname "$small")"
  curl -L --fail --silent --show-error --connect-timeout 20 --max-time 120 \
    --retry 6 --retry-all-errors -o "$DEST/$small" "$BASE/$small" && say "done   $small"
done
say "all LTX files fetched"