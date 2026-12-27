"""Build the route studio (site/studio/index.html) and copy the AG2 code the
website shares with the download service (worker/src/ag2.js -> site/ag2.js).

The studio makes and edits AetherGuide routes in the browser: the route's
details, its steps, and live checks with the add-on's own rules, then the AG2
text to import in game (/ag import) or share on Shared routes.

Usage: python3 site-src/studio/build.py          (writes the page and site/ag2.js)
       python3 site-src/studio/build.py --check  (fails if either is out of date)
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
from sitepage import render, write_or_check  # noqa: E402

OUT = ROOT / "site" / "studio" / "index.html"
AG2_SRC = ROOT / "worker" / "src" / "ag2.js"
AG2_OUT = ROOT / "site" / "ag2.js"

# The actions a hand-made route uses, with what each needs. The add-on knows
# more (professions, dungeons), and the studio keeps them when you open such a route.
ACTIONS = [
    ("ACCEPT", "Take a quest", ["questId"]),
    ("COMPLETE", "Do a quest's objectives", ["questId"]),
    ("TURNIN", "Hand in a quest", ["questId"]),
    ("TRAVEL", "Go somewhere", []),
    ("FLY", "Take a flight", []),
    ("HEARTH", "Use your Hearthstone", []),
    ("GRIND", "Kill monsters until a level", ["level"]),
    ("BUY", "Buy an item", ["itemId"]),
    ("TRAIN", "Visit your class trainer", []),
]

CSS = """
.actions { display: flex; flex-wrap: wrap; gap: 10px; margin: 28px 0 8px; }
main .btn { font: 700 1rem var(--body); padding: 10px 16px; min-height: 44px; border: 1px solid var(--aether); color: var(--frost);
  background: transparent; cursor: pointer; }
main .btn.primary { background: var(--gold); color: var(--on-gold); border-color: var(--gold); }
main .btn.small { padding: 6px 10px; min-height: 36px; font-size: .92rem; }
main .btn:disabled { opacity: .5; cursor: not-allowed; }
.grid { display: grid; grid-template-columns: 2fr 1fr 1fr 1fr; gap: 12px; }
label { display: flex; flex-direction: column; gap: 5px; font-size: .95rem; color: var(--mist); }
input, select, textarea { font: inherit; color: var(--frost); background: rgba(7, 12, 24, .7); border: 1px solid var(--line);
  padding: 8px 10px; min-height: 40px; width: 100%; }
textarea { min-height: 60px; }
.box { margin: 18px 0; padding: 20px 22px; }
.box h2 { font-size: 1.3rem; margin: 0 0 12px; }
.steps { list-style: none; margin: 0; padding: 0; display: grid; gap: 10px; counter-reset: s; }
.step { display: grid; grid-template-columns: 44px 1.4fr .8fr 1.3fr .6fr .6fr; gap: 8px 10px; padding: 12px 14px;
  background: var(--fill); border-left: 3px solid var(--line); align-items: end; }
