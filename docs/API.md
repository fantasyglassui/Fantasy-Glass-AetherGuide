# AetherGuide for add-on authors

AetherGuide has a small public API so your add-on can read where the player is
in their guide, look things up, and add to AetherGuide: facts, suggestions, a row
on the dashboard, or whole guides. This page describes all of it.

Everything is in one table, `AetherGuide.API`. Nothing else in AetherGuide is
promised to stay the same between versions, so use only what's here.

## The ground rules

- **Versioned.** `AetherGuide.API.VERSION` is `2` (2 added `GetDiagnostics`, `replace` and `CONTRACT`). It goes up when something is
  added; nothing listed here is renamed or removed, and nothing changes meaning,
  while the major version stays the same. `AetherGuide.API.CONTRACT` lists the
  name of every function this page promises (see "The contract" at the end);
  other functions on the table (`AetherGuide.API.INTERNAL`) are AetherGuide's own
  helpers and may change.
- **No errors.** Every function checks its arguments. A wrong argument gives
  `nil` (or `false`) and a short reason in English, never a Lua error.
- **Copies only.** Every table you get back is a copy. Changing it changes
  nothing in AetherGuide, and you never get AetherGuide's saved data.
- **The player is in charge.** Whatever you add belongs to your *extension*. The
  player sees every extension in `/ag extensions` (and in the settings, under
  Other), and can turn yours off. While it's off, nothing you handed in runs.
- **A failing extension is turned off.** Your functions run protected. If they
  raise errors five times within a minute, your extension is turned off for the
  session (the player can turn it back on) and the rest of AetherGuide keeps
  working.
- **Outside facts are estimates.** Facts from other add-ons are trusted at most
  0.6 (AetherGuide's word for that is "Estimated"), and suggestions from other
  add-ons are marked as estimates and name your add-on.

Both dot and colon calls work: `AetherGuide.API.GetCurrentStep()` and
`AetherGuide.API:GetCurrentStep()` are the same.

## Getting started

Add AetherGuide to your TOC so it loads first:

```
## OptionalDeps: AetherGuide
```

Then check it's there and new enough:

```lua
local AG = AetherGuide and AetherGuide.API
if not (AG and AG.VERSION >= 1) then return end

local ext = AG.RegisterExtension({
    name = "MyAddon",              -- 1-48 letters, digits, spaces, _ - or .
    title = "My Add-on",           -- what players see (optional)
    version = "1.2.0",
    author = "You",
    description = "Marks fishing spots and suggests when to fish.",
    adds = { "data", "recommendations", "widget", "guides", "events" },
    recordsPlay = false,           -- true if you save what the player does
    needs = "8.0.0",               -- the oldest AetherGuide you work with (optional)
    requires = {                   -- what you need before you're turned on (optional, API 3)
        services = { "dataProviders" },        -- words from GetProduct().capabilities
        client = { "C_QuestLog.GetQuestObjectives" }, -- the client's tables and functions
        optional = { "FantasyGlassUI" },       -- add-ons you use when they're there
    },
})
```

`RegisterExtension` gives back a handle with your name filled in (see
"Your extension" below). If you skip it, your extension is registered the first
time you call one of the `Register...` functions, with your add-on's name as its
title; one `RegisterExtension` call later still fills in the rest.

What you register is checked, and a registration that doesn't pass returns
`nil` and the reason (nothing is kept):

- `title`, `version`, `author` and `description` must be text; `adds` a list;
  `recordsPlay` `true` or `false`; `api` a whole number from 1 (the API version
  you were written for); `needs` an AetherGuide version like `"8.0.0"`. Words in
  `adds` that this AetherGuide doesn't know are left out.
- A name is registered once. Calling `RegisterExtension` again with the same
  name returns `nil` and a reason, unless you pass `replace = true`.
- An extension whose `needs` is newer than this AetherGuide, or whose `api` is
  newer than `AetherGuide.API.VERSION`, is listed as needing a newer AetherGuide,
  can't be turned on, and every `Register...` call for it returns `false` and the
  reason.

Each refusal is in `GetDiagnostics(name)` with `registry = "extension"`
(`problem` is `rejected`, `duplicate`, `incompatible` or `unmet`).

### What your extension needs: `requires`

`requires` is your capability manifest (API 3). It is checked when you
register, before anything of yours is used:

- `services`: words from `GetProduct().capabilities` (`dataProviders`,
  `homeWidgets`, `events`...). One that this AetherGuide doesn't have keeps you
  off.
- `client`: tables or functions of the WoW: Forever client, like `"C_Map"` or
  `"C_QuestLog.GetQuestObjectives"`. They are only looked up, never called. One
  that the client doesn't have keeps you off.
- `optional`: add-ons you use when they're there. A missing one is only listed.

An extension kept off this way is listed with the state `unmet` and what's
missing, can't be turned on, every `Register...` call for it returns `false` and
the reason, and `GetDiagnostics(name)` has an `unmet` entry. Each list holds at
most 20 names. `CheckRequirements(requires)` tells you what the same list would
find, without registering: `{ ok, missing = { names }, services, client,
optional = { { name, ok } } }`.

**If your add-on records the player's play** (anything it saves about what they
do), set `recordsPlay = true`. Your extension then starts turned off, and the
player turns it on in `/ag extensions`. Keep what you save on the player's
computer and keep it small.

