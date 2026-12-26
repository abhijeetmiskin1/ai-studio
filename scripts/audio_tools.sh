#!/bin/bash
# audio_tools.sh — FFmpeg-backed audio operations, confined to studio outputs.
# usage: audio_tools.sh <op> <output> <input> [input2]
# ops: normalize | trim | convert | resample | extract | merge | waveform
set -uo pipefail

FFMPEG="/opt/homebrew/bin/ffmpeg"
OUTROOT="${AI_STUDIO_ROOT:-$HOME/AI-Studio}/outputs"
OP="${1:-}"; OUT="${2:-}"; shift 2 || true
INS=("$@")

die() { echo "audio_tools: $*" >&2; exit 2; }

confined() {
  local p="$1" real
  real=$(cd "$(dirname "$p")" 2>/dev/null && pwd)/$(basename "$p")
  case "$real" in
    "$OUTROOT"/*) return 0 ;;
    *) return 1 ;;
  esac
}

[ -n "$OP" ] && [ -n "$OUT" ] || die "usage: audio_tools.sh <op> <output> <input...>"
confined "$OUT" || die "output outside outputs/"
for f in "${INS[@]:-}"; do
  [ -z "$f" ] && continue
  [ -f "$f" ] || die "missing input: $f"
  confined "$f" || die "input outside outputs/"
done

case "$OP" in
  normalize)
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" -af loudnorm "$OUT" || exit 1
    ;;
  trim)
    # silenceremove both ends, then trim trailing silence
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" \
      -af "silenceremove=start_periods=1:start_silence=0.1:start_threshold=-45dB:detection=peak,areverse,silenceremove=start_periods=1:start_silence=0.1:start_threshold=-45dB:detection=peak,areverse" \
      "$OUT" || exit 1
    ;;
  convert)
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" "$OUT" || exit 1
    ;;
  resample)
    RATE="${RATE:-44100}"
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" -ar "$RATE" "$OUT" || exit 1
    ;;
  extract)
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" -vn -acodec pcm_s16le "$OUT" || exit 1
    ;;
  merge)
    [ "${#INS[@]}" -ge 2 ] || die "merge needs at least 2 inputs"
    FILTER=""
    for i in $(seq 0 $((${#INS[@]} - 1))); do FILTER="${FILTER}[${i}:a]"; done
    FILTER="${FILTER}concat=n=${#INS[@]}:v=0:a=1[out]"
    ARGS=()
    for f in "${INS[@]}"; do ARGS+=(-i "$f"); done
    "$FFMPEG" -y -hide_banner -loglevel error "${ARGS[@]}" -filter_complex "$FILTER" -map "[out]" "$OUT" || exit 1
    ;;
  waveform)
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" \
      -filter_complex "showwavespic=s=1200x300:colors=#4da3ff" -frames:v 1 "$OUT" || exit 1
    ;;
  denoise)
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" \
      -af "afftdn=nf=-25" "$OUT" || exit 1
    ;;
  split)
    AT="${AT:-5}"
    PART1="${OUT%.*}-part1.wav"
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" -t "$AT" "$PART1" || exit 1
    "$FFMPEG" -y -hide_banner -loglevel error -i "${INS[0]}" -ss "$AT" "$OUT" || exit 1
    ;;
  *)
    die "unsupported op: $OP"
    ;;
esac

[ -s "$OUT" ] || die "no output produced"
echo "ok: $OP -> $OUT"
