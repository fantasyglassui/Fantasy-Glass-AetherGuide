#!/usr/bin/env python3
"""The release tag must match the version in Registry.lua.
Usage: version_check.py [TAG]   (TAG like v5.0.0; defaults to GITHUB_REF_NAME;
with no tag, only checks the two values in Registry.lua agree)."""
import os, re, sys, pathlib
src = (pathlib.Path(__file__).resolve().parent.parent / "Registry.lua").read_text(encoding="utf-8")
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
for p in problems:
    print("BAD:", p)
print("version check:", "FAIL" if problems else f"ok ({product})")
sys.exit(1 if problems else 0)