.step.bad { border-left-color: #FF9C8A; }
.step.warn { border-left-color: var(--gold); }
.step .num { font: 600 1.3rem var(--display); color: var(--mist); align-self: center; }
.step .note { grid-column: 2 / 6; }
.step .tools { grid-column: 6; display: flex; gap: 4px; flex-wrap: wrap; justify-content: flex-end; }
.step .problem { grid-column: 2 / -1; margin: 0; font-size: .95rem; color: #FF9C8A; }
.step .problem.warn { color: var(--gold); }
.step .extra { grid-column: 2 / -1; display: flex; gap: 16px; flex-wrap: wrap; font-size: .95rem; color: var(--mist); }
.step .extra label { flex-direction: row; align-items: center; gap: 6px; }
.step .extra input[type=checkbox] { width: 18px; height: 18px; min-height: 0; accent-color: var(--aether); }
.status { margin: 12px 0 0; font-weight: 700; }
.status.ok { color: #7BE0A0; } .status.bad { color: #FF9C8A; }
#out { font: .85rem/1.4 ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; min-height: 110px; word-break: break-all; }
.hint { color: var(--mist); font-size: .95rem; margin: 8px 0 0; }
.sr { position: absolute; left: -9999px; }
@media (max-width: 900px) { .grid { grid-template-columns: 1fr 1fr; } .step { grid-template-columns: 36px 1fr 1fr; }
  .step .note, .step .problem, .step .extra { grid-column: 1 / -1; } .step .tools { grid-column: 1 / -1; justify-content: flex-start; } }
"""

BODY = """
    <div class="actions">
      <button class="btn" type="button" id="new">Start a new route</button>
      <button class="btn" type="button" id="open">Open a route</button>
      <button class="btn" type="button" id="sample">Load an example</button>
    </div>
    <div class="box card filled" id="open-box" hidden>
      <label for="paste">Paste a route that starts with <code>AG2:</code> (from <code>/ag export</code> in game, or from Shared routes)</label>
      <textarea id="paste" spellcheck="false"></textarea>
      <div class="actions"><button class="btn primary" type="button" id="load">Open it</button><span class="status" id="load-msg" role="status"></span></div>
    </div>

    <section class="box card filled" aria-labelledby="h-about">
      <h2 id="h-about">About the route</h2>
      <div class="grid">
        <label>Title<input id="title" maxlength="80" placeholder="My Duskwood loop (20-25)"></label>
        <label>Faction<select id="faction"><option>Alliance</option><option>Horde</option><option>Both</option></select></label>
        <label>From level<input id="min" type="number" min="1" max="60" inputmode="numeric"></label>
        <label>To level<input id="max" type="number" min="1" max="60" inputmode="numeric"></label>
      </div>
    </section>

    <section class="box card filled" aria-labelledby="h-steps">
      <h2 id="h-steps">Steps</h2>
      <p class="hint">Coordinates are the ones on your map, like 52.3, 47.1 (a map add-on or <code>/ag pin</code> shows them). Quest and item numbers are in the address of the quest's page on Wowhead.</p>
      <ol class="steps" id="steps"></ol>
      <div class="actions"><button class="btn" type="button" id="add">Add a step</button></div>
    </section>

    <section class="box card filled" aria-labelledby="h-out">
      <h2 id="h-out">Your route</h2>
      <p class="status" id="status" role="status"></p>
      <label for="out">Copy this and type <code>/ag import</code> in game, then paste it</label>
      <textarea id="out" readonly spellcheck="false"></textarea>
      <div class="actions">
        <button class="btn primary" type="button" id="copy" disabled>Copy</button>
        <button class="btn" type="button" id="download" disabled>Download as a file</button>
        <a class="btn" id="share" href="../routes.html#share">Share it on Shared routes</a>
      </div>
      <p class="hint" id="copied" role="status"></p>
      <p class="hint">Your work is kept in this browser until you start a new route. Nothing is sent anywhere until you share it.</p>
    </section>

<script type="module">
import { exportGuide, parseGuide, validateGuide } from "../ag2.js";
const ZONES = %ZONES%;
const ACTIONS = %ACTIONS%;
const KNOWN = new Set(ACTIONS.map((a) => a[0]));
const NEEDS = Object.fromEntries(ACTIONS.map((a) => [a[0], a[2]]));
const KEY = "aetherguide-studio";
const $ = (id) => document.getElementById(id);
const zoneName = Object.fromEntries(ZONES);
let route = blank();

function blank() { return { title: "", faction: "Alliance", minLevel: 1, maxLevel: 10, steps: [step("ACCEPT")] }; }
function step(action) { return { action, zoneMapId: ZONES.find((z) => z[1] === "Elwynn Forest")[0], x: 50, y: 50, note: "" }; }
function slug(t) { return ("shared_" + t.toLowerCase().normalize("NFD").replace(/[\\u0300-\\u036f]/g, "").replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "")).slice(0, 60) || "shared_route"; }
function save() { try { localStorage.setItem(KEY, JSON.stringify(route)); } catch (e) { /* private window: just don't keep it */ } }
function restore() { try { const r = JSON.parse(localStorage.getItem(KEY) || "null"); if (r && Array.isArray(r.steps)) route = r; } catch (e) {} }

function el(tag, attrs = {}, kids = []) {
  const n = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) { if (k === "text") n.textContent = v; else if (k in n && k !== "list") n[k] = v; else n.setAttribute(k, v); }
  for (const k of [].concat(kids)) n.append(k);
  return n;
}

function num(v) { if (v === "" || v == null) return undefined; const n = Number(String(v).replace(",", ".")); return Number.isFinite(n) ? n : NaN; }

// The guide the add-on gets: the details plus each step, with only the fields it uses.
function guide() {
  const g = { id: slug(route.title || "route"), title: route.title.trim(), faction: route.faction, category: "Shared routes",
              minLevel: num(route.minLevel), maxLevel: num(route.maxLevel), steps: [] };
  for (const s of route.steps) {
    const out = { ...s };
    for (const k of ["questId", "level", "itemId", "zoneMapId", "x", "y"]) if (k in out) { const v = num(out[k]); if (v === undefined) delete out[k]; else out[k] = v; }
    for (const k of Object.keys(out)) if (out[k] === "" || out[k] === false) delete out[k];
    if (out.x !== undefined) out.x = Math.round(out.x * 10) / 10;
    if (out.y !== undefined) out.y = Math.round(out.y * 10) / 10;
    g.steps.push(out);
  }
  return g;
}

// Things the add-on accepts but that are probably mistakes.
function warnings(g) {
  const w = {}, taken = new Set(), handed = new Set();
  g.steps.forEach((s, i) => {
    const add = (t) => { (w[i] = w[i] || []).push(t); };
    if (s.action === "ACCEPT") { if (taken.has(s.questId)) add("This quest was already taken earlier."); taken.add(s.questId); }
    if ((s.action === "COMPLETE" || s.action === "TURNIN") && s.questId && !taken.has(s.questId)) add("This quest isn't taken in an earlier step. Fine if it starts from an item.");
    if (s.action === "TURNIN") handed.add(s.questId);
    if (!s.note) add("Add a short note, so players know what to do here.");
  });
  for (const q of taken) if (!handed.has(q)) {
    const i = g.steps.findIndex((s) => s.action === "ACCEPT" && s.questId === q);
    (w[i] = w[i] || []).push("This quest is never handed in on the route.");
  }
  return w;
}

// The add-on's short messages, said plainly.
const PLAIN = [
  [/invalid map or coordinates/, "x and y are map coordinates from 0 to 100, like 52.3 and 47.1."],
  [/invalid quest ID|missing hand-in quest/, "enter the quest's number (from its Wowhead page address)."],
  [/GRIND requires level/, "say which level to grind to."],
  [/BUY requires item ID|item action requires item ID|missing item ID/, "enter the item's number (from its Wowhead page address)."],
  [/Invalid maximum level/, "the top level has to be the same as or above the first level."],
  [/Invalid minimum level/, "the first level is a number from 1 to 60."],
  [/Invalid title/, "give the route a title."],
];
function plainly(msg) { for (const [re, t] of PLAIN) if (re.test(msg)) return msg.replace(/^(Step \\d+: )?.*$/, "$1" + t); return msg; }

function draw() {
  // Keep the cursor where it was: the list is drawn again from the route.
  const active = document.activeElement, label = active && active.getAttribute("aria-label");
  const caret = active && "selectionStart" in active ? [active.selectionStart, active.selectionEnd] : null;
  $("title").value = route.title; $("faction").value = route.faction; $("min").value = route.minLevel ?? ""; $("max").value = route.maxLevel ?? "";
  const g = guide();
  let problem = null;
  try { validateGuide(structuredClone(g)); } catch (e) { problem = plainly(e.message); }
  if (!problem && !g.title) problem = "Give the route a title.";
  const badStep = problem && /^Step (\\d+):/.test(problem) ? +problem.match(/^Step (\\d+):/)[1] - 1 : -1;
  const warns = warnings(g);
  const list = $("steps"); list.textContent = "";
  route.steps.forEach((s, i) => {
    const known = KNOWN.has(s.action);
    const action = el("select", { "aria-label": `Step ${i + 1}: what to do` },
      (known ? ACTIONS : [[s.action, s.action + " (made in the add-on)"], ...ACTIONS]).map(([v, t]) => el("option", { value: v, text: t, selected: v === s.action })));
    action.addEventListener("change", () => { s.action = action.value; changed(); });
    const needs = NEEDS[s.action] || [];
    const idField = needs[0] || (s.questId != null ? "questId" : null);
    const idLabel = { questId: "Quest number", level: "Until level", itemId: "Item number" }[idField] || "-";
    const id = el("input", { type: "number", inputmode: "numeric", value: idField ? (s[idField] ?? "") : "", disabled: !idField, "aria-label": `Step ${i + 1}: ${idLabel}` });
    id.addEventListener("input", () => { if (idField) { s[idField] = id.value; changed(false); } });
    const zone = el("select", { "aria-label": `Step ${i + 1}: zone` },
      ZONES.map(([mid, name]) => el("option", { value: mid, text: name, selected: +s.zoneMapId === mid })));
    if (s.zoneMapId && !zoneName[s.zoneMapId]) zone.prepend(el("option", { value: s.zoneMapId, text: "Map " + s.zoneMapId, selected: true }));
    zone.addEventListener("change", () => { s.zoneMapId = +zone.value; changed(false); });
    const x = el("input", { inputmode: "decimal", value: s.x ?? "", "aria-label": `Step ${i + 1}: x` });
    const y = el("input", { inputmode: "decimal", value: s.y ?? "", "aria-label": `Step ${i + 1}: y` });
    x.addEventListener("input", () => { s.x = x.value; changed(false); });
    y.addEventListener("input", () => { s.y = y.value; changed(false); });
    const note = el("input", { value: s.note || "", maxlength: 300, placeholder: "What to do, in a few words: Take The People's Militia from Gryan Stoutmantle.", "aria-label": `Step ${i + 1}: note` });
    note.addEventListener("input", () => { s.note = note.value; changed(false); });
    const optional = el("input", { type: "checkbox", checked: !!s.optional });
    optional.addEventListener("change", () => { s.optional = optional.checked; changed(false); });
    const tool = (text, label, fn, off) => { const b = el("button", { type: "button", className: "btn small", text, title: label, "aria-label": `${label} (step ${i + 1})`, disabled: !!off }); b.addEventListener("click", fn); return b; };
    const li = el("li", { className: "step" + (i === badStep ? " bad" : warns[i] ? " warn" : "") }, [
      el("span", { className: "num", text: String(i + 1) }),
      el("label", {}, ["What to do", action]),
      el("label", {}, [idLabel, id]),
      el("label", {}, ["Zone", zone]),
      el("label", {}, ["x", x]),
      el("label", {}, ["y", y]),
      el("label", { className: "note" }, ["Note", note]),
      el("div", { className: "tools" }, [
        tool("↑", "Move up", () => { route.steps.splice(i - 1, 0, route.steps.splice(i, 1)[0]); changed(); }, i === 0),
        tool("↓", "Move down", () => { route.steps.splice(i + 1, 0, route.steps.splice(i, 1)[0]); changed(); }, i === route.steps.length - 1),
        tool("Copy", "Copy this step", () => { route.steps.splice(i + 1, 0, structuredClone(s)); changed(); }),
        tool("✕", "Delete this step", () => { if (route.steps.length > 1) { route.steps.splice(i, 1); changed(); } }, route.steps.length === 1),
      ]),
      el("div", { className: "extra" }, [el("label", {}, [optional, "Optional step"])]),
    ]);
    if (i === badStep) li.append(el("p", { className: "problem", text: problem.replace(/^Step \\d+: /, "Fix this: ") }));
    else if (warns[i]) li.append(el("p", { className: "problem warn", text: warns[i].join(" ") }));
    list.append(li);
  });
  output(g, problem);
  if (label) {
    const again = [...list.querySelectorAll("[aria-label]")].find((n) => n.getAttribute("aria-label") === label);
    if (again) { again.focus(); if (caret && "setSelectionRange" in again) try { again.setSelectionRange(caret[0], caret[1]); } catch (e) {} }
  }
}

function output(g, problem) {
  let text = "";
  if (!problem) { try { text = exportGuide(structuredClone(g)); } catch (e) { problem = e.message; } }
  $("out").value = text;
  $("status").className = "status " + (problem ? "bad" : "ok");
  $("status").textContent = problem ? "Not ready yet: " + problem.replace(/^Step (\\d+): /, "step $1: ") : `Ready: ${g.steps.length} step${g.steps.length === 1 ? "" : "s"}, checked with the add-on's own rules.`;
  $("copy").disabled = $("download").disabled = !text;
  $("share").hidden = !text;
  if (text) { try { sessionStorage.setItem("aetherguide-share", JSON.stringify({ route: text, title: g.title, faction: g.faction, levels: `${g.minLevel}-${g.maxLevel}` })); } catch (e) {} }
}

let timer;
function changed(full = true) {
  save();
  if (full) return draw();
  clearTimeout(timer); timer = setTimeout(draw, 350);     // typing: redraw when they pause
}

$("title").addEventListener("input", () => { route.title = $("title").value; changed(false); });
$("faction").addEventListener("change", () => { route.faction = $("faction").value; changed(false); });
$("min").addEventListener("input", () => { route.minLevel = $("min").value; changed(false); });
$("max").addEventListener("input", () => { route.maxLevel = $("max").value; changed(false); });
$("add").addEventListener("click", () => { const last = route.steps[route.steps.length - 1]; const s = step("TRAVEL"); if (last) { s.zoneMapId = last.zoneMapId; } route.steps.push(s); changed(); });
$("new").addEventListener("click", () => { if (confirm("Start a new route? The one you're working on is cleared.")) { route = blank(); changed(); } });
$("open").addEventListener("click", () => { $("open-box").hidden = !$("open-box").hidden; $("paste").focus(); });
$("load").addEventListener("click", () => {
  try {
    const g = parseGuide($("paste").value);
    route = { title: g.title, faction: g.faction || "Both", minLevel: g.minLevel ?? "", maxLevel: g.maxLevel ?? "", steps: g.steps };
    $("load-msg").className = "status ok"; $("load-msg").textContent = `Opened: ${g.steps.length} steps.`;
    changed();
  } catch (e) { $("load-msg").className = "status bad"; $("load-msg").textContent = "That route didn't open: " + e.message; }
});
$("sample").addEventListener("click", () => {
  route = { title: "Example: Northshire's first quests (1-2)", faction: "Alliance", minLevel: 1, maxLevel: 2, steps: [
    { action: "ACCEPT", questId: 783, zoneMapId: 1429, x: 48.2, y: 42.9, note: "Take A Threat Within from Deputy Willem." },
    { action: "TURNIN", questId: 783, zoneMapId: 1429, x: 48.9, y: 41.6, note: "Hand in A Threat Within to Marshal McBride." },
    { action: "ACCEPT", questId: 7, zoneMapId: 1429, x: 48.9, y: 41.6, note: "Take Kobold Camp Cleanup from Marshal McBride." },
    { action: "COMPLETE", questId: 7, zoneMapId: 1429, x: 48.9, y: 40.2, note: "Kill Kobold Vermin around the abbey." },
    { action: "TURNIN", questId: 7, zoneMapId: 1429, x: 48.9, y: 41.6, note: "Hand in Kobold Camp Cleanup to Marshal McBride." },
  ] };
  changed();
});
$("copy").addEventListener("click", async () => {
  try { await navigator.clipboard.writeText($("out").value); $("copied").textContent = "Copied. In game, type /ag import and paste it."; }
  catch (e) { $("out").select(); $("copied").textContent = "Press Ctrl+C (Cmd+C on a Mac) to copy it."; }
});
$("download").addEventListener("click", () => {
  const a = el("a", { href: URL.createObjectURL(new Blob([$("out").value], { type: "text/plain" })), download: (slug(route.title || "route")) + ".txt" });
  document.body.append(a); a.click(); a.remove();
});
restore();
draw();
// Opened from the approval page: a route waiting to be checked.
try {
  const waiting = localStorage.getItem("aetherguide-studio-open");
  if (waiting) { localStorage.removeItem("aetherguide-studio-open"); $("paste").value = waiting; $("open-box").hidden = false; $("load").click(); }
} catch (e) {}
// Opened from Shared routes: load that route.
const shared = new URLSearchParams(location.search).get("route");
if (shared && /^[a-z0-9]{6,20}$/.test(shared)) {
  fetch("https://download.fantasyglassui.com/routes/route?id=" + encodeURIComponent(shared)).then((r) => r.ok ? r.text() : Promise.reject())
    .then((text) => { $("paste").value = text; $("open-box").hidden = false; $("load").click(); })
    .catch(() => { $("open-box").hidden = false; $("load-msg").className = "status bad"; $("load-msg").textContent = "That shared route didn't load. Copy it on Shared routes and paste it here."; });
}
</script>
"""


def main():
    zones = json.loads((HERE / "zones.json").read_text(encoding="utf-8"))
    ag2 = AG2_SRC.read_text(encoding="utf-8")
    header = ("// Copied from worker/src/ag2.js by site-src/studio/build.py. Edit that file, not this one.\n")
    if "--check" in sys.argv:
        if not AG2_OUT.exists() or AG2_OUT.read_text(encoding="utf-8") != header + ag2:
            raise SystemExit("site/ag2.js is out of date: run python3 site-src/studio/build.py")
    else:
        AG2_OUT.write_text(header + ag2, encoding="utf-8")
    page = render(title="Route studio", description="Make your own AetherGuide route in the browser, checked with the add-on's own rules, then import it in game or share it.",
                  source="site-src/studio/build.py", current="studio", eyebrow="Make a route", h1="Route studio",
                  lede="Make a route step by step, or open one to change it. It's checked with the add-on's own rules as you go, "
                       "so what you import in game just works.",
                  body=BODY.replace("%ZONES%", json.dumps(zones, ensure_ascii=False)).replace("%ACTIONS%", json.dumps(ACTIONS)), css=CSS)
    write_or_check(OUT, page, ROOT, "Route studio", "python3 site-src/studio/build.py")


if __name__ == "__main__":
    main()
