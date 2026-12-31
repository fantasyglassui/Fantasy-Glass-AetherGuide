#!/usr/bin/env bash
# Merge a branch into the current one, resolving the conflicts that come up on
# every merge of feature branches, and never committing a conflict marker
# (10.0, 10-802).
#
# Usage (in the worktree of the branch to merge into, with nothing uncommitted):
#   tools/merge_branch.sh BRANCH       merge BRANCH
#   tools/merge_branch.sh --continue   after resolving what it left by hand
#   tools/merge_branch.sh --abort      give the merge up (git merge --abort)
#
# What it does:
#  1. git merge --no-commit BRANCH.
#  2. Conflicts it knows how to settle:
#     - Locales/*.lua: both sides' new strings kept, each block closed with
#       "})" (tools/merge_locales.py works from git's three versions of the
#       file, not from the text between the markers);
#     - *.toc: ours plus the files theirs added (tools/merge_locales.py --toc);
#     - generated files (SavedShapes.lua, TranslationCounts.lua, the review
#       sheets translations/*.csv, Modules/, site/...):
#       ours is taken, then they're made again in step 3.
#     Anything else is left for you: edit it, git add it, and run --continue.
#  3. Drops a string line that both sides added (git can merge those
#     without a conflict, leaving it twice), then makes the generated files again from the merged sources: SavedShapes.lua,
#     TranslationCounts.lua, translations/*.csv (tools/translations.py export:
#     import a reviewer's sheet before merging), Modules/ and every site page
#     whose builder says it's out of date.
#  4. Refuses to commit while any file is unmerged, any merge-conflict marker
#     is left in a tracked file (tools/check_conflict_markers.sh) or a changed
#     Lua file doesn't compile. Otherwise commits "Merge BRANCH into CURRENT"
#     with your own git name and email.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
LUAC="${LUAC:-luac5.1}"; LUA="${LUA:-lua5.1}"
gitdir="$(git rev-parse --git-dir)"

say() { echo "merge_branch: $*"; }

case "${1:-}" in
  "" ) echo "usage: tools/merge_branch.sh BRANCH | --continue | --abort" >&2; exit 2 ;;
  --abort ) git merge --abort; exit $? ;;
  --continue )
    [[ -f "$gitdir/MERGE_HEAD" ]] || { say "no merge in progress"; exit 2; }
    branch="$(cat "$gitdir/AG_MERGE_BRANCH" 2>/dev/null || git rev-parse --short MERGE_HEAD)" ;;
  * )
    branch="$1"
    git rev-parse --verify -q "$branch^{commit}" >/dev/null || { say "no branch or commit called $branch"; exit 2; }
    [[ -f "$gitdir/MERGE_HEAD" ]] && { say "a merge is already in progress: --continue or --abort"; exit 2; }
    if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
      say "commit or stash your changes first"; exit 2
    fi
    echo "$branch" > "$gitdir/AG_MERGE_BRANCH"
    git merge --no-commit --no-ff "$branch" >/dev/null 2>&1
    if [[ ! -f "$gitdir/MERGE_HEAD" ]]; then
      rm -f "$gitdir/AG_MERGE_BRANCH"
      say "nothing to merge ($branch is already in $(git rev-parse --abbrev-ref HEAD))"; exit 0
    fi
    # Step 2: the conflicts with a known answer.
    while IFS= read -r f; do
      [[ -z "$f" ]] && continue
      case "$f" in
        Locales/*.lua)
          python3 tools/merge_locales.py "$f" && git add -- "$f" ;;
        *.toc)
          python3 tools/merge_locales.py --toc "$f" && git add -- "$f" ;;
        SavedShapes.lua|TranslationCounts.lua|translations/*.csv|site/*|Modules/*)
          git checkout --ours -- "$f" 2>/dev/null && git add -- "$f" && say "$f: ours for now, made again below" ;;
        *) say "$f: resolve by hand, git add it, then run tools/merge_branch.sh --continue" ;;
      esac
    done < <(git diff --name-only --diff-filter=U)
    ;;
esac

current="$(git rev-parse --abbrev-ref HEAD)"
problems=0
unmerged="$(git diff --name-only --diff-filter=U)"
if [[ -n "$unmerged" ]]; then
  say "still unmerged:"; sed 's/^/  /' <<< "$unmerged"; problems=1
fi

# Step 3: generated files, from the merged sources (only once nothing is unmerged:
# the generators load the Lua files).
if [[ $problems -eq 0 ]]; then
  # A string both branches added, merged by git without a conflict, is there twice.
  while IFS= read -r f; do
    [[ -f "$f" ]] && python3 tools/merge_locales.py --dedupe "$f"
  done < <(git diff --cached --name-only HEAD -- 'Locales/*.lua')
  if [[ -f tools/make_sv_fixture.lua && -f tools/make_sv_shapes.lua ]] && command -v "$LUA" >/dev/null; then
    sv="$(mktemp)"
    if "$LUA" tools/make_sv_fixture.lua tests > "$sv" 2>/dev/null \
        && "$LUA" tools/make_sv_shapes.lua tests/fixtures/sv_5_0.lua tests/fixtures/shapes_11_0_remastered.lua "$sv" > "$sv.shapes"; then
      cmp -s "$sv.shapes" SavedShapes.lua || { cp "$sv.shapes" SavedShapes.lua; say "SavedShapes.lua made again"; }
    else
      say "couldn't make SavedShapes.lua (see tests/check.sh)"; problems=1
    fi
    rm -f "$sv" "$sv.shapes"
  fi
  if [[ -f tools/translations.py ]]; then
    # The review sheets come from the language files and translations/reviewed.json.
    python3 tools/translations.py export >/dev/null 2>&1 || { say "couldn't make translations/*.csv"; problems=1; }
    if ! python3 tools/translations.py counts --check >/dev/null 2>&1; then
      python3 tools/translations.py counts >/dev/null && say "TranslationCounts.lua made again"
    fi
  fi
  if [[ -f tools/build_modules.py ]] && ! python3 tools/build_modules.py --check >/dev/null 2>&1; then
    python3 tools/build_modules.py >/dev/null && say "Modules/ made again"
  fi
  for b in site-src/*/build.py; do
    [[ -f "$b" ]] || continue
    grep -q -- "--check" "$b" || continue
    if ! python3 "$b" --check >/dev/null 2>&1; then
      python3 "$b" >/dev/null && say "${b%/build.py} page made again"
    fi
  done
  git add -u
fi

# Step 4: nothing half-merged gets committed.
if ! bash tools/check_conflict_markers.sh; then problems=1; fi
if command -v "$LUAC" >/dev/null; then
  while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    "$LUAC" -p "$f" || { say "$f doesn't compile"; problems=1; }
  done < <(git diff --cached --name-only HEAD -- '*.lua')
fi
if [[ $problems -ne 0 ]]; then
  say "not committed. Fix the above, git add the files, then run tools/merge_branch.sh --continue (or --abort)."
  exit 1
fi
git commit -q --no-edit -m "Merge $branch into $current" || { say "git commit failed"; exit 1; }
rm -f "$gitdir/AG_MERGE_BRANCH"
say "merged $branch into $current: $(git log --oneline -1)"
