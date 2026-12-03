"""Build the Changelog page (site/changelog/index.html).

Usage: python3 site-src/changelog/build.py          (writes the page)
       python3 site-src/changelog/build.py --check  (fails if the page is out of date)

Sources:
  CHANGELOG.md                      the free add-on (this repo's changelog, as it is)
  site-src/changelog/notes/<id>.md  the campaign and each guide pack, one file each, same format:

      # Professions pack
      ## v1.1.0
      * New: Leatherworking to 300.
      ## v1.0.0
      * First release.

The campaign and packs are private, so their notes are written here by hand
when a version comes out: what changed, in plain words (never route steps).
<id> is the item id from worker/src/products.js (see ORDER below), which also sets
the order on the page.

A version heading may end in "(in progress)": it shows as "Not out yet".
Lines are "* " bullets; `code`, **bold** and *italic* are kept.
"""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import e, inline, render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "changelog" / "index.html"
NOTES = HERE / "notes"
ORDER = ["campaign", "professions", "endgame", "dungeons_classes", "forever_extras", "group_duo", "gold", "battlegrounds",
         "short_sessions", "mounts_pets", "explorer", "treasure", "world_events"]


def parse(text, source):
    """[(version, in_progress, [lines])] from a changelog, newest first as written."""
    versions, title = [], None
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.rstrip()
        if not line.strip():
            continue
        if line.startswith("# "):
            title = title or line[2:].strip()
            continue
        m = re.match(r"^##\s+(\S+)\s*(\(in progress\))?\s*$", line)
        if m:
            versions.append([m.group(1), bool(m.group(2)), []])
            continue
        if not versions:
            raise SystemExit(f"{source}:{n}: text before the first '## version' heading")
        if line.startswith(("* ", "- ")):
            versions[-1][2].append(line[2:].strip())
        elif raw[:1].isspace() and versions[-1][2]:
            versions[-1][2][-1] += " " + line.strip()   # a bullet carried on to the next line
        else:
            raise SystemExit(f"{source}:{n}: expected a '* ' line, got {line[:40]!r}")
    for v, _, lines in versions:
        if not lines:
            raise SystemExit(f"{source}: version {v} has no lines")
    return title, versions


def sources():
    """[(anchor, name, intro, versions)]: the add-on first, then the campaign and packs."""
    _, addon = parse((ROOT / "CHANGELOG.md").read_text(encoding="utf-8"), "CHANGELOG.md")
    out = [("addon", "Free add-on", "The tracker, the arrow and the starter routes.", addon)]
    files = sorted(NOTES.glob("*.md"), key=lambda p: (ORDER.index(p.stem) if p.stem in ORDER else len(ORDER), p.stem)) if NOTES.exists() else []
    for p in files:
        if p.stem not in ORDER:
            raise SystemExit(f"{p.relative_to(ROOT)}: unknown id {p.stem!r}; use one of {', '.join(ORDER)}")
        title, versions = parse(p.read_text(encoding="utf-8"), p.relative_to(ROOT))
        if not title:
            raise SystemExit(f"{p.relative_to(ROOT)}: starts without a '# Name' line")
        out.append((p.stem.replace("_", "-"), title, "", versions))
    return out


def build():
    secs = sources()
    jump = "".join(f'<a class="chip" href="#{e(a)}">{e(name)}</a>' for a, name, _, _ in secs)
    body = []
    for anchor, name, intro, versions in secs:
        first_out = next((v for v, prog, _ in versions if not prog), None)
        cards = []
        for v, prog, lines in versions:
            tag = ('<span class="tag soon">Not out yet</span>' if prog
                   else '<span class="tag newest">Newest</span>' if v == first_out else "")
            items = "".join(f"<li>{inline(t)}</li>" for t in lines)
            vid = f"{anchor}-{re.sub(r'[^A-Za-z0-9]+', '-', v).strip('-')}"
            cards.append(f'<article class="ver card{" filled" if v == first_out else ""}" id="{e(vid)}" aria-labelledby="h-{e(vid)}">'
                         f'<header><h3 id="h-{e(vid)}">{e(v)}</h3>{tag}</header><ul>{items}</ul></article>')
        lead = f'<p class="dim">{e(intro)}</p>' if intro else ""
        body.append(f'<section class="cl" id="{e(anchor)}" aria-labelledby="h-{e(anchor)}"><header class="cl-head">'
                    f'<h2 id="h-{e(anchor)}">{e(name)}</h2>{lead}</header>{"".join(cards)}</section>')
    if len(secs) == 1:
        body.append('<section class="cl" id="packs" aria-labelledby="h-packs"><header class="cl-head"><h2 id="h-packs">Campaign and packs</h2></header>'
                    '<p class="dim">What changes in the campaign and each guide pack will be listed here with each new version.</p></section>')
    jump = f'    <nav class="jump" aria-label="On this page">{jump}</nav>\n' if len(secs) > 1 else ""
    content = (jump +
               f'    <p class="dim patch-note">Wondering if the routes still work after a game patch? See the <a href="../patch/">patch check</a>.</p>\n'
               + "\n".join(body))
    return render(
        title="Changelog", current="changelog", source="site-src/changelog/build.py from CHANGELOG.md and site-src/changelog/notes",
        description="What changed in each version of AetherGuide, the questing guide for WoW: Forever, and of the campaign and every guide pack.",
        eyebrow="What's new", h1="Changelog",
        lede="What changed in each version of the free add-on, the campaign and every guide pack, newest first.",
        body=content, css=CSS)


CSS = """
.jump { display: flex; flex-wrap: wrap; gap: 8px; margin: 26px 0 8px; }
.chip { --cut: 8px; display: inline-flex; align-items: center; min-height: 40px; padding: 8px 14px; font: 600 0.95rem/1 var(--body);
  color: var(--frost); text-decoration: none; border: 1px solid var(--line); background: rgba(16, 28, 52, 0.75);
  clip-path: polygon(var(--cut) 0, 100% 0, 100% calc(100% - var(--cut)), calc(100% - var(--cut)) 100%, 0 100%, 0 var(--cut)); }
.chip:hover { border-color: var(--gold); color: var(--gold); }
.patch-note { margin: 18px 0 0; }
.cl:last-child { margin-bottom: 40px; }
.cl { padding: 34px 0 20px; border-top: 1px solid var(--rule); margin-top: 26px; }
.cl-head { margin-bottom: 18px; }
.cl-head p { margin: 6px 0 0; }
.ver { margin: 0 0 16px; max-width: 900px; padding: 20px 24px 14px; }
.ver.filled { --c: color-mix(in srgb, var(--aether) 55%, var(--line)); }
.ver header { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 14px; }
.ver h3 { font-family: var(--display); font-weight: 600; font-size: 1.35rem; margin: 0; }
.ver ul { margin: 12px 0 0; padding-left: 20px; color: #D6E2F0; }
.ver li { margin-bottom: 8px; font-size: 1.02rem; }
.tag.soon { color: var(--gold); border-style: dashed; }
.tag.newest { color: var(--aether); }
"""


def main():
    write_or_check(OUT, build(), ROOT, "Changelog", "python3 site-src/changelog/build.py")


if __name__ == "__main__":
    main()
