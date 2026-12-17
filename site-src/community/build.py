"""The Community guides library: player-made routes the owner has reviewed.

Players share a route as text (in game, /ag studio publish). When a route is
reviewed, the owner adds its text here; this script then writes three things:

  site/community/index.html      the library page (empty and friendly at first)
  site/community/<id>-r<n>.txt   each reviewed route's text, to copy
  CommunityLibrary.lua           the list the add-on ships with: id, revision
                                 and content check of each reviewed route, so
                                 the game can say a route is reviewed (and
                                 that a newer revision exists) without going
                                 online

The list is site-src/community/guides.json; the texts live in
site-src/community/texts/. Don't edit the generated files by hand.

Usage:
  python3 site-src/community/build.py                       (write everything)
  python3 site-src/community/build.py --check               (fail if anything is out of date)
  python3 site-src/community/build.py add FILE [--note TEXT] [--date YYYY-MM-DD]
        FILE holds one route text (AG2:...) published with /ag studio publish.
        Checks it, records its id, revision and content check, copies it in.
  python3 site-src/community/build.py remove ID [REVISION]
"""
import datetime
import json
import math
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import e, render  # noqa: E402

DATA = HERE / "guides.json"
TEXTS = HERE / "texts"
OUT_DIR = ROOT / "site" / "community"
OUT = OUT_DIR / "index.html"
LUA = ROOT / "CommunityLibrary.lua"
DISCORD = "https://discord.gg/qeSMwQWyPR"
MAX_TEXT = 8 * 1024 * 1024

# ---------------------------------------------------------------------------
# AG2 route text (the engine's RouteCodec.lua, read only: nothing is run)
# ---------------------------------------------------------------------------


class RouteError(ValueError):
    pass


def checksum(body):
    a, b = 1, 0
    for c in body:
        a = (a + c) % 65521
        b = (b + a) % 65521
    return "%04x%04x" % (b, a)


def decode(body):
    """AG2 body (bytes) -> Lua-like values: dict, str (latin-1), float, bool."""
    pos = 0

    def length():
        nonlocal pos
        stop = body.find(b":", pos)
        if stop < 0 or stop - pos > 9 or not body[pos:stop].isdigit():
            raise RouteError("Invalid length")
        n = int(body[pos:stop])
        pos = stop + 1
        return n

    def get(depth):
        nonlocal pos
        if depth > 24:
            raise RouteError("Route complexity limit")
        if pos >= len(body):
            raise RouteError("Truncated route")
        tag = body[pos:pos + 1]
        pos += 1
        if tag == b"t":
            return True
        if tag == b"f":
            return False
        if tag in (b"s", b"n"):
            n = length()
            if n > len(body) - pos:
                raise RouteError("Truncated route")
            s = body[pos:pos + n]
            pos += n
            if tag == b"n":
                try:
                    v = float(s)
                except ValueError:
                    raise RouteError("Invalid number") from None
                if not math.isfinite(v):
                    raise RouteError("Invalid number")
                return v
            return re.sub(rb"%([0-9A-Fa-f]{2})", lambda m: bytes([int(m.group(1), 16)]), s).decode("latin-1")
        if tag == b"m":
            n = length()
            t = {}
            for _ in range(n):
                k = get(depth + 1)
                if isinstance(k, (dict, bool)):
                    raise RouteError("Invalid key")
                if k in t:
                    raise RouteError("Duplicate key")
                t[k] = get(depth + 1)
            return t
        raise RouteError("Unknown route token")

    v = get(0)
    if pos != len(body):
        raise RouteError("Trailing route data")
    return v


def _escape(s):
    raw = s.encode("latin-1")
    return re.sub(rb"[%\x00-\x20\x7f]", lambda m: b"%%%02X" % m.group(0)[0], raw)


def encode(v):
    out = []

    def put(x):
        if isinstance(x, bool):
            out.append(b"t" if x else b"f")
        elif isinstance(x, (int, float)):
            s = ("%.17g" % x).encode()
            out.append(b"n%d:%s" % (len(s), s))
        elif isinstance(x, str):
            s = _escape(x)
            out.append(b"s%d:%s" % (len(s), s))
        elif isinstance(x, dict):
            # Lua's order: numbers before strings, each in its own order.
            keys = sorted(x, key=lambda k: (0, k, "") if isinstance(k, (int, float)) else (1, 0, k))
            out.append(b"m%d:" % len(keys))
            for k in keys:
                put(k)
                put(x[k])
        else:
            raise RouteError("Unsupported route value")

    put(v)
    return b"".join(out)


