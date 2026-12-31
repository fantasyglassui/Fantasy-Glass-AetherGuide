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
# A separate add-on shipped next to AetherGuide (its own TOC and modules), not a data folder.
SEPARATE = ("AetherGuide_Content",)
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


# 9.0 (9042, staged loading): a big data file becomes several chunks of at
# most SPLIT_BYTES, so the engine can compile one a frame (Modules.lua,
# QueueModule) instead of the whole file at once. Cuts fall only between
# top-level statements, or between the one-line entries of a top-level table
# (NAME={ ... }) or of an additive registration call (ADDITIVE_CALLS). Every
# chunk after the first starts with the file's top-level `local` lines (they
# only look things up), and a table continued in a later chunk is filled in
# with `for k,v in pairs({...}) do NAME[k]=v end`. Anything else (a guide,
# a terrain line) is never cut. Chunks are named Data.lua, Data.lua#2, ...
SPLIT_BYTES = 64 * 1024
# 11.0: the quest facts (13,000 one-line entries in seven tables) come in
# smaller pieces, 28 KB of entries each, so one frame's compile stays short.
# Only the entries count, each as its line plus CR LF (the package's line
# ends), and a piece takes entries until it reaches the limit (the entry
# that crosses it goes in too). These pieces carry no "(continued ...)" line.
# Every other module keeps the 64 KB pieces above.
FINE_SPLIT = {"AetherGuide_QuestFacts": 28 * 1024}
# Every module says which AetherGuide build it was made for (FileCheck.lua).
BUILD = "@project-version@"
ADDITIVE_CALLS = ("AetherGuide:RegisterQuestNames", "AetherGuide:RegisterQuestLevels")
_ENTRY = re.compile(r'^\s*(\[[^\]]+\]|[A-Za-z_]\w*)\s*=')
_ASSIGN_OPEN = re.compile(r'^([A-Za-z_][\w.]*)\s*=\s*\{\s*$')
_CALL_OPEN = re.compile(r'^([A-Za-z_][\w.:]*)\(\{\s*$')


