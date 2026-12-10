"""Build the Corrections page (site/corrections/index.html).

Players tell us where a guide step is wrong: pick the guide from the catalog
(site/guides/guides.json), give the step number and say what's wrong, or paste
what /ag report show gives them in game. It goes to the download service
(worker/src/corrections.js) for review; confirmed and fixed corrections are
listed under the form. The review page is site/corrections-admin.html.

Usage: python3 site-src/corrections/build.py          (writes the page)
       python3 site-src/corrections/build.py --check  (fails if the page is out of date)
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "corrections" / "index.html"
API = "https://download.fantasyglassui.com"

CSS = """
.layout { display: grid; grid-template-columns: 3fr 2fr; gap: 28px; margin: 32px 0 48px; align-items: start; }
form.card { padding: 26px; }
form h2, .side h2 { font-size: 1.35rem; margin: 0 0 10px; }
label, legend { display: block; font-weight: 700; margin: 16px 0 6px; }
.opt { font-weight: 400; color: var(--mist); }
input[type=text], input[type=number], textarea { width: 100%; font: inherit; color: var(--frost); background: rgba(7, 12, 24, .7);
  border: 1px solid var(--line); padding: 10px 12px; min-height: 44px; }
textarea { min-height: 96px; }
textarea.mono { font: .9rem/1.45 ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; min-height: 140px; }
fieldset { border: 0; padding: 0; margin: 0; }
.reasons { display: grid; grid-template-columns: repeat(2, 1fr); gap: 6px 16px; }
.reasons label { font-weight: 400; margin: 0; display: flex; align-items: center; gap: 8px; min-height: 36px; cursor: pointer; }
.reasons input { width: 18px; height: 18px; accent-color: var(--aether); }
.row { display: grid; grid-template-columns: 3fr 1fr; gap: 14px; }
.hint { color: var(--mist); font-size: .95rem; margin: 6px 0 0; }
details.paste { margin: 18px 0 0; }
details.paste summary { cursor: pointer; color: var(--aether); min-height: 32px; }
.hp { position: absolute; left: -9999px; width: 1px; height: 1px; overflow: hidden; }
.send { margin: 22px 0 0; font: 700 1.05rem var(--body); color: var(--on-gold); background: var(--gold); border: 0; padding: 12px 22px; min-height: 48px; cursor: pointer; }
.send:disabled { opacity: .6; cursor: wait; }
.msg { margin: 12px 0 0; min-height: 1.5em; }
.msg.ok { color: #7BE0A0; } .msg.bad { color: #FF9C8A; }
.side .stat { display: flex; gap: 24px; margin: 0 0 14px; }
.side .stat b { display: block; font: 600 2rem var(--display); color: var(--frost); }
.side .stat span { color: var(--mist); }
.items { list-style: none; margin: 0; padding: 0; display: grid; gap: 10px; }
.items li { padding: 12px 14px; background: var(--fill); border-left: 3px solid var(--aether); }
.items li.fixed { border-left-color: #7BE0A0; }
.items h3 { margin: 0 0 4px; font: 700 1rem var(--body); }
.items p { margin: 4px 0 0; color: var(--mist); font-size: .95rem; }
.state { font: 700 .82rem var(--body); padding: 2px 8px; border: 1px solid currentColor; margin-left: 6px; white-space: nowrap; }
.state.fixed { color: #7BE0A0; } .state.confirmed { color: var(--aether); }
@media (max-width: 900px) { .layout { grid-template-columns: 1fr; } }
@media (max-width: 520px) { .reasons, .row { grid-template-columns: 1fr; } }
"""

BODY = """
    <div class="layout">
      <form class="card filled" id="form" novalidate>
        <h2>Tell us what's wrong</h2>
        <div class="row">
          <div>
            <label for="guide">Guide</label>
            <input id="guide" type="text" list="guide-list" autocomplete="off" placeholder="Start typing its name, for example Westfall">
            <datalist id="guide-list"></datalist>
          </div>
          <div>
            <label for="step">Step <span class="opt">(if you know it)</span></label>
            <input id="step" type="number" min="1" max="9999" inputmode="numeric" placeholder="12">
          </div>
        </div>
        <p class="hint">The guide's name and step number are at the top of the tracker.</p>
        <fieldset>
          <legend>What's wrong with the step?</legend>
          <div class="reasons">
            <label><input type="radio" name="reason" value="place"> Wrong place</label>
            <label><input type="radio" name="reason" value="offered"> Quest not offered</label>
            <label><input type="radio" name="reason" value="cant"> Already done, or can't do it</label>
            <label><input type="radio" name="reason" value="order"> Wrong order</label>
            <label><input type="radio" name="reason" value="text"> Text is wrong</label>
            <label><input type="radio" name="reason" value="other"> Something else</label>
          </div>
        </fieldset>
        <label for="what">What happened</label>
        <textarea id="what" maxlength="600" placeholder="The arrow points into the lake, but Gryan Stoutmantle is at the top of the Sentinel Hill tower."></textarea>
        <label for="fix">What it should be <span class="opt">(optional)</span></label>
        <textarea id="fix" maxlength="400" placeholder="Top of the tower at Sentinel Hill, about 56, 47."></textarea>
        <details class="paste">
          <summary>Reported it in game with the "this step is wrong" button?</summary>
          <p class="hint">Type <code>/ag report show</code> in game, copy everything in the window (Ctrl+A, then Ctrl+C) and paste it here. That's all we need: you can leave the rest of the form empty.</p>
          <label for="reports">Reports from <code>/ag report show</code></label>
          <textarea id="reports" class="mono" spellcheck="false" placeholder="AetherGuide step reports (2), v4.5.0&#10;#1 2026-12-10 06:00 v4.5.0 [place] | …"></textarea>
        </details>
        <label for="author">Name to thank <span class="opt">(optional, not shown on the site)</span></label>
        <input id="author" type="text" maxlength="40" autocomplete="nickname" placeholder="Your character or Discord name">
        <div class="hp" aria-hidden="true"><label for="website">Leave this empty</label><input id="website" type="text" tabindex="-1" autocomplete="off"></div>
        <button class="send" id="send" type="submit">Send the correction</button>
        <p class="msg" id="msg" role="status"></p>
        <p class="hint">No account or e-mail needed. We look at every correction; ones we can confirm show on the right, and fixes come in the next update.</p>
      </form>

      <aside class="side" aria-labelledby="h-done">
        <h2 id="h-done">Corrections so far</h2>
        <div class="stat"><div><b id="n-fixed">-</b><span>fixed</span></div><div><b id="n-confirmed">-</b><span>fix coming</span></div></div>
        <ul class="items" id="items"><li class="empty">Loading…</li></ul>
      </aside>
    </div>

<script>
(function () {
  "use strict";
  var API = "%API%";
  var REASONS = { place: "Wrong place", offered: "Quest not offered", cant: "Already done or can't do", order: "Wrong order", text: "Text is wrong", other: "Something else", reports: "Reported in game" };
  var $ = function (id) { return document.getElementById(id); };
  var byTitle = {};

  fetch("../guides/guides.json").then(function (r) { return r.json(); }).then(function (d) {
    var list = $("guide-list");
    d.guides.forEach(function (g) {
      var label = g.title + (g.faction !== "Both" ? " (" + g.faction + ", " + g.product + ")" : " (" + g.product + ")");
      byTitle[label] = g;
      var o = document.createElement("option"); o.value = label; list.appendChild(o);
    });
  }).catch(function () {});

  function el(tag, cls, text) { var n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; }

  function loadList() {
    fetch(API + "/corrections").then(function (r) { return r.json(); }).then(function (d) {
      $("n-fixed").textContent = d.counts.fixed; $("n-confirmed").textContent = d.counts.confirmed;
      var ul = $("items"); ul.textContent = "";
      if (!d.items.length) { ul.appendChild(el("li", "empty", "None yet. Yours could be the first.")); return; }
      d.items.slice(0, 40).forEach(function (c) {
        var li = el("li", c.status);
        var h = el("h3", null, (c.guideTitle || "A guide") + (c.step ? ", step " + c.step : ""));
        h.appendChild(el("span", "state " + c.status, c.status === "fixed" ? "Fixed in " + c.version : "Fix coming"));
        li.appendChild(h);
        li.appendChild(el("p", null, (REASONS[c.reason] || "") + (c.what ? ": " + c.what : "")));
        if (c.reply) li.appendChild(el("p", null, "DustyMouse: " + c.reply));
        ul.appendChild(li);
      });
    }).catch(function () {
      $("items").textContent = ""; $("items").appendChild(el("li", "empty", "The list didn't load. Reload the page to try again."));
    });
  }
  loadList();

  $("form").addEventListener("submit", function (ev) {
    ev.preventDefault();
    var msg = $("msg"), send = $("send");
    var picked = byTitle[$("guide").value.trim()];
    var reason = document.querySelector("input[name=reason]:checked");
    var body = {
      guide: picked ? picked.id : "", guideTitle: picked ? picked.title : $("guide").value.trim(),
      step: $("step").value, reason: reason ? reason.value : "", what: $("what").value, fix: $("fix").value,
      reports: $("reports").value, author: $("author").value, website: $("website").value,
    };
    msg.className = "msg"; msg.textContent = "Sending…"; send.disabled = true;
    fetch(API + "/corrections/submit", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) })
      .then(function (r) { return r.json().then(function (d) { return [r.ok, d]; }); })
      .then(function (res) {
        if (!res[0]) throw new Error(res[1].error || "That didn't send. Try again in a minute.");
        msg.className = "msg ok"; msg.textContent = "Thank you! We'll look at it, and it shows here once it's confirmed.";
        ["step", "what", "fix", "reports"].forEach(function (id) { $(id).value = ""; });
        if (reason) reason.checked = false;
      })
      .catch(function (e) { msg.className = "msg bad"; msg.textContent = e.message; })
      .then(function () { send.disabled = false; });
  });
})();
</script>
"""


def main():
    page = render(title="Corrections", description="Found a guide step that's wrong? Tell us which one and what's wrong, and see the corrections players have sent and what was fixed.",
                  source="site-src/corrections/build.py", current="corrections", eyebrow="Help us fix it", h1="Corrections",
                  lede="Found a step that sends you to the wrong place, a quest that isn't there, or a note that's wrong? "
                       "Tell us here and it gets fixed for everyone.", body=BODY.replace("%API%", API), css=CSS)
    write_or_check(OUT, page, ROOT, "Corrections", "python3 site-src/corrections/build.py")


if __name__ == "__main__":
    main()
