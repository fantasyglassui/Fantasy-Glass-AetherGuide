"""Build the feature explorer (site/features/index.html).

Pick how you play and see the features that matter for it, by topic, each with
the setting or command that turns it on. The data is features.json; every
setting key and /ag command in it is checked against the add-on's own list
(site-src/help/reference.json, from site-src/help/dump.lua), so the page can't
name a setting the game doesn't have.

Usage: python3 site-src/features/build.py          (writes the page)
       python3 site-src/features/build.py --check  (fails if the page is out of date)
"""
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import e, render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "features" / "index.html"


def load():
    d = json.loads((HERE / "features.json").read_text(encoding="utf-8"))
    ref = json.loads((ROOT / "site-src" / "help" / "reference.json").read_text(encoding="utf-8"))
    settings = {x["key"]: (s["label"], x["label"]) for s in ref["settings"] for x in s["settings"]}
    commands = {c["word"] for t in ref["commands"] for c in t["commands"]} | set(d.get("campaignCommands", []))
    styles = {s["id"] for s in d["styles"]}
    topics = {t["id"] for t in d["topics"]}
    problems = []
    for f in d["features"]:
        for k in f.get("settings", []):
            if k not in settings:
                problems.append(f'{f["name"]}: no setting "{k}" in the add-on')
        for w in f.get("commands", []):
            if w not in commands:
                problems.append(f'{f["name"]}: no command "/ag {w}" in the add-on')
        for s in f["styles"]:
            if s not in styles:
                problems.append(f'{f["name"]}: unknown style "{s}"')
        if f["topic"] not in topics:
            problems.append(f'{f["name"]}: unknown topic "{f["topic"]}"')
        if not f.get("settings") and not f.get("commands"):
            problems.append(f'{f["name"]}: say how to turn it on (a setting or a command)')
    for s in d["styles"]:
        for w in re.findall(r"/ag (\w+)", s["route"]):
            if w not in commands:
                problems.append(f'{s["name"]}: no command "/ag {w}" in the add-on')
    if problems:
        raise SystemExit("features.json:\n  " + "\n  ".join(problems))
    return d, settings


CSS = """
.styles { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; margin: 30px 0 8px; }
.style { text-align: left; font: inherit; color: var(--frost); background: var(--fill); border: 1px solid var(--line);
  padding: 16px 18px; cursor: pointer; min-height: 88px; }
.style b { display: block; font-size: 1.1rem; margin-bottom: 4px; }
.style span { color: var(--mist); font-size: .98rem; }
.style[aria-pressed="true"] { border-color: var(--gold); box-shadow: inset 0 0 0 1px var(--gold); }
.style:hover { border-color: var(--aether); }
.pick { margin: 16px 0 8px; padding: 16px 20px; border-left: 3px solid var(--gold); background: var(--fill); }
.pick p { margin: 4px 0; }
.pick .dim a { color: var(--aether); }
.tabs { display: flex; flex-wrap: wrap; gap: 8px; margin: 28px 0 18px; }
.tab { font: 600 1rem var(--body); color: var(--mist); background: transparent; border: 1px solid var(--line); padding: 9px 14px;
  min-height: 44px; cursor: pointer; }
.tab[aria-selected="true"] { color: var(--on-gold); background: var(--aether); border-color: var(--aether); }
.tab .n { opacity: .75; margin-left: 6px; font-weight: 400; }
.feats { display: grid; grid-template-columns: repeat(2, 1fr); gap: 14px; margin: 0 0 48px; }
.feat { padding: 18px 20px; }
.feat h3 { margin: 0 0 6px; font: 700 1.12rem var(--body); }
.feat p { margin: 0 0 10px; color: var(--mist); }
.feat .preview { font-size: .95rem; color: var(--frost); background: rgba(7, 12, 24, .7); border-left: 3px solid var(--aether);
  padding: 8px 12px; margin: 0 0 10px; }
.feat .how { font-size: .95rem; margin: 0; }
.feat .how b { color: var(--frost); }
.feat .paid { display: inline-block; font: 700 .8rem var(--body); color: var(--gold); border: 1px solid currentColor; padding: 2px 8px; margin: 0 0 8px; }
.feat.dim-out { opacity: .45; }
.feat .for { font-size: .9rem; color: var(--gold); margin: 0 0 6px; }
@media (max-width: 860px) { .styles { grid-template-columns: 1fr 1fr; } .feats { grid-template-columns: 1fr; } }
@media (max-width: 480px) { .styles { grid-template-columns: 1fr; } }
"""


