#!/bin/bash
# studio-lib.sh — shared helpers for the resource manager.
# Sourced by job-worker and ai-studio. DB access is delegated to studio_db.py.

_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_DEFAULT_STUDIO="$(cd "${_LIB_DIR}/.." && pwd)"
SCRIPTS_DIR="${AI_STUDIO_SCRIPTS_DIR:-${_LIB_DIR}}"
STUDIO="${AI_STUDIO_ROOT:-${_DEFAULT_STUDIO}}"
DB="${STUDIO}/registry/studio.db"
RUN="${STUDIO}/logs/run"
MEMJSON="${STUDIO}/logs/memory.json"
LOCKDIR="${RUN}/heavy.lock"
DBTOOL="${SCRIPTS_DIR}/studio_db.py"
PY="python3 -B -I"
LMS_HOST="${AI_STUDIO_LMS_HOST:-127.0.0.1}"
LMS_PORT="${AI_STUDIO_LMS_PORT:-1234}"
export PATH="/opt/homebrew/bin:/usr/local/bin:${HOME}/.lmstudio/bin:${HOME}/.local/bin:${PATH}"
LMSTUDIO_LMS=""
for _lms_cand in \
  "${HOME}/.lmstudio/bin/lms" \
  "/Users/$(id -un)/.lmstudio/bin/lms" \
  "/Applications/LM Studio.app/Contents/Resources/app/.webpack/lms" \
  "${HOME}/Applications/LM Studio.app/Contents/Resources/app/.webpack/lms" \
  "/opt/homebrew/bin/lms" \
  "/usr/local/bin/lms"; do
  if [ -x "$_lms_cand" ]; then
    LMSTUDIO_LMS="$_lms_cand"
    break
  fi
done
if [ -n "$LMSTUDIO_LMS" ]; then
  lms() { "$LMSTUDIO_LMS" "$@"; }
fi

mkdir -p "$RUN" "$STUDIO/logs" "$STUDIO/outputs/receipts"

# ---------------------------------------------------------------- database
db() { AI_STUDIO_DB="$DB" $PY "$DBTOOL" "$@"; }
db_json() { AI_STUDIO_DB="$DB" $PY "$DBTOOL" "$@" 2>/dev/null; }
field() { jq -r --arg k "$2" '.[$k] // empty' <<<"$1"; }

