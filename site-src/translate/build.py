"""Build the Translations page (site/translate/index.html): for each language,
how much a native speaker has reviewed, and how to send a review.

The numbers come from the add-on's language files (Locales/*.lua) and
translations/reviewed.json, read by tools/translations.py. The page also
answers at /help/translate/ (the address the game gives with /ag translate).

Usage: python3 site-src/translate/build.py          (writes the page)
       python3 site-src/translate/build.py --check  (fails if the page is out of date)
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(ROOT / "tools"))
from sitepage import e, render, write_or_check  # noqa: E402
import translations as tr  # noqa: E402

OUT = ROOT / "site" / "translate" / "index.html"
ALIAS = ROOT / "site" / "help" / "translate" / "index.html"
REPO = "https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide"
DISCORD = "https://discord.gg/qeSMwQWyPR"
NATIVE = {
    "deDE": "Deutsch", "frFR": "Français", "esES": "Español (España)", "esMX": "Español (México)",
    "ptBR": "Português (Brasil)", "ruRU": "Русский", "koKR": "한국어", "zhCN": "简体中文", "zhTW": "繁體中文",
}

HTML_LANG = {"zhCN": "zh-Hans", "zhTW": "zh-Hant", "esMX": "es-MX", "ptBR": "pt-BR"}

CSS = """
.langs { display: grid; grid-template-columns: repeat(auto-fill, minmax(330px, 1fr)); gap: 14px; margin: 32px 0 8px; }
.lang h3 { margin: 0 0 2px; font: 700 1.2rem var(--body); }
.lang .native { color: var(--mist); margin: 0 0 12px; }
.bar { display: flex; height: 12px; background: rgba(115, 209, 255, .10); border: 1px solid var(--rule); margin: 6px 0 10px; }
.bar span { display: block; height: 100%; }
.bar .rev { background: var(--gold); }
.bar .mac { background: rgba(115, 209, 255, .45); }
.big { font: 600 1.9rem/1.1 var(--display); color: var(--gold); }
.lang dl { display: grid; grid-template-columns: auto 1fr; gap: 2px 12px; margin: 8px 0 14px; font-size: 1rem; }
.lang dt { color: var(--mist); }
.lang dd { margin: 0; }
.lang .get { display: flex; flex-wrap: wrap; gap: 8px 18px; }
.key { display: flex; flex-wrap: wrap; gap: 6px 18px; color: var(--mist); font-size: .98rem; margin: 10px 0 0; }
.key i { display: inline-block; width: 12px; height: 12px; margin-right: 6px; vertical-align: -1px; }
.how { margin: 48px 0 0; max-width: 860px; }
.how h2 { margin: 0 0 14px; }
.how ol { padding-left: 24px; }
.how li { margin: 10px 0; }
.how table { border-collapse: collapse; margin: 10px 0; }
.how th, .how td { text-align: left; padding: 6px 14px 6px 0; border-bottom: 1px solid var(--rule); vertical-align: top; }
.how th { color: var(--mist); font-weight: 500; }
"""


def pct(part, total):
    return part * 100 // total if total else 0


def card(code, s):
    total = s["total"]
    still = total - s["translated"]
    rev_w = pct(s["reviewed"] * 10, total) / 10 if total else 0
    mac_w = pct(s["machine"] * 10, total) / 10 if total else 0
    sheet = f"translations/{code}.csv"
    return (f'<div class="lang card filled" id="{e(code)}">'
            f'<h3>{e(tr.NAMES[code])} <span class="dim">({e(code)})</span></h3>'
            f'<p class="native" lang="{e(HTML_LANG.get(code, code[:2]))}">{e(NATIVE[code])}</p>'
            f'<span class="big">{pct(s["reviewed"], total)}%</span> <span class="dim">reviewed by a native speaker</span>'
            f'<div class="bar" role="img" aria-label="{s["reviewed"]} reviewed, {s["machine"]} machine-written, {still} still in English">'
            f'<span class="rev" style="width:{rev_w}%"></span><span class="mac" style="width:{mac_w}%"></span></div>'
            f'<dl><dt>Reviewed</dt><dd>{s["reviewed"]:,} of {total:,}</dd>'
            f'<dt>Machine-written</dt><dd>{s["machine"]:,}</dd>'
            f'<dt>Still in English</dt><dd>{still:,}</dd></dl>'
            f'<div class="get"><a href="{REPO}/raw/main/{sheet}" download="{e(code)}.csv">Download the sheet</a>'
            f'<a href="{REPO}/blob/main/{sheet}">See it on GitHub</a></div></div>')


def how():
    return f"""<section class="how" id="send" aria-labelledby="h-send">
