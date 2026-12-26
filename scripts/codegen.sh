#!/bin/bash
# codegen.sh — bounded generate → static → sandbox → repair.
# usage: codegen.sh "<task>" [model] [tests_file] [rounds]
# Prints a JSON report including the final code, static findings, runtime result.
set -uo pipefail
S="${AI_STUDIO_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
TASK="${1:-}"; MODEL="${2:-qwen3.8-9b-distill}"; TESTS="${3:-}"; ROUNDS="${4:-2}"
[ -z "$TASK" ] && { echo '{"ok":false,"error":"task required"}'; exit 2; }

PY="python3"
WORKDIR="$S/quarantine"
mkdir -p "$WORKDIR" "$S/outputs/documents"
STAMP=$(date +%s)$$
IMPL="$WORKDIR/codegen-$STAMP.py"
FEED="$WORKDIR/codegen-$STAMP.feedback.txt"
REPORT="$S/outputs/documents/codegen-$STAMP.json"

gen() {
  # $1 = optional feedback file
  if [ -n "${1:-}" ]; then
    $PY -I "$S/scripts/code_verify.py" --task "$TASK" --model "$MODEL" --feedback-file "$1"
  else
    $PY -I "$S/scripts/code_verify.py" --task "$TASK" --model "$MODEL"
  fi
}

attempt=1
GEN=$(gen "")
if ! echo "$GEN" | jq -e '.ok == true' >/dev/null 2>&1; then
  jq -cn --arg e "$(echo "$GEN" | head -c 300)" '{ok:false,error:("generation failed: "+$e)}'
  exit 1
fi
echo "$GEN" | jq -r '.code' > "$IMPL" 2>/dev/null
STATIC=$(echo "$GEN" | jq -c '.static')
RUNTIME=null
PASSED=false

while : ; do
  if [ "$(echo "$STATIC" | jq -r '.ok // false')" = "true" ] && [ -n "$TESTS" ] && [ -f "$TESTS" ]; then
    RUNTIME=$("$S/scripts/sandbox_run.sh" "$IMPL" "$TESTS")
    [ "$(echo "$RUNTIME" | jq -r '.passed // false')" = "true" ] && PASSED=true
  elif [ "$(echo "$STATIC" | jq -r '.ok // false')" = "true" ]; then
    PASSED=true
  fi

  [ "$PASSED" = "true" ] && break
  [ "$attempt" -ge "$ROUNDS" ] && break

  {
    echo "Static findings: $(echo "$STATIC" | jq -r '.findings | join("; ")')"
    if [ "$RUNTIME" != "null" ]; then
      echo "Runtime failure:"
      echo "$RUNTIME" | jq -r '.stderr // ""' | tail -30
      echo "$RUNTIME" | jq -r '.stdout // ""' | tail -30
    fi
  } > "$FEED"
  attempt=$((attempt + 1))
  GEN=$(gen "$FEED")
  if ! echo "$GEN" | jq -e '.ok == true' >/dev/null 2>&1; then
    jq -cn --arg e "$(echo "$GEN" | head -c 300)" --argjson a "$attempt" \
      '{ok:false,error:("repair generation failed: "+$e),attempts:$a}'
    exit 1
  fi
  echo "$GEN" | jq -r '.code' > "$IMPL" 2>/dev/null
  STATIC=$(echo "$GEN" | jq -c '.static')
  RUNTIME=null
done

jq -n --arg task "$TASK" --arg model "$MODEL" --argjson attempts "$attempt" \
      --argjson passed "$PASSED" --arg impl "$IMPL" \
      --argjson static "$STATIC" --argjson runtime "$RUNTIME" \
      --rawfile code "$IMPL" \
      '{ok:true,task:$task,model:$model,attempts:$attempts,passed:$passed,
        implementation_path:$impl,static:$static,runtime:$runtime,code:$code,
        limits:["static checks are heuristic, not a proof",
                "sandbox denies network and home reads, confines writes; /etc readable",
                "sandbox-exec is deprecated by Apple: hardening, not a formal guarantee"]}' \
  | tee "$REPORT"

rm -f "$FEED"
