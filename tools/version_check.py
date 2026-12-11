#!/usr/bin/env python3
"""The release tag must match the version in Registry.lua.
Usage: version_check.py [TAG]   (TAG like v5.0.0; defaults to GITHUB_REF_NAME;
with no tag, checks the version agrees everywhere it's written down).

Also (6.0 final #05): the top version of CHANGELOG.md, the heading of
RELEASE_NOTES.md (the CurseForge and GitHub notes), the newest entry of the
in-game notes (Changes.lua) and the "What's new" window (Welcome.lua) are
this version, and every TOC has the same Interface and lets the packager
fill in the version."""
import os, re, sys, pathlib
ROOT = pathlib.Path(__file__).resolve().parent.parent
src = (ROOT / "Registry.lua").read_text(encoding="utf-8")
product = re.search(r'PRODUCT_VERSION = "([^"]+)"', src).group(1)
engine = int(re.search(r"ENGINE_VERSION = (\d+)", src).group(1))
major, minor, patch = (int(x) for x in product.split("."))
problems = []
if engine != major * 10000 + minor * 100 + patch:
    problems.append(f"ENGINE_VERSION {engine} doesn't match PRODUCT_VERSION {product}")
tag = (sys.argv[1] if len(sys.argv) > 1 else os.environ.get("GITHUB_REF_NAME", "")).lstrip("v")
base = re.match(r"\d+\.\d+\.\d+", tag)
if tag and base and base.group(0) != product:
    problems.append(f"release tag {tag} doesn't match PRODUCT_VERSION {product} in Registry.lua")


def read(name):
    path = ROOT / name
    return path.read_text(encoding="utf-8") if path.exists() else ""


short = f"{major}.{minor}"
m = re.search(r"^##\s+v?(\d+\.\d+\.\d+)", read("CHANGELOG.md"), re.M)
if not m or m.group(1) != product:
    problems.append(f"CHANGELOG.md's newest version is {m.group(1) if m else 'missing'}, not {product}")
m = re.search(r"^#\s+AetherGuide\s+(\d+\.\d+\.\d+)", read("RELEASE_NOTES.md"), re.M)
if not m or m.group(1) != product:
    problems.append(f"RELEASE_NOTES.md is for {m.group(1) if m else 'no version'}, not {product}")
m = re.search(r'CH\.VERSIONS\s*=\s*\{\s*\{\s*"([^"]+)"', read("Changes.lua"))
if not m or m.group(1) != short:
    problems.append(f"Changes.lua's newest in-game notes are for {m.group(1) if m else 'nothing'}, not {short}")
m = re.search(r'NEWS_VERSION\s*=\s*"([^"]+)"', read("Welcome.lua"))
if not m or m.group(1) != short:
    problems.append(f"Welcome.lua's What's new is for {m.group(1) if m else 'nothing'}, not {short}")
interfaces = {}
for toc in sorted(ROOT.glob("**/*.toc")):
    if any(part in ("tests", "node_modules") for part in toc.parts):
        continue
    text = toc.read_text(encoding="utf-8", errors="replace")
    rel = toc.relative_to(ROOT)
    mi = re.search(r"^## Interface:\s*(\S+)", text, re.M)
    if mi:
        interfaces[str(rel)] = mi.group(1)
    mv = re.search(r"^## Version:\s*(\S+)", text, re.M)
    if mv and mv.group(1) not in ("@project-version@", product):
        problems.append(f"{rel} has Version {mv.group(1)}; use @project-version@ (the packager fills it in)")
if len(set(interfaces.values())) > 1:
    problems.append("the TOCs don't agree on Interface: " + ", ".join(f"{k}={v}" for k, v in interfaces.items()))
for p in problems:
    print("BAD:", p)
print("version check:", "FAIL" if problems else f"ok ({product})")
sys.exit(1 if problems else 0)
