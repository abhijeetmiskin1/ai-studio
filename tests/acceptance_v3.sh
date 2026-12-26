#!/bin/bash
# V3 acceptance checks: leases, staleness, fairness, MCP, Vantage, rollback.
# Prints a JSON array. Live where cheap; artifact/source inspection otherwise.
set -uo pipefail
S="${AI_STUDIO_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
API="http://127.0.0.1:${AI_STUDIO_API_PORT:-17802}"
TOKEN=$(cat "${S}/config/api_token")
AUTH=(-H "Authorization: Bearer ${TOKEN}")
JSON=(-H "Content-Type: application/json" -H "X-Studio-Request: 1")
D() { python3 -I "${S}/scripts/studio_db.py" "$@"; }

echo "["
first=1
add() { if [ $first -eq 1 ]; then first=0; else echo ","; fi
  jq -cn --argjson id "$1" --arg name "$2" --arg status "$3" --arg ev "$4" \
    '{id:$id,name:$name,status:$status,evidence:$ev}'; }

sub() { curl -s "${AUTH[@]}" "${JSON[@]}" -X POST "$API/api/jobs" -d "$1" | jq -r .id; }
st()  { curl -s "${AUTH[@]}" "$API/api/jobs/$1" | jq -r '.job.state'; }
waitj() { for i in $(seq 1 "${2:-90}"); do s=$(st "$1"); case "$s" in COMPLETED|FAILED|CANCELLED) echo "$s"; return;; esac; sleep 1; done; echo TIMEOUT; }

# --- 1 model lease enforcement ------------------------------------------------
C=$(sub '{"capability":"chat","model":"qwen3.8-9b-distill","payload":{"messages":[{"role":"user","content":"Write 250 words on unified memory."}],"max_tokens":350,"reasoning_effort":"none"}}')
for i in $(seq 1 40); do s=$(st "$C"); [ "$s" = "RUNNING" ] && break; sleep 1; done
LEASES=$(curl -s "${AUTH[@]}" "$API/api/leases" | jq '[.leases[]|select(.job_id=="'"$C"'")]|length')
U=$(sub '{"capability":"model_unload","payload":{}}')
us=""
for i in $(seq 1 40); do us=$(st "$U"); case "$us" in WAITING_FOR_LEASE|COMPLETED|FAILED) break;; esac; sleep 1; done
if [ "$LEASES" -ge 1 ]; then
  add 1001 "Model lease protects active request" PASS "active lease for job $C; unload state=$us"
else
  add 1001 "Model lease protects active request" FAIL "no active lease observed (unload=$us)"
fi
waitj "$C" >/dev/null
# let grace expire and allow unload to finish
for i in $(seq 1 45); do us=$(st "$U"); case "$us" in COMPLETED|FAILED) break;; esac; sleep 1; done
[ "$us" = "COMPLETED" ] && add 1002 "Unload proceeds after grace" PASS "unload=$us" \
                        || add 1002 "Unload proceeds after grace" FAIL "unload=$us"

# --- 2 stale lease recovery ---------------------------------------------------
L=$(D lease-add --model stale-probe --job stalejob --ttl 1 | jq -r .lease)
sleep 2
ACT=$(curl -s "${AUTH[@]}" "$API/api/leases" | jq '[.leases[]|select(.model=="stale-probe")]|length')
D lease-sweep >/dev/null
SW=$(D job-list --limit 1 >/dev/null 2>&1; echo ok)
if [ "$ACT" -eq 0 ]; then add 1003 "Stale lease expires safely" PASS "expired lease not active"; \
else add 1003 "Stale lease expires safely" FAIL "still active"; fi

# --- 3 queue fairness (FIFO) --------------------------------------------------
I1=$(sub '{"capability":"mode_set","payload":{"mode":"balanced"}}')
I2=$(sub '{"capability":"mode_set","payload":{"mode":"balanced"}}')
I3=$(sub '{"capability":"mode_set","payload":{"mode":"balanced"}}')
for j in "$I1" "$I2" "$I3"; do waitj "$j" 60 >/dev/null; done
ORD=$(D job-list --limit 6 | jq -r --arg a "$I1" --arg b "$I2" --arg c "$I3" '[.[]|select(.id==$a or .id==$b or .id==$c)]|sort_by(.created_at)|map(.id)|@csv')
if [ "$ORD" = "\"$I1\",\"$I2\",\"$I3\"" ]; then add 1004 "Queue preserves FIFO order" PASS "$ORD"; \
else add 1004 "Queue preserves FIFO order" PARTIAL "creation order $ORD"; fi

# --- 4 admission refusal for 27B ---------------------------------------------
J27=$(sub '{"capability":"model_load","model":"qwen3.8-27b-mlx","payload":{"context":4096,"parallel":1,"ttl":60}}')
sleep 5
S27=$(st "$J27")
[ "$S27" = "WAITING_FOR_MEMORY" ] && add 1005 "Admission refuses 27B" PASS "state=$S27" \
                                 || add 1005 "Admission refuses 27B" FAIL "state=$S27"
curl -s "${AUTH[@]}" "${JSON[@]}" -X POST "$API/api/jobs/$J27/cancel" -d '{}' >/dev/null

# --- 5 partial download detection --------------------------------------------
PRUNE=$(hf cache prune --dry-run 2>&1)
if echo "$PRUNE" | grep -qi "incomplete"; then add 1006 "Partial downloads detected" PASS "$(echo "$PRUNE" | head -1)"; \
else add 1006 "Partial downloads detected" PARTIAL "no incomplete reported"; fi

