#!/usr/bin/env python3
"""tools/merge_branch.sh and tools/merge_locales.py (10.0, 10-802).

Builds a small repo with two branches that each append a block of strings to
a language file and a line to the TOC (the merge that used to leave a block
without its closing "})"), merges them with the tool and checks the result
loads; then a conflict the tool can't settle: nothing is committed while a
marker is left, and --continue commits once it's fixed.

    python3 tests/merge_branch_test.py
"""
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS = ["merge_branch.sh", "merge_locales.py", "check_conflict_markers.sh"]
LT, EQ, GT = "<" * 7, "=" * 7, ">" * 7
passed = failed = 0


def check(cond, name, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print("  ok   " + name)
    else:
        failed += 1
        print("  FAIL " + name + (("\n       " + detail) if detail else ""))


def git(repo, *args, ok=True):
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t",
               GIT_COMMITTER_EMAIL="t@t")
    r = subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, env=env)
    if ok and r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr}")
    return r


def run(repo, *args):
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t",
               GIT_COMMITTER_EMAIL="t@t")
    return subprocess.run(["bash", "tools/merge_branch.sh", *args], cwd=repo, capture_output=True, text=True, env=env)


def compiles(path):
    luac = shutil.which("luac5.1")
    if not luac:
        return True
    return subprocess.run([luac, "-p", str(path)], capture_output=True).returncode == 0


LOCALE = '''-- test language file
local Engine = AetherGuide
if not Engine or not Engine.RegisterLocale then return end

Engine:RegisterLocale("deDE", {
    ["Old"] = "Alt",
    ["Gone"] = "Weg",
    ["Fix me"] = "Falsch",
})
'''


def block(*pairs, comment=None):
    lines = ["", f"-- {comment}"] if comment else [""]
    lines.append('Engine:RegisterLocale("deDE", {')
    lines += [f'    ["{k}"] = "{v}",' for k, v in pairs]
    lines.append("})")
    return "\n".join(lines) + "\n"


def make_repo(tmp):
    repo = pathlib.Path(tmp) / "repo"
    (repo / "tools").mkdir(parents=True)
    (repo / "Locales").mkdir()
    for t in TOOLS:
        shutil.copy(ROOT / "tools" / t, repo / "tools" / t)
    (repo / "Locales" / "deDE.lua").write_text(LOCALE)
    (repo / "AetherGuide.toc").write_text("## Interface: 16001\nCore.lua\nLast.lua\n")
    (repo / "notes.txt").write_text("one\ntwo\nthree\n")
    git(repo, "init", "-q", "-b", "dev")
    git(repo, "add", ".")
    git(repo, "commit", "-qm", "base")
    return repo


