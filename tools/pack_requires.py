"""Data pack dependency manifests (9.0, 9288): checks that the reference
packs that go out together fit together, with the rule the game uses
(Modules.lua, Engine:PackRequirementProblem).

Each pack's TOC may say
    ## X-AetherGuide-Revision: 3
    ## X-AetherGuide-Requires: AetherGuide_NPC>=2, AetherGuide_QuestNames
A pack with no revision line counts as revision 0. A requirement that names
a pack that isn't there, or an older revision than it needs, is an
incompatible combination.

    python3 tools/pack_requires.py [--root DIR ...] [--json]

--root   a folder holding AetherGuide_*/ pack folders (default: the repo;
         give it more than once to check packs from several places together)
Exits 0 when every combination fits, 1 when one doesn't, 2 on a TOC whose
fields can't be read.
"""
import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
REQ = re.compile(r"^([A-Za-z0-9_]+)\s*(?:>=\s*(\d+))?$")


def parse_requires(text):
    """'A>=2, B' -> [('A', 2), ('B', 0)]; raises ValueError on a part it can't read."""
    out = []
    for part in (text or "").split(","):
        part = part.strip()
        if not part:
            continue
        m = REQ.match(part)
        if not m:
            raise ValueError("can't read '%s'" % part)
        out.append((m.group(1), int(m.group(2) or 0)))
    return out


def read_meta(toc):
    meta = {}
    for line in toc.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("##"):
            k, _, v = line[2:].partition(":")
            meta[k.strip()] = v.strip()
    return meta


def packs(roots):
    """{name: {"revision": n, "requires": [...], "toc": path}}"""
    out = {}
    for root in roots:
        for toc in sorted(pathlib.Path(root).glob("AetherGuide_*/AetherGuide_*.toc")):
            name = toc.stem
            if toc.parent.name != name:
                continue
            meta = read_meta(toc)
            rev = meta.get("X-AetherGuide-Revision", "0") or "0"
            if not rev.isdigit():
                raise ValueError("%s: X-AetherGuide-Revision must be a whole number, not '%s'" % (toc, rev))
            try:
                req = parse_requires(meta.get("X-AetherGuide-Requires"))
            except ValueError as e:
                raise ValueError("%s: X-AetherGuide-Requires: %s" % (toc, e))
            out[name] = {"revision": int(rev), "requires": req, "toc": str(toc)}
    return out


def problems(found):
    out = []
    for name in sorted(found):
        for dep, need in found[name]["requires"]:
            have = found.get(dep)
            if have is None:
                out.append("%s needs %s, which is not installed" % (name, dep))
            elif have["revision"] < need:
                out.append("%s needs %s revision %d or later; it is revision %d" % (name, dep, need, have["revision"]))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", action="append")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args(argv)
    try:
        found = packs(a.root or [ROOT])
    except ValueError as e:
        print(e, file=sys.stderr)
        return 2
    bad = problems(found)
    if a.json:
        print(json.dumps({"packs": {k: {"revision": v["revision"], "requires": [{"name": n, "min": m} for n, m in v["requires"]]}
                                    for k, v in sorted(found.items())}, "problems": bad}, indent=1))
    else:
        print("%d packs, %d incompatible combinations" % (len(found), len(bad)))
        for p in bad:
            print("  " + p)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
