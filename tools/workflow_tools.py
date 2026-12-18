#!/usr/bin/env python3
"""The release dry run installs the same tools as the release (10.0, 10-801).

.github/workflows/release-dry-run.yml runs the release job's steps on every
push to a dev/ branch and every pull request to main, without uploading, so
a release that would fail (a tool the build needs and the job doesn't
install: lupa for the content parts in 9.0.0) fails there first. That only
holds while both workflows set up the same tools: this compares them.

A workflow's tools are the actions it uses (with their versions and the
versions they're asked for: python-version, node-version) and the packages
its steps install (apt-get install, pip install, npm install / npm ci).
actions/checkout and the release-only upload steps aren't tools.

    python3 tools/workflow_tools.py                  # release.yml against release-dry-run.yml
    python3 tools/workflow_tools.py A.yml B.yml      # any two workflow files
    python3 tools/workflow_tools.py --list A.yml     # the tools one file sets up

No YAML library needed (the runners' Python has none): it reads the step
lines it needs.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
WF = ROOT / ".github" / "workflows"
NOT_TOOLS = ("actions/checkout",)
VERSION_KEYS = ("python-version", "node-version", "java-version", "go-version", "lua-version")


def steps(text):
    """Each step as {uses, with: {..}, run: "..."} from a workflow's text."""
    out, cur, block, block_indent, in_with = [], None, None, 0, False
    for raw in text.splitlines():
        line = raw.rstrip()
        if block is not None:
            indent = len(line) - len(line.lstrip())
            if not line.strip() or indent > block_indent:
                cur["run"] += line.strip() + "\n"
                continue
            block = None
        m = re.match(r"^(\s*)- (\w[\w-]*):\s*(.*)$", line)
        if m and m.group(2) in ("name", "uses", "run", "id", "if", "env", "with", "shell"):
            cur = {"uses": "", "with": {}, "run": ""}
            out.append(cur)
            in_with = False
            key, val, indent = m.group(2), m.group(3), len(m.group(1)) + 2
        else:
            m = re.match(r"^(\s*)(\w[\w-]*):\s*(.*)$", line)
            if not m or cur is None:
                continue
            key, val, indent = m.group(2), m.group(3), len(m.group(1))
            if in_with and indent > with_indent:
                cur["with"][key] = val.strip().strip('"\'')
                continue
            in_with = False
        if key == "uses":
            cur["uses"] = val.strip()
        elif key == "with":
            in_with, with_indent = True, indent
        elif key == "run":
            if val.strip() in ("|", ">", "|-", ">-"):
                block, block_indent = True, indent
            else:
                cur["run"] = val.strip() + "\n"
    return out


def tools(text):
    """The set of tools a workflow sets up."""
    found = set()
    for s in steps(text):
        uses = s["uses"]
        if uses and not uses.startswith(NOT_TOOLS):
            asked = ",".join(f"{k}={s['with'][k]}" for k in VERSION_KEYS if k in s["with"])
            found.add(f"action {uses}" + (f" ({asked})" if asked else ""))
        for cmd in re.split(r"&&|;|\n", s["run"]):
            words = cmd.split()
            for i, w in enumerate(words):
                if w == "install" and i > 0 and words[i - 1] in ("apt-get", "apt", "pip", "pip3"):
                    kind = "apt" if words[i - 1].startswith("apt") else "pip"
                    for pkg in words[i + 1:]:
                        if not pkg.startswith("-"):
                            found.add(f"{kind} {pkg}")
                elif w == "-m" and words[i + 1:i + 3] == ["pip", "install"]:
                    for pkg in words[i + 3:]:
                        if not pkg.startswith("-"):
                            found.add(f"pip {pkg}")
                elif w == "npm" and words[i + 1:i + 2] in (["install"], ["ci"]):
                    found.add("npm " + " ".join(p for p in words[i + 1:] if not p.startswith("-")))
    return found


def compare(release, dry):
    a, b = tools(release.read_text()), tools(dry.read_text())
    problems = [f"{release.name} sets up {t}; {dry.name} doesn't" for t in sorted(a - b)]
    problems += [f"{dry.name} sets up {t}; {release.name} doesn't" for t in sorted(b - a)]
    return a, problems


def main(argv):
    if argv[:1] == ["--list"]:
        for t in sorted(tools(pathlib.Path(argv[1]).read_text())):
            print(t)
        return 0
    release = pathlib.Path(argv[0]) if argv else WF / "release.yml"
    dry = pathlib.Path(argv[1]) if len(argv) > 1 else WF / "release-dry-run.yml"
    if not dry.exists():
        print(f"MISSING: {dry} (the release dry run)")
        return 1
    have, problems = compare(release, dry)
    for p in problems:
        print("MISMATCH: " + p)
    if not problems:
        print(f"The release dry run sets up the same {len(have)} tools as the release.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