## Reading the guide

### `GetVersion()`
`{ api = 2, addon = "8.0.0", build = "8.0.0-test13", engine = 80000, routeFormat = 2 }`

### `GetCurrentGuide()`
The guide the player is following, or `nil`:
`{ id, title, category, faction, minLevel, maxLevel, kind, pack, nextGuideId, steps = count, percent, extension }`

### `GetCurrentStep()`
The step the player is on, or `nil`:

```lua
{ index = 12, total = 140, guideId = "...", action = "ACCEPT", questId = 783,
  questName = "A Threat Within", text = "Accept: A Threat Within",
  map = 1429, x = 48.2, y = 42.1, note = "...", optional = false, itemId = nil, level = nil,
  confidence = 0.9, confidenceLevel = "verified", confidenceLabel = "Verified" }
```

`x` and `y` are map percent (0-100). `map` is the game's map id.

### `GetProgress([guideId])`
`{ guideId, step, steps, percent, active }` for the given guide, or the current
one without an argument.

### `GetGuide(id [, withSteps])` and `ListGuides([filter])`
One guide's summary (with `stepList`, a copy of its steps, when `withSteps` is
true), or a list of summaries sorted by id. `filter` may have `faction`,
`level` and `category`.

```lua
for _, g in ipairs(AG.ListGuides({ level = 20, faction = "Horde" })) do
    print(g.title, g.minLevel, g.maxLevel)
end
```

## Looking things up

### `Search(text [, limit])`
Everything AetherGuide's Knowledge Center can find: quests, people, items,
places, tools and more. Each result is `{ kind, id, title, detail, command, score }`;
`command` is an `/ag` command that opens it, when there is one.

### `Inspect(kind, id)`
A few lines of text about one search result.

### `GetEntity(kind, id)`
One quest, NPC, item, spell, object, place, zone, recipe or faction, with every
field merged from all the sources AetherGuide has:

```lua
local q = AG.GetEntity("quest", 783)
-- q.name, q.level, q.map, q.x, q.y, ...
-- q.sources.name = { { source = "packs", value = "...", trust = 0.9 }, ... }
-- q.conflicts = { "x", "y" }    -- fields the sources disagree about
-- q.confidence = 0.85, q.confidenceLevel = "verified", q.confidenceLabel = "Verified"
```

### `GetConfidence(kind, id)` and `ConfidenceWords(number)`
How sure AetherGuide is: `0.85, "verified", "Verified"`. The levels are
`verified` (0.8 and up), `estimated` (0.4 and up) and `unverified`. Use the
label when you show it, so players see the same words everywhere.

### `GetOpportunities([limit])`
What's worth doing now, best first, as the Adventure Director ranks it
(`/ag next`): `{ id, title, kind, why, minutes, difficulty, verified, score, command, source, from }`.

## Adding to AetherGuide

