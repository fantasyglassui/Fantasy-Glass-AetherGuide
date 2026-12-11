"""Build AetherGuide's modules: the free data folders as parts of the one AetherGuide folder.

AetherGuide used to ship 17 folders. The reference data (AetherGuide_Terrain01-08,
AetherGuide_NPC, AetherGuide_Transport, AetherGuide_Services, AetherGuide_Risk,
AetherGuide_Rewards, AetherGuide_Experimental) still lives in those folders in
this repo, as the data tools write it, but players get it inside AetherGuide:
this script turns each folder into Modules/<Name>.lua, which registers the
module (Modules.lua) and adds each of its files as text, run only when the
engine first needs that data. The starter routes are plain files in the TOC
(AetherGuide_Starter\\...), loaded at login as before.

    python3 tools/build_modules.py           # write Modules/ and the TOC's module lines
    python3 tools/build_modules.py --check   # fail if they're out of date (tests/check.sh)
"""
import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "Modules"
TOC = ROOT / "AetherGuide.toc"
STARTER = "AetherGuide_Starter"
BEGIN = "# Modules (tools/build_modules.py; don't edit by hand)"
END = "# End of modules"
KEEP_META = ("Version", "X-Part-Of", "X-AetherGuide-Data", "X-AetherGuide-MinEngine", "X-AetherGuide-Family", "Notes")


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def long_str(text):
    n = 0
    while ("]" + "=" * n + "]") in text:
        n += 1
    eq = "=" * n
    # A long string drops a newline right after its opening bracket; start on a new line.
    return f"[{eq}[\n{text}]{eq}]"


def read_toc(path):
    meta, files = {}, []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("##"):
            k, _, v = line[2:].partition(":")
            meta[k.strip()] = v.strip()
        elif line and not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    return meta, files


# 5.0 (phase 2, smaller data): most of the 10,000 NPC records repeat the same
# default values (rank 0, not elite, no quests...). The module stores only what
# differs and gives every record one shared table of defaults to fall back on,
# so reading npc.elite still gives false. About a third less text to hold and
# less memory once loaded. The source file (AetherGuide_NPC/Data.lua) is unchanged.
NPC_DEFAULTS = {"rank": "0", "elite": "false", "rare": "false", "reviewed": "false", "npcFlags": "0",
                "questStarts": "{}", "questEnds": "{}", "spawns": '""'}
NPC_LINE = re.compile(r'^R\.npcs\[(\d+)\]=\{(.*)\}$')
NPC_PAIR = re.compile(r'\["(\w+)"\]=("(?:[^"\\]|\\.)*"|\{[^{}]*\}|[^,{}"]+)(?:,|$)')


def compact_npcs(text):
    out, n = [], 0
    for line in text.splitlines():
        m = NPC_LINE.match(line)
        if not m:
            out.append(line)
            continue
        pairs = NPC_PAIR.findall(m.group(2))
        if ",".join(f'["{k}"]={v}' for k, v in pairs) != m.group(2):
            out.append(line)                      # not the simple shape: keep it as it is
            continue
        keep = [f"{k}={v}" for k, v in pairs if NPC_DEFAULTS.get(k) != v]
        out.append(f"N[{m.group(1)}]={{{','.join(keep)}}}")
        n += 1
    if not n:
        return text
    head = ("local N=R.npcs\n"
            "-- Values most NPCs share; each record keeps only what differs (tools/build_modules.py).\n"
            "local DEFAULT={__index={" + ",".join(f"{k}={v}" for k, v in NPC_DEFAULTS.items()) + "}}\n")
    body = "\n".join(out)
    body = body.replace("R.npcs={}\n", "R.npcs={}\n" + head, 1)
    return body + "\nfor _,n in pairs(N) do setmetatable(n,DEFAULT) end\n"


