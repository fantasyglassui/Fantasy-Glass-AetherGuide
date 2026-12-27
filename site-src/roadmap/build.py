"""Build the Roadmap page (site/roadmap/index.html) from roadmap.json.

Usage: python3 site-src/roadmap/build.py          (writes the page)
       python3 site-src/roadmap/build.py --check  (fails if the page is out of date)

Same shape as fantasyglassui.com/roadmap: every idea with its status and no dates, the Ready ideas first
(newest version first), then one section per group, a filter by status, and an "Ideas welcome" box.
"""
import html
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import sitepage  # noqa: E402
ROOT = HERE.parent.parent
DATA = HERE / "roadmap.json"
OUT = ROOT / "site" / "roadmap" / "index.html"
EMAIL = "email-forwarding@fantasyglassui.com"


def e(t):
    return html.escape(str(t), quote=True)


def vkey(v):
    return [int(x) for x in str(v).split(".") if x.isdigit()]


def load():
    d = json.loads(DATA.read_text(encoding="utf-8"))
    statuses = {s["id"] for s in d["statuses"]}
    groups = {g["id"] for g in d["groups"]}
    seen = set()
    for i in d["ideas"]:
        if i["status"] not in statuses:
            raise SystemExit(f"roadmap.json: idea {i['n']} has the status {i['status']!r}")
        if i["group"] not in groups:
            raise SystemExit(f"roadmap.json: idea {i['n']} has the group {i['group']!r}")
        if i["n"] in seen:
            raise SystemExit(f"roadmap.json: two ideas numbered {i['n']}")
        if i["status"] in ("ready", "almost", "progress") and not i.get("version"):
            raise SystemExit(f"roadmap.json: {i['status']} idea {i['n']} has no \"version\"")
        if i.get("preview") and (i["status"] not in ("almost", "progress", "next") or not i.get("version")):
            raise SystemExit(f"roadmap.json: idea {i['n']} has a preview but isn't Next, In progress or Almost complete with a version")
        if i.get("pack") and i["group"] == "addon":
            raise SystemExit(f"roadmap.json: idea {i['n']} is in the free add-on but names a pack")
        seen.add(i["n"])
    return d


def previews(d):
    """[(version, [ideas])]: the Next and In-progress ideas with a preview, oldest version first."""
    out = {}
    for i in d["ideas"]:
        if i["status"] in ("almost", "progress", "next") and i.get("preview"):
            out.setdefault(str(i["version"]), []).append(i)
    return [(v, out[v]) for v in sorted(out, key=vkey)]


def anchor(v):
    return "coming-" + str(v).replace(".", "-")


def coming(d, sname):
    gorder = {g["id"]: k for k, g in enumerate(d["groups"])}
    secs = []
    for v, ideas in previews(d):
        a = anchor(v)
        cards = "".join(
            f'<article class="pv card{" headline" if i.get("headline") else ""}" aria-labelledby="pv-h-{i["n"]}"><span class="tag {e(i["status"])}">{e(sname[i["status"]])}</span>'
            f'<h3 id="pv-h-{i["n"]}">{e(i["title"])}</h3><p>{e(i["preview"])}</p></article>'
            for i in sorted(ideas, key=lambda i: (i.get("headline", 99), gorder[i["group"]], i["n"])))
        secs.append(f'<section class="rm-coming" id="{a}" aria-labelledby="h-{a}"><header><span class="eyebrow">Preview</span>'
                    f'<h2 id="h-{a}">Coming in {e(v)}</h2>'
                    f'<p class="dim">What the ideas marked for {e(v)} will do once they are out, in plain words.</p></header>'
                    f'<p class="notyet" role="note"><b class="tag-soon">Not out yet</b> {e(v)} is not out yet and has no date. '
                    f'Any of this may change before it comes out.</p><div class="previews">{cards}</div></section>')
    return "\n".join(secs)


def pack_line(i):
    """Where an idea goes: a pack people already own gets it as a free update."""
    if not i.get("pack"):
        return ""
    where = "the Campaign" if i["pack"] == "Campaign" else f'the {i["pack"]} pack'
    return f'<p class="pk">In {e(where)}, free for owners</p>'


