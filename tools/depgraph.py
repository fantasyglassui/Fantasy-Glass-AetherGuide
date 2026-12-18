"""The add-on's dependency map (5.0 phase 1): which file uses what another
file defines on the AetherGuide table, and what that shows.

    python3 tools/depgraph.py                 writes docs/DEPENDENCIES.md
    python3 tools/depgraph.py --check         fails on new problems (see below)

What it finds:
  missing     a name used as AetherGuide.X / AetherGuide:X(...) that no file
              defines (a typo, or a feature that was removed)
  early       a file uses, while it loads (outside any function), a name a
              later file in the TOC defines: it gets nil
  loops       groups of files that use each other in a circle (allowed at
              run time, but each one makes the code harder to change)
  twice       a function defined in two files (the later one replaces the
              first everywhere, which is how 5.0's first Guard hid the old one)
  unused      names defined but used nowhere, not even in the campaign or the
              tests (dead code, or a hook for packs; listed, not a failure)

--check fails when a missing or early name appears that isn't in
tools/depgraph_known.txt (names looked at and kept, one per line).

Each file's aliases for the AetherGuide table are found by their
`local X = AetherGuide` (or `= Engine`, `= E`) lines.
"""
import collections
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KNOWN = ROOT / "tools" / "depgraph_known.txt"
OUT = ROOT / "docs" / "DEPENDENCIES.md"

ALIAS = re.compile(r"\blocal\s+(\w+)\s*=\s*(?:_G\.)?AetherGuide\b(?![.:\[\w])")
ALIAS2 = re.compile(r"\blocal\s+(\w+)\s*=\s*(Engine|E)\b(?![.:\[\w])")
# A name some game client gives the table (AetherGuide.X = ... in another add-on) is out of scope.


def toc_files():
    out = []
    for line in (ROOT / "AetherGuide.toc").read_text(encoding="utf-8").splitlines():
        line = line.split("[", 1)[0].strip()  # without inline directives ([AllowLoadTextLocale deDE])
        if line and not line.startswith("#") and line.endswith(".lua"):
            out.append(line.replace("\\", "/"))
    return out


def strip_comments(src):
    src = re.sub(r"--\[(=*)\[.*?\]\1\]", "", src, flags=re.S)
    src = re.sub(r"--[^\n]*", "", src)
    return src


def aliases(src):
    names = {"AetherGuide"}
    names |= set(ALIAS.findall(src))
    for name, base in ALIAS2.findall(src):
        if base in names:
            names.add(name)
    return names


def scan(src):
    """(defined names, used names, names used at load time) for one file."""
    src = strip_comments(src)
    al = aliases(src)
    pat = "|".join(sorted(map(re.escape, al), key=len, reverse=True))
    defs = set(re.findall(rf"\bfunction\s+(?:{pat})[.:](\w+)\s*\(", src))
    defs |= set(re.findall(rf"(?<![\w.])(?:{pat})\.(\w+)\s*=(?!=)", src))
    # Several at once: "AetherGuide.A, AetherGuide.B = ..."
    for lhs in re.findall(rf"^[ \t]*((?:(?:{pat})\.\w+[ \t]*,[ \t]*)+(?:{pat})\.\w+)[ \t]*=(?!=)", src, re.M):
        defs |= set(re.findall(rf"(?:{pat})\.(\w+)", lhs))
    uses = set(re.findall(rf"(?<![\w.])(?:{pat})[.:](\w+)", src))
    # Load time: lines outside any function body. Lua's blocks are tracked by
    # counting function/do/then/repeat ... end on each line (good enough here).
    depth, early = 0, set()
    for line in src.splitlines():
        if depth == 0:
            for m in re.finditer(rf"(?<![\w.])(?:{pat})[.:](\w+)", line):
                before = line[:m.start()]
                if "function" in before:          # a definition or a function starting on this line
                    continue
                after = line[m.end():m.end() + 3]
                if re.match(r"\s*=[^=]", after):  # assigning, not reading
                    continue
                early.add(m.group(1))
        opens = len(re.findall(r"\bfunction\b|\bdo\b|\bthen\b|\brepeat\b", line)) \
            - len(re.findall(r"\belseif\b", line))
        closes = len(re.findall(r"\bend\b|\buntil\b", line))
        depth = max(0, depth + opens - closes)
    return defs, uses - defs, early


