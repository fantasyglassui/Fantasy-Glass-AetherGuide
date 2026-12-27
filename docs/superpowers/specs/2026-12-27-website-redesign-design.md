# Website redesign: modern glass (design)

Approved by the owner on 2026-12-27 ("Run with it").

## Intent

AetherGuide is free now, and the website is the first thing a CurseForge
visitor sees after the add-on page. Today it looks like an older fantasy
site (carved Cinzel headings in gold, cut-corner cards on night blue), while
the add-on's tracker and the new logo are Modern Glass. The site should look
as polished and current as the add-on: modern, sleek, glass.

## Goals

- One look across every page: dark slate base, soft plum-to-navy light from
  the logo, translucent glass cards with thin borders, one clean typeface
  (Inter) with large, tight headings. Gold only on the main Download button
  and small details.
- One shared stylesheet (`site/site.css`) used by the hand-written pages and
  by the shared shell of the generated pages (`site-src/sitepage.py`), so a
  future change is one edit.
- A shorter home page: the hero is the live tracker demo beside "Every
  quest, in the right order" and one Download button; then a few feature
  tiles, a "free, everything included" band, the install steps, and the FAQ
  folded away.
- A slim top bar on every page: logo, five links, Download.
- Translated pages (8 languages) get the same look.

## Non-goals

- No new pages, no content rewrite beyond trimming the home page. Text and
  links stay as they are, so existing translations keep applying.
- No change to the add-on.

## Anti-goals

- No ads, no donation asks, nothing paid (Blizzard policy; the add-on is free).
- Nothing that breaks the generated pages' stale checks in `tests/check.sh`,
  the translation builder, or the tools/pages that run on the site (calculator,
  try, studio, admin pages keep working).
- No look-alike of anyone else's brand; no templated SaaS look (identical
  cards with grey shadows, ALL-CAPS eyebrows everywhere).

## Constraints

- Static site on GitHub Pages (`site/`, published on pushes to main).
- Generated pages come from `site-src/*/build.py` through `sitepage.py`;
  `tests/check.sh` rebuilds and compares some of them.
- `site-src/i18n/build.py` cuts the English pages into text units; a unit
  whose English text changes stays English until translated.
- Fonts from Google Fonts (already used); no build step.

## Approaches

1. **Shared stylesheet plus restyled shell (picked).** Write `site/site.css`
   once; the shell and the hand-written pages link it and drop their own
   copies of the base styles, keeping only page-specific rules. Home page
   rebuilt on it first as a preview. One place to change the look later.
2. **Restyle each page in place.** Edit every page's inline styles. Fastest
   for one page, but 31 copies drift apart again; rejected.
3. **Static site generator rewrite.** Move everything to a framework. Big
   change for a site that already works; rejected.

## Order

1. Home page on the new stylesheet, sent to the owner as a preview (not on
   main) before anything goes live.
2. After the owner likes it: the shell (generated pages), then the
   hand-written pages, then the translated pages are rebuilt.
3. One PR to main when the whole site is done.

## Left to the builder

Exact palette values within the brand (plum #4E2F4A, navy #1E2A52, gold
#F6C25A, blue #4C9EE6), spacing, the feature tiles chosen for the home page,
and how page-specific widgets (calculator, roadmap, studio) map onto the new
cards.