def card(i, sname, meta):
    return (f'<li class="idea card" data-status="{e(i["status"])}"><span class="tag {e(i["status"])}">{e(sname)}</span>'
            f'{meta}<h3>{e(i["title"])}</h3><p>{e(i["text"])}</p>{pack_line(i)}</li>')


def build():
    d = load()
    order = [s["id"] for s in d["statuses"]]
    sname = {s["id"]: s["name"] for s in d["statuses"]}
    stext = {s["id"]: s["text"] for s in d["statuses"]}
    gname = {g["id"]: g["name"] for g in d["groups"]}
    count = {s: sum(1 for i in d["ideas"] if i["status"] == s) for s in order}

    legend = "".join(f'<li><span class="tag {e(s["id"])}">{e(s["name"])}</span> {e(s["text"])}</li>' for s in d["statuses"])
    legend += ('</ul><details class="criteria"><summary>When an idea moves from one status to the next</summary><dl>'
               + "".join(f'<dt><span class="tag {e(s["id"])}">{e(s["name"])}</span></dt><dd>{e(s["criteria"])}</dd>'
                         for s in d["statuses"] if s.get("criteria")) + '</dl></details><ul hidden>')
    chips = [f'<button class="chip" type="button" data-show="all" aria-pressed="true">All <span>{len(d["ideas"])}</span></button>']
    chips += [f'<button class="chip" type="button" data-show="{e(s["id"])}" aria-pressed="false">{e(s["name"])} <span>{count[s["id"]]}</span></button>'
              for s in d["statuses"]]

    done = sorted((i for i in d["ideas"] if i["status"] == "ready"), key=lambda i: ([-x for x in vkey(i["version"])], i["n"]))
    latest = done[0]["version"] if done else None
    ritems = "".join(card(i, sname["ready"], f'<span class="ver">Version {e(i["version"])} · {e(gname[i["group"]])}</span>') for i in done) \
        or '<li class="empty dim">Nothing here yet: ideas move here as they come out.</li>'
    secs = [f'<section class="rm-group rm-ready" id="ready" data-keep="ready" aria-labelledby="h-ready"><header><h2 id="h-ready">Ready</h2>'
            f'<p class="dim">{e(stext["ready"])}</p></header><ul class="ideas">{ritems}</ul></section>']
    pv = coming(d, sname)
    if pv:
        secs.append(pv)
    for g in d["groups"]:
        ideas = sorted((i for i in d["ideas"] if i["group"] == g["id"] and i["status"] != "ready"),
                       key=lambda i: (order.index(i["status"]), i["n"]))
        if not ideas:
            continue
        items = "".join(card(i, sname[i["status"]],
                             f'<span class="ver">Expected in {e(i["version"])}</span>' if i.get("version") else "")
                        for i in ideas)
        secs.append(f'<section class="rm-group" id="{e(g["id"])}" aria-labelledby="h-{e(g["id"])}"><header><h2 id="h-{e(g["id"])}">{e(g["name"])}</h2>'
                    f'<p class="dim">{e(g["text"])}</p></header><ul class="ideas">{items}</ul></section>')

    # What each release is known for, in a few words, for "Just out in ...".
    highlights = {
        "1.16": "the full 12–60 campaign, every leveling dungeon and Forever's new zones",
        "2.0": "smart travel, quests taken and handed in for you, the gear advisor, the activity center and four guide packs",
        "4.5": "nine new ways to level, the new dashboard, starting at any level and Hardcore safety helpers",
        "5.0": "Dashboard 2.0, the side panel, smarter routes and travel planned as one network",
        "6.0": "turn-by-turn directions, the quest radar, the discovery journal and the exploration atlas",
        "7.0": "the Adventure Director, the world book, collections and your chronicle",
        "8.0": "how sure the data is, the leveling lab, instance mastery, the class academy, the completionist and your guides shared",
    }
    just_out = (f' Just out in {e(latest)}: {e(highlights[latest])}, under <a href="#ready">Ready</a>.'
                if latest in highlights else f' Just out in {e(latest)}: see <a href="#ready">Ready</a>.' if latest else "")
    p = previews(d)
    if p:
        just_out += f' Next up: <a href="#{anchor(p[0][0])}">what\'s coming in {e(p[0][0])}</a>.'

    return TEMPLATE.format(legend=legend, chips="".join(chips), sections="\n".join(secs), just_out=just_out, email=EMAIL,
                           fonts=sitepage.FONTS, bar=sitepage.bar("roadmap"), footer=sitepage.footer())


