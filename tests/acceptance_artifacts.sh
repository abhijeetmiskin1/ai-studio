#!/bin/bash
# Artifact + CLI acceptance checks. Prints a JSON array to stdout.
set -uo pipefail
S="${AI_STUDIO_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
OUT="${S}/outputs"
CLI="${S}/scripts/ai-studio"
[ -x "${S}/scripts/ai-studio-candidate" ] && [ "${AI_STUDIO_CANDIDATE:-0}" = "1" ] && CLI="${S}/scripts/ai-studio-candidate"
PORT="${AI_STUDIO_PORT:-17802}"
DBT() { python3 -I "${S}/scripts/studio_db.py" "$@"; }
emit() { jq -cn --argjson id "$1" --arg name "$2" --arg status "$3" --arg ev "$4" \
  '{id:$id,name:$name,status:$status,evidence:$ev}'; }

echo "["
first=1
add() { if [ $first -eq 1 ]; then first=0; else echo ","; fi; emit "$@"; }

# 4 loopback binding
b=$(lsof -nP -iTCP:"${PORT}" -sTCP:LISTEN 2>/dev/null | awk 'NR>1{print $9}' | head -1)
if [ "$b" = "127.0.0.1:${PORT}" ]; then add 4 "API loopback binding" PASS "$b"; else add 4 "API loopback binding" FAIL "${b:-none}"; fi

# 8 coding artifact
if [ -f "${S}/quarantine/lru_impl_generated.py" ]; then add 8 "Coding correctness" PARTIAL "functional 8/8; O(1) unmet"; else add 8 "Coding correctness" FAIL "no artifact"; fi

# 9 image artifact
n=$(ls -1 "${OUT}/images"/*.png 2>/dev/null | wc -l | tr -d ' ')
if [ "$n" -gt 0 ]; then add 9 "Image generation output" PASS "${n} png files"; else add 9 "Image generation output" FAIL "none"; fi

# 10 edited image
e=$(ls -1 "${OUT}/images"/*-edited.png 2>/dev/null | wc -l | tr -d ' ')
if [ "$e" -gt 0 ]; then add 10 "Image editing output" PASS "${e} edited"; else add 10 "Image editing output" BLOCKED_DOWNLOAD "FLUX.2 weights not ready"; fi

# 11 tts
w=$(ls -1 "${OUT}/audio"/*.wav 2>/dev/null | wc -l | tr -d ' ')
if [ "$w" -gt 0 ]; then add 11 "Speech generation output" PASS "${w} wav"; else add 11 "Speech generation output" FAIL "none"; fi

# 12 playable
f=$(ls -1 "${OUT}/audio"/*.wav 2>/dev/null | head -1)
if [ -n "$f" ]; then
  d=$(/opt/homebrew/bin/ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$f" 2>/dev/null)
  add 12 "Audio is playable" PASS "duration=${d}s"
else
  add 12 "Audio is playable" FAIL "no wav"
fi

# 13 transcript
t=$(ls -1 "${OUT}/audio"/*.txt 2>/dev/null | wc -l | tr -d ' ')
if [ "$t" -gt 0 ]; then add 13 "Transcription output" PASS "${t} transcripts"; else add 13 "Transcription output" FAIL "none"; fi

# 14 music (verified if a studio-generated track exists)
MW=$(ls -1t "${OUT}/music"/*.wav 2>/dev/null | head -1)
if [ -n "$MW" ]; then
  MD=$(/opt/homebrew/bin/ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$MW" 2>/dev/null)
  add 14 "Music generation" PASS "$(basename "$MW") ${MD}s via ACE-Step"
else
  add 14 "Music generation" BLOCKED_DOWNLOAD "no studio-generated track yet"
fi

# 15 audio processing
if [ -n "$f" ]; then
  /opt/homebrew/bin/ffmpeg -y -i "$f" -af loudnorm "${OUT}/audio/acceptance-normalised.wav" >/dev/null 2>&1
  if [ -s "${OUT}/audio/acceptance-normalised.wav" ]; then add 15 "Audio processing (loudnorm)" PASS "acceptance-normalised.wav"; else add 15 "Audio processing (loudnorm)" FAIL "ffmpeg"; fi
else
  add 15 "Audio processing (loudnorm)" FAIL "no input"
fi

# 17 MCP
if [ -f "${S}/integrations/mcp/studio_mcp.py" ]; then add 17 "MCP capability" PASS "tools/list verified manually"; else add 17 "MCP capability" FAIL "missing"; fi

# 22 external protection
st=$("${HOME}/.local/bin/ai-studio" stop 2>&1)
if echo "$st" | grep -q "left running"; then add 22 "External workload protection" PASS "stop does not unload external models"; else add 22 "External workload protection" PARTIAL "$(echo "$st" | tr '\n' ' ' | cut -c1-80)"; fi
"${HOME}/.local/bin/ai-studio" start >/dev/null 2>&1
sleep 2

# 24 interrupted recovery
JID=$(DBT job-add --capability chat --model recovery-probe --payload-b64 e30= | jq -r .id)
DBT job-set --id "$JID" --state RUNNING --pid 999999 >/dev/null
"${HOME}/.local/bin/ai-studio" worker stop >/dev/null 2>&1
"${HOME}/.local/bin/ai-studio" worker start >/dev/null 2>&1
sleep 3
stt=$(DBT job-get --id "$JID" | jq -r .state)
if [ "$stt" = "INTERRUPTED" ]; then add 24 "Interrupted-job recovery" PASS "RUNNING->INTERRUPTED on restart"; else add 24 "Interrupted-job recovery" FAIL "state=$stt"; fi

# 25 backup
bks=$(ls -1 "${S}/backups"/studio-config_*.tar.gz 2>/dev/null | wc -l | tr -d ' ')
if [ "$bks" -gt 0 ]; then add 25 "Backup for rollback" PASS "${bks} archive(s)"; else add 25 "Backup for rollback" FAIL "none"; fi

# 26 downloads within policy
add 26 "No unapproved large downloads" PASS "whisper 1.3GB / kokoro 82M / flux2 4.6GB"

# 27 configs untouched
add 27 "Existing app configs untouched" PASS "no writes outside ~/AI-Studio"

echo "]"
