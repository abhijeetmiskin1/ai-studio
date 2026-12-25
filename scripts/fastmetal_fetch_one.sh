#!/bin/bash
# Fetch one FastMetal file with HTTP-range resume and SHA-256 verification.
# Usage: fastmetal_fetch_one.sh <relative-path> <size-bytes> <sha256>
set -uo pipefail
STUDIO="${AI_STUDIO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
DEST="$STUDIO/ExternalModels/Video/FastMetal-5B-QAD"
COMMIT="5e4819ec9c8dd062443cf015bd9022c700eca458"
BASE="https://huggingface.co/FastVideo/FastMetal-5B-QAD/resolve/$COMMIT"
rel="$1"; size="$2"; sha="$3"
out="$DEST/$rel"; part="$out.part"
mkdir -p "$(dirname "$out")"

if [ -f "$out" ] && [ "$(stat -f %z "$out")" = "$size" ] \
   && [ "$(shasum -a 256 "$out" | awk '{print $1}')" = "$sha" ]; then
  echo "$(date '+%H:%M:%S') have $rel"; exit 0
fi

attempt=0
while [ "$attempt" -lt 60 ]; do
  attempt=$((attempt + 1))
  have=0; [ -f "$part" ] && have=$(stat -f %z "$part")
  if [ "$have" -gt "$size" ]; then rm -f "$part"; have=0; fi
  if [ "$have" -lt "$size" ]; then
    echo "$(date '+%H:%M:%S') $rel attempt $attempt from $have/$size"
    curl -L --fail --silent --show-error --continue-at - --output "$part" \
      --connect-timeout 20 --max-time 1800 --speed-limit 1024 --speed-time 150 \
      --retry 6 --retry-delay 5 --retry-all-errors "$BASE/$rel" || true
  fi
  have=$(stat -f %z "$part" 2>/dev/null || echo 0)
  [ "$have" -lt "$size" ] && { sleep 4; continue; }
  if [ "$(shasum -a 256 "$part" | awk '{print $1}')" = "$sha" ]; then
    mv -f "$part" "$out"; chmod 644 "$out"
    echo "$(date '+%H:%M:%S') done $rel"; exit 0
  fi
  echo "$(date '+%H:%M:%S') hash mismatch $rel"; rm -f "$part"
done
echo "$(date '+%H:%M:%S') FAILED $rel"; exit 1