def main():
    d, settings = load()
    styles = "".join(
        f'<button class="style" type="button" data-style="{e(s["id"])}" aria-pressed="false"><b>{e(s["name"])}</b><span>{e(s["text"])}</span></button>'
        for s in d["styles"])
    picks = "".join(
        f'<div class="pick" data-pick="{e(s["id"])}" hidden><p><strong>Start with:</strong> {e(s["route"])}.</p>'
        + (f'<p class="dim">Guide packs worth a look: {e(", ".join(s["packs"]))}. <a href="../guides/">See what\'s in each</a>.</p>' if s["packs"] else "")
        + "</div>" for s in d["styles"])
    tabs = ['<button class="tab" type="button" role="tab" data-topic="" aria-selected="true">Everything</button>']
    tabs += [f'<button class="tab" type="button" role="tab" data-topic="{e(t["id"])}" aria-selected="false">{e(t["name"])}</button>' for t in d["topics"]]
    cards = []
    for f in d["features"]:
        how = []
        for k in f.get("settings", []):
            sec, label = settings[k]
            how.append(f"Settings, {e(sec)}: <b>{e(label)}</b>")
        if f.get("commands"):
            how.append("Type " + ", ".join(f"<code>/ag {e(w)}</code>" for w in f["commands"]))
        cards.append(
            f'<article class="feat card filled" data-topic="{e(f["topic"])}" data-styles="{e(" ".join(f["styles"]))}">'
            + (f'<span class="paid">Needs {e(f["pack"])}</span>' if f.get("pack") else "")
            + f'<h3>{e(f["name"])}</h3><p>{e(f["text"])}</p>'
            + (f'<div class="preview" aria-label="How it looks in the tracker">{e(f["preview"])}</div>' if f.get("preview") else "")
            + f'<p class="how">{" · ".join(how)}</p></article>')
    body = f"""
    <h2 style="margin-top:36px">How do you play?</h2>
    <div class="styles" role="group" aria-label="How you play">{styles}</div>
    {picks}
    <div class="tabs" role="tablist" aria-label="Topics">{"".join(tabs)}</div>
    <p class="dim" id="fcount" aria-live="polite"></p>
    <div class="feats" id="feats">{"".join(cards)}</div>
    <p class="dim" style="margin:0 0 48px">All of this is in the free add-on unless it says it needs the campaign or a pack.
      Every setting is on the <a href="../help/#settings">Help page</a>. <a href="../#install">Get AetherGuide free</a>.</p>
<script>
(function () {{
  "use strict";
  var style = "", topic = "";
  var styleBtns = Array.prototype.slice.call(document.querySelectorAll(".style"));
  var tabs = Array.prototype.slice.call(document.querySelectorAll(".tab"));
  var feats = Array.prototype.slice.call(document.querySelectorAll(".feat"));
  var picks = Array.prototype.slice.call(document.querySelectorAll(".pick"));
  var count = document.getElementById("fcount");
  function draw() {{
    var shown = 0, mine = 0;
    feats.forEach(function (f) {{
      var on = !topic || f.dataset.topic === topic;
      var fits = !style || f.dataset.styles.split(" ").indexOf(style) !== -1;
      f.hidden = !on;
      f.classList.toggle("dim-out", on && !fits);
      if (on) {{ shown++; if (style && fits) mine++; }}
    }});
    // Features that fit the chosen style come first within the shown set.
    var box = document.getElementById("feats");
    feats.slice().sort(function (a, b) {{
      var fa = !style || a.dataset.styles.split(" ").indexOf(style) !== -1, fb = !style || b.dataset.styles.split(" ").indexOf(style) !== -1;
      return (fb - fa) || (feats.indexOf(a) - feats.indexOf(b));
    }}).forEach(function (f) {{ box.appendChild(f); }});
    picks.forEach(function (p) {{ p.hidden = p.dataset.pick !== style; }});
    count.textContent = style ? mine + " of " + shown + " features here suit you; the rest are faded." : shown + " features.";
  }}
  styleBtns.forEach(function (b) {{
    b.addEventListener("click", function () {{
      style = style === b.dataset.style ? "" : b.dataset.style;
      styleBtns.forEach(function (x) {{ x.setAttribute("aria-pressed", String(x.dataset.style === style)); }});
      draw();
    }});
  }});
  tabs.forEach(function (t) {{
    t.addEventListener("click", function () {{
      topic = t.dataset.topic;
      tabs.forEach(function (x) {{ x.setAttribute("aria-selected", String(x === t)); }});
      draw();
    }});
  }});
  draw();
}})();
</script>
"""
    page = render(title="What it does", description="Explore what AetherGuide does before you download it: pick how you play and see the features that matter, and how to turn each one on.",
                  source="site-src/features/build.py", current="features", eyebrow="Feature explorer", h1="What AetherGuide does",
                  lede="Pick how you play to see the features that matter most for you, and how to turn each one on. "
                       "Everything here is free unless it says otherwise.", body=body, css=CSS)
    write_or_check(OUT, page, ROOT, "Feature explorer", "python3 site-src/features/build.py")


if __name__ == "__main__":
    main()
