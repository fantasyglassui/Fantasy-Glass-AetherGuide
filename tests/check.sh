#!/usr/bin/env bash
# Checks that every Lua file compiles, every file a TOC lists exists,
# and every Lua file is listed in some TOC.
# Usage: tests/check.sh [LUAC]   (default: luac5.1)
set -u
LUAC="${1:-luac5.1}"
cd "$(dirname "$0")/.."
fail=0

while IFS= read -r f; do
  if ! "$LUAC" -p "$f"; then fail=1; fi
done < <(git ls-files '*.lua')

listed=""
while IFS= read -r toc; do
  dir="$(dirname "$toc")"
  while IFS= read -r line; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    # Inline directives after the file name ("Locales/deDE.lua [AllowLoadTextLocale deDE]").
    line="${line%%[*}"; line="${line%"${line##*[![:space:]]}"}"
    path="$dir/$line"; path="${path#./}"
    if [[ ! -f "$path" ]]; then
      echo "MISSING: $toc lists $line, which doesn't exist"; fail=1
    fi
    listed+="$path"$'\n'
  done < "$toc"
done < <(git ls-files '*.toc')

while IFS= read -r f; do
  if ! grep -qxF "$f" <<< "$listed"; then
    echo "UNLISTED: $f isn't in any TOC, so WoW won't load it"; fail=1
  fi
done < <(git ls-files '*.lua' | grep -v '^tests/' | grep -v '^tools/' | grep -v '^site-src/' | grep -v '^worker/')

# The dependency map (tools/depgraph.py): no new missing names, and nothing
# read while loading before the file that defines it has loaded.
if ! python3 tools/depgraph.py --check; then fail=1; fi
# Text on screen that skips the translations (5.0 #131): no file may add more
# than tools/untranslated_known.txt allows.
if ! python3 tools/untranslated.py --check > /tmp/ag_untr_$$.txt; then cat /tmp/ag_untr_$$.txt; fail=1; fi
rm -f /tmp/ag_untr_$$.txt
# SavedShapes.lua (6.0 final #37) must match what a real session saves now.
sv="$(mktemp)"; shapes="$(mktemp)"
if lua5.1 tools/make_sv_fixture.lua tests > "$sv" 2>/dev/null && lua5.1 tools/make_sv_shapes.lua tests/fixtures/sv_5_0.lua tests/fixtures/shapes_11_0_remastered.lua "$sv" > "$shapes"; then
  if ! cmp -s "$shapes" SavedShapes.lua; then
    echo "STALE: SavedShapes.lua doesn't match what AetherGuide saves now. Run: lua5.1 tools/make_sv_fixture.lua tests > /tmp/sv.lua && lua5.1 tools/make_sv_shapes.lua tests/fixtures/sv_5_0.lua tests/fixtures/shapes_11_0_remastered.lua /tmp/sv.lua > SavedShapes.lua"; fail=1
  fi
else
  echo "FAIL: couldn't make the saved data shapes"; fail=1
fi
rm -f "$sv" "$shapes"
# Short labels whose translation is far longer can spill out of buttons (5.0 #134).
if ! python3 tools/locale_lengths.py --check > /tmp/ag_len_$$.txt; then cat /tmp/ag_len_$$.txt; fail=1; fi
rm -f /tmp/ag_len_$$.txt

# Translations keep English's format specifiers, in order (6.0 final #33).
if ! python3 tools/check_locale_formats.py > /tmp/ag_fmt_$$.txt; then cat /tmp/ag_fmt_$$.txt; fail=1; fi
rm -f /tmp/ag_fmt_$$.txt

# The 6.0 panels, settings and lines read and look alike (6.0 final #31).
if ! python3 tools/check_interface.py; then fail=1; fi

# The Roadmap page is built from site-src/roadmap/roadmap.json.
if command -v python3 >/dev/null && ! python3 site-src/roadmap/build.py --check >/dev/null; then
  echo "STALE: site/roadmap/index.html doesn't match roadmap.json; run python3 site-src/roadmap/build.py"; fail=1
fi
# The Changelog page is built from CHANGELOG.md (and site-src/changelog/notes).
if command -v python3 >/dev/null && ! python3 site-src/changelog/build.py --check >/dev/null; then
  echo "STALE: site/changelog/index.html doesn't match CHANGELOG.md; run python3 site-src/changelog/build.py"; fail=1
fi
# Every website page shares site/site.css (website redesign).
if command -v python3 >/dev/null && ! python3 tests/site_style_test.py >/dev/null; then
  echo "SITE: a page doesn't use the shared look; run python3 tests/site_style_test.py"; fail=1
fi
# The website as a visitor sees it (skipped without playwright and Chrome).
if command -v python3 >/dev/null && ! python3 tests/site_render_test.py >/dev/null 2>&1; then
  echo "SITE: a page looks wrong in the browser; run python3 tests/site_render_test.py"; fail=1
fi
# The Patch check page is built from site-src/patch/patch.json.
# The Community guides library page and CommunityLibrary.lua (8.0, 8149).
if command -v python3 >/dev/null && ! python3 site-src/community/build.py --check >/dev/null; then
  echo "STALE: site/community/ or CommunityLibrary.lua doesn't match guides.json; run python3 site-src/community/build.py"; fail=1
fi
if command -v python3 >/dev/null && ! python3 tests/community_build_test.py >/dev/null 2>&1; then
  echo "FAIL: python3 tests/community_build_test.py"; fail=1
fi
# The quest facts builder reads QuestieDB as text (8.1, tools/quest_facts.py).
if command -v python3 >/dev/null && ! python3 tests/quest_facts_test.py >/dev/null 2>&1; then
  echo "FAIL: python3 tests/quest_facts_test.py"; fail=1
fi
if command -v python3 >/dev/null && ! python3 site-src/patch/build.py --check >/dev/null; then
  echo "STALE: site/patch/index.html doesn't match patch.json; run python3 site-src/patch/build.py"; fail=1
fi

if command -v python3 >/dev/null && ! python3 tools/build_modules.py --check; then
  echo "STALE: Modules/ doesn't match the data folders; run python3 tools/build_modules.py"; fail=1
fi

# Data sources (5.0 #147): every data file has a known source, and
# docs/DATA_SOURCES.md is up to date.
if command -v python3 >/dev/null && ! python3 tools/data_sources.py --check; then fail=1; fi

# Tooltips: SetText(text, r, g, b, a, wrap). A true/false alpha errors in game.
if command -v python3 >/dev/null && ! python3 tools/check_settext.py >/dev/null; then
  echo "BAD: SetText with true/false as alpha; run python3 tools/check_settext.py"; fail=1
fi

# Events: Forever's client lacks some classic events, and registering a missing
# one is an error. Register through AetherGuide.SafeRegister(frame, event).
if grep -rnE "[A-Za-z_][A-Za-z0-9_]*:RegisterEvent\(" --include=*.lua . | grep -v "^./tests/" | grep -vE "function [A-Za-z_.]+:RegisterEvent|^[^:]+:[0-9]+:[[:space:]]*--"; then
  echo "BAD: direct RegisterEvent; use AetherGuide.SafeRegister(frame, event)"; fail=1
fi

# The same for a pcall'd RegisterEvent and a direct RegisterUnitEvent (use
# AetherGuide.SafeRegisterUnit). Registry.lua defines both.
if grep -rnE "pcall\([A-Za-z_.]+\.Register(Unit)?Event[,)]|[A-Za-z_][A-Za-z0-9_]*:RegisterUnitEvent\(" --include=*.lua . | grep -v "^./tests/" | grep -v "^./Registry.lua:" | grep -vE "^[^:]+:[0-9]+:[[:space:]]*--"; then
  echo "BAD: pcall'd RegisterEvent or direct RegisterUnitEvent; use AetherGuide.SafeRegister / SafeRegisterUnit"; fail=1
fi

# "Plain and Plain(x) or x" hands back the secret value when Plain gives nil.
if grep -rnE "Plain and [A-Za-z]+\.Plain\(" --include=*.lua . | grep -v "^./tests/"; then
  echo "BAD: 'Plain and Plain(x) or x' leaks secret values; call Engine.Plain(x) alone"; fail=1
fi

# 10.0 (10-802): no merge-conflict markers in any tracked file; the merge tool
# and the hooks that refuse them.
if ! bash tools/check_conflict_markers.sh; then fail=1; fi
if command -v python3 >/dev/null; then
  for t in conflict_markers merge_branch workflow_tools; do
    if ! python3 "tests/${t}_test.py" > /tmp/ag_t_$$.txt 2>&1; then
      grep FAIL /tmp/ag_t_$$.txt; echo "FAIL: python3 tests/${t}_test.py"; fail=1
    fi
  done
  rm -f /tmp/ag_t_$$.txt
  # 10.0 (10-801): the release dry run sets up the same tools as the release.
  if ! python3 tools/workflow_tools.py >/dev/null; then python3 tools/workflow_tools.py; fail=1; fi
fi

if [[ $fail -eq 0 ]]; then echo "All checks passed."; fi
exit $fail
