# Reviewing a translation

AetherGuide's nine languages besides English started out machine-written.
This page is for players who speak one of them and want to check it: you read
the translation next to the English, fix what reads wrong, and send the sheet
back. You don't need to know Lua, Git or GitHub.

In game, `/ag translate` shows the language AetherGuide is using and how much
of it a person has reviewed. The website shows every language:
https://aetherguide.fantasyglassui.com/translate/

## 1. Get your language's sheet

Each language has a spreadsheet in the `translations` folder of the
repository, one row for every text the add-on shows:

| Language | Sheet |
| --- | --- |
| German | `translations/deDE.csv` |
| French | `translations/frFR.csv` |
| Spanish (Spain) | `translations/esES.csv` |
| Spanish (Latin America) | `translations/esMX.csv` |
| Portuguese (Brazil) | `translations/ptBR.csv` |
| Russian | `translations/ruRU.csv` |
| Korean | `translations/koKR.csv` |
| Chinese (simplified) | `translations/zhCN.csv` |
| Chinese (traditional) | `translations/zhTW.csv` |

Download it from the Translations page on the website, or open the file on
GitHub and use the download button. Open it in LibreOffice, Google Sheets,
Numbers or Excel. If it asks, pick UTF-8 and commas.

## 2. Review the rows

| Column | What it is |
| --- | --- |
| `key` | A short id for the English text. Leave it as it is. |
| `english` | The English text. Leave it as it is. |
| `translation` | The text in your language. Edit this one. |
| `status` | `machine` (not checked yet), `missing` (no translation yet) or `reviewed` (someone checked it). |
| `note` | Anything the next reviewer should know. Optional. |

For each row you check:

- If the translation reads wrong, fix it and write `changed` in `status`.
- If it's already right, write `ok` in `status`.
- If you're not sure, leave the row alone.

Only rows marked `changed` or `ok` count. A row you edit without writing
`changed` is not taken (and you'll hear about it), so nothing changes by
accident. You don't have to finish the sheet: send back what you did.

Start with what players see most: short buttons and labels, the step lines,
and the messages that begin with "AetherGuide:".

## 3. Keep the codes

Some texts carry codes the game fills in or uses for colour. They must stay
the same as in the English, or the row is refused:

- `%s`, `%d`, `%.0f`, `%.1f`, `%02d`, `%+d`: a name or a number goes here.
  Keep every one, **in the same order** as the English (the game can't
  reorder them). If your language needs a different word order, rephrase so
  the order stays.
- `%%` is a percent sign. Keep it as `%%`.
- `|cffffd966` ... `|r`: the words in between are shown in a colour. Keep
  both and put them around the same words.
- `|T...|t` is a small picture and `|H...|h` a link. Keep them unchanged.
- `\n` is a line break.

Also:

- Commands such as `/ag config` stay in English: they're what players type.
- Names of quests, people, places and items should match what the game shows
  in your language.
- Keep it short. Buttons and tracker lines have little room; if your text is
  much longer than the English, look for a shorter way to say it.
- Plain and friendly, like the English: "you", short sentences, no jargon.

## 4. Send it back

Save the sheet as CSV (UTF-8) with the same name, then either:

- **Pull request:** on GitHub, open `translations/<your language>.csv`,
  choose "Upload files" (or the pencil), replace it with your file and open a
  pull request. Or
- **Discord:** post the file in the **#ideas** forum with the **AetherGuide**
  tag, in the thread "Translating: *your language*" (start it if there isn't
  one yet).

Tell us the name you'd like in the credits, if any.

## What happens next (for maintainers)

```
python3 tools/translations.py import translations/deDE.csv --dry-run   # see what it would do
python3 tools/translations.py import translations/deDE.csv             # write it
```

The import:

- writes only the rows marked `changed` into `Locales/<code>.lua`, on the
  line that already holds that string (or in a new block at the end of the
  file if the language didn't have it yet), and leaves every other line alone;
- refuses a row, with the reason, when its `%` placeholders or `|c`, `|r`,
  `|T`, `|H` codes don't match the English, when the translation is empty,
  when the English changed since the sheet was made, or when a row was edited
  without `changed`. The good rows still go in; the command then exits with
  an error, so refused rows are passed back to the reviewer;
- records every `changed` and `ok` row in `translations/reviewed.json`
  (with the reviewer's note). A mark holds only while both the English and
  the translation stay as they were, so a string that changes later counts
  as unreviewed again;
- rewrites `TranslationCounts.lua`, the reviewed counts `/ag translate` shows.

Other commands:

```
python3 tools/translations.py export            # fresh sheets for every language (after strings change)
python3 tools/translations.py status            # reviewed / machine-written / English per language
python3 tools/translations.py check             # existing translations whose codes don't match English
python3 tools/translations.py counts --check    # TranslationCounts.lua up to date?
python3 site-src/translate/build.py             # the website's Translations page
```

Export the sheets again after new strings are added, so reviewers get them.
Rebuild the Translations page after an import; the website workflow also
builds it on every push.
