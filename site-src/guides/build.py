"""Build the guide catalog page (site/guides/index.html).

The list itself is site/guides/guides.json, made by the campaign repo's
tools/site_catalog.py (it reads the paid guides, so it lives there). This page
loads that file and lets visitors search and filter it.

Usage: python3 site-src/guides/build.py          (writes the page)
       python3 site-src/guides/build.py --check  (fails if the page is out of date)
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "guides" / "index.html"
DATA = ROOT / "site" / "guides" / "guides.json"

# Where each product is sold or tried; the free guides need nothing.
LINKS = {"campaign": "../#campaign", "pack": "../#packs"}

CSS = """
.tools { display: grid; grid-template-columns: 2fr repeat(4, 1fr); gap: 12px; margin: 32px 0 14px; }
.tools label { display: flex; flex-direction: column; gap: 6px; font-size: .95rem; color: var(--mist); }
.tools input, .tools select { font: inherit; color: var(--frost); background: rgba(16, 28, 52, .9);
  border: 1px solid var(--line); padding: 9px 11px; min-height: 44px; }
.checks { display: flex; flex-wrap: wrap; gap: 8px 20px; margin: 0 0 18px; color: var(--mist); font-size: 1rem; }
.checks label { display: inline-flex; align-items: center; gap: 8px; min-height: 32px; cursor: pointer; }
.checks input { width: 18px; height: 18px; accent-color: var(--aether); }
.count { color: var(--mist); margin: 0 0 12px; }
.list { list-style: none; margin: 0; padding: 0; display: grid; gap: 10px; }
.g { display: grid; grid-template-columns: 1fr auto; gap: 4px 18px; padding: 14px 18px; background: var(--fill);
  border-left: 3px solid var(--line); }