def main():
    print("merge_branch.sh: language files and TOCs merge, markers never get committed")
    with tempfile.TemporaryDirectory() as tmp:
        repo = make_repo(tmp)
        loc = repo / "Locales" / "deDE.lua"
        # Theirs: a new block, a fixed translation, a removed string, a new file in the TOC.
        git(repo, "checkout", "-qb", "feature")
        loc.write_text(LOCALE.replace('"Falsch"', '"Richtig"').replace('    ["Gone"] = "Weg",\n', "")
                       + block(("From feature", "Vom Zweig"), ("Shared", "Gemeinsam")))
        (repo / "AetherGuide.toc").write_text("## Interface: 16001\nCore.lua\nLast.lua\nFeature.lua\n")
        git(repo, "commit", "-qam", "feature")
        # Ours: another new block at the same place, another TOC line.
        git(repo, "checkout", "-q", "dev")
        loc.write_text(LOCALE + block(("From dev", "Vom Haupt"), ("Shared", "Gemeinsam")))
        (repo / "AetherGuide.toc").write_text("## Interface: 16001\nCore.lua\nLast.lua\nDev.lua\n")
        git(repo, "commit", "-qam", "dev")
        head = git(repo, "rev-parse", "HEAD").stdout.strip()

        conflict = git(repo, "merge-tree", "--write-tree", "dev", "feature", ok=False)
        check(conflict.returncode == 1 and "Locales/deDE.lua" in conflict.stdout,
              "git alone can't merge the language file (the case the tool is for)", conflict.stdout)
        r = run(repo, "feature")
        check(r.returncode == 0, "the append conflicts are settled and the merge is committed", r.stdout + r.stderr)
        text = loc.read_text()
        check(LT not in text and GT not in text, "no markers in the language file")
        check(compiles(loc), "the merged language file compiles", text)
        check(text.count("RegisterLocale(") == text.count("})"), "every block is closed with })", text)
        check('"From dev"' in text and '"From feature"' in text, "both sides' new strings are kept")
        check(text.count('["Shared"]') == 1, "a string both sides added is there once")
        check('"Richtig"' in text and '"Falsch"' not in text, "theirs' fixed translation is taken")
        check('["Gone"]' not in text, "theirs' removed string is gone")
        toc = (repo / "AetherGuide.toc").read_text().splitlines()
        check("Dev.lua" in toc and "Feature.lua" in toc and len(toc) == len(set(toc)), "the TOC has both new files once",
              str(toc))
        log = git(repo, "log", "--format=%s", "-1").stdout.strip()
        check(log == "Merge feature into dev", "the commit says what was merged", log)
        check(git(repo, "rev-parse", "HEAD^2", ok=False).returncode == 0, "it's a merge commit with both parents")

        # A conflict the tool can't settle: refused until it's fixed by hand.
        git(repo, "checkout", "-qb", "other", head)
        (repo / "notes.txt").write_text("one\nTWO from other\nthree\n")
        git(repo, "commit", "-qam", "other")
        git(repo, "checkout", "-q", "dev")
        (repo / "notes.txt").write_text("one\ntwo from dev\nthree\n")
        git(repo, "commit", "-qam", "dev notes")
        before = git(repo, "rev-parse", "HEAD").stdout.strip()
        r = run(repo, "other")
        check(r.returncode == 1, "a conflict it can't settle stops it", r.stdout)
        check("notes.txt" in r.stdout, "it names the file to resolve", r.stdout)
        check(git(repo, "rev-parse", "HEAD").stdout.strip() == before, "nothing was committed")
        check((repo / ".git" / "MERGE_HEAD").exists(), "the merge is left in progress for the fix")
        # Marked as resolved with the markers still in: refused.
        git(repo, "add", "notes.txt")
        r = run(repo, "--continue")
        check(r.returncode == 1 and "notes.txt:2:" + LT in r.stdout.replace("  ", ""),
              "--continue refuses while a marker is left", r.stdout)
        check(git(repo, "rev-parse", "HEAD").stdout.strip() == before, "still nothing committed")
        (repo / "notes.txt").write_text("one\ntwo from both\nthree\n")
        git(repo, "add", "notes.txt")
        r = run(repo, "--continue")
        check(r.returncode == 0, "--continue commits once the file is fixed", r.stdout + r.stderr)
        check(git(repo, "log", "--format=%s", "-1").stdout.strip() == "Merge other into dev", "and says what was merged")

        # Both add the same string where git merges without a conflict: it's there once.
        git(repo, "checkout", "-qb", "dupe")
        loc.write_text(loc.read_text() + block(("Twice", "Zweimal"), comment="from dupe"))
        git(repo, "commit", "-qam", "dupe")
        git(repo, "checkout", "-q", "dev")
        loc.write_text(loc.read_text().replace('    ["Old"] = "Alt",\n', '    ["Old"] = "Alt",\n    ["Twice"] = "Zweimal",\n'))
        git(repo, "commit", "-qam", "dev twice")
        r = run(repo, "dupe")
        text = loc.read_text()
        check(r.returncode == 0 and text.count('["Twice"]') == 1, "a string both added is kept once", r.stdout + text)
        check(compiles(loc), "and the file still compiles")

        # A translation both sides changed differently is a real conflict.
        git(repo, "checkout", "-qb", "fixA")
        loc.write_text(loc.read_text().replace('"Alt"', '"Alt A"'))
        git(repo, "commit", "-qam", "A")
        git(repo, "checkout", "-q", "dev")
        loc.write_text(loc.read_text().replace('"Alt"', '"Alt B"'))
        git(repo, "commit", "-qam", "B")
        r = run(repo, "fixA")
        check(r.returncode == 1 and "both sides changed" in r.stdout, "two different fixes of one string stop it",
              r.stdout)
        run(repo, "--abort")
        check(not (repo / ".git" / "MERGE_HEAD").exists(), "--abort gives the merge up")

    print(f"{passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
