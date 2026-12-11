#!/usr/bin/env python3
"""Format arguments in translations (6.0 final #33).

Every translation must carry the same format specifiers as its English text,
in the same order (%s %d %.1f %5.2f %% ...), the same {template} names and the
same |c colour / |r / |T / |H codes. Also refused: positional specifiers like
%1$s (Lua 5.1's string.format has none), a stray % that isn't a valid
specifier (string.format would raise an error in game), a full-width
percent sign or placeholder letter standing in for %s, and a translation that
is empty.

    python3 tools/check_locale_formats.py            # exits 1 on any mismatch
    python3 tools/check_locale_formats.py deDE ...   # only these languages
"""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import translations as T  # noqa: E402

SPEC = re.compile(r"%(?:%|[-+#0]*\d*(?:\.\d+)?[cdiouxXeEfgGqs])")
POSITIONAL = re.compile(r"%\d+\$")
TEMPLATE = re.compile(r"\{(\w+)\}")
FULLWIDTH = re.compile("[％]")  # full-width percent sign


def stray(text):
    """A % that isn't part of a valid specifier."""
    rest = SPEC.sub("", text)
    return "%" in rest


def check(en, tr, has_args):
    out = []
    if not tr.strip():
        return ["empty translation"]
    a, b = SPEC.findall(en), SPEC.findall(tr)
    if a != b:
        out.append("specifiers differ: English %s, translation %s" % (a or "none", b or "none"))
    if POSITIONAL.search(tr):
        out.append("positional specifier (%1$s); Lua 5.1 can't use it")
    if stray(tr) and not stray(en):
        out.append("stray % that isn't a valid specifier (write %% for a percent sign)")
    if FULLWIDTH.search(tr) and not FULLWIDTH.search(en):
        out.append("full-width percent sign; the game fills in %s, %d only when written as ASCII")
    if sorted(TEMPLATE.findall(en)) != sorted(TEMPLATE.findall(tr)):
        out.append("{template} names differ: English %s, translation %s" % (TEMPLATE.findall(en), TEMPLATE.findall(tr)))
    ca, cb = T.codes(en), T.codes(tr)
    if ca != cb:
        out.append("colour/link codes differ: English %s, translation %s" % (ca, cb))
    return out


def self_test():
    """The checker itself: bad translations are caught, good ones pass."""
    bad = [("Buy %dx %s", "Kaufe %sx %d"), ("Buy %dx %s", "Kaufe %s"), ("%d yds", "%1$d m"),
           ("Hello", "50% weniger"), ("|cffff0000%s|r", "%s"), ("Hi {name}", "Hi {nom}"), ("%.1f s", "%d s"),
           ("%d%%", "%d%")]
    good = [("Buy %dx %s", "Kaufe %dx %s"), ("%d%%", "%d%%"), ("Hi {name}", "Hallo {name}"),
            ("under 20% health", "unter 20 % Gesundheit")]
    for en, tr in bad:
        assert check(en, tr, True), (en, tr)
    for en, tr in good:
        assert not check(en, tr, True), (en, tr, check(en, tr, True))
    print("self-test ok")


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    langs = sys.argv[1:] or [l for l in T.LANGS if l != "enUS"]
    keys, bad, n = T.english(), 0, 0
    for code in langs:
        tr = T.read_locale(code)
        for en in keys:
            t = tr.get(en)
            if not isinstance(t, str):
                continue
            n += 1
            for why in check(en, t, True):
                print(f"{code} {en[:60]!r}: {why}")
                bad += 1
    print(f"{n} translations checked, {bad} format problems")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
