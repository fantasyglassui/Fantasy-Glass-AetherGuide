# Modern Glass preview (offline)

A picture of the Modern Glass dashboard and tracker without the game, to
compare with the design targets before an in-game capture. Dev tools only:
`tools/` is in `.pkgmeta`'s ignore list, so none of this ships.

```
bash tools/ui_preview/run.sh /tmp/glass_preview/now
AG_PACKS=../packs-9.0 bash tools/ui_preview/run.sh /tmp/glass_preview/now --bg screenshot.jpg
```

- `preview.lua` loads the whole add-on against the tests' stand-in WoW API
  (`tests/harness.lua`, `tests/uistub.lua`), teaches the stand-in frames
  what a picture needs (textures, texcoords, vertex colour, fonts, text
  colour, justification, scale, scroll children, measured and wrapped text,
  anchors worked out to rects), selects the real Elwynn starter guide at
  "Turn in Goldtooth" (the owner's capture) with the real NPC and quest
  names, and writes one JSON file per page and screen size: Today, Guides,
  Tools, the travel itinerary (a page inside the window) and the tracker,
  at 1280x720 and 1920x1080 (UIParent in UI units, one unit one pixel).
  Each visible region: absolute rect, strata, level, layer, colour, alpha,
  texture path and texcoords, wrapped text lines, font, size,
  justification, and the scroll frame's clip.
  The tracker's danger record (5 deaths in 5 tries) is the capture's, set
  in the harness; nothing else is made up.
  `AG_PACKS=<campaign worktree>` lists the campaign's guides as installed
  (read only), as a player with the campaign has them.
  `AG_LOCALE=deDE` (or ruRU, frFR...) draws every page in that language,
  as a client in it loads the add-on; a text cut with "..." or longer than
  its height is marked `"cut"` or `"overflow"` in the JSON
  (tests/locale_fit_test.lua checks German and Russian at 1280x720).
  `AG_PREVIEW_SETUP=<lua file>` runs a scene of your own (another guide
  or step, a quest log, bags) with the add-on and the stand-in API before
  the pages are drawn: `loadfile(file)(E, UI)`.
- `render.py` draws the JSON to PNG with Pillow: fills, the add-on's own
  TGAs (texcoords, vertex colour), status bars and text, cut at its rect
  and at its scroll frame as the game cuts it, and by its mask textures
  (the rounded corners of the banner pictures: CLAMP carries a mask's edge
  on, as the game does). Textures from the game
  itself (icons, world map tiles) are not here and show as a crossed grey
  box, or as the map's plain fill. Each page comes as the whole screen and
  as `-crop` around the window. `render.py compare A.png B.png OUT.png`
  puts two pictures side by side.
- `metrics.lua` holds the character widths (`render.py metrics` writes
  it), so the harness wraps text where the renderer draws it. The game's
  own font (Friz Quadrata) is not free: DejaVu Sans, a little wider, stands
  in for it; the Modern Glass text is the add-on's own Inter.

What it cannot show: the game's world map art, icons, real tooltips, hover
and animation, and the exact pixel rounding of the client. Check those in
the game at the same guide state and UI scale.

`tests/ui_preview_test.lua` runs the harness and checks the pages' words,
the single danger box and that Today, Guides and Tools fit the window.
