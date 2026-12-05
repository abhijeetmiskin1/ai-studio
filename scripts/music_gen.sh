#!/bin/bash
# music_gen.sh — generate one track via the ACE-Step native server (127.0.0.1:8001).
# usage: music_gen.sh "<caption>" <duration_s> <steps> <output.wav>
# Prints a JSON summary. Exits non-zero if no playable file is produced.
set -uo pipefail

PROMPT="${1:-}"; DUR="${2:-15}"; STEPS="${3:-8}"; OUT="${4:-}"
API="http://127.0.0.1:8001"
FFPROBE="/opt/homebrew/bin/ffprobe"

die() { jq -cn --arg e "$1" '{ok:false,error:$e}'; exit 1; }
[ -n "$PROMPT" ] && [ -n "$OUT" ] || die "usage: music_gen.sh <caption> <duration> <steps> <out.wav>"
curl -s -m 5 "$API/health" | grep -q '"status":"ok"' || die "ACE-Step server not running (ai-studio music start)"

BODY=$(jq -cn --arg p "$PROMPT" --argjson d "$DUR" --argjson s "$STEPS" \
  '{prompt:$p,lyrics:"",audio_format:"wav",audio_duration:$d,thinking:false,model:"acestep-v15-turbo",inference_steps:$s}')
RESP=$(curl -s -m 30 -X POST "$API/release_task" -H 'Content-Type: application/json' -d "$BODY")
TID=$(echo "$RESP" | jq -r '.data.task_id // empty' 2>/dev/null)
[ -n "$TID" ] || die "release_task failed: $(echo "$RESP" | head -c 200)"

STATUS=0
FILEURL=""
for i in $(seq 1 180); do
  Q=$(curl -s -m 10 -X POST "$API/query_result" -H 'Content-Type: application/json' \
        -d "$(jq -cn --arg t "$TID" '{task_id_list:[$t]}')")
  STATUS=$(echo "$Q" | jq -r '.data[0].status // 0' 2>/dev/null)
  if [ "$STATUS" = "1" ]; then
    FILEURL=$(echo "$Q" | jq -r '.data[0].result | fromjson | .[0].file' 2>/dev/null)
    break
  fi
  [ "$STATUS" = "2" ] && die "generation failed (status 2)"
  sleep 5
done
[ "$STATUS" = "1" ] || die "timeout waiting for generation"
[ -n "$FILEURL" ] || die "no file in result"

# file is /v1/audio?path=<urlencoded absolute path>
ENC=$(printf '%s' "$FILEURL" | sed -n 's/.*path=//p')
SRC=$(python3 -I -c 'import sys,urllib.parse;print(urllib.parse.unquote(sys.argv[1]))' "$ENC")
[ -f "$SRC" ] || die "generated file missing: $SRC"

mkdir -p "$(dirname "$OUT")"
cp "$SRC" "$OUT" || die "copy failed"
DURATION=$("$FFPROBE" -v error -show_entries format=duration -of default=nw=1:nk=1 "$OUT" 2>/dev/null)
RATE=$("$FFPROBE" -v error -select_streams a:0 -show_entries stream=sample_rate -of default=nw=1:nk=1 "$OUT" 2>/dev/null)
CH=$("$FFPROBE" -v error -select_streams a:0 -show_entries stream=channels -of default=nw=1:nk=1 "$OUT" 2>/dev/null)

jq -cn --arg tid "$TID" --arg out "$OUT" --argjson dur "${DURATION:-0}" \
       --argjson rate "${RATE:-0}" --argjson ch "${CH:-0}" \
  '{ok:true,task_id:$tid,output:$out,duration_s:$dur,sample_rate:$rate,channels:$ch,model:"acestep-v15-turbo"}'