Provider ids are your own: AetherGuide keeps each one as `ext:<your name>:<id>`,
so two extensions can both call a provider `main` without touching each other.
Registering the same id twice keeps the first one and returns `false` and a
reason; pass `replace = true` (in the provider or widget table, or
`{ replace = true }` after a recommendation function) to replace your own on
purpose. `GetDiagnostics(name)` lists what went wrong with your providers this
session, newest first: `{ registry, id, problem, detail, count, first, last, hint }`,
where `problem` is `duplicate` (an id registered twice), `error` (your function
raised an error) or `rejected` (records left out as malformed: a NaN id, a
negative duration, a score outside 0 to 1, a field of the wrong type). The list
is capped and lasts the session. Problems with the registration itself are
listed too, with `registry = "extension"` and `problem = "incompatible"` for an
extension that needs a newer AetherGuide.

### Facts: `RegisterDataProvider(owner, id, provider)`

```lua
AG.RegisterDataProvider("MyAddon", "fishing", {
    kinds = { "place", "npc" },              -- what you know about
    trust = 0.5,                              -- 0..0.6; more is lowered to 0.6
    get = function(kind, id)
        if kind == "npc" and id == 3333 then
            return { name = "Old Fisherman", map = 1429, x = 41.2, y = 66.0 }
        end
    end,
})
```

- `kinds` must be from `quest, npc, item, spell, object, place, zone, recipe,
  faction`; anything else and the call returns `false, reason`.
- `get` returns a table of fields, or `nil` when you don't know that one.
- Fields are checked: `name`, `zone` and `faction` text; `map`, `npcId`,
  `questId` and `itemId` whole numbers; `x` and `y` 0-100; `level`, `minLevel`,
  `maxLevel` 1-255. Other fields may be text, numbers or true/false. Anything of
  the wrong kind is left out; tables and functions are left out; colour codes
  are made harmless.
- Your facts sit next to AetherGuide's own. Where you disagree, the record keeps
  both and marks a conflict, and the more trusted source wins.

### Suggestions: `RegisterRecommendationProvider(owner, id, fn)`

```lua
AG.RegisterRecommendationProvider("MyAddon", "fishing", function(ctx)
    -- ctx = { level, map, x, y, minutes, limit }
    return {
        { title = "Fish at Lake Everstill", why = "Your fishing is 20 points under the zone.",
          kind = "farm", minutes = 15, difficulty = 1, reward = 0.6, relevance = 0.7,
          command = "/ag fishing" },
        { title = "Sell your fish", onClick = function() MyAddon:OpenSellList() end },
    }
end)
```

- At most 10 suggestions per call are used. Each needs a `title`.
- `minutes` 1-600, `difficulty` 1-3, `reward` and `relevance` 0-0.8 (outside
  suggestions can't push everything else down).
- `command` must be an `/ag` command; to do anything else, give `onClick`.
- Suggestions are always shown as estimates, and "From: My Add-on (another
  add-on)" says where they came from.

### A row on the dashboard's home: `RegisterHomeWidget(owner, widget)`

```lua
AG.RegisterHomeWidget("MyAddon", {
    id = "today",
    title = "Fishing today",
    order = 90,                              -- 83 to 99; AetherGuide's own rows come first
    items = function()
        return {
            "42 fish",                       -- plain text
            { text = "Best spot", tip = { "Lake Everstill", "12 fish an hour" },
              icon = "Interface\\Icons\\Trade_Fishing", onClick = function() MyAddon:Show() end },
            { text = "All spots", command = "/ag fishing" },
        }
    end,
})
```

- At most 6 items show, each up to 48 characters. `tip` is a line or a list of
  up to 6 lines. `icon` must be a game texture path (`Interface\...`).
- A click runs `onClick`, or an `/ag` `command`.
- The row shows only when `items` returns something, and the player can hide it
  in the dashboard's Customize like any other row.

### Guides: `RegisterGuide(owner, guide)`

```lua
local ok, report = AG.RegisterGuide("MyAddon", {
    id = "myaddon_fishing_tour", title = "Fishing tour", minLevel = 10, maxLevel = 30,
    steps = { { action = "TRAVEL", zoneMapId = 1429, x = 41.2, y = 66.0, note = "Fish here." } },
})
if not ok then for _, p in ipairs(report.problems or {}) do print(p.step, p.text) end end
```

The guide is checked first (see `ValidateGuide`); one with an error isn't
added. AetherGuide keeps a copy, listed with your extension: turning your
extension off removes its guides, and on brings them back. The format is
described in [GUIDE-FORMAT.md](GUIDE-FORMAT.md).