# ---------------------------------------------------------------- memory
# Emits JSON: free/inactive/active/wired/compressor MB, swap, free_pct,
# headroom_mb, reserve_mb, admission_mb. Real macOS signals, not swap alone.
mem_probe() {
  local vm_out page free inactive active wired comp spec purge throttled
  vm_out=$(vm_stat 2>/dev/null)
  page=$(awk '/page size of/ {gsub(/[^0-9]/,"",$8); print $8+0}' <<<"$vm_out")
  [ -z "$page" ] && page=16384
  free=$(awk '/Pages free/ {gsub(/\./,"",$3); print $3+0}' <<<"$vm_out")
  inactive=$(awk '/Pages inactive/ {gsub(/\./,"",$3); print $3+0}' <<<"$vm_out")
  active=$(awk '/Pages active/ {gsub(/\./,"",$3); print $3+0}' <<<"$vm_out")
  wired=$(awk '/Pages wired down/ {gsub(/\./,"",$4); print $4+0}' <<<"$vm_out")
  comp=$(awk '/occupied by compressor/ {gsub(/\./,"",$5); print $5+0}' <<<"$vm_out")
  spec=$(awk '/Pages speculative/ {gsub(/\./,"",$3); print $3+0}' <<<"$vm_out")
  purge=$(awk '/Pages purgeable/ {gsub(/\./,"",$3); print $3+0}' <<<"$vm_out")
  throttled=$(awk '/Pages throttled/ {gsub(/\./,"",$3); print $3+0}' <<<"$vm_out")

  local mb_free mb_inactive mb_active mb_wired mb_comp mb_spec mb_purge
  mb_free=$(( ${free:-0} * page / 1048576 ))
  mb_inactive=$(( ${inactive:-0} * page / 1048576 ))
  mb_active=$(( ${active:-0} * page / 1048576 ))
  mb_wired=$(( ${wired:-0} * page / 1048576 ))
  mb_comp=$(( ${comp:-0} * page / 1048576 ))
  mb_spec=$(( ${spec:-0} * page / 1048576 ))
  mb_purge=$(( ${purge:-0} * page / 1048576 ))

  local swap_used swap_total pct
  swap_used=$(sysctl -n vm.swapusage | sed -n 's/.*used = \([0-9.]*\)M.*/\1/p')
  swap_total=$(sysctl -n vm.swapusage | sed -n 's/.*total = \([0-9.]*\)M.*/\1/p')
  swap_used=${swap_used%.*}; [ -z "$swap_used" ] && swap_used=0
  swap_total=${swap_total%.*}; [ -z "$swap_total" ] && swap_total=0
  pct=$(memory_pressure 2>/dev/null | sed -n 's/.*free percentage: \([0-9]*\)%.*/\1/p')
  [ -z "$pct" ] && pct=0

  local reserve admission headroom total_mb avail_mb
  total_mb=$(( $(sysctl -n hw.memsize) / 1048576 ))
  # headroom = free + inactive (reclaimable) + speculative + purgeable
  headroom=$(( mb_free + mb_inactive + mb_spec + mb_purge ))
  if [ "$total_mb" -le 16384 ]; then reserve=2048; else reserve=3072; fi
  # macOS's own free-percentage is the best available proxy for what it can
  # supply without thrashing (it accounts for purgeable/compressed pages).
  # Fall back to vm_stat headroom if memory_pressure is unavailable or returns 0.
  if [ "${pct:-0}" -le 0 ] && [ "$headroom" -gt "$reserve" ]; then
    pct=$(( total_mb > 0 ? headroom * 100 / total_mb : 0 ))
    admission=$(( headroom - reserve ))
  else
    admission=$(( (total_mb * ${pct:-0}) / 100 - reserve ))
  fi
  [ "$admission" -lt 0 ] && admission=0
  avail_mb=$(( total_mb - mb_wired - mb_active - mb_comp ))
  [ "$avail_mb" -lt 0 ] && avail_mb=0

  local nproc_loaded
  nproc_loaded=$(lms ps 2>/dev/null | awk 'NR>2 && NF>2 {c++} END{print c+0}')

  # V3 telemetry: compressor share, swap growth since last sample, pressure
  # level, top memory consumers, and an actionable recommendation.
  local comp_pct prev_swap swap_growth level rec top
  comp_pct=$(( total_mb > 0 ? mb_comp * 100 / total_mb : 0 ))
  prev_swap=$(cat "$RUN/last_swap" 2>/dev/null)
  prev_swap=${prev_swap%.*}
  [ -z "$prev_swap" ] && prev_swap="${swap_used:-0}"
  swap_growth=$(( ${swap_used:-0} - prev_swap ))
  echo "${swap_used:-0}" > "$RUN/last_swap"

  if [ "$pct" -lt 12 ]; then
    level="red"; rec="Close the Android emulator or Docker before heavy work."
  elif [ "$pct" -lt 25 ]; then
    level="yellow"; rec="Limited headroom; expect queueing. Free an app for faster runs."
  else
    level="green"; rec="Headroom is adequate for BALANCED workloads."
  fi

  top=$(ps -Ao rss=,comm= 2>/dev/null | sort -rn | head -3 | awk '{n=$2; sub(/.*\//,"",n); printf "%s:%dMB ", n, $1/1024}')

  jq -n \
    --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson page "$page" --argjson free "$mb_free" --argjson inactive "$mb_inactive" \
    --argjson active "$mb_active" --argjson wired "$mb_wired" --argjson compressor "$mb_comp" \
    --argjson purge "$mb_purge" \
    --argjson swap_used "${swap_used:-0}" --argjson swap_total "${swap_total:-0}" \
    --argjson free_pct "$pct" --argjson headroom "$headroom" --argjson reserve "$reserve" \
    --argjson admission "$admission" --argjson total "$total_mb" --argjson avail "$avail_mb" \
    --argjson loaded "$nproc_loaded" --argjson comp_pct "$comp_pct" \
    --argjson swap_growth "$swap_growth" --arg level "$level" --arg rec "$rec" --arg top "$top" \
    '{at:$at,page_size:$page,free_mb:$free,inactive_mb:$inactive,active_mb:$active,wired_mb:$wired,compressor_mb:$compressor,purgeable_mb:$purge,swap_used_mb:$swap_used,swap_total_mb:$swap_total,free_pct:$free_pct,headroom_mb:$headroom,reserve_mb:$reserve,admission_mb:$admission,total_mb:$total,available_mb:$avail,loaded_models:$loaded,compressor_pct:$comp_pct,swap_growth_mb:$swap_growth,pressure:$level,recommendation:$rec,top:$top}' \
    > "$MEMJSON.tmp" && mv "$MEMJSON.tmp" "$MEMJSON"
  jq -c '{at,free_pct,swap_used_mb,swap_growth_mb,admission_mb,compressor_pct,pressure}' "$MEMJSON" \
    >> "${STUDIO}/logs/memory_history.jsonl" 2>/dev/null
  tail -n 240 "${STUDIO}/logs/memory_history.jsonl" > "${STUDIO}/logs/memory_history.tmp" 2>/dev/null \
    && mv "${STUDIO}/logs/memory_history.tmp" "${STUDIO}/logs/memory_history.jsonl"
  cat "$MEMJSON"
}

