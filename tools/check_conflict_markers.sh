#!/usr/bin/env bash
# Refuses merge-conflict markers left in tracked text files (10.0, 10-802).
#
# A file fails when it has a line that starts with seven <, seven > or seven |
# followed by a space or the end of the line, or a line of exactly seven =
# in a file that also has one of those. A ======= line on its own (a Markdown
# heading underline) is fine.
#
# Usage:
#   tools/check_conflict_markers.sh                 the tracked files as they are now
#   tools/check_conflict_markers.sh --staged        what's staged for the next commit (the pre-commit hook)
#   tools/check_conflict_markers.sh --rev COMMIT    the files of a commit (the pre-push hook)
#
# A file that has to show the markers as they are (a document about merging)
# goes in tools/conflict_markers_ok.txt, one path or git pathspec a line.
# Exits 1 and lists file:line for every marker found.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2

mode=(); label="tracked files"
case "${1:-}" in
  --staged) mode=(--cached); label="staged files" ;;
  --rev) [[ -n "${2:-}" ]] || { echo "usage: $0 [--staged | --rev COMMIT]" >&2; exit 2; }
         mode=("$2"); label="files of ${2:0:12}" ;;
  "") ;;
  *) echo "usage: $0 [--staged | --rev COMMIT]" >&2; exit 2 ;;
esac

skip=()
if [[ -f tools/conflict_markers_ok.txt ]]; then
  while IFS= read -r line; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    skip+=(":(exclude)$line")
  done < tools/conflict_markers_ok.txt
fi

lt='<<<<<<<'; gt='>>>>>>>'; eq='======='
cr=$'\r'
side="^(${lt}|${gt}|[|]{7})( |${cr}?\$)"
# -I skips binary files; the pathspec "." with the exclusions keeps the rest.
files="$(git grep -lI -E -e "$side" "${mode[@]}" -- . "${skip[@]}" 2>/dev/null)"
[[ -z "$files" ]] && exit 0
rev=""; [[ ${#mode[@]} -eq 1 && "${mode[0]}" != --cached ]] && rev="${mode[0]}:"
echo "Merge-conflict markers in the $label (resolve them, then commit):"
while IFS= read -r f; do
  # In those files the ======= lines belong to the same conflicts.
  git grep -nI -E -e "$side" -e "^${eq}${cr}?\$" "${mode[@]}" -- "${f#"$rev"}" | while IFS= read -r line; do echo "  ${line#"$rev"}"; done
done <<< "$files"
exit 1
