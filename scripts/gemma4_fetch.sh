#!/bin/bash
# Resumable, size/SHA-verified fetch for jorch/gemma-4-e4b-it-lm-4bit (MLX 4-bit).
set -uo pipefail

STUDIO="${AI_STUDIO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
DEST="$STUDIO/ExternalModels/LLM/Gemma-4-E4B-IT-MLX-4bit"
COMMIT="04f8ca5e4d547d045149c0b381bd95f00a090111"
BASE="https://huggingface.co/jorch/gemma-4-e4b-it-lm-4bit/resolve/$COMMIT"
LOG="$STUDIO/logs/Gemma4/download.log"
mkdir -p "$(dirname "$LOG")" "$DEST"

say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }

fetch() {
  local rel="$1" size="$2" sha="${3:-}"
  local out="$DEST/$rel" part="$DEST/$rel.part"
  mkdir -p "$(dirname "$out")"
  if [ -f "$out" ] && [ "$(stat -f %z "$out")" = "$size" ]; then
    if [ -z "$sha" ] || [ "$(shasum -a 256 "$out" | awk '{print $1}')" = "$sha" ]; then
      say "have   $rel"; return 0
    fi
  fi
  local attempt=0
  while [ "$attempt" -lt 500 ]; do
    attempt=$((attempt + 1))
    local have=0; [ -f "$part" ] && have=$(stat -f %z "$part")
    if [ "$have" -gt "$size" ]; then rm -f "$part"; have=0; fi
    if [ "$have" -lt "$size" ]; then
      say "get    $rel attempt $attempt from $have/$size"
      curl -L --fail --silent --show-error \
        --range "${have}-" --output - \
        --connect-timeout 20 --max-time 600 \
        --speed-limit 150000 --speed-time 60 \
        --retry 0 "$BASE/$rel" >> "$part" || true
    fi
    have=$(stat -f %z "$part" 2>/dev/null || echo 0)
    [ "$have" -lt "$size" ] && { sleep 3; continue; }
    if [ -z "$sha" ] || [ "$(shasum -a 256 "$part" | awk '{print $1}')" = "$sha" ]; then
      mv -f "$part" "$out"; chmod 644 "$out"; say "done   $rel"; return 0
    fi
    say "hash mismatch $rel -> restart"; rm -f "$part"
  done
  say "FAILED $rel"; return 1
}

fetch "model.safetensors" 4229925045 42d49561bbdca225cd811e1cae8f4d27de2fe4c7ead0947774750ccb41e5d711 || exit 1
fetch "tokenizer.json" 32169626 || exit 1
fetch "model.safetensors.index.json" 130109 || exit 1
fetch "chat_template.jinja" 11926 || exit 1
fetch "config.json" 4929 || exit 1
fetch "tokenizer_config.json" 2685 || exit 1
fetch "generation_config.json" 208 || exit 1
say "all Gemma 4 files fetched"