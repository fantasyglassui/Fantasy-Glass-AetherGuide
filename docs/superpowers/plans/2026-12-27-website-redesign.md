# Website redesign: modern glass — implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every page of aetherguide.fantasyglassui.com in one modern glass look from one shared stylesheet, starting with a shorter home page previewed before anything goes live.

**Architecture:** `site/site.css` holds the tokens, base, top bar, buttons, glass cards and footer. The hand-written pages and the generated-page shell (`site-src/sitepage.py`) link it and keep only page-specific rules inline. A checker (`tests/site_style_test.py`) enforces it.

**Tech Stack:** static HTML/CSS/vanilla JS on GitHub Pages; Python 3 generators with BeautifulSoup; Google Fonts (Inter).

**Spec:** `docs/superpowers/specs/2026-12-27-website-redesign-design.md`

## Global Constraints

- Palette from the logo: plum `#4E2F4A`, navy `#1E2A52`, gold `#F6C25A`, blue `#4C9EE6`; base slate near `#0E1424`. Gold only on the primary Download button and small details.
- One typeface: Inter (400/500/600/700). No Cinzel, no Alegreya Sans anywhere on the site.
- Text and links unchanged except the home page trim; no new pages; no ads, donations or paid wording.
- Every page: top bar with logo, five links (Features, Guides, Install, Roadmap, Help) and a Download button; the "Made by DustyMouse" line moves to the footer; the language menu stays on the four translated pages.
- `tests/check.sh` must stay green (generated pages rebuilt with their builders).
- Commits as "Fantasy Glass UI <fantasyglassui@gmail.com>", no other trailers.

## Review Focus

1. Narrow phones (360px): top bar, hero demo and cards must not overflow sideways.
2. Translated pages: longer German/Russian words in buttons and nav must wrap, and the language menu still works.
3. Tool pages (calculator, try, studio, routes, corrections and both admin pages): their scripts still find the elements they use after the restyle.
4. Keyboard users: visible focus on every link and button in the new gold/blue.
5. Reduced motion: no animation when the visitor asks for none.

---

### Task 1: Shared stylesheet and checker

**Files:**
- Create: `site/site.css`, `tests/site_style_test.py`
- Modify: `tests/check.sh` (run the checker)

**Interfaces:**
- Produces: CSS classes `.bar` (top bar), `.brand`, `.btn`, `.btn-primary` (gold), `.btn-ghost`, `.glass` (card), `.wrap` (1120px column), `.lede`, `.muted`, `.grid` (auto-fit tiles), `footer.site`; custom properties `--bg --plum --navy --gold --blue --text --muted --line --glass --radius`.
- Produces: `python3 tests/site_style_test.py` exits 0 when every non-admin English page and every translated page links `site.css` (relative path) and no page loads Cinzel or Alegreya.

- [ ] Write `tests/site_style_test.py` with checks `links_site_css(page)`, `no_old_fonts(page)`, `has_top_bar(page)` (an element with class `bar` holding the five nav links) and `no_overflow_rules(page)` (no fixed width over 400px outside a media query), each failing with the page path.
- [ ] Run it: fails on every page.
- [ ] Write `site/site.css`: tokens, base type scale (Inter, h1 clamp(2.4rem,5vw,3.6rem)/1.05, letter-spacing −0.02em), background (slate with plum and navy radial light), `.bar` sticky with backdrop blur, `.glass` (rgba fill, 1px border, 16px radius, backdrop-filter, no grey shadow), buttons, focus ring, footer, reduced-motion and 600px rules.
- [ ] Hook the checker into `tests/check.sh` after the stale-page checks; it may report pages not yet converted until Task 4 (allow-list them in the test, shrinking per task).
- [ ] Commit.

### Task 2: Home page (preview)

**Files:**
- Modify: `site/index.html`

- [ ] Remove `index.html` from the checker's allow-list; run it: fails.
- [ ] Rebuild the page on `site.css`: top bar; hero (h1 "Every quest, in the right order.", lede, Download + Try it buttons, the existing Modern Glass tracker demo on the right); four feature tiles from the current "What AetherGuide does" list; one "Free, everything included" band (campaign + packs); install steps; FAQ as `<details>`; footer with maker line and links. Keep existing sentences so translations still match.
- [ ] Checker passes for `index.html`; open it in the browser at 1280px and 360px and check by eye.
- [ ] Send the owner a screenshot and the page; wait for their go-ahead before Task 3.
- [ ] Commit.

### Task 3: Generated pages (shell)

**Files:**
- Modify: `site-src/sitepage.py`, any `site-src/*/build.py` whose extra CSS uses removed classes (`.card` cut corners, `.eyebrow`, `--display`)

- [ ] Remove the generated pages from the allow-list; run the checker: fails.
- [ ] `render()` links `../site.css`, drops the inline base styles, uses the new `.bar` and footer; keep the `render(*, title, description, source, current, eyebrow, h1, lede, body, css="")` signature. Map `.card`/`.card.filled` to the glass look in `site.css` so builders keep working.
- [ ] Rebuild every generator (`python3 site-src/<name>/build.py` for bug, changelog, community, corrections, features, guides, help, patch, roadmap, studio, translate); `bash tests/check.sh` passes.
- [ ] Commit.

### Task 4: Hand-written pages

**Files:**
- Modify: the remaining English pages in `site/` (install, calculator, try, community, creators, custom, notes, overlay, privacy, race, refunds, routes, testers, translate, videos, vote; admin pages link `site.css` but keep their layout)

- [ ] Empty the allow-list; run the checker: fails on these.
- [ ] Each page: link `site.css`, swap header/footer for the shared ones, delete its copy of the base styles, keep page-specific rules; tool pages keep every id/class their scripts use (grep the page's script for selectors before editing).
- [ ] Checker passes; spot-check calculator, try and studio in the browser.
- [ ] Commit.

### Task 5: Translated pages and finish

**Files:**
- Modify: `site-src/i18n/<lang>.json` only for units whose English changed on the home page (left English until translated is acceptable); regenerate `site/<lang>/`

- [ ] `python3 site-src/i18n/build.py`; checker passes for all 8 languages; `python3 site-src/i18n/build.py --missing` lists only the new home-page units.
- [ ] Browser check: German home page at 360px.
- [ ] `bash tests/check.sh` and `python3 tests/site_style_test.py` pass; open a PR to main for the owner.
- [ ] Commit.
