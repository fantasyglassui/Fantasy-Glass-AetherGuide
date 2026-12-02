# Video guides: scripts and storyboards

Short scripts for the three videos on the website's video guides page
(`site/videos.html`). Each one is a few minutes, recorded in game and on the
desktop, with a calm voice-over. They are written for 2.0: anything marked
**(2.0)** only exists once PRs #54-#57 are merged and released, so record
after that release, or cut those shots.

| File | Video | Length |
|---|---|---|
| `01-installing.md` | Installing AetherGuide and the campaign | about 4 minutes |
| `02-tracker-settings.md` | The tracker's settings | about 5 minutes |
| `03-guide-packs.md` | The guide packs | about 4 minutes |

## Style

- **Voice:** plain, friendly, unhurried. Say what to click, then click it. No
  jargon; say "the AddOns folder", not "the AddOns directory".
- **Screen:** 1920x1080, UI scale at default, the tracker at 110-120% scale so
  it reads on a phone. Hide chat and other add-ons' windows. Use a fresh
  character so nothing personal shows.
- **Look:** title card and end card in the site's colours (night blue
  `#0B1324`, aether blue `#73D1FF`, gold `#FFD161`, Cinzel for titles). Zoom
  in (about 150%) whenever the tracker's text is the point of the shot.
- **Captions:** burn in nothing; upload proper captions (the script is the
  caption text).
- **Privacy:** blur the Battle.net account name, email addresses, the
  purchase code in any download link (`session_id=cs_...`) and your realm.
- **End card (5 s):** "aetherguide.fantasyglassui.com · Help and ideas on
  Discord". No music bed over speech; a quiet one under title cards is fine.

## Publishing

Upload to YouTube, then put each video's ID (the part after `v=`) into the
`VIDEOS` list at the bottom of `site/videos.html`. Until an ID is filled in,
that slot says "Coming soon". The page uses YouTube's privacy-enhanced
player and only loads it when a visitor presses play.