mem_get() { jq -r --arg k "$1" '.[$k] // 0' "$MEMJSON" 2>/dev/null; }

# Sustained-pressure check: returns 0 (pressure) if free_pct below threshold
# for N consecutive samples. Uses a small counter file.
pressure_sustained() {
  local threshold="${1:-10}" need="${2:-3}"
  local pct counter
  pct=$(mem_get free_pct)
  counter="$RUN/pressure.count"
  if [ "${pct:-100}" -lt "$threshold" ]; then
    local n=0; [ -f "$counter" ] && n=$(cat "$counter")
    n=$((n + 1)); echo "$n" > "$counter"
    [ "$n" -ge "$need" ] && return 0
  else
    echo 0 > "$counter"
  fi
  return 1
}

# ---------------------------------------------------------------- lock
# Atomic mkdir lock. Reclaims if owner pid is dead or lock older than 2h.
lock_owner_pid() { sed -n '2p' "$LOCKDIR/owner" 2>/dev/null; }
lock_owner_job() { sed -n '1p' "$LOCKDIR/owner" 2>/dev/null; }
lock_age() { local t; t=$(sed -n '3p' "$LOCKDIR/owner" 2>/dev/null); echo $(( $(date +%s) - ${t:-0} )); }

lock_state() {
  local st
  st=$(db_json lock-state 2>/dev/null)
  case "$(jq -r '.state // "free"' <<<"$st" 2>/dev/null)" in
    held) echo "held job=$(jq -r '.job // "?"' <<<"$st") pid=$(jq -r '.pid // "?"' <<<"$st") age=$(jq -r '.age // 0' <<<"$st")s" ;;
    stale) echo "stale pid=$(jq -r '.pid // "?"' <<<"$st") age=$(jq -r '.age // 0' <<<"$st")s" ;;
    *) echo free ;;
  esac
}

lock_acquire() {
  local job="$1"
  db lock-acquire --gid "$job" --pid $$ --ttl 7200 >/dev/null 2>&1 || return 1
  db event --job "$job" --kind lock_acquired --detail "shared reservation" >/dev/null 2>&1 || true
  return 0
}

lock_release() {
  local job="$1"
  db lock-release --gid "$job" >/dev/null 2>&1 || true
  return 0
}

