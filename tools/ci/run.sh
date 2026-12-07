#!/usr/bin/env bash
set -u
name="$1"
shift
log="$(mktemp)"
echo "==> $name: $*"
"$@" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
report="$(grep -o "SMOKE_REPORT .*" "$log" | tail -n 1)"
if [ -n "$report" ]; then
  printf '::notice title=%s report::%s\n' "$name" "$report"
fi
if [ "$code" -ne 0 ]; then
  esc() { python3 -c 'import sys
d=sys.stdin.read()
d=d.replace("%","%25").replace("\r","%0D").replace("\n","%0A")
sys.stdout.write(d)' 2>/dev/null || sed -e 's/%/%25/g' | awk '{printf "%s%%0A", $0}'; }
  matches="$(grep -nE "error|Error|ERROR|FAILED|Failed|failed|Exception|\[E\]|: e:|warning:.*\[-W" "$log" | grep -vE "^\s*$" | head -n 160)"
  if [ -n "$matches" ]; then
    printf '::error title=%s matches::%s\n' "$name" "$(printf '%s' "$matches" | esc)"
  fi
  ctx="$(grep -nE -A24 "EXCEPTION CAUGHT|Expected:|Error: |error •|: error:|FAILURE:|What went wrong" "$log" | head -n 120)"
  if [ -n "$ctx" ]; then
    printf '::error title=%s context::%s\n' "$name" "$(printf '%s' "$ctx" | esc)"
  fi
  printf '::error title=%s tail::%s\n' "$name" "$(tail -n 140 "$log" | esc)"
fi
rm -f "$log"
exit "$code"