def _depth_change(line):
    """Net change in bracket depth over one line ({ ( [ vs } ) ]), outside strings and comments."""
    d, i, n, quote = 0, 0, len(line), None
    while i < n:
        c = line[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in "\"'":
            quote = c
        elif c == "-" and line.startswith("--", i):
            break
        elif c in "{([":
            d += 1
        elif c in "})]":
            d -= 1
        i += 1
    return d


def _units(lines):
    """Top-level units: ("line", [text]) or ("block", head, [entries], close, kind) or ("whole", [lines])."""
    out, i, n = [], 0, len(lines)
    while i < n:
        line = lines[i]
        d = _depth_change(line)
        if d == 0:
            out.append(("line", [line]))
            i += 1
            continue
        # A multi-line construct: find where it closes.
        j, depth, entries_ok = i + 1, d, True
        while j < n and depth > 0:
            dj = _depth_change(lines[j])
            if depth + dj > 0 and (depth != d or dj != 0 or not _ENTRY.match(lines[j])):
                entries_ok = False
            depth += dj
            j += 1
        body = lines[i + 1:j - 1]
        close = lines[j - 1] if j - 1 > i else ""
        m_assign, m_call = _ASSIGN_OPEN.match(line), _CALL_OPEN.match(line)
        kind = None
        if entries_ok and d == 1 and m_assign and close.strip() == "}":
            kind = ("assign", m_assign.group(1))
        elif entries_ok and d == 2 and m_call and m_call.group(1) in ADDITIVE_CALLS and close.strip() == "})":
            kind = ("call", m_call.group(1))
        if kind and body:
            out.append(("block", line, body, close, kind))
        else:
            out.append(("whole", lines[i:j]))
        i = j
    return out


_KEYWORDS = re.compile(r"\b(function|do|then|repeat|end|until|elseif|return|break|goto)\b")
_STRINGS = re.compile(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'|--.*$')


def _plain_statement(line):
    """True when a top-level line opens and closes no block and has no return (safe to cut around)."""
    words = _KEYWORDS.findall(_STRINGS.sub("", line))
    if any(w in ("return", "break", "goto") for w in words):
        return False
    opens = sum(1 for w in words if w in ("function", "do", "then", "repeat"))
    closes = sum(1 for w in words if w in ("end", "until", "elseif"))
    return opens == closes


def _crlf_size(line):
    return len(line.encode("utf-8")) + 2


def split_chunk(text, limit=SPLIT_BYTES, fine=False):
    """[text, ...]: one file as chunks of about `limit` bytes (just [text] when small or not cuttable).

    fine=True is the FINE_SPLIT rule: only entries count (with CR LF), a piece
    fills until it reaches `limit`, and no "(continued ...)" line is added."""
    if len(text.encode("utf-8")) <= limit:
        return [text]
    lines = text.split("\n")
    trailing_newline = lines and lines[-1] == ""
    if trailing_newline:
        lines = lines[:-1]
    units = _units(lines)
    # Only files made of plain statements and cuttable tables are cut: a
    # guard that returns early, a block over several lines or a nested
    # construct keeps the file whole.
    for u in units:
        if u[0] == "whole" or (u[0] == "line" and not _plain_statement(u[1][0])):
            return [text]
    pieces, cur, size, prelude = [], [], 0, []

    def flush():
        nonlocal cur, size
        if cur:
            pieces.append((list(prelude_at_start), cur))
        cur, size = [], 0

    prelude_at_start = []
    if fine:
        for u in units:
            if u[0] in ("line", "whole"):
                ulines = u[1]
                if cur and size >= limit and any(x.strip() and not x.lstrip().startswith("--") for x in cur):
                    flush()
                    prelude_at_start = list(prelude)
                cur.extend(ulines)
                if ulines[0].startswith("local "):
                    prelude.extend(ulines)
                elif not ulines[0].lstrip().startswith("--"):
                    size += sum(_crlf_size(x) for x in ulines)
                continue
            _, head, body, close, (how, name) = u
            first, k = True, 0
            while k < len(body):
                take = []
                while k < len(body) and size < limit:
                    take.append(body[k])
                    size += _crlf_size(body[k])
                    k += 1
                if first:
                    opener, closer = head, close
                elif how == "assign":
                    opener, closer = "for k,v in pairs({", "}) do %s[k]=v end" % name
                else:
                    opener, closer = head, close
                if take:
                    cur.extend([opener] + take + [closer])
                    first = False
                if k < len(body):
                    flush()
                    prelude_at_start = list(prelude)
            if size >= limit:
                flush()
                prelude_at_start = list(prelude)
        flush()
        return ["\n".join(([] if i == 0 else pre) + body) + ("\n" if trailing_newline else "")
                for i, (pre, body) in enumerate(pieces)]
    for u in units:
        if u[0] in ("line", "whole"):
            ulines = u[1]
            usize = sum(len(x) + 1 for x in ulines)
            if cur and size + usize > limit and any(x.strip() and not x.lstrip().startswith("--") for x in cur):
                flush()
                prelude_at_start = list(prelude)
            cur.extend(ulines)
            size += usize
            if ulines[0].startswith("local "):
                prelude.extend(ulines)
            continue
        _, head, body, close, (how, name) = u
        first = True
        k = 0
        while k < len(body):
            room = limit - size
            take, got = [], 0
            while k < len(body) and (not take or got + len(body[k]) + 1 <= room):
                take.append(body[k])
                got += len(body[k]) + 1
                k += 1
            if first:
                opener, closer = head, close
            elif how == "assign":
                opener, closer = "for k,v in pairs({", "}) do %s[k]=v end" % name
            else:
                opener, closer = head, close
            cur.extend([opener] + take + [closer])
            size += got + len(opener) + len(closer) + 2
            first = False
            if k < len(body):
                flush()
                prelude_at_start = list(prelude)
        if size >= limit:
            flush()
            prelude_at_start = list(prelude)
    flush()
    out = []
    for i, (pre, body) in enumerate(pieces):
        part = ([] if i == 0 else ["-- (continued: tools/build_modules.py split this file to load a piece a frame)"] + pre) + body
        out.append("\n".join(part) + ("\n" if trailing_newline else ""))
    return out


def repair_line():
    """11.0: the repair index the Services module carries (Modules.lua, TownVisit.lua):
    every NPC in AetherGuide_NPC/Data.lua with the repair flag (npcFlags 16384),
    sorted. Added after the 64 KB split, as the 11.0.0 Remastered build has it."""
    ids = []
    for m in re.finditer(r'^R\.npcs\[(\d+)\]=\{.*?\["npcFlags"\]=(\d+)', (ROOT / "AetherGuide_NPC" / "Data.lua").read_text(encoding="utf-8"), re.M):
        if int(m.group(2)) & 16384:
            ids.append(int(m.group(1)))
    return "R.repairNPCs={" + ",".join(f"[{i}]=true" for i in sorted(ids)) + "}"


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
               ", ".join([f"[{lua_str('X-AetherGuide-Build')}] = {lua_str(BUILD)}"]
                         + [f"[{lua_str(k)}] = {lua_str(v)}" for k, v in sorted(keep.items())]))]
    for f in files:
        text = (folder / f).read_text(encoding="utf-8")
        if folder.name == "AetherGuide_NPC" and f == "Data.lua":
            text = compact_npcs(text)
        if not lod:
            parts = [text]
        elif name in FINE_SPLIT:
            parts = split_chunk(text, FINE_SPLIT[name], fine=True)
        else:
            parts = split_chunk(text)
        if name == "AetherGuide_Services" and f == "Data.lua":
            parts[0] = parts[0].replace("R.services={}\n", "R.services={}\n" + repair_line() + "\n", 1)
        for i, part in enumerate(parts):
            chunk = f if i == 0 else f"{f}#{i + 1}"
            out.append(f"E:AddModuleChunk({lua_str(name)}, {lua_str(chunk)}, {long_str(part)})")
    return "\n".join(out) + "\n"


def starter_files():
    _, files = read_toc(ROOT / STARTER / f"{STARTER}.toc")
    return [f"{STARTER}/{f}" for f in files]


def build():
    """{path: text} for every file this script owns, and the new TOC text."""
    out = {}
    folders = sorted(p for p in ROOT.glob("AetherGuide_*") if p.is_dir() and (p / f"{p.name}.toc").exists()
                     and p.name != STARTER and p.name not in SEPARATE)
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
        "E:RegisterModule({ name = %s, title = %s, loadOnDemand = false, meta = { [\"X-AetherGuide-Build\"] = %s, [\"X-Part-Of\"] = \"AetherGuide\", Version = %s } })\n"
        % (lua_str(STARTER), lua_str(re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", smeta.get("Title", STARTER))), lua_str(BUILD),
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
