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

    return TEMPLATE.format(legend=legend, chips="".join(chips), sections="\n".join(secs), just_out=just_out, email=EMAIL)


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
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cinzel:wght@600;700&family=Alegreya+Sans:wght@400;500;700&display=swap">
<style>
:root {{
  --night: #0B1324; --aether: #73D1FF; --frost: #E8F1FB; --mist: #9FB3CC; --gold: #FFD161; --on-gold: #070C18;
  --line: rgba(115, 209, 255, 0.22); --rule: rgba(115, 209, 255, 0.14); --raised: rgba(16, 28, 52, 0.75); --fill: rgba(16, 28, 52, 0.62);
  --display: "Cinzel", Georgia, serif; --body: "Alegreya Sans", "Segoe UI", system-ui, sans-serif; --cut: 12px;
}}
* {{ box-sizing: border-box; }}
body {{ margin: 0; background: radial-gradient(1200px 600px at 78% 8%, rgba(115, 209, 255, 0.10), transparent 60%), var(--night);
  color: var(--frost); font: 1.125rem/1.55 var(--body); }}
a {{ color: var(--aether); }} a:hover {{ color: #B8E8FF; }}
:focus-visible {{ outline: 2px solid var(--gold); outline-offset: 3px; }}
.maker {{ background: rgba(7, 12, 24, 0.85); border-bottom: 1px solid rgba(115, 209, 255, 0.14); font-size: 0.92rem; color: #9FB3CC; }}
.maker-in {{ max-width: 1160px; margin: 0 auto; padding: 8px 28px; display: flex; flex-wrap: wrap; justify-content: space-between; gap: 4px 20px; }}
.maker strong {{ color: #E8F1FB; font-weight: 700; }}
.maker a {{ color: #73D1FF; text-decoration: none; font-weight: 500; }}
.maker a:hover {{ text-decoration: underline; }}
@media (max-width: 600px) {{ .maker-in {{ padding: 8px 16px; }} }}
.wrap {{ max-width: 1160px; margin: 0 auto; padding: 0 28px; }}
.dim {{ color: var(--mist); }}
.sr-only {{ position: absolute !important; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); clip-path: inset(50%); white-space: nowrap; }}
.top {{ display: flex; align-items: center; justify-content: space-between; gap: 20px; padding: 22px 0; flex-wrap: wrap; }}
.brand {{ display: flex; align-items: center; gap: 12px; text-decoration: none; color: var(--frost); }}
.brand img {{ width: 40px; height: 40px; }}
.brand span {{ font-family: var(--display); font-weight: 600; font-size: 1.35rem; letter-spacing: 0.02em; }}
.top nav {{ display: flex; gap: 26px; flex-wrap: wrap; }}
.top nav a {{ color: var(--mist); text-decoration: none; font-weight: 500; }}
.top nav a:hover, .top nav a[aria-current] {{ color: var(--frost); }}
h1, h2 {{ font-family: var(--display); font-weight: 600; line-height: 1.15; }}
h1 {{ font-size: clamp(2.4rem, 5vw, 3.4rem); margin: 0 0 14px; }}
h2 {{ font-size: clamp(1.6rem, 3vw, 2.1rem); margin: 0; }}
.page-head {{ padding: 48px 0 8px; }}
.eyebrow {{ display: block; margin: 0 0 10px; color: var(--gold); font: 700 0.82rem/1.2 var(--body); letter-spacing: 0.08em; text-transform: uppercase; }}
.lede {{ color: var(--mist); font-size: 1.2rem; max-width: 62ch; margin: 0; }}
.nodates {{ margin: 14px 0 0; max-width: 70ch; }}
.rm {{ padding: 26px 0 56px; }}
ul.legend {{ list-style: none; margin: 0 0 22px; padding: 0; display: flex; flex-wrap: wrap; gap: 10px 28px; color: var(--mist); font-size: .95rem; }}
ul.legend li {{ display: flex; align-items: center; gap: 10px; }}
details.criteria {{ margin: -8px 0 24px; color: var(--mist); }}
details.criteria summary {{ cursor: pointer; color: var(--aether); min-height: 32px; }}
details.criteria dl {{ display: grid; grid-template-columns: max-content 1fr; gap: 10px 16px; margin: 14px 0 0; align-items: start; }}
details.criteria dd {{ margin: 0; }}
.tag {{ display: inline-flex; align-items: center; min-height: 24px; padding: 3px 9px; font: 700 .74rem/1.1 var(--body); letter-spacing: .07em; text-transform: uppercase; white-space: nowrap; border: 1px solid currentColor; }}
.tag.ready {{ color: var(--aether); }}
.tag.ready::before {{ content: "\\2713"; margin-right: 6px; font-weight: 700; }}
.tag.progress {{ background: var(--aether); border-color: var(--aether); color: var(--on-gold); }}
.tag.almost {{ background: color-mix(in srgb, var(--aether) 55%, var(--gold)); border-color: var(--gold); color: var(--on-gold); }}
.tag.next {{ background: var(--gold); border-color: var(--gold); color: var(--on-gold); }}
.tag.planned {{ color: var(--gold); }}
.tag.thinking {{ color: var(--mist); border-style: dashed; }}
.filters {{ display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 18px; }}
.chip {{ --cut: 8px; display: inline-flex; align-items: center; gap: 4px; min-height: 40px; padding: 8px 14px;
  font: 600 0.95rem/1 var(--body); color: var(--frost); cursor: pointer; border: 1px solid var(--line); background: var(--raised);
  clip-path: polygon(var(--cut) 0, 100% 0, 100% calc(100% - var(--cut)), calc(100% - var(--cut)) 100%, 0 100%, 0 var(--cut)); }}
.chip:hover {{ border-color: var(--gold); color: var(--gold); }}
.chip[aria-pressed="true"] {{ background: var(--gold); border-color: var(--gold); color: var(--on-gold); }}
.chip span {{ opacity: .75; margin-left: 4px; font-variant-numeric: tabular-nums; }}
.chip:focus-visible {{ outline: 2px solid currentColor; outline-offset: -6px; }}
.card {{ --c: var(--line); position: relative; padding: 24px; border: 1px solid var(--c);
  clip-path: polygon(var(--cut) 0, 100% 0, 100% calc(100% - var(--cut)), calc(100% - var(--cut)) 100%, 0 100%, 0 var(--cut));
  background:
    linear-gradient(to bottom right, transparent 50%, var(--c) 50%, var(--c) calc(50% + 1.5px), transparent calc(50% + 1.5px)) top left / var(--cut) var(--cut) no-repeat border-box,
    linear-gradient(to bottom right, transparent calc(50% - 1.5px), var(--c) calc(50% - 1.5px), var(--c) 50%, transparent 50%) bottom right / var(--cut) var(--cut) no-repeat border-box,
    var(--card-fill, transparent); }}
.card.filled {{ --card-fill: var(--fill); }}
.rm-group {{ padding: 30px 0 6px; border-top: 1px solid var(--rule); }}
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
.rm-coming {{ padding: 30px 0 10px; border-top: 1px solid var(--rule); }}
.rm-coming[hidden] {{ display: none; }}
.rm-coming header {{ display: grid; gap: 8px; margin-bottom: 16px; }}
.rm-coming header .eyebrow, .rm-coming header p {{ margin: 0; }}
.notyet {{ margin: 0 0 20px; padding: 12px 16px; border: 1px dashed var(--line); max-width: 80ch; line-height: 1.7; }}
.notyet .tag-soon {{ margin-right: 10px; vertical-align: 1px; }}
.tag-soon {{ display: inline-flex; vertical-align: middle; align-items: center; min-height: 24px; padding: 3px 9px; font: 700 .74rem/1.1 var(--body); letter-spacing: .07em; text-transform: uppercase; color: var(--gold); border: 1px dashed currentColor; white-space: nowrap; }}
.previews {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 440px), 1fr)); gap: 18px; }}
.pv {{ --c: color-mix(in srgb, var(--gold) 60%, var(--line)); padding: 20px 22px 18px; }}
.pv.headline {{ --c: var(--gold); --card-fill: var(--fill); }}
.pv h3 {{ font-size: 1.3rem; font-weight: 700; margin: 12px 0 8px; }}
.pv p {{ margin: 0; color: var(--mist); }}
.welcome {{ margin-top: 34px; padding: 26px 28px; }}
.welcome h2 {{ margin-bottom: 8px; }}
.welcome p {{ margin: 0; font-size: 1.05rem; }}
footer {{ padding: 40px 0 56px; color: var(--mist); font-size: 0.95rem; border-top: 1px solid var(--rule); }}
footer .wrap {{ display: flex; justify-content: space-between; gap: 20px; flex-wrap: wrap; }}
@media (max-width: 600px) {{ .wrap {{ padding: 0 16px; }} body {{ font-size: 1.05rem; }} }}
</style>
</head>
<body>
<div class="maker"><div class="maker-in"><span>Made by <strong>DustyMouse</strong></span><span class="maker-also">Also by DustyMouse: <a href="https://fantasyglassui.com/">Fantasy Glass UI</a> · <a href="https://warcrest-addon.com/">Warcrest</a></span></div></div>
<div class="wrap">
  <header class="top">
    <a class="brand" href="../" aria-label="AetherGuide home">
      <img src="../logo.svg" alt="" width="40" height="40">
      <span>AetherGuide</span>
    </a>
    <nav aria-label="Main">
      <a href="../features/">Features</a>
      <a href="../#campaign">Campaign</a>
      <a href="../guides/">Guides</a>
      <a href="../#install">Install</a>
      <a href="./" aria-current="page">Roadmap</a>
      <a href="../community.html">Community</a>
      <a href="../help/">Help</a>
      <a href="../translate/">Translate</a>
    </nav>
  </header>
  <main>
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
</div>
<footer>
  <div class="wrap">
    <span>Fantasy Glass: AetherGuide</span>
    <span>Contact: <a href="mailto:{email}">{email}</a></span>
    <span><a href="../community.html">Community</a> · <a href="../notes.html">Dev notes</a> · <a href="../refunds.html">Refund policy</a> · <a href="../privacy.html">Privacy</a></span>
    <span>Not affiliated with or endorsed by Blizzard Entertainment.</span>
  </div>
</footer>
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
