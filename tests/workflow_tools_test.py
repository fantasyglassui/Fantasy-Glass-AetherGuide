#!/usr/bin/env python3
"""The release dry run (10.0, 10-801): .github/workflows/release-dry-run.yml runs
on dev/ branches and pull requests to main, uploads nothing, and sets up the
same tools as release.yml (tools/workflow_tools.py); a dry run that leaves a
tool out is caught.

    python3 tests/workflow_tools_test.py
"""
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import workflow_tools as wt  # noqa: E402

WF = ROOT / ".github" / "workflows"
passed = failed = 0


def check(cond, name, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print("  ok   " + name)
    else:
        failed += 1
        print("  FAIL " + name + (("\n       " + detail) if detail else ""))


def main():
    print("release dry run: same tools as the release, no upload")
    release, dry = (WF / "release.yml").read_text(), (WF / "release-dry-run.yml").read_text()
    r = subprocess.run([sys.executable, str(ROOT / "tools" / "workflow_tools.py")], capture_output=True, text=True)
    check(r.returncode == 0, "the dry run sets up the same tools as the release", r.stdout)
    have = wt.tools(release)
    check(any(t.startswith("apt lua5.1") for t in have) and any("packager" in t for t in have),
          "the reader finds the release's tools", str(sorted(have)))
    check('- "dev/**"' in dry and "pull_request:" in dry and "- main" in dry,
          "it runs on pushes to dev/ branches and pull requests to main")
    check("args: -d" in dry, "the packager runs in dry-run mode")
    check("secrets." not in dry and "gh release" not in dry and "contents: read" in dry,
          "it has no secrets and can't write a release")
    check("release_gate.sh" in dry and "RELEASE_TAG=" in dry, "the release gate runs with this version's tag")
    # A dry run that leaves out a tool the release installs fails the check.
    with tempfile.TemporaryDirectory() as tmp:
        broken = pathlib.Path(tmp) / "dry.yml"
        broken.write_text(dry.replace("sudo apt-get install -y -q lua5.1", "true"))
        _, problems = wt.compare(WF / "release.yml", broken)
        check(any("apt lua5.1" in p for p in problems), "leaving Lua out of the dry run is caught", str(problems))
        broken.write_text(dry.replace('node-version: "20"', 'node-version: "18"'))
        _, problems = wt.compare(WF / "release.yml", broken)
        check(any("node-version=18" in p for p in problems), "another Node version is caught", str(problems))
        extra = pathlib.Path(tmp) / "rel.yml"
        extra.write_text(release + "\n      - name: Install lupa\n        run: pip install lupa\n")
        _, problems = wt.compare(extra, WF / "release-dry-run.yml")
        check(any("pip lupa" in p for p in problems), "a tool added to the release only is caught", str(problems))
    print(f"{passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
