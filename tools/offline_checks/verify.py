"""Run offline AetherGuide checks from an unpacked developer build."""
import argparse
import shutil
import subprocess
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--lua", help="Lua 5.1 or 5.4 interpreter path")
parser.add_argument("--benchmark", action="store_true", help="Also time the quest-hub selector")
args = parser.parse_args()
requested = args.lua or "lua"
lua = shutil.which(requested)
if not lua:
    parser.error(f"Cannot find {requested!r}. Pass an installed interpreter with --lua.")
lua = str(Path(lua).resolve())
checks = Path(__file__).resolve().parent
root = checks.parent
addon = root / "AetherGuide"
files = []
for folder in (addon, root / "AetherGuide_Content"):
    files.extend(sorted(folder.rglob("*.lua")))
    toc = folder / (folder.name + ".toc")
    for line in toc.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and not (folder / line.replace("\\", "/")).is_file():
            raise ValueError(f"Missing file in {toc.name}: {line}")

with tempfile.TemporaryDirectory() as temp:
    script = Path(temp) / "syntax.lua"
    script.write_text('for name in io.lines(arg[1]) do assert(loadfile(name)) end\nprint(_VERSION)\n')
    manifest = Path(temp) / "files.txt"
    manifest.write_text("\n".join(str(file) for file in files), encoding="utf-8")
    subprocess.run([lua, str(script), str(manifest)], check=True, cwd=addon)
print(f"Parsed {len(files)} addon Lua files. Both TOCs resolved.", flush=True)
scripts = ["reference-check.lua", "ag-test.lua"]
if args.benchmark:
    scripts.append("benchmark.lua")
for name in scripts:
    subprocess.run([lua, str(checks / name)], cwd=addon, check=True)
