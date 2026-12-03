"""Turns src/<lang>.py (T: translations in en.json's order, None = keep English; JS: script words)
into <lang>.json, checking that each translation keeps the English unit's tags and links."""
import importlib.util, json, pathlib, re, sys
HERE = pathlib.Path(__file__).resolve().parent
# T lists follow src/en_units.json (the units when the translations were written);
# EXTRA (English -> translation) covers units added since.
EN = json.loads((HERE / "en_units.json").read_text())

def tags(s):
    return [(m.group(1), m.group(2), re.findall(r'(?:href|data-[\w-]+|class|id)="[^"]*"', m.group(0)))
            for m in re.finditer(r"<(/?)(\w+)[^>]*>", s)]

def load(lang):
    spec = importlib.util.spec_from_file_location(lang, HERE / f"{lang.replace('-', '_')}.py")
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    return mod

def make(lang, T=None, JS=None, EXTRA=None):
    if T is None:
        mod = load(lang); T, JS, EXTRA = mod.T, mod.JS, getattr(mod, "EXTRA", {})
    assert len(T) == len(EN), f"{lang}: {len(T)} translations for {len(EN)} units"
    out, bad = {}, []
    for i, (en, tr) in enumerate(zip(EN, T)):
        if tr is None:
            continue
        if tags(en) != tags(tr):
            bad.append(f"{lang} #{i}: tags differ\n  en: {en[:120]}\n  tr: {tr[:120]}")
        out[en] = tr
    for en, tr in (EXTRA or {}).items():
        if tags(en) != tags(tr):
            bad.append(f"{lang} extra: tags differ\n  en: {en[:120]}\n  tr: {tr[:120]}")
        out[en] = tr
    for page, words in (JS or {}).items():
        out[f"js:{page}"] = words
    (HERE.parent / f"{lang}.json").write_text(json.dumps(out, ensure_ascii=False, indent=1))
    return bad

if __name__ == "__main__":
    problems = []
    for lang in sys.argv[1:]:
        problems += make(lang)
    print("\n".join(problems) or "ok")
