#!/usr/bin/env python3
"""tools/check_conflict_markers.sh and the hooks in tools/hooks/ (10.0, 10-802).

In a scratch repo: a file with a conflict left in fails (tracked files, the
staged files and a commit's files), a Markdown heading underline alone
doesn't, a file listed in tools/conflict_markers_ok.txt is let through, the
pre-commit hook refuses the commit and the pre-push hook the push. Last, this
repo's own tracked files have no markers.

    python3 tests/conflict_markers_test.py
"""
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
LT, EQ, GT = "<" * 7, "=" * 7, ">" * 7
ENV = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
passed = failed = 0


def check(cond, name, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print("  ok   " + name)
    else:
        failed += 1
        print("  FAIL " + name + (("\n       " + detail) if detail else ""))


def sh(repo, *args, stdin=None):
    return subprocess.run(list(args), cwd=repo, capture_output=True, text=True, env=ENV, input=stdin)


def checker(repo, *args):
    return sh(repo, "bash", "tools/check_conflict_markers.sh", *args)


def main():
    print("conflict markers are refused in CI, in commits and in pushes")
    with tempfile.TemporaryDirectory() as tmp:
        repo = pathlib.Path(tmp)
        (repo / "tools" / "hooks").mkdir(parents=True)
        shutil.copy(ROOT / "tools" / "check_conflict_markers.sh", repo / "tools")
        for h in ("pre-commit", "pre-push"):
            shutil.copy(ROOT / "tools" / "hooks" / h, repo / "tools" / "hooks" / h)
        (repo / "README.md").write_text(f"Title\n{EQ}\n\ntext\n")
        (repo / "a.lua").write_text("local x = 1\n")
        sh(repo, "git", "init", "-q")
        sh(repo, "git", "add", ".")
        r = sh(repo, "git", "commit", "-qm", "clean")
        check(r.returncode == 0, "a clean repo commits", r.stderr)
        check(checker(repo).returncode == 0, "a heading underline alone isn't a marker")

        bad = f"local x = 1\n{LT} HEAD\nlocal y = 2\n{EQ}\nlocal y = 3\n{GT} feature\n"
        (repo / "a.lua").write_text(bad)
        r = checker(repo)
        check(r.returncode == 1, "a conflict left in a tracked file fails", r.stdout)
        check(f"a.lua:2:{LT} HEAD" in r.stdout and f"a.lua:4:{EQ}" in r.stdout and f"a.lua:6:{GT}" in r.stdout,
              "it lists each marker with its line, the ======= too", r.stdout)
        check("README.md" not in r.stdout, "the Markdown file isn't listed")
        check(checker(repo, "--staged").returncode == 0, "--staged looks at the staged files only")
        sh(repo, "git", "add", "a.lua")
        check(checker(repo, "--staged").returncode == 1, "--staged finds it once it's staged")

        # A file with Windows line ends (the translation sheets).
        (repo / "c.csv").write_bytes(f"a\r\n{LT} HEAD\r\nx\r\n{EQ}\r\ny\r\n{GT}\r\n".encode())
        sh(repo, "git", "add", "c.csv")
        out = checker(repo, "--staged").stdout
        check("c.csv:2:" in out and "c.csv:4:" in out and "c.csv:6:" in out, "markers in a CRLF file are found", out)
        sh(repo, "git", "rm", "-q", "--cached", "c.csv")
        (repo / "c.csv").unlink()

        # Only the side markers count; diff3's base marker too.
        (repo / "b.txt").write_text(f"x\n{'|' * 7} base\ny\n")
        sh(repo, "git", "add", "b.txt")
        check("b.txt:2:" in checker(repo, "--staged").stdout, "diff3's base marker is found")
        sh(repo, "git", "rm", "-q", "--cached", "b.txt")
        (repo / "b.txt").unlink()

        # The hooks.
        sh(repo, "git", "config", "core.hooksPath", "tools/hooks")
        r = sh(repo, "git", "commit", "-qm", "with a conflict")
        check(r.returncode != 0, "the pre-commit hook refuses the commit", r.stdout + r.stderr)
        check("a.lua:2:" in r.stdout + r.stderr, "and says where", r.stdout + r.stderr)
        r = sh(repo, "git", "commit", "-qm", "forced", "--no-verify")
        check(r.returncode == 0, "(committed with --no-verify to try the push)", r.stderr)
        sha = sh(repo, "git", "rev-parse", "HEAD").stdout.strip()
        check(checker(repo, "--rev", sha).returncode == 1, "--rev finds it in the commit")
        r = sh(repo, "bash", "tools/hooks/pre-push", "origin", "x",
               stdin=f"refs/heads/main {sha} refs/heads/main {'0' * 40}\n")
        check(r.returncode == 1, "the pre-push hook refuses the push", r.stdout)
        r = sh(repo, "bash", "tools/hooks/pre-push", "origin", "x",
               stdin=f"(delete) {'0' * 40} refs/heads/old {sha}\n")
        check(r.returncode == 0, "deleting a branch isn't checked")

        # A document that has to show the markers.
        (repo / "tools" / "conflict_markers_ok.txt").write_text("# shows a conflict on purpose\na.lua\n")
        check(checker(repo).returncode == 0, "a file in tools/conflict_markers_ok.txt is let through")
        (repo / "tools" / "conflict_markers_ok.txt").unlink()

        (repo / "a.lua").write_text("local x = 1\nlocal y = 3\n")
        sh(repo, "git", "add", "a.lua")
        r = sh(repo, "git", "commit", "-qm", "fixed")
        check(r.returncode == 0, "the fixed file commits through the hook", r.stdout + r.stderr)

    r = subprocess.run(["bash", "tools/check_conflict_markers.sh"], cwd=ROOT, capture_output=True, text=True)
    check(r.returncode == 0, "no conflict markers in this repo's tracked files", r.stdout)
    print(f"{passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