# ---------------------------------------------------------------- models
# Models currently loaded according to LM Studio.
lms_resident_json() { lms ps --json 2>/dev/null; }
lms_loaded() {
  local j
  j=$(lms_resident_json)
  if [ -n "$j" ] && jq -e 'type == "array"' >/dev/null 2>&1 <<<"$j"; then
    jq -r '.[] | (.identifier // .modelKey // empty)' 2>/dev/null <<<"$j"
    return 0
  fi
  lms ps 2>/dev/null | awk 'NR>2 && $1!="" {print $1}'
}

lms_server_up() {
  curl --noproxy '*' -fsS -m 5 "http://${LMS_HOST}:${LMS_PORT}/v1/models" >/dev/null 2>&1 \
    || curl --noproxy '*' -fsS -m 5 "http://${LMS_HOST}:${LMS_PORT}/api/v0/models" >/dev/null 2>&1 \
    || python3 -B -I -c "import http.client, socket, sys
try:
    c = http.client.HTTPConnection('${LMS_HOST}', int('${LMS_PORT}'), timeout=3)
    c.request('GET', '/v1/models')
    r = c.getresponse()
    if r.status == 200:
        sys.exit(0)
except Exception:
    pass
try:
    s = socket.create_connection(('${LMS_HOST}', int('${LMS_PORT}')), timeout=1.5)
    s.close()
    sys.exit(0)
except Exception:
    sys.exit(1)" >/dev/null 2>&1
}

ensure_lms_server() {
  lms_server_up && return 0
  local has_lms=0
  if command -v lms >/dev/null 2>&1; then
    has_lms=1
    lms daemon up >/dev/null 2>&1 || true
    lms server start --port "${LMS_PORT}" --bind "${LMS_HOST}" >/dev/null 2>&1 \
      || lms server start --port "${LMS_PORT}" >/dev/null 2>&1 \
      || lms server start >/dev/null 2>&1 || true
  fi
  local i
  for i in $(seq 1 12); do
    lms_server_up && return 0
    sleep 0.5
  done
  # Fallback: launch LM Studio.app in the background if installed, then retry lms server start.
  if [ -d "/Applications/LM Studio.app" ]; then
    open -g -a "LM Studio" >/dev/null 2>&1 || true
    sleep 2
    if [ "$has_lms" -eq 1 ]; then
      lms server start --port "${LMS_PORT}" --bind "${LMS_HOST}" >/dev/null 2>&1 \
        || lms server start --port "${LMS_PORT}" >/dev/null 2>&1 \
        || lms server start >/dev/null 2>&1 || true
    fi
    for i in $(seq 1 36); do
      lms_server_up && return 0
      sleep 0.5
    done
  fi
  return 1
}

# Classify a resident model without ever acting on it.
resident_class() {
  local m="$1"
  if [ "$(lease_active_for_model "$m")" -gt 0 ]; then echo "active-lease"; return; fi
  if db_json job-active 2>/dev/null | jq -e --arg m "$m" \
      '.[] | select(.model==$m and (.state=="QUEUED" or .state=="RUNNING" or .state=="LOADING" or .state=="VALIDATING"))' >/dev/null 2>&1; then
    echo "pending-job"; return
  fi
  if db_json usage-list 2>/dev/null | jq -e --arg m "$m" '.[] | select(.model==$m)' >/dev/null 2>&1; then
    echo "studio-known-idle"; return
  fi
  echo "external-or-unknown"
}

# Heavy residents other than the target: tab-separated modelKey, sizeBytes, status.
heavy_residents_excluding() {
  local target="$1"
  lms_resident_json 2>/dev/null | jq -r --arg t "$target" \
    '.[] | select(.modelKey != $t and (.sizeBytes // 0) >= 4000000000) | [.modelKey, .sizeBytes, (.status // "unknown")] | @tsv' 2>/dev/null
}

