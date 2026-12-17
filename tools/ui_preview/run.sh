#!/usr/bin/env bash
# Offline preview of the Modern Glass dashboard and tracker: dump the frames
# (preview.lua), draw them (render.py). A dev tool; tools/ is not packaged.
#
#   bash tools/ui_preview/run.sh [OUTDIR] [--bg IMAGE]
#
# OUTDIR defaults to /tmp/glass_preview/now. AG_PACKS=<campaign worktree>
# lists the campaign's guides as installed (read only). --bg puts a picture
# (a screenshot of the game) behind the tracker, blurred.
set -eu
cd "$(dirname "$0")/../.."
out="${1:-/tmp/glass_preview/now}"
bg=""
if [[ "${2:-}" == "--bg" ]]; then bg="${3:-}"; fi
lua5.1 tools/ui_preview/preview.lua "$out/dump" | grep -v '^|c' || true
if [[ -n "$bg" ]]; then
  python3 tools/ui_preview/render.py all "$out/dump" "$out" --bg-tracker "$bg"
else
  python3 tools/ui_preview/render.py all "$out/dump" "$out"
fi
