"""The website's pages share one look (site/site.css, website redesign 2026-12-27).

Every page links site.css, none loads the old fantasy fonts, every full page
has the shared top bar with the five main links, and no page sets a fixed
width that would push a phone sideways.

    python3 tests/site_style_test.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
LANGS = ("de", "es", "fr", "ko", "pt", "ru", "zh-cn", "zh-tw")
NAV = ("features", "guides", "install", "changelog", "help")
# Pages that are not full pages: redirects, the admin tools, the stream overlay.
NO_BAR = {"help/translate/index.html", "corrections-admin.html", "routes-admin.html", "overlay.html"}
REDIRECTS = {"help/translate/index.html"}
# The stream overlay is a transparent browser source for OBS: it keeps its own
# styles (site.css would paint its background) but drops the old fonts too.
STANDALONE = {"overlay.html"}
# Not converted yet; shrinks task by task and ends empty.
PENDING = set()


def pages():
    for p in sorted(SITE.rglob("*.html")):
        rel = p.relative_to(SITE).as_posix()
        yield rel, p.read_text(encoding="utf-8")


def english(rel):
    return rel.split("/")[0] not in LANGS


def base(rel):
    """The English page a translated page comes from."""
    parts = rel.split("/")
    return "/".join(parts[1:]) if parts[0] in LANGS else rel


def links_site_css(rel, text):
    depth = rel.count("/")
    want = "../" * depth + "site.css"
    for tag in re.findall(r"<link\b[^>]*>", text):
        if 'rel="stylesheet"' in tag and 'href="' + want + '"' in tag:
            return True
    return False


def no_old_fonts(text):
    return not re.search(r"Cinzel|Alegreya", text)


def has_top_bar(text):
    m = re.search(r'<header class="topbar"[\s\S]*?</header>', text)
    if not m:
        return False
    bar = m.group(0)
    return all(re.search(r'href="[^"]*' + n + r'[^"]*"', bar) for n in NAV)


def no_overflow_rules(text):
    """No fixed width over 400px outside a media query in the page's own CSS."""
    css = "".join(re.findall(r"<style[^>]*>([\s\S]*?)</style>", text))
    css = re.sub(r"@media[^{]*\{(?:[^{}]*\{[^{}]*\})*[^{}]*\}", "", css)
    for m in re.finditer(r"(?<![-\w])(min-)?width\s*:\s*(\d+)px", css):
        if int(m.group(2)) > 400:
            return False
    return True


def balanced(css):
    """Braces open and close in order: one stray line breaks every rule after it."""
    css = re.sub(r"/\*[\s\S]*?\*/", "", css)
    depth = 0
    for ch in css:
        depth += ch == "{"
        depth -= ch == "}"
        if depth < 0:
            return False
    return depth == 0


def orphans(css):
    """Lines that carry declarations outside any rule."""
    css = re.sub(r"/\*[\s\S]*?\*/", "", css)
    depth, bad = 0, []
    for line in css.splitlines():
        if depth == 0 and re.match(r"\s*[a-z-]+\s*:\s*[^;{}]+;", line) and "{" not in line:
            bad.append(line.strip()[:60])
        depth += line.count("{") - line.count("}")
    return bad


def main():
    problems = []
    seen = 0
    for rel, text in pages():
        if rel in REDIRECTS or base(rel) in PENDING:
            continue
        seen += 1
        if base(rel) not in STANDALONE and not links_site_css(rel, text):
            problems.append(f"{rel}: doesn't link site.css")
        if not no_old_fonts(text):
            problems.append(f"{rel}: still loads the old fonts (Cinzel or Alegreya)")
        if base(rel) not in NO_BAR and not has_top_bar(text):
            problems.append(f"{rel}: no shared top bar with {', '.join(NAV)}")
        if base(rel) not in STANDALONE and not no_overflow_rules(text):
            problems.append(f"{rel}: a fixed width over 400px outside a media query")
    css = SITE / "site.css"
    if not css.exists():
        problems.append("site/site.css is missing")
    sheets = [("site.css", css.read_text(encoding="utf-8") if css.exists() else "")]
    sheets += [(p.relative_to(SITE).as_posix(), p.read_text(encoding="utf-8")) for p in SITE.glob("*.css") if p.name != "site.css"]
    sheets += [(rel, "".join(re.findall(r"<style[^>]*>([\s\S]*?)</style>", text))) for rel, text in pages()]
    for rel, sheet in sheets:
        if not balanced(sheet):
            problems.append(f"{rel}: CSS braces don't balance")
        for line in orphans(sheet):
            problems.append(f"{rel}: CSS line outside any rule: {line}")
    for p in problems:
        print("FAIL " + p)
    print(f"{seen} pages checked, {len(problems)} problems, {len(PENDING)} pages not converted yet")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
