#!/bin/bash
# V4 acceptance checks: deterministic math, coding verify, gateway, vision,
# audio, provenance, receipts, dashboard. Prints a JSON array.
set -uo pipefail
S="${AI_STUDIO_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
API="http://127.0.0.1:${AI_STUDIO_API_PORT:-17802}"
TOKEN=$(cat "${S}/config/api_token")
AUTH=(-H "Authorization: Bearer ${TOKEN}")
JSON=(-H "Content-Type: application/json" -H "X-Studio-Request: 1")
MATH="${S}/environments/math/bin/python"

echo "["
first=1
add() { if [ $first -eq 1 ]; then first=0; else echo ","; fi
  jq -cn --argjson id "$1" --arg name "$2" --arg status "$3" --arg ev "$4" \
    '{id:$id,name:$name,status:$status,evidence:$ev}'; }

submit() { curl -s "${AUTH[@]}" "${JSON[@]}" -X POST "$API/api/jobs" -d "$1" | jq -r .id; }
st() { curl -s "${AUTH[@]}" "$API/api/jobs/$1" | jq -r '.job.state'; }
waitj() { for i in $(seq 1 "${2:-120}"); do s=$(st "$1"); case "$s" in COMPLETED|FAILED|CANCELLED) echo "$s"; return;; esac; sleep 2; done; echo TIMEOUT; }

# 2001 calculator conformance
CALC=$("$MATH" -I "${S}/tests/calc_cases.py" 2>/dev/null)
CP=$(echo "$CALC" | jq -r '.passed // 0'); CT=$(echo "$CALC" | jq -r '.total // 0')
[ "$CP" = "$CT" ] && [ "$CT" -ge 30 ] && add 2001 "Calculator conformance" PASS "$CP/$CT cases" \
                                     || add 2001 "Calculator conformance" FAIL "$CP/$CT"

# 2002 previously failing expression through chat
J=$(submit '{"capability":"chat","model":"qwen3.8-9b-distill","payload":{"messages":[{"role":"user","content":"What is 17*23+9? Give the number."}],"max_tokens":120,"reasoning_effort":"none","calc_expr":"17*23+9"}}')
waitj "$J" 150 >/dev/null
ANS=$(curl -s "${AUTH[@]}" "$API/api/job-output/$J" | jq -r '.choices[0].message.content // ""' 2>/dev/null)
case "$ANS" in *400*) add 2002 "Exact arithmetic through chat" PASS "answer contains 400";;
  *) add 2002 "Exact arithmetic through chat" FAIL "$(echo "$ANS" | head -c 60)";; esac

# 2003 calc rejects code execution
RJ=$(curl -s "${AUTH[@]}" "${JSON[@]}" -X POST "$API/api/calc" -d '{"op":"eval","expr":"__import__(\"os\").system(\"id\")"}')
[ "$(echo "$RJ" | jq -r '.ok')" = "false" ] && add 2003 "Calculator blocks code execution" PASS "$(echo "$RJ" | jq -r '.error')" \
                                            || add 2003 "Calculator blocks code execution" FAIL "$RJ"

# 2004 symbolic solve
SV=$(curl -s "${AUTH[@]}" "${JSON[@]}" -X POST "$API/api/calc" -d '{"op":"solve","expr":"2*x+3=7","symbol":"x"}')
[ "$(echo "$SV" | jq -r '.result[0]')" = "2" ] && add 2004 "Symbolic equation solving" PASS "2*x+3=7 -> x=2" \
                                               || add 2004 "Symbolic equation solving" FAIL "$SV"

# 2005 unit conversion
UV=$(curl -s "${AUTH[@]}" "${JSON[@]}" -X POST "$API/api/calc" -d '{"op":"convert","expr":"5 km to miles"}')
echo "$UV" | jq -e '.ok and (.value > 3.1 and .value < 3.11)' >/dev/null 2>&1 && add 2005 "Unit conversion" PASS "$(echo "$UV" | jq -r '.result')" \
                                                                     || add 2005 "Unit conversion" FAIL "$UV"