TEMPLATE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Roadmap · AetherGuide</title>
<meta name="description" content="What is coming to AetherGuide, the questing guide for WoW: Forever, and what is being thought about. No dates.">
<!-- Generated by site-src/roadmap/build.py from site-src/roadmap/roadmap.json. Edit the data, not this file. -->
<link rel="icon" href="../logo.svg" type="image/svg+xml">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
{fonts}
<link rel="stylesheet" href="../site.css">
<style>
.sr-only {{ position: absolute !important; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); clip-path: inset(50%); white-space: nowrap; }}
:root {{ --raised: rgba(255, 255, 255, 0.05); --on-gold: #1A1206; --aether: var(--blue-hi); }}
.nodates {{ margin: 14px 0 0; max-width: 70ch; }}
.rm {{ padding: 26px 0 56px; }}
ul.legend {{ list-style: none; margin: 0 0 22px; padding: 0; display: flex; flex-wrap: wrap; gap: 10px 28px; color: var(--mist); font-size: .95rem; }}
ul.legend li {{ display: flex; align-items: center; gap: 10px; }}
details.criteria {{ margin: -8px 0 24px; color: var(--mist); }}
details.criteria summary {{ cursor: pointer; color: var(--aether); min-height: 32px; }}
details.criteria dl {{ display: grid; grid-template-columns: max-content 1fr; gap: 10px 16px; margin: 14px 0 0; align-items: start; }}
details.criteria dd {{ margin: 0; }}
.tag.ready {{ color: var(--aether); }}
.tag.ready::before {{ content: "\\2713"; margin-right: 6px; font-weight: 700; }}
.tag.progress {{ background: var(--aether); border-color: var(--aether); color: var(--on-gold); }}
.tag.almost {{ background: color-mix(in srgb, var(--aether) 55%, var(--gold)); border-color: var(--gold); color: var(--on-gold); }}
.tag.next {{ background: var(--gold); border-color: var(--gold); color: var(--on-gold); }}
.tag.planned {{ color: var(--gold); }}
.tag.thinking {{ color: var(--mist); border-style: dashed; }}
.filters {{ display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 18px; }}
.chip {{ display: inline-flex; align-items: center; gap: 4px; min-height: 40px; padding: 8px 16px; border-radius: 999px;
  font: 600 0.92rem/1 var(--font); color: var(--text); cursor: pointer; border: 1px solid var(--line); background: var(--raised); }}
.chip:hover {{ border-color: var(--gold); color: var(--gold); }}
.chip[aria-pressed="true"] {{ background: var(--gold); border-color: var(--gold); color: var(--on-gold); }}
.chip span {{ opacity: .75; margin-left: 4px; font-variant-numeric: tabular-nums; }}
.chip:focus-visible {{ outline: 2px solid currentColor; outline-offset: -6px; }}
.card {{ --c: var(--line); border-color: var(--c); }}
.rm-group {{ padding: 36px 0 6px; border-top: 1px solid var(--line); }}
.rm-group[hidden] {{ display: none; }}
.rm-group header {{ display: flex; flex-wrap: wrap; align-items: baseline; gap: 4px 18px; margin-bottom: 18px; }}
.rm-group header p {{ margin: 0; }}
.rm-ready {{ border-top: 0; padding-top: 6px; }}
.rm-ready .empty {{ padding: 14px 0; list-style: none; }}
ul.ideas {{ list-style: none; margin: 0; padding: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 270px), 1fr)); gap: 16px; }}
.idea {{ padding: 18px 20px 16px; }}
.idea[hidden] {{ display: none; }}
.idea h3 {{ font-size: 1.2rem; font-weight: 700; margin: 12px 0 6px; }}
.idea p {{ margin: 0; font-size: 1rem; color: var(--mist); }}
.idea .ver {{ display: inline-block; margin-left: 10px; color: var(--mist); font-size: .9rem; }}
.idea .pk {{ margin-top: 8px; color: var(--mist); font-size: .9rem; }}
.idea:has(.tag.ready), .idea:has(.tag.almost), .idea:has(.tag.progress) {{ --c: color-mix(in srgb, var(--aether) 55%, var(--line)); }}
.idea:has(.tag.next) {{ --c: color-mix(in srgb, var(--gold) 60%, var(--line)); }}
.rm-coming {{ padding: 36px 0 10px; border-top: 1px solid var(--line); }}
.rm-coming[hidden] {{ display: none; }}
.rm-coming header {{ display: grid; gap: 8px; margin-bottom: 16px; }}
.rm-coming header .eyebrow, .rm-coming header p {{ margin: 0; }}
.notyet {{ margin: 0 0 20px; padding: 12px 16px; border: 1px dashed var(--line-strong); border-radius: 12px; max-width: 80ch; line-height: 1.7; }}
.notyet .tag-soon {{ margin-right: 10px; vertical-align: 1px; }}
.tag-soon {{ display: inline-flex; vertical-align: middle; align-items: center; min-height: 24px; padding: 2px 10px; border-radius: 999px; font: 600 .78rem/1.1 var(--font); color: var(--gold); border: 1px dashed currentColor; white-space: nowrap; }}
.previews {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 440px), 1fr)); gap: 18px; }}
.pv {{ --c: color-mix(in srgb, var(--gold) 60%, var(--line)); padding: 20px 22px 18px; }}
.pv.headline {{ --c: rgba(246, 194, 90, 0.55); }}
.pv h3 {{ font-size: 1.3rem; font-weight: 700; margin: 12px 0 8px; }}
.pv p {{ margin: 0; color: var(--mist); }}
.welcome {{ margin-top: 34px; padding: 26px 28px; }}
.welcome h2 {{ margin-bottom: 8px; }}
.welcome p {{ margin: 0; font-size: 1.05rem; }}
</style>
</head>
<body>
{bar}
<main class="wrap">
    <div class="page-head">
      <span class="eyebrow">What's next</span>
      <h1>Roadmap</h1>
      <p class="lede">What is coming to AetherGuide, and what is being thought about.</p>
      <p class="dim nodates">There are no dates: an idea moves up when it is ready, and the list changes as we go.{just_out}</p>
    </div>
    <div class="rm">
      <ul class="legend">{legend}</ul>
      <div class="filters" role="group" aria-label="Show">{chips}</div>
      <p class="sr-only" id="rm-count" role="status"></p>
{sections}
      <aside class="card filled welcome" aria-labelledby="h-welcome">
        <h2 id="h-welcome">Ideas welcome</h2>
        <p>Something you would like to see, or an idea on this list you want sooner? Post it in the #ideas forum on <a href="https://discord.gg/qeSMwQWyPR">our Discord</a> with the AetherGuide tag, or write to <a href="mailto:{email}">{email}</a>. Own a pack? <a href="../vote.html">Vote on what's next</a>.</p>
      </aside>
    </div>