def fingerprint(body):
    """E:StepContentFingerprint of an encoded value."""
    a = b = 0
    for c in body:
        a = (a * 131 + c) % 2147483647
        b = (b * 137 + c) % 2147483629
    return "data:%d:%08x:%08x" % (len(body), a, b)


def steps_of(g):
    s = g.get("steps")
    if not isinstance(s, dict):
        return []
    return [s[float(i)] for i in range(1, len(s) + 1) if float(i) in s]


def parse(raw):
    """A route text -> its guide (dict). Raises RouteError."""
    if isinstance(raw, str):
        raw = raw.encode("latin-1", errors="strict")
    raw = raw.lstrip()
    if len(raw) > MAX_TEXT + 32:
        raise RouteError("Route text too large")
    m = re.match(rb"AG2:([0-9a-fA-F]{8}):(.*)\Z", raw, re.S)
    if not m:
        raise RouteError("Not an AG2 route text (it starts with AG2:)")
    sum_, body = m.group(1).decode().lower(), m.group(2)
    if checksum(body) != sum_:
        raise RouteError("The text was changed or cut short (its check doesn't match)")
    g = decode(body)
    if not isinstance(g, dict) or not isinstance(g.get("id"), str) or not g["id"] or re.search(r"[\x00-\x1f|]", g["id"]):
        raise RouteError("Invalid guide ID")
    if not isinstance(g.get("title"), str) or not g["title"]:
        raise RouteError("Invalid title")
    steps = g.get("steps")
    if not isinstance(steps, dict) or not steps or len(steps_of(g)) != len(steps):
        raise RouteError("Invalid step array")
    return g


def content_hash(g):
    """StudioPublish's SP.ContentHash: the route without its publishing details."""
    copy = {k: v for k, v in g.items() if k not in ("publish", "source")}
    # A community route kept under its own id in game (9.0, 9299) is checked as first shared.
    src = g.get("source")
    if isinstance(src, dict) and isinstance(src.get("id"), str) and src["id"]:
        copy["id"] = src["id"]
    return fingerprint(encode(copy))


def text(s):
    """A decoded route string (bytes as latin-1) as the text it is (UTF-8)."""
    return s.encode("latin-1").decode("utf-8", "replace") if isinstance(s, str) else s


SHARING = {
    "free": "Anyone may share and change it.",
    "credit": "Anyone may share and change it, naming its author.",
    "ask": "Ask its author before you share it again.",
    "none": "Its author doesn't want it shared again.",
}


def attribution(pub):
    """The author's own credit, sharing wish and terms (9.0, 9292), and the earlier
    authors a route was based on, as the route text carries them. Only what it says."""
    a = pub.get("attribution") if isinstance(pub.get("attribution"), dict) else {}

    def words(v, n=200):
        return re.sub(r"[\x00-\x1f|]", " ", text(v)).strip()[:n] if isinstance(v, str) else ""

    out = {}
    for k in ("credit", "terms"):
        if words(a.get(k)):
            out[k] = words(a.get(k))
    if a.get("sharing") in SHARING:
        out["sharing"] = a["sharing"]
    up = a.get("upstream")
    if isinstance(up, dict):
        names = []
        for i in sorted(k for k in up if isinstance(k, float)):
            u = up[i]
            if isinstance(u, dict):
                names.append({"id": words(u.get("id"), 200), "author": words(u.get("author"), 48),
                              **({"sharing": u["sharing"]} if u.get("sharing") in SHARING else {}),
                              **({"terms": words(u.get("terms"))} if words(u.get("terms")) else {})})
        if names:
            out["upstream"] = names[:8]
    return out


