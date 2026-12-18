# Native-speaker review: German, French and Russian (10.0)

AetherGuide 10.0 starts the review of its translations by people who speak
the language, with German, French and Russian. This page is for the
reviewer, and for whoever brings their work back into the add-on.
`docs/TRANSLATING.md` explains the codes (`%s`, `|c...|r`, `\n`) and the
tone; read it first, everything there holds here too.

## The review files

| Language | File |
| --- | --- |
| German | `translations/review/deDE.csv` |
| French | `translations/review/frFR.csv` |
| Russian | `translations/review/ruRU.csv` |

They are the same sheets as `translations/<code>.csv`, with three more
columns and in a different order: what players see most comes first, so
the first hours of a review count the most.

| Column | What it is | Change it? |
| --- | --- | --- |
| `key` | A short id for the English text. | No |
| `english` | The English text. | No |
| `translation` | The text in your language. | Yes |
| `status` | `machine`, `missing` or `reviewed`; write `changed` or `ok` (below). | Yes |
| `note` | Anything the next reviewer should know. | Yes |
| `where` | The first files and lines that show the text, for context (`GlassTracker.lua:212`). | No |
| `limit` | About how many characters fit where the text shows. Blank: the text wraps, but shorter is still better. | No |
| `visibility` | 1: the Modern Glass pages (Today, Guides, Tools) and the tracker. 2: settings and commands. 3: the rest of the add-on. 4: not found in the code (route data, built at run time). | No |

The file is sorted by `visibility`, then in the order the English file
has the strings. A spreadsheet can sort or filter by `where` to review one
window at a time.

## How to fill it in

For each row you check:

- The translation reads wrong: fix it in `translation` and write
  `changed` in `status`.
- It's right as it is: write `ok` in `status`.
- Not sure: leave the row as it is.

Keep within `limit` where there is one. A label longer than its room
shrinks a little and is then cut with "...", and German and Russian
are often a third longer than English: look for the shorter word, not
an abbreviation. If there's no short way to say it, keep the
translation and write in `note` what you'd want; we'll make the room
bigger.

Rows you didn't mark are skipped, so you can stop any time and send back
what you did. Send the file (as CSV, UTF-8) the way `docs/TRANSLATING.md`
says.

## Bringing a review back in

```
python3 tools/translations.py import translations/review/deDE.csv --dry-run
python3 tools/translations.py import translations/review/deDE.csv
```

The import takes the review files as they are (the extra columns are
read, not needed). It writes the rows marked `changed` into
`Locales/deDE.lua`, marks `changed` and `ok` rows as reviewed in
`translations/reviewed.json` (so `/ag translate` and the website count
them), rewrites `TranslationCounts.lua`, and refuses rows whose codes
don't match the English or whose English changed since the file was
made (it lists them and ends with an error; the good rows still go in).
Then, as for any change to the translations:

```
python3 tools/translations.py export
python3 tools/translations.py counts
python3 site-src/translate/build.py
python3 tools/locale_lengths.py --write
python3 tools/translations.py review     # fresh review files
bash tests/check.sh && bash tests/run_all.sh
```

Check the longest corrections in the game or with the offline preview:
`AG_LOCALE=deDE bash tools/ui_preview/run.sh /tmp/glass_de` draws Today,
Guides, Tools, the tracker and its menu in German at 1280x720 and
1920x1080 (tests/locale_fit_test.lua checks they fit).

## Making fresh files

The files are made from the add-on's current strings:

```
python3 tools/translations.py review              # German, French, Russian
python3 tools/translations.py review esES koKR    # any other language
```

Make them again when English strings were added or changed since; the
import refuses rows whose English text changed, and says so.
