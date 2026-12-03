"""The website in more languages (roadmap #54).

Each page in PAGES is cut into text units: the inner HTML of every leaf block
(paragraphs, list items, headings, buttons, labels, table cells...), plus the
title, the description and a few attributes (alt, aria-label, placeholder).
<lang>.json maps an English unit to its translation, keeping its inline tags.
build.py writes site/<lang>/<page> with every unit it has a translation for
(anything new or changed stays English until it's translated), links pointing
one folder up, <html lang>, and hreflang links. The language menu in the maker
bar is in the English pages and copied over.

    python3 site-src/i18n/build.py            # build the translated pages
    python3 site-src/i18n/build.py --missing  # list units with no translation, per language
"""
import json
import pathlib
import re
import sys

from bs4 import BeautifulSoup

HERE = pathlib.Path(__file__).resolve().parent
SITE = HERE.parent.parent / "site"
# The refund policy and privacy page stay in English (the English wording is the one that applies).
PAGES = ["index.html", "install.html", "calculator.html", "try.html"]
LANGS = {"de": "Deutsch", "fr": "Français", "es": "Español", "pt": "Português", "ru": "Русский",
         "ko": "한국어", "zh-cn": "简体中文", "zh-tw": "繁體中文"}
HTML_LANG = {"de": "de", "fr": "fr", "es": "es", "pt": "pt-BR", "ru": "ru", "ko": "ko", "zh-cn": "zh-Hans", "zh-tw": "zh-Hant"}
BLOCKS = {"p", "li", "h1", "h2", "h3", "summary", "button", "label", "option", "th", "td", "figcaption", "dt", "dd"}
ATTRS = ("alt", "aria-label", "placeholder", "title")


def units(soup):
    """(element, kind, key) for each translatable unit."""
    out = []
    if soup.title and soup.title.string:
        out.append((soup.title, "string", soup.title.string.strip()))
    d = soup.find("meta", attrs={"name": "description"})
    if d and d.get("content"):
        out.append((d, "attr:content", d["content"].strip()))
    body = soup.body
    for el in body.find_all(True):
        if el.find_parent(["script", "style"]) or el.name in ("script", "style"):
            continue
        for a in ATTRS:
            if el.get(a) and re.search(r"[A-Za-z]", el[a]):
                out.append((el, f"attr:{a}", el[a].strip()))
        # Blocks, button links, and links standing on their own (menus).
        alone = el.name == "a" and not el.find_parent(list(BLOCKS)) and not el.get("data-lang-link")
        # The "Made by DustyMouse" bar at the top.
        maker = el.name == "span" and el.parent is not None and "maker-in" in (el.parent.get("class") or [])
        leaf = el.name in BLOCKS or (el.name == "a" and "btn" in (el.get("class") or [])) or alone or maker
        if not leaf or el.find(list(BLOCKS)):
            continue
        inner = el.decode_contents().strip()
        if re.search(r"[A-Za-z]", re.sub(r"<[^>]+>", "", inner)):
            out.append((el, "inner", inner))
    return out


def keys():
    seen = []
    for page in PAGES:
        soup = BeautifulSoup((SITE / page).read_text(), "html.parser")
        for _, _, k in units(soup):
            if k not in seen:
                seen.append(k)
    return seen


def relink(soup):
    """Links to the translated pages stay in this language's folder; everything else is one folder up."""
    for el in soup.find_all(True):
        for a in ("href", "src"):
            v = el.get(a)
            if not v or re.match(r"^(https?:|mailto:|#|data:|/)", v) or el.get("data-lang-link"):
                continue
            target = v.split("#")[0].split("?")[0]
            if target in PAGES:
                continue
            if target in ("", "./"):
                el[a] = "./" + v[len(target):] if target == "./" else v
                continue
            el[a] = "../" + v


def build():
    report = []
    for lang in LANGS:
        path = HERE / f"{lang}.json"
        tr = json.loads(path.read_text()) if path.exists() else {}
        out = SITE / lang
        out.mkdir(exist_ok=True)
        missing = 0
        for page in PAGES:
            soup = BeautifulSoup((SITE / page).read_text(), "html.parser")
            for el, kind, key in units(soup):
                t = tr.get(key)
                if not t:
                    missing += 1
                    continue
                if kind == "string":
                    el.string = t
                elif kind == "inner":
                    el.clear()
                    el.append(BeautifulSoup(t, "html.parser"))
                else:
                    el[kind.split(":", 1)[1]] = t
            # The words the page's own script uses (const TEXT = {...};).
            js = tr.get(f"js:{page}")
            if js:
                for sc in soup.find_all("script"):
                    if sc.string and "const TEXT = {" in sc.string:
                        sc.string = re.sub(r"const TEXT = \{.*?\};", lambda m: "const TEXT = " + json.dumps(js, ensure_ascii=False) + ";",
                                           sc.string, count=1, flags=re.S)
            soup.html["lang"] = HTML_LANG[lang]
            relink(soup)
            # The language menu: this page in each language.
            for a in soup.select("[data-lang-link]"):
                code = a["data-lang-link"]
                a["href"] = ("../" if code == "en" else f"../{code}/") + page
                if code == lang:
                    a["aria-current"] = "true"
                elif a.has_attr("aria-current"):
                    del a["aria-current"]
            (out / page).write_text(str(soup))
        report.append(f"{lang}: {missing} units left in English")
    return report


def missing():
    ks = keys()
    for lang in LANGS:
        path = HERE / f"{lang}.json"
        tr = json.loads(path.read_text()) if path.exists() else {}
        print(lang, sum(1 for k in ks if k not in tr), "of", len(ks), "untranslated")


if __name__ == "__main__":
    if "--missing" in sys.argv:
        missing()
    elif "--keys" in sys.argv:
        print(json.dumps(keys(), ensure_ascii=False, indent=0))
    else:
        for line in build():
            print(line)
