#!/bin/bash
# FastMetal-5B-QAD smoke test: verify weights, render one clip, probe it.
# Usage: bash scripts/fastmetal_smoke.sh [height width frames]
set -uo pipefail
STUDIO="${AI_STUDIO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
MODEL="$STUDIO/ExternalModels/Video/FastMetal-5B-QAD"
PY="$STUDIO/runtimes/FastVideo-MLX/.venv/bin/python"
RUNNER="$STUDIO/runtimes/FastVideo-MLX/examples/inference/basic/mlx_wan22_generate.py"
OUTDIR="$STUDIO/Generated/Videos/FastMetal-5B-QAD"
LOGDIR="$STUDIO/logs/FastMetal-5B-QAD"
H="${1:-448}"; W="${2:-832}"; F="${3:-41}"
STAMP=$(date '+%Y%m%d-%H%M%S')
OUT="$OUTDIR/smoke_${H}x${W}_${F}f_${STAMP}.mp4"
METRICS="$LOGDIR/smoke_${STAMP}.json"
mkdir -p "$OUTDIR" "$LOGDIR"

echo "== verify =="
"$PY" "$STUDIO/scripts/verify_fastmetal.py" || { echo "weights not verified"; exit 3; }

echo "== render ${W}x${H} ${F}f =="
/usr/bin/time -l "$PY" "$RUNNER" \
  --mlx-checkpoint "$MODEL" \
  --text-encoder-root "$MODEL" \
  --vae-root "$MODEL/vae" \
  --prompt "A red fox trotting through fresh snow in a pine forest at golden hour, cinematic" \
  --height "$H" --width "$W" --num-frames "$F" \
  --fast \
  --output-path "$OUT" \
  --metrics-json "$METRICS" 2>&1 | tee "$LOGDIR/smoke_${STAMP}.log"
rc=${PIPESTATUS[0]}
echo "runner_rc=$rc"

[ -f "$OUT" ] || { echo "no output file"; exit 4; }
echo "== probe =="
ffprobe -v error -select_streams v:0 \
  -show_entries stream=width,height,nb_frames,r_frame_rate,codec_name \
  -show_entries format=duration,size,bit_rate -of json "$OUT" > "$LOGDIR/probe_${STAMP}.json"
cat "$LOGDIR/probe_${STAMP}.json"
shasum -a 256 "$OUT"
echo "output=$OUT"
echo "metrics=$METRICS"