def module_source(folder):
    name = folder.name
    meta, files = read_toc(folder / f"{name}.toc")
    lod = meta.get("LoadOnDemand") == "1"
    deps = [d.strip() for d in meta.get("Dependencies", "").split(",") if d.strip() and d.strip() != "AetherGuide"]
    keep = {k: v for k, v in meta.items() if k in KEEP_META}
    title = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", meta.get("Title", name))
    out = [f"-- {name}: built by tools/build_modules.py from {name}/ (don't edit)",
           "local E = AetherGuide",
           "if not (E and E.RegisterModule) then return end",
           "E:RegisterModule({ name = %s, title = %s, loadOnDemand = %s, deps = { %s }, meta = { %s } })" % (
               lua_str(name), lua_str(title), "true" if lod else "false",
               ", ".join(lua_str(d) for d in deps),
               ", ".join(f"[{lua_str(k)}] = {lua_str(v)}" for k, v in sorted(keep.items())))]
    for f in files:
        text = (folder / f).read_text(encoding="utf-8")
        if folder.name == "AetherGuide_NPC" and f == "Data.lua":
            text = compact_npcs(text)
        out.append(f"E:AddModuleChunk({lua_str(name)}, {lua_str(f)}, {long_str(text)})")
    return "\n".join(out) + "\n"


def starter_files():
    _, files = read_toc(ROOT / STARTER / f"{STARTER}.toc")
    return [f"{STARTER}/{f}" for f in files]


def build():
    """{path: text} for every file this script owns, and the new TOC text."""
    out = {}
    folders = sorted(p for p in ROOT.glob("AetherGuide_*") if p.is_dir() and (p / f"{p.name}.toc").exists()
                     and p.name != STARTER)
    names = []
    for folder in folders:
        out[OUT / f"{folder.name}.lua"] = module_source(folder)
        names.append(folder.name)
        # Licence and notice files go along, next to the module.
        for extra in sorted(folder.iterdir()):
            if extra.is_file() and extra.suffix not in (".lua", ".toc"):
                out[OUT / folder.name / extra.name] = extra.read_text(encoding="utf-8")
    smeta, _ = read_toc(ROOT / STARTER / f"{STARTER}.toc")
    out[OUT / f"{STARTER}.lua"] = (
        f"-- {STARTER}: the starter routes are plain files in AetherGuide.toc; this only names them\n"
        "-- as a module, for /ag packs and old-folder checks (tools/build_modules.py).\n"
        "local E = AetherGuide\nif not (E and E.RegisterModule) then return end\n"
        "E:RegisterModule({ name = %s, title = %s, loadOnDemand = false, meta = { [\"X-Part-Of\"] = \"AetherGuide\", Version = %s } })\n"
        % (lua_str(STARTER), lua_str(re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", smeta.get("Title", STARTER))),
           lua_str(smeta.get("Version", "@project-version@"))))
    lines = [BEGIN, f"Modules/{STARTER}.lua"] + starter_files() + [f"Modules/{n}.lua" for n in names] + [END]
    toc = TOC.read_text(encoding="utf-8")
    if BEGIN in toc:
        toc = toc[:toc.index(BEGIN)].rstrip("\n") + "\n"
    toc = toc.rstrip("\n") + "\n" + "\n".join(lines) + "\n"
    return out, toc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    files, toc = build()
    stale = [p for p, t in files.items() if not p.exists() or p.read_text(encoding="utf-8") != t]
    extra = [p for p in OUT.rglob("*") if p.is_file() and p not in files] if OUT.exists() else []
    if TOC.read_text(encoding="utf-8") != toc:
        stale.append(TOC)
    if args.check:
        for p in stale + extra:
            print(f"out of date: {p.relative_to(ROOT)} (run python3 tools/build_modules.py)")
        sys.exit(1 if stale or extra else 0)
    OUT.mkdir(exist_ok=True)
    for p, t in files.items():
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(t, encoding="utf-8")
    for p in extra:
        p.unlink()
    TOC.write_text(toc, encoding="utf-8")
    print(f"wrote {len(files)} modules and the TOC's module lines")


if __name__ == "__main__":
    main()
