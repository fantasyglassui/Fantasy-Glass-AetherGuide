#!/usr/bin/env python3
"""Release certification (6.0 final #40). docs/<major.minor>-CERTIFICATION.md
lists every finalization task as a checkbox line:

  - [x] 36 Run a complete automated regression suite — evidence: tests/run_all.sh, 0 failed
  - [ ] 39 Perform representative gameplay and performance tests — needs: live client

A task is only ticked when its evidence is written on the line. Offline checks
can't tick a task marked "needs: live client", "needs: verified data" or
"needs: native speaker": a person who did that check ticks it and writes what
they checked (who, when, client build).

Usage: certification_check.py [TAG]
  no tag, or a test/beta tag (v6.0.0-test2): the file must exist and be well
  formed; open items are listed but don't fail.
  a release tag (v6.0.0): every item must be ticked with evidence.
"""
import os, re, sys, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
src = (root / "Registry.lua").read_text(encoding="utf-8")
product = re.search(r'PRODUCT_VERSION = "([^"]+)"', src).group(1)
major_minor = ".".join(product.split(".")[:2])
path = root / "docs" / f"{major_minor}-CERTIFICATION.md"
tag = (sys.argv[1] if len(sys.argv) > 1 else os.environ.get("RELEASE_TAG", os.environ.get("GITHUB_REF_NAME", ""))).lstrip("v")
final = bool(re.fullmatch(r"\d+\.\d+\.\d+", tag))

if not path.exists():
    print(f"BAD: {path.relative_to(root)} is missing")
    print("certification: FAIL")
    sys.exit(1)

line_re = re.compile(r"^- \[( |x)\] (\d+) (.+)$")
problems, open_items, seen = [], [], set()
for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
    m = line_re.match(line)
    if not m:
        continue
    ticked, num, rest = m.group(1) == "x", int(m.group(2)), m.group(3)
    if num in seen:
        problems.append(f"line {n}: task {num} is listed twice")
    seen.add(num)
    if ticked and "evidence:" not in rest:
        problems.append(f"line {n}: task {num} is ticked without evidence")
    if ticked and re.search(r"needs:", rest):
        problems.append(f"line {n}: task {num} is ticked but still says what it needs")
    if not ticked:
        open_items.append(f"{num} {rest}")

if not seen:
    problems.append("no tasks listed")
if final:
    for item in open_items:
        problems.append(f"not certified for release: {item}")

for p in problems:
    print("BAD:", p)
if open_items and not final:
    print(f"certification: {len(seen) - len(open_items)} of {len(seen)} tasks ticked; open:")
    for item in open_items:
        print("  " + item)
print("certification:", "FAIL" if problems else "ok")
sys.exit(1 if problems else 0)