def entry_for(raw, note="", date=None):
    """The library entry for a published route text."""
    g = parse(raw)
    pub = g.get("publish")
    if not isinstance(pub, dict) or not isinstance(pub.get("revision"), float) or pub["revision"] < 1 \
            or pub["revision"] % 1:
        raise RouteError("Only published routes go in the library: in game, /ag studio publish gives the text")
    h = content_hash(g)
    if isinstance(pub.get("hash"), str) and pub["hash"] != h:
        raise RouteError("The route was changed after it was published: publish it again")
    steps = steps_of(g)
    quests = {s.get("questId") for s in steps if isinstance(s, dict) and s.get("questId")}
    lv = [g.get("minLevel"), g.get("maxLevel")]
    return {
        "id": text(g["id"]), "revision": int(pub["revision"]), "hash": h,
        "title": text(g["title"]), "author": text(pub.get("author")) if isinstance(pub.get("author"), str) else "",
        "faction": g.get("faction") if g.get("faction") in ("Alliance", "Horde", "Both") else "Both",
        "levels": [int(x) for x in lv] if all(isinstance(x, float) for x in lv) else None,
        "steps": len(steps), "quests": len(quests),
        "reviewed": date or datetime.date.today().isoformat(), "note": note,
        **({"attribution": attribution(pub)} if attribution(pub) else {}),
    }


# ---------------------------------------------------------------------------
# The list
# ---------------------------------------------------------------------------


def slug(text):
    return re.sub(r"[^A-Za-z0-9_-]+", "_", text).strip("_")[:80] or "route"


def text_name(entry):
    return f"{slug(entry['id'])}-r{entry['revision']}.txt"


def load():
    d = json.loads(DATA.read_text(encoding="utf-8"))
    seen = set()
    for g in d["guides"]:
        key = (g["id"], g["revision"])
        if key in seen:
            raise SystemExit(f"guides.json: {g['id']} revision {g['revision']} is listed twice")
        seen.add(key)
        path = TEXTS / text_name(g)
        if not path.exists():
            raise SystemExit(f"guides.json: {g['id']} revision {g['revision']} has no text ({path.relative_to(ROOT)})")
        got = entry_for(path.read_bytes(), g.get("note", ""), g.get("reviewed"))
        for k in ("hash", "title", "id", "revision"):
            if got[k] != g[k]:
                raise SystemExit(f"guides.json: {g['id']} revision {g['revision']}: its text says {k} {got[k]!r}, "
                                 f"the list says {g[k]!r}")
        if not re.match(r"^\d{4}-\d{2}-\d{2}$", str(g.get("reviewed", ""))):
            raise SystemExit(f"guides.json: {g['id']} revision {g['revision']} needs a \"reviewed\" date")
    return d


def save(d):
    d["guides"].sort(key=lambda g: (g["title"].lower(), g["id"], g["revision"]))
    DATA.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def add(path, note="", date=None):
    raw = pathlib.Path(path).read_bytes().strip()
    entry = entry_for(raw, note, date)
    d = json.loads(DATA.read_text(encoding="utf-8"))
    if any(g["id"] == entry["id"] and g["revision"] == entry["revision"] for g in d["guides"]):
        raise SystemExit(f"{entry['id']} revision {entry['revision']} is in the library already")
    TEXTS.mkdir(exist_ok=True)
    (TEXTS / text_name(entry)).write_bytes(raw)
    d["guides"].append(entry)
    save(d)
    print(f"Added {entry['title']} ({entry['id']}) revision {entry['revision']}. Run the build next.")
    return entry


def remove(gid, revision=None):
    d = json.loads(DATA.read_text(encoding="utf-8"))
    keep, gone = [], []
    for g in d["guides"]:
        (gone if g["id"] == gid and (revision is None or g["revision"] == int(revision)) else keep).append(g)
    if not gone:
        raise SystemExit(f"{gid} isn't in the library")
    for g in gone:
        p = TEXTS / text_name(g)
        if p.exists():
            p.unlink()
    d["guides"] = keep
    save(d)
    print(f"Removed {len(gone)} entr{'y' if len(gone) == 1 else 'ies'} for {gid}. Run the build next.")


# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------


def lua_string(s):
    out = []
    for ch in s.encode("utf-8"):
        c = chr(ch)
        if c in '"\\':
            out.append("\\" + c)
        elif 32 <= ch < 127:
            out.append(c)
        else:
            out.append("\\%d" % ch)
    return '"' + "".join(out) + '"'