def main():
    files = [f for f in toc_files() if (ROOT / f).is_file() and not f.startswith("Locales/")]
    order = {f: i for i, f in enumerate(files)}
    defs_by, uses_by, early_by = {}, {}, {}
    for f in files:
        d, u, e = scan((ROOT / f).read_text(encoding="utf-8", errors="replace"))
        defs_by[f], uses_by[f], early_by[f] = d, u, e
    owner = {}
    fn_defs = collections.defaultdict(list)
    for f in files:
        src = strip_comments((ROOT / f).read_text(encoding="utf-8", errors="replace"))
        pat = "|".join(sorted(map(re.escape, aliases(src)), key=len, reverse=True))
        for n in set(re.findall(rf"^function\s+(?:{pat})[.:](\w+)\s*\(", src, re.M)):
            fn_defs[n].append(f)
        for n in defs_by[f]:
            owner.setdefault(n, f)                 # the first file (in load order) to define it
    # A later file that keeps the earlier function (local get = Engine.Name)
    # and calls it is wrapping it on purpose; only a plain replacement counts.
    def wraps(f, n):
        src = (ROOT / f).read_text(encoding="utf-8", errors="replace")
        pat = "|".join(sorted(map(re.escape, aliases(src)), key=len, reverse=True))
        return re.search(rf"=\s*(?:{pat})\.{n}\b(?!\s*\()", src) is not None
    twice = {}
    for n, fs in fn_defs.items():
        fs = sorted(fs, key=order.get)
        if len(fs) > 1 and not all(wraps(f, n) for f in fs[1:]):
            twice[n] = fs
    # Names the game, other add-ons or packs put on the table; tests and the campaign use some too.
    outside = ""
    for p in list((ROOT / "tests").glob("*.lua")):
        outside += p.read_text(encoding="utf-8", errors="replace")
    campaign = ROOT.parent / "packs-3.0"
    if campaign.is_dir():
        for p in campaign.rglob("*.lua"):
            if "/packs/" in str(p) or p.parent == campaign:
                outside += p.read_text(encoding="utf-8", errors="replace")[:200000]
    used_anywhere = set().union(*uses_by.values()) | set(re.findall(r"(?:AetherGuide|Engine)[.:](\w+)", outside))

    missing = collections.defaultdict(list)
    early = collections.defaultdict(list)
    edges = collections.defaultdict(set)
    for f in files:
        for n in uses_by[f]:
            if n not in owner:
                missing[n].append(f)
            else:
                edges[f].add(owner[n])
        for n in early_by[f]:
            o = owner.get(n)
            if o and order[o] > order[f] and n not in defs_by[f]:
                early[n].append(f"{f} (defined in {o})")
    unused = sorted(n for n, f in owner.items() if n not in used_anywhere and not n.isupper())

    # Loops: strongly connected groups (Tarjan).
    index, low, stack, on, sccs, counter = {}, {}, [], set(), [], [0]
    sys.setrecursionlimit(10000)

    def strong(v):
        index[v] = low[v] = counter[0]; counter[0] += 1; stack.append(v); on.add(v)
        for w in edges[v]:
            if w == v:
                continue
            if w not in index:
                strong(w); low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = stack.pop(); on.discard(w); comp.append(w)
                if w == v:
                    break
            if len(comp) > 1:
                sccs.append(sorted(comp, key=order.get))
    for f in files:
        if f not in index:
            strong(f)

    known = set()
    if KNOWN.is_file():
        known = {l.split("#")[0].strip() for l in KNOWN.read_text().splitlines()} - {""}
    new_missing = sorted(n for n in missing if f"missing {n}" not in known)
    new_early = sorted(n for n in early if f"early {n}" not in known)
    new_twice = sorted(n for n in twice if f"twice {n}" not in known)

    lines = ["# Dependency map", "",
             "Made by `python3 tools/depgraph.py`; don't edit by hand. What one file of the add-on uses from another, through the AetherGuide table.", "",
             f"- {len(files)} files, {len(owner)} names defined, {sum(len(e) for e in edges.values())} links between files.",
             f"- Missing names: {len(missing)} ({len(new_missing)} not looked at yet).",
             f"- Used while loading before they're defined: {len(early)} ({len(new_early)} not looked at yet).",
             f"- Functions defined in two files: {len(twice)} ({len(new_twice)} not looked at yet).",
             f"- Loops: {len(sccs)} groups of files that use each other.",
             f"- Unused names: {len(unused)}.", ""]
    lines += ["## Missing names", "", "Used but defined by no file. Each is either guarded (`if Engine.X then`) or a bug.", ""]
    lines += [f"- `{n}`: {', '.join(sorted(set(fs))[:4])}{' and more' if len(set(fs)) > 4 else ''}" + ("" if f"missing {n}" in known else " **(new)**") for n, fs in sorted(missing.items())] or ["None."]
    lines += ["", "## Used while loading, defined later", "", "Read outside any function in a file that loads before the one that defines it, so it's nil at that moment.", ""]
    lines += [f"- `{n}`: {'; '.join(fs[:3])}" + ("" if f"early {n}" in known else " **(new)**") for n, fs in sorted(early.items())] or ["None."]
    lines += ["", "## Defined in two files", "", "The file loaded later replaces the first file's function for everyone.", ""]
    lines += [f"- `{n}`: {', '.join(fs)}" + ("" if f"twice {n}" in known else " **(new)**") for n, fs in sorted(twice.items())] or ["None."]
    lines += ["", "## Loops", "", "Files that use each other in a circle. Not an error at run time, but each loop makes the files harder to change on their own.", ""]
    lines += [f"- {len(c)} files: {', '.join(c[:8])}{' ...' if len(c) > 8 else ''}" for c in sorted(sccs, key=len, reverse=True)] or ["None."]
    lines += ["", "## Unused names", "", "Defined but used by nothing in the add-on, the tests or the campaign: dead code, or a hook kept for packs.", ""]
    lines += [", ".join(f"`{n}`" for n in unused) or "None."]
    text = "\n".join(lines) + "\n"
    if "--check" in sys.argv:
        problems = [f"missing {n}: {', '.join(sorted(set(missing[n]))[:3])}" for n in new_missing] + \
                   [f"early {n}: {early[n][0]}" for n in new_early] + \
                   [f"twice {n}: {', '.join(twice[n])}" for n in new_twice]
        if problems:
            print("New dependency problems (fix them, or add the line to tools/depgraph_known.txt with why):")
            for p in problems:
                print("  " + p)
            sys.exit(1)
        print(f"Dependency map: no new problems ({len(files)} files, {len(sccs)} loops, {len(unused)} unused names).")
        return
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text(text, encoding="utf-8")
    print(f"Wrote {OUT.relative_to(ROOT)}: {len(missing)} missing, {len(early)} early, {len(sccs)} loops, {len(unused)} unused.")


if __name__ == "__main__":
    main()
