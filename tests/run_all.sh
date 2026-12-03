#!/usr/bin/env bash
# Runs every Lua test file (tests/*_test.lua) and the starter route simulator.
# Usage: bash tests/run_all.sh
set -u
cd "$(dirname "$0")/.."
fail=0
for t in tests/*_test.lua; do
  echo "== $t"
  out="$(lua5.1 "$t" 2>&1)"; code=$?
  echo "$out" | grep -E "^  FAIL|^[0-9]+ passed, "
  [[ $code -ne 0 ]] && { echo "FAILED: $t"; fail=1; }
done
echo "== tests/simulate.lua"
out="$(lua5.1 tests/simulate.lua 2>&1)"; code=$?
echo "$out" | tail -1
[[ $code -ne 0 ]] && fail=1
exit $fail