def lua_file(d):
    lines = [
        "-- The community library's reviewed routes (8.0, CommunityGuides.lua reads it).",
        "-- Generated by site-src/community/build.py from site-src/community/guides.json. Don't edit by hand.",
        "local ADDON_NAME, NS = ...",
        "local E = AetherGuide",
        "if not E then return end",
        "E.CommunityLibrary = {",
    ]
    for g in d["guides"]:
        lines.append("    { id = %s, revision = %d, hash = %s, title = %s, author = %s, reviewed = %s }," % (
            lua_string(g["id"]), g["revision"], lua_string(g["hash"]), lua_string(g["title"]),
            lua_string(g.get("author") or ""), lua_string(g["reviewed"])))
    lines.append("}")
    return "\n".join(lines) + "\n"


CSS = """
.lib { list-style: none; margin: 32px 0 0; padding: 0; display: grid; gap: 12px; }
.lib li { padding: 16px 20px; background: var(--fill); border-left: 3px solid #7BE0A0; }
.lib h3 { margin: 0 0 4px; font: 700 1.15rem/1.3 var(--body); }
.lib .who { color: var(--mist); font-size: 1rem; margin: 0 0 6px; }
.lib .note { margin: 6px 0 8px; }
.lib .acts { display: flex; flex-wrap: wrap; gap: 10px; margin-top: 8px; }
.lib button, .lib a.get { font: 700 1rem var(--body); color: var(--on-gold); background: var(--gold); border: 0;
  padding: 9px 16px; min-height: 44px; cursor: pointer; text-decoration: none; display: inline-flex; align-items: center; }
.lib a.get { background: transparent; color: var(--aether); border: 1px solid var(--line); }
.empty { margin: 32px 0 0; }
.empty h2 { font-size: 1.5rem; margin-bottom: 10px; }
.how { margin: 40px 0 56px; display: grid; grid-template-columns: repeat(3, 1fr); gap: 16px; }
.how h2 { font-size: 1.25rem; margin-bottom: 8px; }
.how p, .how ol { margin: 0 0 8px; color: var(--mist); }
.how ol { padding-left: 1.2em; }
@media (max-width: 860px) { .how { grid-template-columns: 1fr; } }
"""

SCRIPT = """
<script>
(function () {
  document.querySelectorAll("button[data-text]").forEach(function (b) {
    b.addEventListener("click", function () {
      fetch(b.getAttribute("data-text")).then(function (r) { if (!r.ok) throw new Error(r.status); return r.text(); })
        .then(function (t) { return navigator.clipboard.writeText(t.trim()); })
        .then(function () { b.textContent = "Copied: in game, type /ag import and paste"; })
        .catch(function () { b.textContent = "Couldn't copy: open the text instead"; });
    });
  });
})();
</script>
"""


def item(g):
    lv = f" · levels {g['levels'][0]}-{g['levels'][1]}" if g.get("levels") else ""
    side = "Alliance and Horde" if g["faction"] == "Both" else g["faction"]
    who = f"by {e(g['author'])} · " if g.get("author") else ""
    note = f'<p class="note">{e(g["note"])}</p>' if g.get("note") else ""
    a = g.get("attribution") or {}
    terms = [SHARING[a["sharing"]]] if a.get("sharing") in SHARING else []
    if a.get("credit"):
        terms.append("Credits: " + a["credit"])
    if a.get("terms"):
        terms.append("Terms: " + a["terms"])
    for u in a.get("upstream") or []:
        terms.append(f"Based on {u.get('id') or '?'} by {u.get('author') or 'someone'}."
                     + (" " + SHARING[u["sharing"]] if u.get("sharing") in SHARING else "")
                     + (" Terms: " + u["terms"] if u.get("terms") else ""))
    note += f'<p class="terms">{e(" ".join(terms))}</p>' if terms else ""
    name = text_name(g)
    return f"""      <li>
        <h3>{e(g['title'])}</h3>
        <p class="who">{who}{e(side)}{lv} · {g['steps']} steps · revision {g['revision']} · reviewed {e(g['reviewed'])}</p>
        {note}
        <div class="acts"><button type="button" data-text="{e(name)}">Copy the route</button><a class="get" href="{e(name)}">Open the text</a></div>
      </li>"""


