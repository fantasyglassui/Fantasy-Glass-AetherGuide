"""Regression bisect manifest (9.0, 9130): which tests use which add-on files,
and each file's hash, so a test that starts failing points at the files that
changed between two builds, and the commits that changed them.

    python3 tools/bisect_manifest.py build --out bisect.json [--content guide-manifest.json]
    python3 tools/bisect_manifest.py suspects OLD.json NEW.json tests/x_test.lua [...] [--git A..B]

build      hashes every Lua file the TOC loads (and the tests' own helpers),
           and lists for each tests/*_test.lua the add-on files it loads:
           the harness's files plus the ones the test names
           (dofile("tests/harness.lua")({ ... }), loadfile("X.lua"),
           io.open("X.lua")), or the whole TOC for a test that loads it all
           (UI.tocFiles()). --content adds the campaign's guide manifest
           (its tools/content_release.py manifest): each guide's hash.
suspects   for each failing test, the files it loads that changed between
           OLD and NEW (the ones the test names first, then the rest), and
           guides whose content changed. With --git, the commits in the
           range that touched each suspect file.
"""
import argparse
import hashlib
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
HARNESS_FILES = re.compile(r'local files = \{([^}]*)\}')
HARNESS_CALL = re.compile(r'dofile\("tests/harness\.lua"\)\s*\(\s*\{([^}]*)\}')
LOADS = re.compile(r'(?:loadfile|io\.open|dofile)\(\s*"([^"]+\.lua)"')
QUOTED = re.compile(r'"([^"]+\.lua)"')


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def toc_files(root):
    out = []
    for line in (root / "AetherGuide.toc").read_text(encoding="utf-8").splitlines():
        # Without inline directives ("Locales/deDE.lua [AllowLoadTextLocale deDE]").
        line = line.split("[", 1)[0].strip().replace("\\", "/")
        if line and not line.startswith("#") and line.endswith(".lua"):
            out.append(line)
    return out


def harness_base(root):
    h = root / "tests" / "harness.lua"
    if not h.exists():
        return []
    m = HARNESS_FILES.search(h.read_text(encoding="utf-8"))
    return QUOTED.findall(m.group(1)) if m else []


def test_files(root, text, toc, base):
    """(named, inherited): the add-on files a test names itself, and those it gets from the harness or the TOC."""
    named, inherited = [], []
    if 'harness.lua' in text:
        inherited += base
    for m in HARNESS_CALL.finditer(text):
        named += QUOTED.findall(m.group(1))
    named += [f for f in LOADS.findall(text) if not f.startswith("tests/")]
    if "tocFiles()" in text or "UI.loadAddon(" in text:
        inherited += toc
    named = [f for f in dict.fromkeys(named) if (root / f).exists()]
    inherited = [f for f in dict.fromkeys(inherited) if (root / f).exists() and f not in named]
    return named, inherited


def build(root=ROOT, content=None):
    root = pathlib.Path(root)
    toc = toc_files(root)
    base = harness_base(root)
    files = {f: sha(root / f) for f in toc if (root / f).exists()}
    for helper in sorted((root / "tests").glob("*.lua")):
        if not helper.name.endswith("_test.lua"):
            files[helper.relative_to(root).as_posix()] = sha(helper)
    tests = {}
    for t in sorted((root / "tests").glob("*_test.lua")):
        text = t.read_text(encoding="utf-8", errors="replace")
        named, inherited = test_files(root, text, toc, base)
        for f in named + inherited:
            if f not in files:
                files[f] = sha(root / f)
        helpers = sorted({f for f in LOADS.findall(text) if f.startswith("tests/")} | ({"tests/harness.lua"} if "harness.lua" in text else set()))
        tests[t.relative_to(root).as_posix()] = {"named": named, "inherited": inherited, "helpers": helpers,
                                                  "hash": sha(t)}
    out = {"files": dict(sorted(files.items())), "tests": tests}
    if content:
        m = json.loads(pathlib.Path(content).read_text(encoding="utf-8"))
        out["content"] = {gid: g["hash"] for gid, g in m.get("guides", {}).items()}
    return out


def changed(old, new):
    a, b = old.get("files", {}), new.get("files", {})
    return sorted(f for f in set(a) | set(b) if a.get(f) != b.get(f))


def suspects(old, new, failing):
    """{ test: { "named": [...], "inherited": [...], "test": bool, "guides": [...] } }"""
    diff = set(changed(old, new))
    ca, cb = old.get("content", {}), new.get("content", {})
    guides = sorted(g for g in set(ca) | set(cb) if ca.get(g) != cb.get(g))
    out = {}
    for t in failing:
        t = t.replace("\\", "/")
        info = new.get("tests", {}).get(t) or old.get("tests", {}).get(t)
        if info is None:
            out[t] = {"unknown": True}
            continue
        prev = old.get("tests", {}).get(t, {})
        out[t] = {
            "test": prev.get("hash") != info.get("hash"),
            "named": [f for f in info["named"] if f in diff],
            "inherited": [f for f in info["inherited"] + info.get("helpers", []) if f in diff],
            "guides": guides,
        }
    return out


def commits(files, rng, root=ROOT):
    """{ file: [ 'abc1234 subject', ... ] } for the commits in rng that touched each file."""
    out = {}
    for f in files:
        r = subprocess.run(["git", "log", "--format=%h %s", rng, "--", f], cwd=root, capture_output=True, text=True)
        out[f] = [l for l in r.stdout.splitlines() if l]
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build")
    b.add_argument("--out", required=True)
    b.add_argument("--content")
    b.add_argument("--root", default=str(ROOT))
    s = sub.add_parser("suspects")
    s.add_argument("old")
    s.add_argument("new")
    s.add_argument("tests", nargs="+")
    s.add_argument("--git")
    args = ap.parse_args(argv)
    if args.cmd == "build":
        m = build(args.root, args.content)
        pathlib.Path(args.out).write_text(json.dumps(m, indent=1, sort_keys=True), encoding="utf-8")
        print(f"{len(m['files'])} files, {len(m['tests'])} tests")
        return 0
    old = json.loads(pathlib.Path(args.old).read_text(encoding="utf-8"))
    new = json.loads(pathlib.Path(args.new).read_text(encoding="utf-8"))
    result = suspects(old, new, args.tests)
    for t, r in result.items():
        if r.get("unknown"):
            print(f"{t}: not in either manifest")
            continue
        files = r["named"] + r["inherited"]
        print(f"{t}:" + (" the test itself changed;" if r["test"] else "") +
              (f" {len(files)} changed files it loads" if files else " none of the files it loads changed"))
        for f in r["named"]:
            print(f"  {f} (named by the test)")
        for f in r["inherited"]:
            print(f"  {f}")
        if r["guides"]:
            print(f"  guides whose content changed: {', '.join(r['guides'][:20])}" + (" ..." if len(r["guides"]) > 20 else ""))
        if args.git and files:
            for f, cs in commits(files, args.git).items():
                for c in cs:
                    print(f"    {f}: {c}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
