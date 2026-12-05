#!/bin/bash
# sandbox_run.sh — execute generated Python inside sandbox-exec.
# usage: sandbox_run.sh <impl.py> <tests.py>
# Prints JSON: {ran,passed,rc,stdout,stderr}
# Profile: allow default; deny network; deny writes except the work dir;
#          deny reads of the entire home directory.
set -uo pipefail

IMPL="${1:-}"; TESTS="${2:-}"
WORK="/private/tmp/ai-studio-cv-run"
SANDBOX="/usr/bin/sandbox-exec"
PY="/opt/homebrew/bin/python3"

fail() { jq -cn --arg e "$1" '{ran:false,passed:false,rc:null,stdout:"",stderr:$e}'; exit 0; }
[ -f "$IMPL" ] || fail "impl missing"
[ -f "$TESTS" ] || fail "tests missing"

rm -rf "$WORK"; mkdir -p "$WORK" || fail "workdir"
cp "$IMPL" "$WORK/impl.py" || fail "copy impl"
{
  printf 'import importlib.util\n'
  printf 'spec = importlib.util.spec_from_file_location("impl", "%s/impl.py")\n' "$WORK"
  printf 'm = importlib.util.module_from_spec(spec)\n'
  printf 'spec.loader.exec_module(m)\n'
  printf 'globals().update({k: v for k, v in vars(m).items() if not k.startswith("__")})\n'
  cat "$TESTS"
  printf '\nprint("TESTS_PASS")\n'
} > "$WORK/run_tests.py" || fail "write runner"

PROFILE="(version 1)(allow default)(deny network*)(deny file-write*)(allow file-write* (subpath \"$WORK\"))(deny file-read* (subpath \"/Users/abhijeetmiskin\"))"

OUT=$(cd "$WORK" && env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$WORK" \
      "$SANDBOX" -p "$PROFILE" "$PY" -I run_tests.py 2>"$WORK/.err")
RC=$?
ERR=$(tail -20 "$WORK/.err" 2>/dev/null)
PASSED=false
[ "$RC" -eq 0 ] && echo "$OUT" | grep -q TESTS_PASS && PASSED=true

jq -cn --argjson ran true --argjson passed "$PASSED" --argjson rc "$RC" \
  --arg out "${OUT: -2000}" --arg err "$ERR" \
  '{ran:$ran,passed:$passed,rc:$rc,stdout:$out,stderr:$err}'

rm -rf "$WORK"