### Checking a guide: `ValidateGuide(guide)`

```lua
local report = AG.ValidateGuide(myGuide)
-- report.ok, report.errors, report.warnings, report.notes
-- report.problems = { { severity = 3, step = 4, field = "x", text = "invalid map or coordinates" }, ... }
```

Severity 3 is an error (the guide won't load or share), 2 a warning, 1 a note.
The same check runs outside the game: `lua5.1 tools/validate_guide.lua MyGuide.lua`.
In the game, `/ag extensions check <guide id>` prints the report.

### Events: `OnEvent(owner, event, fn)`

| Event | `fn` gets |
|---|---|
| `STEP_CHANGED` | the step, as `GetCurrentStep()` gives it |
| `GUIDE_COMPLETED` | the guide's id |
| `EXTENSION_CHANGED` | an extension's name, and `true` when it was turned on |

```lua
AG.OnEvent("MyAddon", "STEP_CHANGED", function(step)
    if step and step.action == "TURNIN" then MyAddon:Remind() end
end)
```

## Your extension

`RegisterExtension` returns a handle:

| Method | Same as |
|---|---|
| `ext:AddData(id, provider)` | `RegisterDataProvider(name, id, provider)` |
| `ext:AddRecommendations(id, fn)` | `RegisterRecommendationProvider(name, id, fn)` |
| `ext:AddHomeWidget(widget)` | `RegisterHomeWidget(name, widget)` |
| `ext:AddGuide(guide)` | `RegisterGuide(name, guide)` |
| `ext:On(event, fn)` | `OnEvent(name, event, fn)` |
| `ext:IsOn()` | `IsExtensionOn(name)` |
| `ext:OnToggle(fn)` | `fn(on)` runs when the player turns your extension off or on |

`ListExtensions()` lists every extension:
`{ name, title, version, author, description, state, adds, recordsPlay }`, where
`state` is `on`, `off` (the player turned it off), `waiting` (records play and
isn't turned on yet), `failed` (turned off after errors), `needs` (needs a
newer AetherGuide) or `unmet` (something in `requires` is missing).

### Time, results and what went wrong

AetherGuide counts, for every provider, how often it ran this session, how many
results it gave and how long it took (API 3). `GetProviderBudget(name)` gives
your providers', most time first:
`{ { registry, id, calls, results, ms, maxMs, avgMs } }`. Players see every
provider's with `/ag extensions budget`. Nothing of it is saved.

`GetIsolationReport(name)` gives everything that went wrong with your extension
this session as plain lines you can ask a player to send: its state, what
`requires` is missing, its provider problems, whether it was turned off after
errors, and its providers' time. Only your extension's entries are in it, never
another add-on's or AetherGuide's own, and the character's name, the realm,
group members' names and the folders of the player's computer are taken out.
Players get the same with `/ag extensions report <name>`.

## When your extension is turned off

The player can turn your extension off at any time, and AetherGuide turns it off
by itself when it keeps failing. While it is off:

- `get`, your suggestion function, your home row's `items` and your event
  handlers aren't called;
- your facts are gone from every merged record, and your suggestions from the
  ranked list (cached lists are dropped at once);
- your home rows are taken off the home and out of Customize (the player's
  place for them is kept);
- your guides are taken out (the player's progress in them is kept);
- a row or suggestion of yours still on screen does nothing when clicked, its
  `/ag` command included.

Turned back on (by the player, in `/ag extensions`, also after it failed),
everything comes back as it was, without you registering anything again.
`ext:OnToggle(fn)` tells you when either happens.

## Products that work together

AetherGuide and other products (such as Fantasy Glass UI) find each other with a
small handshake. It is never a hard dependency: each works without the other.

- `GetProduct()` is AetherGuide's side:
  `{ name = "AetherGuide", version, api, capabilities = { guides = true, ... }, theme }`.
- `Hello(info)` is how another product says who it is:
  `AG.Hello({ name = "MyUI", version = "2.0", api = 1, capabilities = { "theme", "toasts" } })`.
  It returns `GetProduct()`.
- `GetLinkedProducts()` lists the products AetherGuide knows about.
- `GetTheme()` is AetherGuide's look: `{ key, border = { r, g, b, a }, background = { r, g, b }, alpha }`,
  so a UI add-on can match it.

Fantasy Glass UI doesn't need to call `Hello`: AetherGuide reads what it can do
from its public table (`FantasyGlassUI_API`), and if that table has a `Hello`
function of its own, AetherGuide calls it with `GetProduct()`.

## Limits

| What | Limit |
|---|---|
| Extensions | 50 |
| Suggestions used per provider per ask | 10 |
| Items in a home row | 6 |
| Home row order | 83-99 |
| Trust of outside facts | 0.6 |
| Reward and fit of outside suggestions | 0.8 |
| Event handlers per event | 100 |
| Errors before an extension is turned off | 5 within a minute |

## The contract

Every function `AetherGuide.API.CONTRACT` names, what it takes and what it
gives back. Each one takes a dot or a colon call, never raises an error, and
gives back copies. "Refused" is what a wrong argument gives: `nil` (or `false`)
and a short reason.

| Function | Takes | Gives back | Refused |
|---|---|---|---|
| `GetVersion()` | nothing | `{ api, addon, build, engine, routeFormat }` | never |
| `GetTheme()` | nothing | `{ key, border, background, alpha }` | never |
| `GetProduct()` | nothing | `{ name, title, version, build, api, capabilities, theme }` | never |
| `Hello(info)` | `{ name, title, version, api, capabilities }` | `GetProduct()` | `nil, reason` |
| `GetLinkedProducts()` | nothing | list of `{ name, title, version, api, capabilities }` | never |
| `GetCurrentGuide()` | nothing | guide summary, or `nil` | never |
| `GetCurrentStep()` | nothing | step info, or `nil` | never |
| `GetProgress(guideId)` | a guide id, or nothing | `{ guideId, step, steps, percent, active }` | `nil, reason` |
| `GetGuide(id, withSteps)` | a guide id, `true` for the steps | guide summary (with `stepList`) | `nil, reason` |
| `ListGuides(filter)` | `{ faction, level, category }` or nothing | list of guide summaries, by id | never |
| `GetOpportunities(limit)` | 1-50, default 10 | list of suggestions, best first | never |
| `Search(text, limit)` | text, 1-50 | list of `{ kind, id, title, detail, command, score }` | `nil, reason` |
| `Inspect(kind, id)` | a search result's kind and id | lines of text, or `nil` | `nil, reason` |
| `GetEntity(kind, id)` | a kind (quest, npc, item, ...) and an id | the merged record, or `nil` | `nil, reason` |
| `GetConfidence(kind, id)` | a kind and an id | `number, level, label`, or `nil` | `nil, reason` |
| `ConfidenceWords(number)` | 0..1 | `label, level` | `nil, reason` |
| `RegisterExtension(def)` | `{ name, title, version, author, description, adds, recordsPlay, needs, api, requires, replace }` | your handle | `nil, reason` |
| `IsExtensionOn(name)` | an extension's name | `true` or `false` | never |
| `GetDiagnostics(name)` | your name, or nothing | list of `{ registry, id, problem, detail, count, first, last, hint }` | `nil, reason` |
| `ListExtensions()` | nothing | list of `{ name, title, version, author, description, state, adds, recordsPlay, needs }` | never |
| `CheckRequirements(requires)` | `{ services, client, optional }` | `{ ok, missing, services, client, optional }` | `nil, reason` |
| `GetProviderBudget(name)` | your name, or nothing | list of `{ registry, id, calls, results, ms, maxMs, avgMs }`, most time first | `nil, reason` |
| `GetDeprecations()` | nothing | list of `{ name, since, replacement, removal, note }`, by name | never |
| `GetIsolationReport(name)` | your name | lines of text | `nil, reason` |
| `RegisterDataProvider(owner, id, provider)` | your name, an id, `{ kinds, get, trust, replace }` | `true` | `false, reason` |
| `RegisterRecommendationProvider(owner, id, fn, opts)` | your name, an id, `fn(ctx)`, `{ replace }` | `true` | `false, reason` |
| `RegisterHomeWidget(owner, widget)` | your name, `{ id, title, order, items, replace }` | `true` | `false, reason` |
| `ValidateGuide(guide)` | a guide table | `{ ok, errors, warnings, notes, problems }` | the report, with `ok = false` |
| `RegisterGuide(owner, guide)` | your name, a guide table | `true, report` | `false, report or reason` |
| `OnEvent(owner, event, fn)` | your name, `STEP_CHANGED`, `GUIDE_COMPLETED` or `EXTENSION_CHANGED`, a function | `true` | `false, reason` |

A complete sample extension that uses every `Register...` call is in
`tools/examples/SampleExtension.lua`. The tests load it against AetherGuide and
check each contract above (`tests/developer_platform_test.lua`); you can copy it
as a start.

### Testing your extension without the game

`tools/contract_kit.lua` is a stand-in for `AetherGuide.API` with one fixture
for every function in the table above: an example call that must work, the
shape of what it gives back, and a call that must be refused. With plain
`lua5.1`, no game and no AetherGuide:

```lua
local Kit = dofile("tools/contract_kit.lua")
Kit.install()                          -- AetherGuide.API is the stand-in
dofile("MyAddon.lua")                  -- your add-on registers itself
assert(#Kit.registered.data == 1)      -- what you registered
local facts = Kit.run("data", "npc", 424242)   -- calls your provider
Kit.fire("STEP_CHANGED", { index = 1 })        -- calls your handlers
assert(#Kit.Check(AetherGuide.API) == 0)       -- every contract holds
```

AetherGuide's own tests run the same fixtures against the real API
(`tests/developer_kit_test.lua`), so the kit can't drift from it.

## Deprecations

A function that is going away stays in the contract and keeps working, unchanged,
until its removal version, which is always in a later major version than the
one that deprecated it: nothing is removed inside a major version. Each call to
it is noted in `GetDiagnostics(name)` (registry `api`, problem `deprecated`)
under the extension that called it, with what to use instead and when it goes.
`GetDeprecations()` lists them, and this table has a row for each.

| Function | Deprecated in | Use instead | Removal |
|---|---|---|---|

Nothing is deprecated in API version 3.

## Examples

Small add-ons that each show one way to extend AetherGuide. Each lists
`## OptionalDeps: AetherGuide` and does nothing without AetherGuide, so it never
becomes a hard dependency, and each says what it needs with `requires`.

| File | Shows |
|---|---|
| `tools/examples/SampleExtension.lua` | every `Register...` call: facts, suggestions, a home row, a guide and an event handler |
| `tools/examples/HomeWidgetExample.lua` | one row on the home with the current guide and step; records nothing, so it's on by default |
| `tools/examples/RecommendationExample.lua` | suggestions from its own session count; opt-in (`recordsPlay = true`), so it's off until the player turns it on |

## Interchange

Guides and evidence have a versioned JSON form for applications outside the
game (API 3). The schemas are `docs/schemas/guide-v1.schema.json` (a document
`{ "format": "aetherguide.guide", "version": 1, "guides": [...] }`, each guide
in the route format of [GUIDE-FORMAT.md](GUIDE-FORMAT.md)) and
`docs/schemas/evidence-v1.schema.json` (`{ "format": "aetherguide.evidence",
"version": 1, "reports": [...] }`, the step reports players send from
`/ag report export`, with no names, realms, guilds, groups or chat).
`tools/interchange.lua` converts:

```
lua5.1 tools/interchange.lua guide MyGuide.lua > guides.json   # guide files or share text in
lua5.1 tools/interchange.lua to-ag2 guides.json                # share text (/ag import) out
lua5.1 tools/interchange.lua evidence export.txt > reports.json
```

A guide goes through without changing: every field, the steps' stable ids and
every number exactly. A version 1 document only ever gains optional fields; a
change that could break a reader is version 2, and the tool says which version
it reads. Passing the schema isn't the final word for a guide: the game's own
check (`tools/validate_guide.lua`) is.

## Outside the add-on

Some of the work around guides and extensions happens outside the game, and
none of it ships in the add-on: the checker and round-trip tool
(`tools/validate_guide.lua`, see [GUIDE-FORMAT.md](GUIDE-FORMAT.md)), the route
studio for Windows (`tools/RouteStudio`), the campaign repository's data tools,
and the community library website (`site-src/community`), which turns a
reviewed route's published text into the list the add-on ships with.