<h2 id="h-send">How to send a review</h2>
<p>You don't need to know GitHub or code. A spreadsheet program is enough: LibreOffice, Google Sheets, Numbers or Excel.</p>
<ol>
<li><strong>Download your language's sheet</strong> from its card above. It has one row for every text the add-on shows.</li>
<li><strong>Open it</strong> in your spreadsheet program. If it asks, pick UTF-8 and commas.</li>
<li><strong>Read the translation column</strong> next to the English. Fix what reads wrong and write <code>changed</code> in the status column. If a row is already right, write <code>ok</code>. Rows you skip stay as they are, so do as many as you like.</li>
<li><strong>Save it as CSV</strong> (UTF-8) with the same name.</li>
<li><strong>Send it back</strong>, whichever is easier for you:
<ul>
<li>open a pull request that replaces <code>translations/<em>language</em>.csv</code> in the <a href="{REPO}">public repository</a> (on GitHub, open the file, then the pencil or "Upload files"), or</li>
<li>post the file on <a href="{DISCORD}">our Discord</a> in the <strong>#ideas</strong> forum, in the thread "Translating: <em>your language</em>" (start it if there isn't one yet).</li>
</ul></li>
</ol>
<h3>The columns</h3>
<table>
<tr><th scope="row"><code>key</code></th><td>A short id for the English text. Leave it as it is.</td></tr>
<tr><th scope="row"><code>english</code></th><td>The English text. Leave it as it is.</td></tr>
<tr><th scope="row"><code>translation</code></th><td>The text in your language. Edit this one.</td></tr>
<tr><th scope="row"><code>status</code></th><td><code>changed</code> when you fixed it, <code>ok</code> when it was already right. The sheet starts with <code>machine</code>, <code>missing</code> or <code>reviewed</code>.</td></tr>
<tr><th scope="row"><code>note</code></th><td>Anything the next reviewer should know. Optional.</td></tr>
</table>
<h3>Keep these as they are</h3>
<ul>
<li><code>%s</code>, <code>%d</code>, <code>%.0f</code>, <code>%.1f</code> and <code>%%</code>: the game puts a name or a number there. Keep each one, in the same order as the English.</li>
<li><code>|cffffd966</code> &hellip; <code>|r</code>: a colour starts and ends there. <code>|T</code> &hellip; <code>|t</code> is a small picture. Keep them around the same words.</li>
<li><code>\\n</code> is a line break.</li>
<li>Commands such as <code>/ag config</code> stay in English. Names of quests, people, places and items should match what your game shows.</li>
</ul>
<p>We check every row when it comes back. A row whose codes don't match the English is sent back to you with the reason, and the rest still goes in. Reviewed rows count towards the share above in the next update, and <code>/ag translate</code> in game shows the same numbers.</p>
<p class="dim">More detail for reviewers: <a href="{REPO}/blob/main/docs/TRANSLATING.md">docs/TRANSLATING.md</a>. Want to help with step notes too? See <a href="../translate.html">Help translate</a>.</p>
</section>"""


ALIAS_PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Translations · AetherGuide</title>
<!-- Generated by site-src/translate/build.py: /help/translate/ (the address /ag translate gives) opens the Translations page. -->
<meta http-equiv="refresh" content="0; url=../../translate/">
<link rel="canonical" href="../../translate/">
</head>
<body>
<p><a href="../../translate/">Translations: how much of each language is reviewed, and how to help</a></p>
</body>
</html>
"""


def main():
    keys, rev = tr.english(), tr.load_reviewed()
    stats = {code: tr.stats(code, keys, rev) for code in tr.LANGS}
    reviewed = sum(s["reviewed"] for s in stats.values())
    cards = "".join(card(code, stats[code]) for code in tr.LANGS)
    body = (f'<p class="key"><span><i style="background:var(--gold)"></i>Reviewed by a native speaker</span>'
            f'<span><i style="background:rgba(115,209,255,.45)"></i>Machine-written</span>'
            f'<span><i style="background:rgba(115,209,255,.10);border:1px solid var(--rule)"></i>Still in English</span>'
            f'<span>{len(keys):,} texts in each language · {reviewed:,} reviewed in all</span></p>'
            f'<div class="langs">{cards}</div>' + how()
            + '<p class="dim" style="margin:40px 0 48px">Questions? Ask on <a href="' + DISCORD + '">our Discord</a>.</p>')
    page = render(title="Translations", description="How much of each AetherGuide language a native speaker has reviewed, and how to send a review.",
                  source="site-src/translate/build.py", current="translate", eyebrow="Translations", h1="Translations",
                  lede="AetherGuide speaks nine languages besides English. They started machine-written; native speakers are checking them. "
                       "Here's how far each one is, and how you can help with yours.",
                  body=body, css=CSS)
    write_or_check(OUT, page, ROOT, "Translations", "python3 site-src/translate/build.py")
    write_or_check(ALIAS, ALIAS_PAGE, ROOT, "Translations (help address)", "python3 site-src/translate/build.py")


if __name__ == "__main__":
    main()