</main>
{footer}
<script>
// The status chips show every idea, or only the ideas with one status (a group with none left is hidden).
(function () {{
  "use strict";
  var chips = [].slice.call(document.querySelectorAll(".rm .chip[data-show]")), say = document.getElementById("rm-count");
  function show(which) {{
    var n = 0;
    chips.forEach(function (c) {{ c.setAttribute("aria-pressed", String(c.dataset.show === which)); }});
    [].forEach.call(document.querySelectorAll(".rm-group"), function (g) {{
      var any = false;
      [].forEach.call(g.querySelectorAll(".idea"), function (i) {{
        var on = which === "all" || i.dataset.status === which;
        i.hidden = !on; if (on) {{ any = true; n++; }}
      }});
      g.hidden = !any && !(g.dataset.keep && (which === "all" || which === g.dataset.keep));
    }});
    [].forEach.call(document.querySelectorAll(".rm-coming"), function (c) {{ c.hidden = !(which === "all" || which === "next" || which === "almost" || which === "progress"); }});
    if (say) say.textContent = n + (n === 1 ? " idea shown" : " ideas shown");
  }}
  chips.forEach(function (c) {{ c.addEventListener("click", function () {{ show(c.dataset.show); }}); }});
}})();
</script>
</body>
</html>
"""


def main():
    page = build()
    if "--check" in sys.argv:
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != page:
            raise SystemExit("site/roadmap/index.html is out of date: run python3 site-src/roadmap/build.py")
        print("Roadmap page is up to date.")
        return
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(page, encoding="utf-8")
    print(f"Wrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