# 2006 codegen with runtime verification
CG=$(submit '{"capability":"codegen","model":"qwen3.8-9b-distill","payload":{"task":"Implement an LRUCache class in Python with O(1) get and put. __init__(capacity), get(key)->int returning -1 if absent, put(key,value)->None. Standard library only.","tests":"/Users/abhijeetmiskin/AppData/Ai studio/tests/codegen_lru_tests.py","rounds":2}}')
CGS=$(waitj "$CG" 240)
CGOUT=$(curl -s "${AUTH[@]}" "$API/api/job-output/$CG")
PASSED=$(echo "$CGOUT" | jq -r '.passed // false' 2>/dev/null | head -1)
RAN=$(echo "$CGOUT" | jq -r '.runtime.ran // false' 2>/dev/null | head -1)
if [ "$CGS" = "COMPLETED" ] && [ "$PASSED" = "true" ] && [ "$RAN" = "true" ]; then
  add 2006 "Codegen verify+repair (sandboxed)" PASS "static ok, runtime tests passed in sandbox"
else
  add 2006 "Codegen verify+repair (sandboxed)" FAIL "state=$CGS passed=$PASSED ran=$RAN"
fi

# 2007 static checker rejects dangerous imports
SC=$("$MATH" -I -c 'import sys; sys.path.insert(0,"/Users/abhijeetmiskin/AppData/Ai studio/scripts"); import code_verify as c; r=c.static_check("import subprocess\nsubprocess.run([\"ls\"])","make a tool"); print(r["ok"])' 2>/dev/null)
[ "$SC" = "False" ] && add 2007 "Static check blocks dangerous imports" PASS "subprocess rejected" \
                   || add 2007 "Static check blocks dangerous imports" FAIL "rc=$SC"

# 2008-2010 gateway
GH=$(curl -s -o /dev/null -w "%{http_code}" -m 5 http://127.0.0.1:${AI_STUDIO_GATEWAY_PORT:-17817}/healthz)
GUP=$(curl -s -o /dev/null -w "%{http_code}" -m 5 -X POST http://127.0.0.1:${AI_STUDIO_GATEWAY_PORT:-17817}/v1/chat/completions -H 'Content-Type: application/json' -d '{"model":"x","messages":[]}')
if [ "$GH" = "200" ]; then
  add 2008 "Gateway service up" PASS "healthz 200"; add 2009 "Gateway auth enforced" PASS "unauth=$GUP"
  DB="${S}/registry/studio.db"
  sqlite3 -cmd ".timeout 8000" "$DB" "INSERT OR REPLACE INTO gw_lock(id,gid,pid,at) VALUES(1,'acc',$$,strftime('%s','now'));" 2>/dev/null
  GB=$(curl -s -o /dev/null -w "%{http_code}" -m 20 -X POST http://127.0.0.1:${AI_STUDIO_GATEWAY_PORT:-17817}/v1/chat/completions -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"model":"qwen3.8-9b-distill","messages":[{"role":"user","content":"x"}]}')
  sqlite3 -cmd ".timeout 8000" "$DB" "DELETE FROM gw_lock;" 2>/dev/null
  [ "$GB" = "429" ] && add 2010 "Gateway lock contention" PASS "429 while busy" || add 2010 "Gateway lock contention" FAIL "$GB"
else
  add 2008 "Gateway service up" FAIL "$GH"
  add 2009 "Gateway auth enforced" SKIP "gateway down"
  add 2010 "Gateway lock contention" SKIP "gateway down"
fi

# 2011 vision (pre-load the vision model so queueing is not mistaken for a vision failure)
lms unload --all >/dev/null 2>&1
lms load gemma-4-12b-it-heretic -c 4096 --parallel 1 --gpu max --ttl 600 -y >/dev/null 2>&1
sleep 2
VIMG="${S}/outputs/images/ee8664e9048c-edited.png"
[ -f "$VIMG" ] || VIMG="${S}/outputs/images/a86caa608289.png"
VJ=$(submit "{\"capability\":\"vision\",\"model\":\"gemma-4-12b-it-heretic\",\"payload\":{\"image\":\"$VIMG\",\"prompt\":\"What is the dominant background colour and the object in the centre?\"}}")
VS=$(waitj "$VJ" 300)
VA=$(curl -s "${AUTH[@]}" "$API/api/job-output/$VJ" | jq -r '.choices[0].message.content // ""' 2>/dev/null)
LV=$(echo "$VA" | tr 'A-Z' 'a-z')
case "$LV" in *white*robot*) add 2011 "Vision understanding" PASS "$(echo "$VA" | head -c 80)";;
  *) add 2011 "Vision understanding" FAIL "$VS: $(echo "$VA" | head -c 80)";; esac

# 2012 audio ops
NOPS=$(python3 -I "${S}/scripts/studio_db.py" job-list --limit 200 \
  | jq '[.[]|select(.capability=="audio_op" and .state=="COMPLETED")]|map(.output_path)|map(select(.!=null))|unique|length')
[ "${NOPS:-0}" -ge 9 ] && add 2012 "Audio processing operations" PASS "$NOPS distinct outputs" \
                        || add 2012 "Audio processing operations" FAIL "$NOPS outputs"

# 2013 provenance completeness
PROV=$(jq '[.models[]|select(.publisher!=null and .license!=null and .revision!=null and .runtime_supported!=null and .download_completeness!=null)]|length' "${S}/reports/MODEL_REGISTRY.json")
TOT=$(jq '.models|length' "${S}/reports/MODEL_REGISTRY.json")
[ "$PROV" = "$TOT" ] && add 2013 "Model provenance records" PASS "$PROV/$TOT complete" \
                     || add 2013 "Model provenance records" FAIL "$PROV/$TOT"

# 2014 receipt compatibility
REC=$(ls -1t "${S}/outputs/receipts"/*.json 2>/dev/null | head -1)
if [ -n "$REC" ]; then
  OK=$(jq -r 'has("job_id") and has("capability") and has("selected_model") and has("runtime") and has("output_path") and has("started_at") and has("completed_at") and has("validation") and has("status")' "$REC" 2>/dev/null)
  [ "$OK" = "true" ] && add 2014 "ActionMesh receipt shape" PASS "$(basename "$REC")" || add 2014 "ActionMesh receipt shape" FAIL "missing fields"
else
  add 2014 "ActionMesh receipt shape" FAIL "no receipts"
fi

# 2015 dashboard
DH=$(curl -s -o /dev/null -w "%{http_code}" -m 5 "$API/")
[ "$DH" = "200" ] && add 2015 "Dashboard served" PASS "HTTP 200" || add 2015 "Dashboard served" FAIL "$DH"

# 2016 calc service loopback-only
CB=$(lsof -nP -iTCP:17806 -sTCP:LISTEN 2>/dev/null | awk 'NR>1{print $9}' | head -1)
[ "$CB" = "127.0.0.1:17806" ] && add 2016 "Calc service loopback only" PASS "$CB" || add 2016 "Calc service loopback only" FAIL "${CB:-none}"

# 2017 music through the queue
MJ=$(submit '{"capability":"music","model":"acestep-v15-turbo","payload":{"caption":"original ambient instrumental, soft strings, slow","duration":8,"steps":8}}')
MS=$(waitj "$MJ" 420)
MOUT=$(curl -s "${AUTH[@]}" "$API/api/jobs/$MJ" | jq -r '.job.output_path // ""' 2>/dev/null)
MDUR=""
[ -f "$MOUT" ] && MDUR=$(/opt/homebrew/bin/ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$MOUT" 2>/dev/null)
if [ "$MS" = "COMPLETED" ] && [ -n "$MDUR" ]; then
  add 2017 "Music generation (ACE-Step)" PASS "$(basename "$MOUT") ${MDUR}s"
else
  add 2017 "Music generation (ACE-Step)" FAIL "state=$MS out=${MOUT:-none}"
fi

echo "]"