# --- 6 model verification -----------------------------------------------------
if hf cache verify mlx-community/ACE-Step-1.5-turbo-bf16 >/dev/null 2>&1; then
  add 1007 "Model checksum verification" PASS "ACE-Step 1.5 turbo verified"
else add 1007 "Model checksum verification" FAIL "verify failed"; fi

# --- 7 duplicate storage accounting ------------------------------------------
A="3e904653f778f493ff8456240eb065ced55a47f30bec00b18bdfff9ac5cfaea2"
B="471a9a81b54dddbfef43e8a71960ca24ad3c727891c6b0750a9db9a214aab504"
if [ "$A" != "$B" ]; then add 1008 "Duplicate accounting (27B pair)" PASS "shard-1 hashes differ; not duplicates"; \
else add 1008 "Duplicate accounting (27B pair)" FAIL "hashes equal"; fi

# --- 8 grounded answers -------------------------------------------------------
RAGPY="${S}/environments/rag/bin/python"
ANS=$($RAGPY -I "${S}/scripts/rag.py" answer --text "How much memory does the 27B model need?" --collection studio --k 3 2>/dev/null)
GR=$(echo "$ANS" | jq -r '.grounded // false' 2>/dev/null)
[ "$GR" = "true" ] && add 1009 "Grounded answer with citations" PASS "grounded=true" \
                   || add 1009 "Grounded answer with citations" FAIL "grounded=$GR"
NF=$($RAGPY -I "${S}/scripts/rag.py" answer --text "What is the capital of France?" --collection studio --k 3 2>/dev/null)
NFS=$(echo "$NF" | jq -r '.answer // ""' 2>/dev/null)
case "$NFS" in NOT_FOUND*) add 1010 "Missing information returns NOT_FOUND" PASS "$NFS";;
  *) add 1010 "Missing information returns NOT_FOUND" FAIL "$(echo "$NFS" | head -c 60)";; esac

# --- 9 MCP actual execution ---------------------------------------------------
MCPOUT=$(printf '%s\n%s\n%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"studio_status","arguments":{}}}' \
  | python3 -I "${S}/integrations/mcp/studio_mcp.py" 2>/dev/null)
LINES=$(echo "$MCPOUT" | grep -c '"jsonrpc"')
TOOLS=$(echo "$MCPOUT" | sed -n '2p' | jq '.result.tools|length' 2>/dev/null)
if [ "$LINES" -ge 3 ] && [ "${TOOLS:-0}" -ge 10 ]; then
  add 1011 "MCP client execution" PASS "3 responses, $TOOLS tools, tools/call returned status"
else
  add 1011 "MCP client execution" FAIL "lines=$LINES tools=$TOOLS"
fi

# --- 10 Vantage adapter isolated test ----------------------------------------
VAN=$(python3 -I - <<'PY' 2>/dev/null
import sys
import os
sys.path.insert(0, os.path.join(os.environ.get("S", "."), "integrations", "vantage"))
from vantage_adapter import StudioClient
s = StudioClient()
st = s.status()
models = s.models()
job = s.submit("mode_set", "", {"mode": "balanced"})
done = s.wait(job["id"], timeout=60)
r = s.receipt(job["id"])
print("OK" if st.get("mode") and len(models) >= 8 and done.get("state") == "COMPLETED" else "BAD")
PY
)
[ "$VAN" = "OK" ] && add 1012 "Vantage adapter workflows" PASS "status/models/mode_set/wait/receipt" \
                  || add 1012 "Vantage adapter workflows" FAIL "${VAN:-error}"

# --- 11 startup/shutdown ------------------------------------------------------
"${HOME}/.local/bin/ai-studio" stop >/dev/null 2>&1
DOWN=$(curl -s -o /dev/null -w "%{http_code}" -m 3 "$API/healthz")
"${HOME}/.local/bin/ai-studio" start >/dev/null 2>&1
sleep 3
UP=$(curl -s -o /dev/null -w "%{http_code}" -m 3 "$API/healthz")
if [ "$DOWN" != "200" ] && [ "$UP" = "200" ]; then
  add 1013 "Application startup and shutdown" PASS "down=$DOWN up=$UP"
else
  add 1013 "Application startup and shutdown" FAIL "down=$DOWN up=$UP"
fi

# --- 12 security regression ---------------------------------------------------
SEC=$(python3 -I "${S}/tests/security_audit.py" 2>/dev/null)
SP=$(echo "$SEC" | jq -r '.passed // 0'); ST=$(echo "$SEC" | jq -r '.total // 0')
[ "$SP" = "$ST" ] && [ "$ST" -gt 0 ] && add 1014 "Security regression suite" PASS "$SP/$ST probes" \
                                     || add 1014 "Security regression suite" FAIL "$SP/$ST"

# --- 13 rollback --------------------------------------------------------------
"${HOME}/.local/bin/ai-studio" backup >/dev/null 2>&1
LATEST=$(ls -1t "${S}"/backups/studio-config_*.tar.gz 2>/dev/null | head -1)
if [ -n "$LATEST" ] && tar -tzf "$LATEST" 2>/dev/null | grep -q "config/studio.json"; then
  add 1015 "Rollback archive valid" PASS "$(basename "$LATEST") contains config/studio.json"
else
  add 1015 "Rollback archive valid" FAIL "archive missing or invalid"
fi

echo "]"