# Models the studio itself caused to be loaded: explicit model_load jobs plus
# models used by recent chat/benchmark jobs (LM Studio JIT-loads those).
studio_loaded() {
  db_json job-list --limit 50 2>/dev/null \
    | jq -r '[.[] | select(.capability=="model_load" or .capability=="chat" or .capability=="benchmark") | select(.state=="COMPLETED" or .state=="RUNNING" or .state=="LOADING") | select(.model != null and .model != "")][0].model // empty'
}

# Unload a studio-owned model only if no lease and no recent use.
unload_studio_model() {
  local model="$1" job="$2"
  [ -z "$model" ] && return 1
  if ! can_unload_model "$model"; then
    db event --job "$job" --kind unload_blocked --detail "$model leased or recently used" >/dev/null
    return 2
  fi
  if lms_loaded | grep -Fxq "$model"; then
    unload_recheck "$model" "$job" || return 2
    lms unload "$model" >/dev/null 2>&1
    db event --job "$job" --kind unloaded --detail "$model" >/dev/null
    return 0
  fi
  return 1
}

# ---------------------------------------------------------------- leases
# A lease protects a model from studio-initiated unloading while a request is
# in flight. External clients cannot take leases; see RESOURCE_MANAGER_V3.
LEASE_GRACE_S="${LEASE_GRACE_S:-10}"

lease_active_count() {
  db_json lease-active 2>/dev/null | jq 'length' 2>/dev/null || echo 0
}

lease_active_for_model() {
  db_json lease-active --model "$1" 2>/dev/null | jq 'length' 2>/dev/null || echo 0
}

# True if the model was used within the grace window (protects follow-up calls
# from a just-finished studio request).
model_recently_used() {
  local m="$1" grace="${2:-$LEASE_GRACE_S}"
  local last
  last=$(db_json usage-list 2>/dev/null | jq -r --arg m "$m" '.[] | select(.model==$m) | .last_used_at // empty' 2>/dev/null)
  [ -z "$last" ] && return 1
  local last_epoch now_epoch
  last_epoch=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$last" +%s 2>/dev/null)
  [ -z "$last_epoch" ] && return 1
  now_epoch=$(date -u +%s)
  [ $(( now_epoch - last_epoch )) -lt "$grace" ]
}

# Unload is allowed only when no active lease exists, the model was not used
# inside the grace window, the unload policy permits it, and the model is still
# the studio's (present in model_usage).
unload_policy() { jq -r '.unload_policy // "grace"' "${STUDIO}/config/studio.json" 2>/dev/null; }

can_unload_model() {
  local m="$1" explicit="${2:-0}"
  [ "$(unload_policy)" = "never" ] && return 1
  [ "$(lease_active_for_model "$m")" -gt 0 ] && return 1
  [ "$explicit" = "1" ] && return 0
  model_recently_used "$m" && return 1
  # Ownership: unload-all only touches studio-recorded models. An explicit
  # single-model request may also unload an externally loaded model; lease and
  # recent-use checks above still apply.
  [ "$explicit" = "1" ] && return 0
  db_json usage-list 2>/dev/null | jq -e --arg m "$m" '.[] | select(.model==$m)' >/dev/null 2>&1 || return 1
  return 0
}

# Re-check immediately before the destructive call, closing the window between
# admission and unload.
unload_recheck() {
  local m="$1" job="$2"
  can_unload_model "$m" || { db event --job "$job" --kind unload_recheck_failed --detail "$m" >/dev/null; return 1; }
  sleep 0.2
  can_unload_model "$m" || { db event --job "$job" --kind unload_recheck_failed --detail "$m after delay" >/dev/null; return 1; }
  return 0
}

# ---------------------------------------------------------------- misc
mode_get() { jq -r .mode "$STUDIO/config/studio.json" 2>/dev/null || echo balanced; }
mode_target_mb() {
  case "$(mode_get)" in
    eco) echo 5120 ;;
    balanced) echo 10240 ;;
    power) echo 16384 ;;
    creative) echo 10240 ;;
    *) echo 10240 ;;
  esac
}

now_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }
