"""Build the Help page (site/help/index.html): searchable articles, every /ag
command by topic and every setting by section.

The articles are articles.json. The command and setting lists come from the
add-on itself (reference.json), so they match the game:
    lua5.1 site-src/help/dump.lua > site-src/help/reference.json

Usage: python3 site-src/help/build.py          (writes the page)
       python3 site-src/help/build.py --check  (fails if the page is out of date)
"""
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import e, render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "help" / "index.html"


def md(text):
    """`code`, **bold** and [links](url) in an escaped line."""
    out = []
    for k, part in enumerate(re.split(r"(`[^`]*`)", text)):
        if k % 2:
            out.append(f"<code>{e(part[1:-1])}</code>")
            continue
        part = e(part)
        part = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", part)
        part = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r'<a href="\2">\1</a>', part)
        out.append(part)
    return "".join(out)


def body_html(paras):
    html, items = [], []
    for p in paras + [""]:
        if p.startswith("- "):
            items.append(f"<li>{md(p[2:])}</li>")
            continue
        if items:
            html.append("<ul>" + "".join(items) + "</ul>")
            items = []
        if p:
            html.append(f"<p>{md(p)}</p>")
    return "".join(html)


def plain(paras):
    return re.sub(r"[`*\[\]]|\([^)]*\)", " ", " ".join(paras))


CSS = """
.search { margin: 32px 0 8px; max-width: 720px; }
.search label { display: block; font-weight: 700; margin-bottom: 6px; }
.search input { width: 100%; font: inherit; color: var(--frost); background: rgba(16, 28, 52, .9); border: 1px solid var(--line);
  padding: 11px 14px; min-height: 48px; }
.count { color: var(--mist); margin: 8px 0 0; min-height: 1.5em; }
.toc { display: flex; flex-wrap: wrap; gap: 8px 22px; margin: 16px 0 8px; }
.help-sec { margin: 40px 0 0; }
.help-sec > h2 { margin: 0 0 14px; }
.art { margin: 0 0 12px; max-width: 860px; }
.art summary { cursor: pointer; font-weight: 700; font-size: 1.12rem; padding: 6px 0; min-height: 40px; list-style-position: outside; }
.art[open] summary { color: var(--aether); }
.art p { margin: 8px 0; }
.art ul { margin: 8px 0; padding-left: 22px; }
.art li { margin: 4px 0; }
.ref { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 320px), 1fr)); gap: 14px; align-items: start; }
.ref h3 { margin: 0 0 8px; font: 700 1.1rem var(--body); }
.ref dl { margin: 0; }
.ref dt { margin-top: 8px; }
.ref dt code { font-size: .95rem; }
.ref dd { margin: 2px 0 0; color: var(--mist); font-size: .98rem; }
.ref .card { padding: 18px 20px; }
[hidden] { display: none !important; }
mark { background: rgba(255, 209, 97, .28); color: inherit; }
"""

SCRIPT = """
<script>
(function () {
  "use strict";
  var input = document.getElementById("hq"), count = document.getElementById("hcount");
  var items = Array.prototype.slice.call(document.querySelectorAll("[data-find]"));
  var groups = Array.prototype.slice.call(document.querySelectorAll("[data-group]"));
  function norm(s) { return String(s).toLowerCase().normalize("NFD").replace(/[\\u0300-\\u036f]/g, ""); }
  items.forEach(function (n) { n._t = norm(n.dataset.find + " " + n.textContent); });
  function run() {
    var words = norm(input.value).split(/\\s+/).filter(Boolean), hits = 0;
    items.forEach(function (n) {
      var on = !words.length || words.every(function (w) { return n._t.indexOf(w) !== -1; });
      n.hidden = !on; if (on) hits++;
      if (n.tagName === "DETAILS") n.open = !!words.length && on && n.classList.contains("art");
    });
    groups.forEach(function (g) { g.hidden = !g.querySelector("[data-find]:not([hidden])"); });
    count.textContent = words.length ? (hits ? hits + (hits === 1 ? " match" : " matches") : "Nothing matches. Try another word, or ask on Discord.") : "";
  }
  input.addEventListener("input", run);
  var q = new URLSearchParams(location.search).get("q");
  if (q) { input.value = q; run(); }
  if (location.hash) { var t = document.getElementById(location.hash.slice(1)); if (t && t.tagName === "DETAILS") t.open = true; }
})();
</script>
"""


def main():
    arts = json.loads((HERE / "articles.json").read_text(encoding="utf-8"))
    ref = json.loads((HERE / "reference.json").read_text(encoding="utf-8"))
    parts = ['<div class="search" role="search"><label for="hq">Search help</label>'
             '<input id="hq" type="search" autocomplete="off" placeholder="For example: campaign not showing, skip, talents, /ag reset">'
             '<p class="count" id="hcount" aria-live="polite"></p></div>',
             '<nav class="toc" aria-label="On this page">'
             + "".join(f'<a href="#{e(s["id"])}">{e(s["name"])}</a>' for s in arts["sections"])
             + '<a href="#commands">Every command</a><a href="#settings">Every setting</a></nav>']
    for s in arts["sections"]:
        rows = "".join(
            f'<details class="art card filled" id="{e(a["id"])}" data-find="{e(a["title"] + " " + a.get("words", "") + " " + plain(a["body"]))}">'
            f'<summary>{e(a["title"])}</summary>{body_html(a["body"])}</details>'
            for a in arts["articles"] if a["section"] == s["id"])
        parts.append(f'<section class="help-sec" id="{e(s["id"])}" data-group aria-labelledby="h-{e(s["id"])}">'
                     f'<h2 id="h-{e(s["id"])}">{e(s["name"])}</h2>{rows}</section>')
    cards = "".join(
        f'<div class="card filled" data-group><h3>{e(t["label"])}</h3><dl>'
        + "".join(f'<div data-find="/ag {e(c["word"])} {e(t["label"])}"><dt><code>/ag {e(c["word"])}</code></dt><dd>{e(c["text"])}</dd></div>'
                  for c in t["commands"]) + "</dl></div>" for t in ref["commands"])
    parts.append('<section class="help-sec" id="commands" data-group aria-labelledby="h-commands"><h2 id="h-commands">Every command</h2>'
                 '<p class="dim">Type these in the chat box in game. Guide packs add a few more of their own; '
                 '<code>/ag help</code> in game lists everything you have.</p>'
                 f'<div class="ref">{cards}</div></section>')
    cards = "".join(
        f'<div class="card filled" data-group><h3>{e(s["label"])}</h3><dl>'
        + "".join(f'<div data-find="{e(x["label"] + " " + s["label"])}"><dt>{e(x["label"])}</dt><dd>{e(x["text"])}</dd></div>'
                  for x in s["settings"]) + "</dl></div>" for s in ref["settings"])
    parts.append('<section class="help-sec" id="settings" data-group aria-labelledby="h-settings"><h2 id="h-settings">Every setting</h2>'
                 '<p class="dim">Open them with <code>/ag config</code>. They\'re grouped the same way in game.</p>'
                 f'<div class="ref">{cards}</div></section>')
    parts.append('<p class="dim" style="margin:40px 0 48px">Not here? Ask on <a href="https://discord.gg/qeSMwQWyPR">our Discord</a>, '
                 'or <a href="../bug/">report a bug</a>.</p>')
    page = render(title="Help", description="Setting up AetherGuide, using it, and fixing problems: searchable help, every /ag command and every setting.",
                  source="site-src/help/build.py", current="help", eyebrow="Help", h1="Help",
                  lede="How to set up AetherGuide, use it and fix problems. Search for what you need, or browse every command and setting.",
                  body="\n".join(parts) + SCRIPT, css=CSS)
    write_or_check(OUT, page, ROOT, "Help", "python3 site-src/help/build.py")


if __name__ == "__main__":
    main()
