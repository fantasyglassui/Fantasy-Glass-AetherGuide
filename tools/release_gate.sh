#!/usr/bin/env bash
# Release gate (5.0 #150): runs every test and check a release needs, the same
# as .github/workflows/release.yml does before it packages, and prints one
# line at the end: RELEASE GATE: PASS or RELEASE GATE: FAIL (with what failed).
# Usage: bash tools/release_gate.sh [-v]   (-v shows each step's full output)
set -u
cd "$(dirname "$0")/.."
verbose=0; [[ "${1:-}" == "-v" ]] && verbose=1
failed=()
log="$(mktemp)"; trap 'rm -f "$log"' EXIT

step() {
  local name="$1"; shift
  printf '%-40s' "$name"
  if "$@" >"$log" 2>&1; then
    echo "ok"
  else
    echo "FAILED"; failed+=("$name")
    [[ $verbose -eq 0 ]] && grep -E "FAIL|MISSING|UNLISTED|STALE|BAD|DATA SOURCE|error" "$log" | head -20
  fi
  [[ $verbose -eq 1 ]] && cat "$log"
  return 0
}

for tool in lua5.1 luac5.1 python3; do
  command -v "$tool" >/dev/null || failed+=("$tool is not installed")
done

# 10.0 (10-803): for a release (and the release dry run) the load time must be
# compared with the last release measured on this machine (tests/perf_compare_test.lua);
# falling back to the stored number would hide a slowdown, so it fails instead.
# The release jobs check out with every tag (fetch-depth: 0).
if [[ -n "${RELEASE_TAG:-}" ]]; then
  export AG_PERF_STRICT=1
  command -v git >/dev/null || failed+=("git is not installed (the load-time check needs it)")
fi

if [[ ${#failed[@]} -eq 0 ]]; then
  step "Version matches the tag" python3 tools/version_check.py "${RELEASE_TAG:-}"
  step "Release certification (docs/*-CERTIFICATION.md)" python3 tools/certification_check.py "${RELEASE_TAG:-}"
  step "Syntax, TOC and data checks" bash tests/check.sh luac5.1
  step "Engine tests and starter routes" bash tests/run_all.sh
  if command -v node >/dev/null; then
    step "Download service tests" node --test worker/test/worker.test.mjs
  else
    echo "Download service tests                  skipped (no node)"
  fi
fi

if [[ ${#failed[@]} -eq 0 ]]; then
  echo "RELEASE GATE: PASS"
  exit 0
fi
echo "RELEASE GATE: FAIL ($(IFS=';'; echo "${failed[*]}"))"
exit 1