def latest_only(guides):
    best = {}
    for g in guides:
        if g["id"] not in best or g["revision"] > best[g["id"]]["revision"]:
            best[g["id"]] = g
    return sorted(best.values(), key=lambda g: (g["title"].lower(), g["id"]))


def page(d):
    shown = latest_only(d["guides"])
    if shown:
        listing = '    <ul class="lib">\n' + "\n".join(item(g) for g in shown) + "\n    </ul>\n" + SCRIPT
    else:
        listing = f"""    <div class="card filled empty">
      <h2>No guides here yet</h2>
      <p>This is where routes made by players go once they've been checked. Be the first: make a route in game and
      share it on the <a href="{DISCORD}">Discord</a>.</p>
    </div>"""
    how = f"""    <div class="how">
      <div class="card"><h2>Use a guide</h2><ol><li>Copy a route above.</li><li>In game, type <code>/ag import</code> and paste it.</li>
        <li>Already have an older revision? The add-on tells you, and <code>/ag studio update</code> swaps it in.</li></ol></div>
      <div class="card"><h2>Share yours</h2><ol><li>Make a route with <code>/ag edit</code> or the route studio.</li>
        <li>Type <code>/ag studio publish</code> and copy the text.</li>
        <li>Post it on the <a href="{DISCORD}">Discord</a> in <strong>#aetherguide-routes</strong> and say what it's good for.</li></ol></div>
      <div class="card"><h2>What "reviewed" means</h2><p>Every route here was played through and checked by hand before it went up.
        The add-on knows each reviewed route by its content, so <code>/ag studio community</code> shows which of yours are reviewed. A route
        changed after its review isn't marked reviewed any more.</p></div>
    </div>"""
    return render(
        title="Community guides", source="site-src/community/build.py", current=None,
        description="Routes made by AetherGuide players, checked by hand before they go up. Copy one and import it in game.",
        eyebrow="Community", h1="Community guides",
        lede="Routes made by other players, each one checked by hand before it goes up. Copy one, then in game type "
             "<code>/ag import</code> and paste it.",
        body=listing + "\n" + how, css=CSS)


def outputs(d):
    """{path: bytes} for everything the build writes."""
    out = {OUT: page(d).encode("utf-8"), LUA: lua_file(d).encode("utf-8")}
    for g in d["guides"]:
        out[OUT_DIR / text_name(g)] = (TEXTS / text_name(g)).read_bytes()
    return out


def build(check=False):
    d = load()
    want = outputs(d)
    stale = [p for p, b in want.items() if not p.exists() or p.read_bytes() != b]
    extra = [p for p in OUT_DIR.glob("*.txt") if p not in want] if OUT_DIR.exists() else []
    if check:
        if stale or extra:
            names = ", ".join(str(p.relative_to(ROOT)) for p in stale + extra)
            raise SystemExit(f"Community guides out of date ({names}): run python3 site-src/community/build.py")
        print("Community guides page is up to date.")
        return
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for p, b in want.items():
        p.write_bytes(b)
        print(f"Wrote {p.relative_to(ROOT)}")
    for p in extra:
        p.unlink()
        print(f"Removed {p.relative_to(ROOT)}")


def main(argv):
    if argv[:1] == ["add"] and len(argv) >= 2:
        note, date = "", None
        rest = argv[2:]
        while rest:
            flag = rest.pop(0)
            if flag == "--note" and rest:
                note = rest.pop(0)
            elif flag == "--date" and rest:
                date = rest.pop(0)
            else:
                raise SystemExit(__doc__)
        try:
            add(argv[1], note, date)
        except RouteError as err:
            raise SystemExit(f"Not added: {err}")
        return
    if argv[:1] == ["remove"] and len(argv) in (2, 3):
        remove(argv[1], argv[2] if len(argv) == 3 else None)
        return
    if argv and argv != ["--check"]:
        raise SystemExit(__doc__)
    build(check=argv == ["--check"])


if __name__ == "__main__":
    main(sys.argv[1:])
