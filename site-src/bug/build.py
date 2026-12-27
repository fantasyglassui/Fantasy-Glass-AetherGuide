"""Build the bug report page (site/bug/index.html).

Players paste the text `/ag bug` gives them; the page removes personal details
(folder paths with a user name, e-mail addresses, BattleTags, the character
name they type) and formats it for Discord or a GitHub issue. Everything runs
in the browser: nothing is sent anywhere until the player posts it.

Usage: python3 site-src/bug/build.py          (writes the page)
       python3 site-src/bug/build.py --check  (fails if the page is out of date)
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "bug" / "index.html"
DISCORD = "https://discord.gg/qeSMwQWyPR"
ISSUES = "https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide/issues/new"

CSS = """
.steps { display: grid; gap: 18px; margin: 32px 0 48px; max-width: 860px; }
.steps h2 { font-size: 1.35rem; margin: 0 0 6px; }
.steps p { margin: 0 0 10px; color: var(--mist); }
label { display: block; font-weight: 700; margin: 14px 0 6px; }
textarea, input[type=text] { width: 100%; font: 1rem/1.45 ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; color: var(--frost);
  background: rgba(7, 12, 24, .7); border: 1px solid var(--line); padding: 10px 12px; }
input[type=text] { font-family: var(--body); min-height: 44px; }
textarea#paste { min-height: 220px; }
textarea.short { min-height: 90px; font-family: var(--body); }
.hint { color: var(--mist); font-size: .95rem; margin: 6px 0 0; }
.removed { margin: 10px 0 0; color: var(--mist); font-size: .98rem; }
.removed strong { color: var(--frost); }
.out { white-space: pre-wrap; word-break: break-word; max-height: 360px; overflow: auto; margin: 0; padding: 12px;
  background: rgba(7, 12, 24, .7); border: 1px solid var(--line); font: .92rem/1.45 ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; }
.actions { display: flex; flex-wrap: wrap; gap: 10px; margin: 14px 0 0; }
main .btn { font: 700 1rem var(--body); padding: 11px 18px; min-height: 44px; border: 1px solid var(--aether); color: var(--frost);
  background: transparent; cursor: pointer; text-decoration: none; display: inline-flex; align-items: center; }
