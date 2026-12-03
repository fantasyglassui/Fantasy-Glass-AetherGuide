"""Build the Patch check page (site/patch/index.html) from patch.json.

Usage: python3 site-src/patch/build.py          (writes the page)
       python3 site-src/patch/build.py --check  (fails if the page is out of date or patch.json is wrong)

After a WoW: Forever patch: set "game_patch", play through what changed, then
for each download set "status", "version", "patch", "checked" and any "notes"
(see "_about" in patch.json), run this script and commit both files.
"""
import datetime
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import e, inline, render, write_or_check  # noqa: E402

DATA = HERE / "patch.json"
OUT = ROOT / "site" / "patch" / "index.html"
STATUS = {
    "ok": ("Checked", "Checked against this patch. Everything works."),
    "fixing": ("Fix on the way", "Checked against this patch. Something needs a fix, and it's on the way."),
    "unchecked": ("Not checked yet", "Not checked against the newest patch yet. It most likely still works."),
}
IDS = {"addon", "campaign", "professions", "endgame", "dungeons_classes", "forever_extras"}


def day(value, where):
    try:
        return datetime.date.fromisoformat(value)
    except (TypeError, ValueError):
        raise SystemExit(f"patch.json: {where} must be a date like 2026-12-01, not {value!r}")


def load():
    d = json.loads(DATA.read_text(encoding="utf-8"))
    gp = d.get("game_patch") or {}
    if gp.get("name") and gp.get("released"):
        day(gp["released"], "game_patch.released")
    elif gp.get("name") or gp.get("released"):
        raise SystemExit("patch.json: game_patch needs both a name and a released date (or neither)")
    seen = set()
    for c in d["checks"]:
        cid = c.get("id")
        if cid not in IDS or cid in seen:
            raise SystemExit(f"patch.json: check id {cid!r} is unknown or listed twice")
        seen.add(cid)
        if c.get("status") not in STATUS:
            raise SystemExit(f"patch.json: {cid} has the status {c.get('status')!r}; use {', '.join(STATUS)}")
        if c["status"] != "unchecked":
            for k in ("version", "patch", "checked"):
                if not c.get(k):
                    raise SystemExit(f"patch.json: {cid} is {c['status']} but has no {k!r}")
            day(c["checked"], f"{cid}.checked")
    return d


def nice(d):
    return f"{d.day} {d.strftime('%B %Y')}"


def build():
    d = load()
    gp = d.get("game_patch") or {}
    current = gp.get("name")
    if current:
        banner = (f'<p class="patch card filled"><span class="eyebrow">Newest game patch</span>'
                  f'<strong>{e(current)}</strong> <span class="dim">out {e(nice(day(gp["released"], "")))}</span></p>')
    else:
        banner = ('<p class="patch card filled"><span class="eyebrow">Newest game patch</span>'
                  '<strong>No check recorded yet.</strong> <span class="dim">The first check will show here after the next WoW: Forever patch.</span></p>')
    cards = []
    for c in d["checks"]:
        status = c["status"]
        # A check against an older patch doesn't count for the newest one.
        if status != "unchecked" and current and c["patch"] != current:
            status = "unchecked"
        name, text = STATUS[status]
        facts = ""
        if c["status"] != "unchecked":
            facts = (f'<p class="facts">Version <strong>{e(c["version"])}</strong> checked against '
                     f'<strong>{e(c["patch"])}</strong> on {e(nice(day(c["checked"], "")))}.</p>')
        notes = f'<p class="notes">{inline(c["notes"])}</p>' if c.get("notes") else ""
        cards.append(f'<li class="check card" data-status="{e(status)}"><span class="tag {e(status)}">{e(name)}</span>'
                     f'<h2>{e(c["name"])}</h2><p class="dim">{e(text)}</p>{facts}{notes}</li>')
    body = (f"    {banner}\n    <ul class=\"checks\">{''.join(cards)}</ul>\n"
            '    <aside class="card how"><h2>How we check</h2><p>After each WoW: Forever patch we play through the parts of the routes '
            'the patch touched, and look for quests, people and places that moved or changed. Anything that needs a fix goes in the next '
            'version, and the <a href="../changelog/">changelog</a> says what changed. Found something we missed? Tell us on '
            '<a href="https://discord.gg/qeSMwQWyPR">our Discord</a> (type <code>/ag bug</code> in game and paste the report).</p></aside>')
    return render(
        title="Patch check", current=None, source="site-src/patch/build.py from site-src/patch/patch.json",
        description="Whether AetherGuide's routes have been checked against the newest WoW: Forever patch.",
        eyebrow="After each game patch", h1="Patch check",
        lede="Whether the routes have been checked against the newest WoW: Forever patch.",
        body=body, css=CSS)


CSS = """
.patch { margin: 30px 0 26px; max-width: 760px; padding: 18px 24px; }
.patch .eyebrow { margin-bottom: 6px; }
.patch strong { font-family: var(--display); font-weight: 600; font-size: 1.4rem; margin-right: 10px; }
.checks { list-style: none; margin: 0; padding: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 340px), 1fr)); gap: 16px; }
.check { padding: 20px 22px 16px; }
.check h2 { font-family: var(--body); font-weight: 700; font-size: 1.25rem; margin: 12px 0 4px; }
.check p { margin: 0 0 6px; font-size: 1rem; }
.check .facts { color: var(--frost); }
.check .notes { color: #D6E2F0; border-left: 2px solid var(--line); padding-left: 12px; margin-top: 10px; }
.check[data-status="ok"] { --c: color-mix(in srgb, var(--aether) 55%, var(--line)); }
.check[data-status="fixing"] { --c: color-mix(in srgb, var(--gold) 60%, var(--line)); }
.tag.ok { color: var(--aether); }
.tag.ok::before { content: "\\2713"; margin-right: 6px; }
.tag.fixing { background: var(--gold); border-color: var(--gold); color: var(--on-gold); }
.tag.unchecked { color: var(--mist); border-style: dashed; }
.how { margin: 34px 0 56px; max-width: 900px; }
.how h2 { font-size: 1.5rem; margin-bottom: 8px; }
.how p { margin: 0; }
"""


def main():
    write_or_check(OUT, build(), ROOT, "Patch check", "python3 site-src/patch/build.py")


if __name__ == "__main__":
    main()
