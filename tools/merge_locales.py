#!/usr/bin/env python3
"""Resolve a merge conflict in a language file (Locales/*.lua) or a TOC (10.0, 10-802).

Two branches that each add strings append a block to every language file:

    Engine:RegisterLocale("deDE", {
        ["New text"] = "Neuer Text",
    })

and git can't tell which of the two blocks goes first, so the files conflict.
Cutting the markers out by hand has gone wrong before: the first block lost
its closing "})" and the file stopped loading. This works from git's three
versions of the file instead (the common base, ours and theirs), never from
the text between the markers:

- ours is kept as it is, with what theirs changed applied to it, string by
  string: a string theirs added (and ours doesn't have) goes into a new block
  of its own at the end, opened and closed like every other block, with the
  comments theirs wrote next to it; a translation theirs changed (and ours
  left alone) is changed; a string theirs removed (and ours left alone) goes.
- a string both sides changed to something different is a real conflict: the
  file is left as it is and the command fails.

    python3 tools/merge_locales.py Locales/deDE.lua [more files]   # during a merge
    python3 tools/merge_locales.py --toc AetherGuide.toc            # TOC: ours plus theirs' new lines
    python3 tools/merge_locales.py --dedupe Locales/enUS.lua        # drop a string line repeated exactly

Writes each file it resolves and prints one line for it; exits 1 if any file
couldn't be resolved.
"""
import difflib
import re
import subprocess
import sys

ENTRY = re.compile(r'^\s*\[("(?:[^"\\]|\\.)*")\]\s*=')
OPEN = re.compile(r'^\s*[A-Za-z_][A-Za-z0-9_.:]*RegisterLocale\(')
CLOSE = re.compile(r'^\s*\}\)\s*$')


def stage(n, path):
    """Stage n (1 base, 2 ours, 3 theirs) of a conflicted file, as lines; [] when that side has none."""
    r = subprocess.run(["git", "show", f":{n}:{path}"], capture_output=True)
    if r.returncode != 0:
        return []
    return r.stdout.decode("utf-8").splitlines(keepends=True)


def entries(lines):
    """{key: line} for the string lines (the first line for a key used twice)."""
    out = {}
    for line in lines:
        m = ENTRY.match(line)
        if m and m.group(1) not in out:
            out[m.group(1)] = line
    return out


def added_runs(base, theirs):
    """The lines theirs added to base, in runs (each run a list of lines)."""
    runs = []
    for op, _, _, j1, j2 in difflib.SequenceMatcher(None, base, theirs, autojunk=False).get_opcodes():
        if op in ("insert", "replace"):
            runs.append(theirs[j1:j2])
    return runs


def merge_locale(base, ours, theirs):
    """The merged file (a list of lines) or raises ValueError with the conflicting keys."""
    b, o, t = entries(base), entries(ours), entries(theirs)
    clash = [k for k in b if k in o and k in t and o[k] != b[k] and t[k] != b[k] and o[k] != t[k]]
    if clash:
        raise ValueError("both sides changed " + ", ".join(sorted(set(clash))[:5]))
    # A string both sides added: ours' translation stays (say so).
    for k in t:
        if k not in b and k in o and o[k].strip() != t[k].strip():
            print(f"  note: both sides added {k}; kept ours: {o[k].strip()}")
    changed = {k: t[k] for k in b if k in t and t[k] != b[k] and o.get(k) == b[k]}
    removed = {k for k in b if k not in t and o.get(k) == b[k]}
    out = []
    for line in ours:
        m = ENTRY.match(line)
        if m and m.group(1) in removed:
            continue
        if m and m.group(1) in changed:
            line = changed[m.group(1)]
        out.append(line)
    # Theirs' new strings (and their comments), in theirs' order, in one new block.
    new = []
    for run in added_runs(base, theirs):
        for line in run:
            m = ENTRY.match(line)
            if m:
                if m.group(1) not in b and m.group(1) not in o:
                    new.append(line)
            elif line.strip().startswith("--") and line not in ours:
                new.append(line)
    while new and not ENTRY.match(new[-1]):
        new.pop()                      # a comment with no string after it stays out
    if new:
        opener = next((line for line in ours if OPEN.match(line)), None)
        if opener is None:
            raise ValueError("ours has no RegisterLocale block to copy")
        if out and not out[-1].endswith("\n"):
            out[-1] += "\n"
        if out and out[-1].strip():
            out.append("\n")
        out += [opener] + new + ["})\n"]
    return out


def merge_toc(base, ours, theirs):
    """Ours, then theirs' new lines that ours doesn't have, where theirs put them (after the line before them)."""
    out = list(ours)
    have = set(line.rstrip("\r\n") for line in ours)
    for op, _, _, j1, j2 in difflib.SequenceMatcher(None, base, theirs, autojunk=False).get_opcodes():
        if op not in ("insert", "replace"):
            continue
        anchor = theirs[j1 - 1].rstrip("\r\n") if j1 > 0 else None
        at = len(out)
        if anchor is not None:
            for i in range(len(out) - 1, -1, -1):
                if out[i].rstrip("\r\n") == anchor:
                    at = i + 1
                    break
        for line in theirs[j1:j2]:
            if line.rstrip("\r\n") in have:
                continue
            out.insert(at, line if line.endswith("\n") else line + "\n")
            have.add(line.rstrip("\r\n"))
            at += 1
    # A file theirs took out of the TOC goes (blank lines and comments stay).
    removed = set(line.rstrip("\r\n") for line in base) - set(line.rstrip("\r\n") for line in theirs)
    removed = {x for x in removed if x.strip() and not x.startswith("#")}
    return [line for line in out if line.rstrip("\r\n") not in removed]


def dedupe(lines):
    """Drops a string line that repeats an earlier one exactly (key and text): two
    branches that both added it, merged by git without a conflict."""
    seen, out, dropped = set(), [], []
    for line in lines:
        m = ENTRY.match(line)
        if m:
            if line.strip() in seen:
                dropped.append(m.group(1))
                continue
            seen.add(line.strip())
        out.append(line)
    return out, dropped


def main(argv):
    if argv[:1] == ["--dedupe"]:
        for path in argv[1:]:
            with open(path, encoding="utf-8", newline="") as f:
                lines, dropped = dedupe(f.read().splitlines(keepends=True))
            if dropped:
                with open(path, "w", encoding="utf-8", newline="") as f:
                    f.write("".join(lines))
                print(f"{path}: {len(dropped)} repeated strings dropped ({', '.join(dropped[:3])})")
        return 0
    toc = "--toc" in argv
    paths = [a for a in argv if a != "--toc"]
    if not paths:
        print(__doc__.strip().splitlines()[0])
        return 2
    bad = 0
    for path in paths:
        base, ours, theirs = stage(1, path), stage(2, path), stage(3, path)
        if not ours or not theirs:
            print(f"{path}: not a conflict with both sides (resolve by hand)")
            bad = 1
            continue
        try:
            merged = merge_toc(base, ours, theirs) if toc else merge_locale(base, ours, theirs)
        except ValueError as err:
            print(f"{path}: {err} (resolve by hand)")
            bad = 1
            continue
        with open(path, "w", encoding="utf-8", newline="") as f:
            f.write("".join(merged))
        print(f"{path}: resolved ({len(merged)} lines)")
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