main .btn.primary { background: var(--gold); color: var(--on-gold); border-color: var(--gold); }
main .btn:disabled { opacity: .5; cursor: not-allowed; }
.done { color: #7BE0A0; min-height: 1.5em; margin: 8px 0 0; }
"""

BODY = f"""
    <div class="steps">
      <section class="card filled" aria-labelledby="s1">
        <h2 id="s1">1. Get the report from the game</h2>
        <p>In game, type <code>/ag bug</code> right after the problem happens, while you're still on the step. A window opens with the report selected: press Ctrl+C (Cmd+C on a Mac) to copy it.</p>
        <label for="paste">Paste the report here</label>
        <textarea id="paste" spellcheck="false" placeholder="AetherGuide bug report (paste it on our Discord: …)"></textarea>
        <label for="who">Your character's name (optional)</label>
        <input id="who" type="text" autocomplete="off" placeholder="So it can be taken out of the report">
        <p class="hint">The report doesn't name your character, but error lines sometimes do. Names you type here are removed. Nothing on this page is sent anywhere.</p>
      </section>

      <section class="card filled" aria-labelledby="s2">
        <h2 id="s2">2. Say what went wrong</h2>
        <label for="what">What happened, and what you expected</label>
        <textarea id="what" class="short" placeholder="The arrow pointed into the lake for The Defias Brotherhood. I expected it to point at Sentinel Hill."></textarea>
        <label for="again">Does it happen again? How?</label>
        <textarea id="again" class="short" placeholder="Every time I reload on that step."></textarea>
      </section>

      <section class="card filled" aria-labelledby="s3">
        <h2 id="s3">3. Post it</h2>
        <p>Here's the report with personal details taken out. Check it before you post.</p>
        <pre class="out" id="out" aria-live="polite">Paste a report in step 1 to see it here.</pre>
        <p class="removed" id="removed"></p>
        <div class="actions">
          <button class="btn primary" id="copy" type="button" disabled>Copy for Discord</button>
          <a class="btn" id="open-discord" href="{DISCORD}" target="_blank" rel="noopener">Open our Discord</a>
          <button class="btn" id="issue" type="button" disabled>Open a GitHub issue</button>
        </div>
        <p class="done" id="done" role="status"></p>
        <p class="hint">On Discord, paste it in the bug reports channel. A GitHub issue needs a free GitHub account; the report fills in the issue for you.</p>
      </section>
    </div>

<script>
(function () {{
  "use strict";
  var ISSUES = {ISSUES!r};
  var $ = function (id) {{ return document.getElementById(id); }};
  var paste = $("paste"), who = $("who"), what = $("what"), again = $("again");
  var out = $("out"), removed = $("removed"), copy = $("copy"), issue = $("issue"), done = $("done");
  var MAX_DISCORD = 1900;

  function esc(s) {{ return s.replace(/[.*+?^${{}}()|[\\]\\\\]/g, "\\\\$&"); }}

  // Returns [cleaned text, {{kind: count}}].
  function clean(text) {{
    var n = {{}};
    function cut(re, repl, kind) {{ text = text.replace(re, function () {{ n[kind] = (n[kind] || 0) + 1; return typeof repl === "function" ? repl.apply(null, arguments) : repl; }}); }}
    cut(/[A-Za-z]:[\\\\/](?:Users|Documents and Settings)[\\\\/][^\\\\/\\s]+/gi, "<your folder>", "folder");
    cut(/\\/(?:Users|home)\\/[^\\/\\s]+/g, "<your folder>", "folder");
    cut(/[\\w.+-]+@[\\w-]+\\.[\\w.-]+/g, "<e-mail>", "e-mail");
    cut(/\\b[A-Za-z\\u00C0-\\u024F][\\w\\u00C0-\\u024F]{{2,11}}#\\d{{4,5}}\\b/g, "<BattleTag>", "BattleTag");
    who.value.split(/[,\\s]+/).map(function (s) {{ return s.replace(/-.*/, "").trim(); }}).filter(function (s) {{ return s.length >= 2; }})
      .forEach(function (name) {{ cut(new RegExp("\\\\b" + esc(name) + "(?:-[\\\\w'\\u00C0-\\u024F]+)?\\\\b", "gi"), "<character>", "name"); }});
    return [text.trim(), n];
  }}

  function body() {{
    var r = clean(paste.value);
    var parts = [];
    if (what.value.trim()) parts.push("What happened: " + clean(what.value)[0]);
    if (again.value.trim()) parts.push("Does it happen again: " + clean(again.value)[0]);
    return [parts, r[0], r[1]];
  }}

  function draw() {{
    var b = body(), parts = b[0], report = b[1], n = b[2];
    var ok = report.indexOf("AetherGuide") !== -1;
    out.textContent = report ? (parts.concat(["", report]).join("\\n").trim()) : "Paste a report in step 1 to see it here.";
    var kinds = Object.keys(n);
    removed.innerHTML = "";
    if (kinds.length) {{
      var s = document.createElement("strong"); s.textContent = "Taken out: ";
      removed.appendChild(s);
      removed.appendChild(document.createTextNode(kinds.map(function (k) {{ return n[k] + " " + k + (n[k] > 1 ? "s" : ""); }}).join(", ") + "."));
    }} else if (report && !ok) {{
      removed.textContent = "This doesn't look like a report from /ag bug. Copy the whole window the command opens.";
    }}
    copy.disabled = issue.disabled = !report;
  }}

  function discordText() {{
    var b = body(), lines = b[0].slice();
    var report = b[1];
    var room = MAX_DISCORD - lines.join("\\n").length - 12;
    if (report.length > room) report = report.slice(0, Math.max(0, room - 40)) + "\\n… (cut to fit Discord; send the rest after)";
    lines.push("```", report, "```");
    return lines.join("\\n");
  }}

  copy.addEventListener("click", function () {{
    var t = discordText();
    (navigator.clipboard ? navigator.clipboard.writeText(t) : Promise.reject()).then(function () {{
      done.textContent = "Copied. Paste it on Discord in the bug reports channel.";
    }}, function () {{
      out.textContent = t; done.textContent = "Select the text above and copy it.";
    }});
  }});

  issue.addEventListener("click", function () {{
    var b = body();
    var first = (b[0][0] || "").replace(/^What happened: /, "").split("\\n")[0].slice(0, 70);
    var title = "Bug: " + (first || "something went wrong");
    var text = b[0].join("\\n\\n") + "\\n\\n```\\n" + b[1] + "\\n```";
    var url = ISSUES + "?title=" + encodeURIComponent(title) + "&body=" + encodeURIComponent(text.slice(0, 6000)) + "&labels=bug";
    window.open(url, "_blank", "noopener");
  }});

  [paste, who, what, again].forEach(function (n) {{ n.addEventListener("input", draw); }});
}})();
</script>
"""


def main():
    page = render(title="Report a bug", description="Turn the report /ag bug gives you into a post for Discord or GitHub, with personal details taken out first.",
                  source="site-src/bug/build.py", current="bug", eyebrow="Help", h1="Report a bug",
                  lede="Something not working? Three steps: copy the report from the game, say what went wrong, and post it. "
                       "Personal details are taken out here, in your browser.", body=BODY, css=CSS)
    write_or_check(OUT, page, ROOT, "Bug report", "python3 site-src/bug/build.py")


if __name__ == "__main__":
    main()