.g[data-source="free"] { border-left-color: #7BE0A0; }
.g[data-source="campaign"] { border-left-color: var(--aether); }
.g[data-source="pack"] { border-left-color: var(--gold); }
.g h3 { margin: 0; font: 700 1.1rem/1.3 var(--body); }
.g .where { color: var(--mist); font-size: .98rem; }
.g .nums { grid-column: 2; grid-row: 1 / span 2; text-align: right; color: var(--mist); font-size: .95rem; white-space: nowrap; }
.g .zones { grid-column: 1 / -1; color: var(--mist); font-size: .95rem; }
.badges { display: inline-flex; gap: 6px; margin-left: 8px; vertical-align: 2px; }
.badge { font: 700 .78rem/1 var(--body); padding: 4px 8px; border: 1px solid currentColor; white-space: nowrap; }
.badge.ref { color: var(--aether); }
.badge.play { color: #7BE0A0; }
.more { margin: 18px 0 0; font: 700 1rem var(--body); color: var(--on-gold); background: var(--gold); border: 0;
  padding: 11px 20px; min-height: 44px; cursor: pointer; }
.key { display: grid; grid-template-columns: repeat(2, 1fr); gap: 16px; margin: 40px 0 48px; }
.key h2 { font-size: 1.35rem; margin-bottom: 8px; }
.key p { margin: 0 0 8px; color: var(--mist); }
.empty { color: var(--mist); padding: 20px 0; }
@media (max-width: 860px) { .tools { grid-template-columns: 1fr 1fr; } .tools .q { grid-column: 1 / -1; } .key { grid-template-columns: 1fr; } }
@media (max-width: 520px) { .tools { grid-template-columns: minmax(0, 1fr); } .tools input, .tools select { min-width: 0; width: 100%; } .g { grid-template-columns: 1fr; } .g .nums { grid-column: 1; grid-row: auto; text-align: left; } }
"""

BODY = """
    <form class="tools" role="search" onsubmit="return false">
      <label class="q">Search guides
        <input id="q" type="search" placeholder="A guide, zone or pack, for example Westfall or Molten Core" autocomplete="off">
      </label>
      <label>Comes with
        <select id="source">
          <option value="">Everything</option>
          <option value="free">The free add-on</option>
          <option value="campaign">The 12-60 campaign</option>
          <option value="pack">Guide packs</option>
        </select>
      </label>
      <label>Route or pack
        <select id="product"><option value="">Any</option></select>
      </label>
      <label>Faction
        <select id="faction">
          <option value="">Both</option>
          <option value="Alliance">Alliance</option>
          <option value="Horde">Horde</option>
        </select>
      </label>
      <label>Your level
        <input id="level" type="number" min="1" max="60" placeholder="1-60" inputmode="numeric">
      </label>
    </form>
    <div class="checks" role="group" aria-label="Show only">
      <label><input type="checkbox" data-tag="group"> Group or duo</label>
      <label><input type="checkbox" data-tag="hardcore"> Hardcore</label>
      <label><input type="checkbox" data-tag="short"> Short (60 steps or fewer)</label>
      <label id="played-filter" hidden><input type="checkbox" data-badge="gameplay"> Played through in game</label>
    </div>
    <p class="count" id="count" aria-live="polite">Loading the guide list…</p>
    <ul class="list" id="list"></ul>
    <button class="more" id="more" type="button" hidden>Show more guides</button>

    <section class="key" aria-labelledby="badges-h">
      <div class="card filled">
        <h2 id="badges-h"><span class="badge ref">Checked</span> Checked against the quest data</h2>
        <p>Every step was compared with QuestieDB and AllTheThings: the quest named in the note is the quest the step tracks, kill and loot steps sit where those monsters and objects are, class and race quests only go to that class or race, and nothing is picked up without being handed in.</p>
        <p>The check runs on every guide before each release, and the badge shows only when it found nothing.</p>
      </div>
      <div class="card filled">
        <h2><span class="badge play">Played</span> Played through in game</h2>
        <p>Someone played the guide from start to finish on WoW: Forever and it worked. The date shows when.</p>
        <p>Played a guide all the way through? Tell us on <a href="https://discord.gg/qeSMwQWyPR">Discord</a> and it gets the badge.</p>
      </div>
    </section>

<script>
(function () {
  "use strict";
  var LINKS = %LINKS%;
  var PAGE = 60, shown = PAGE, all = [];
  var $ = function (id) { return document.getElementById(id); };
  var q = $("q"), source = $("source"), product = $("product"), faction = $("faction"), level = $("level");
  var list = $("list"), count = $("count"), more = $("more");
  var checks = Array.prototype.slice.call(document.querySelectorAll(".checks input"));
  var WHERE = { free: "Starting zones", campaign: "12-60 campaign", pack: "Guide pack" };

  function el(tag, cls, text) { var n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; }
  function norm(s) { return String(s).toLowerCase().normalize("NFD").replace(/[\\u0300-\\u036f]/g, ""); }

  function matches(g) {
    var words = norm(q.value).split(/\\s+/).filter(Boolean);
    if (words.length && !words.every(function (w) { return g._text.indexOf(w) !== -1; })) return false;
    if (source.value && g.source !== source.value) return false;
    if (product.value && g.product !== product.value) return false;
    if (faction.value && g.faction !== faction.value && g.faction !== "Both") return false;
    var lv = parseInt(level.value, 10);
    if (lv >= 1 && lv <= 60 && g.levels && (lv < g.levels[0] || lv > g.levels[1])) return false;
    for (var i = 0; i < checks.length; i++) {
      var c = checks[i];
      if (!c.checked) continue;
      if (c.dataset.tag && g.tags.indexOf(c.dataset.tag) === -1) return false;
      if (c.dataset.badge && g.badges.indexOf(c.dataset.badge) === -1) return false;
    }
    return true;
  }

  function item(g) {
    var li = el("li", "g"); li.dataset.source = g.source;
    var h = el("h3", null, g.title);
    var b = el("span", "badges");
    if (g.badges.indexOf("reference") !== -1) { var r = el("span", "badge ref", "Checked"); r.title = "Checked against QuestieDB and AllTheThings"; b.appendChild(r); }
    if (g.badges.indexOf("gameplay") !== -1) { var p = el("span", "badge play", "Played"); p.title = "Played through in game" + (g.played ? " (" + g.played + ")" : ""); b.appendChild(p); }
    if (b.childNodes.length) h.appendChild(b);
    li.appendChild(h);
    var where = el("div", "where");
    var label = WHERE[g.source] + (g.source === "free" ? "" : ": " + g.product);
    if (LINKS[g.source]) { var a = el("a", null, label); a.href = LINKS[g.source]; where.appendChild(a); } else where.textContent = label;
    where.appendChild(document.createTextNode(" · " + (g.faction === "Both" ? "Alliance and Horde" : g.faction) +
      (g.levels ? " · levels " + g.levels[0] + "-" + g.levels[1] : "")));
    li.appendChild(where);
    li.appendChild(el("div", "nums", g.steps + " steps" + (g.quests ? " · " + g.quests + " quests" : "")));
    if (g.zones.length) li.appendChild(el("div", "zones", g.zones.join(", ") + (g.moreZones ? " and " + g.moreZones + " more" : "")));
    return li;
  }

  function draw() {
    var hits = all.filter(matches);
    list.textContent = "";
    hits.slice(0, shown).forEach(function (g) { list.appendChild(item(g)); });
    count.textContent = hits.length === all.length ? all.length + " guides" :
      hits.length + " of " + all.length + " guides";
    if (!hits.length) list.appendChild(el("li", "empty", "No guide matches. Try fewer words, or clear a filter."));
    more.hidden = hits.length <= shown;
  }

  function reset() { shown = PAGE; draw(); }
  [q, level].forEach(function (n) { n.addEventListener("input", reset); });
  [source, product, faction].forEach(function (n) { n.addEventListener("change", reset); });
  checks.forEach(function (n) { n.addEventListener("change", reset); });
  more.addEventListener("click", function () { shown += PAGE; draw(); });

  var params = new URLSearchParams(location.search);
  if (params.get("q")) q.value = params.get("q");

  fetch("guides.json").then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); }).then(function (d) {
    all = d.guides;
    all.forEach(function (g) { g._text = norm([g.title, g.product, g.faction, g.zones.join(" ")].join(" ")); });
    var seen = {};
    all.forEach(function (g) {
      if (seen[g.product]) return; seen[g.product] = 1;
      var o = el("option", null, g.product); o.value = g.product; product.appendChild(o);
    });
    if (params.get("product")) product.value = params.get("product");
    if (all.some(function (g) { return g.badges.indexOf("gameplay") !== -1; })) $("played-filter").hidden = false;
    draw();
  }).catch(function () {
    count.textContent = "The guide list didn't load. Reload the page to try again.";
  });
})();
</script>
"""


def main():
    counts = json.loads(DATA.read_text(encoding="utf-8")).get("total", 0) if DATA.exists() else 0
    page = render(
        title="Every guide", description="Search every AetherGuide guide: the free starting zones, the 12-60 campaign's routes and every guide pack, with levels, steps and how each was checked.",
        source="site-src/guides/build.py", current="guides", eyebrow="Guide catalog", h1="Every guide",
        lede=f"All {counts} guides in AetherGuide: the free starting zones, every route of the 12-60 campaign and every guide pack. "
             "Search by name, zone or level to see what's in the free download. "
             "Routes made by other players are in <a href=\"../community/\">Community guides</a>.",
        body=BODY.replace("%LINKS%", json.dumps(LINKS)), css=CSS)
    write_or_check(OUT, page, ROOT, "Guide catalog", "python3 site-src/guides/build.py")


if __name__ == "__main__":
    main()
