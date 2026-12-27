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
NAV = ("features", "guides", "install", "roadmap", "help")
# Pages that are not full pages: redirects, the admin tools, the stream overlay.
NO_BAR = {"help/translate/index.html", "corrections-admin.html", "routes-admin.html", "overlay.html"}
REDIRECTS = {"help/translate/index.html"}
# Not converted yet; shrinks task by task and ends empty.
PENDING = {
    "bug/index.html",
    "calculator.html",
    "changelog/index.html",
    "community.html",
    "community/index.html",
    "corrections-admin.html",
    "corrections/index.html",
    "creators.html",
    "custom.html",
    "features/index.html",
    "guides/index.html",
    "help/index.html",
    "install.html",
    "notes.html",
    "overlay.html",
    "patch/index.html",
    "privacy.html",
    "race.html",
    "refunds.html",
    "roadmap/index.html",
    "routes-admin.html",
    "routes.html",
    "studio/index.html",
    "testers.html",
    "translate.html",
    "translate/index.html",
    "try.html",
    "videos.html",
    "vote.html",
}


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
    m = re.search(r'<header class="bar"[\s\S]*?</header>', text)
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


def main():
    problems = []
    seen = 0
    for rel, text in pages():
        if rel in REDIRECTS or base(rel) in PENDING:
            continue
        seen += 1
        if not links_site_css(rel, text):
            problems.append(f"{rel}: doesn't link site.css")
        if not no_old_fonts(text):
            problems.append(f"{rel}: still loads the old fonts (Cinzel or Alegreya)")
        if base(rel) not in NO_BAR and not has_top_bar(text):
            problems.append(f"{rel}: no shared top bar with {', '.join(NAV)}")
        if not no_overflow_rules(text):
            problems.append(f"{rel}: a fixed width over 400px outside a media query")
    css = SITE / "site.css"
    if not css.exists():
        problems.append("site/site.css is missing")
    for p in problems:
        print("FAIL " + p)
    print(f"{seen} pages checked, {len(problems)} problems, {len(PENDING)} pages not converted yet")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
