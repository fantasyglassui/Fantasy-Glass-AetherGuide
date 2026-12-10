-- The dashboard (4.0, reworked): the tracker's gear opens it; a pill with
-- search, Characters and Settings over one panel: the rail of kinds and quick
-- switches, and the main area (For you, a kind's rows, search, characters,
-- settings).
-- Run from the repo root: lua5.1 tests/dashboard_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: the dashboard")

local level = 22
function UnitLevel() return level end
function UnitClass() return "Hunter", "HUNTER" end
function UnitRace() return "Night Elf", "NightElf" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Thalwyn" end end
local unspent = 3
function UnitCharacterPoints() return unspent end

AetherGuideDB = nil
UI.login()

local D = Engine.Dashboard

test("loads and logs in without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(D, "Engine.Dashboard")
    assert(Engine.slashCommands.dashboard, "/ag dashboard")
end)

local westfall = { id = "dash_westfall", title = "Westfall", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 18, maxLevel = 25, steps = {
        { action = "ACCEPT", questId = 64, zoneMapId = 1436, x = 56, y = 47, note = "Accept The Defias Brotherhood from Gryan Stoutmantle." },
        { action = "ACCEPT", questId = 102, zoneMapId = 1436, x = 56, y = 47, note = "Accept Patrolling Westfall." },
        { action = "COMPLETE", questId = 9, zoneMapId = 1436, x = 40, y = 40, note = "Harvest Watchers near the Molsen farm." },
    } }
local duskwood = { id = "dash_duskwood", title = "Duskwood", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 23, maxLevel = 30, description = "Darkshire and the Raven Hill crypts.",
    steps = { { action = "ACCEPT", questId = 5, zoneMapId = 1431, x = 70, y = 70, note = "Darkshire." } } }
local darkshore = { id = "dash_darkshore", title = "Darkshore", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 12, maxLevel = 20, steps = { { action = "ACCEPT", questId = 6, zoneMapId = 1439, x = 36, y = 44 } } }
local stv = { id = "dash_stv", title = "Stranglethorn Vale", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 30, maxLevel = 40, steps = { { action = "ACCEPT", questId = 7, zoneMapId = 1434, x = 27, y = 77 } } }
local redridge = { id = "dash_redridge", title = "Redridge", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 15, maxLevel = 25, steps = {
        { action = "ACCEPT", questId = 20, zoneMapId = 1433, x = 30, y = 40 },
        { action = "ACCEPT", questId = 21, zoneMapId = 1433, x = 30, y = 41 },
        { action = "ACCEPT", questId = 22, zoneMapId = 1433, x = 30, y = 42 },
    } }
local deadmines = { id = "dash_deadmines", title = "The Deadmines", category = "Dungeon quests", faction = "Alliance",
    minLevel = 17, maxLevel = 26, steps = {
        { action = "ACCEPT", questId = 64, zoneMapId = 1436, x = 56, y = 47 },
        { action = "COMPLETE", questId = 166, zoneMapId = 1436, x = 42, y = 72 },
    } }
local horde = { id = "dash_barrens", title = "The Barrens", category = "Complete Campaign (12-60)", faction = "Horde",
    minLevel = 12, maxLevel = 25, steps = { { action = "ACCEPT", questId = 8, zoneMapId = 1413, x = 50, y = 50 } } }
for _, g in ipairs({ westfall, duskwood, darkshore, stv, redridge, deadmines, horde }) do Engine:RegisterGuide(g) end
Engine:SelectGuide(westfall.id, 1)
AetherGuideCharDB.guideProgress[darkshore.id] = 2 -- finished
AetherGuideCharDB.guideProgress[redridge.id] = 2  -- started

local function P() return D.Parts() end
local function KindButton(id)
    for _, b in ipairs(P().rail.kinds) do if b.kindId == id then return b end end
end
local function Click(b) assert(b, "button"); b.scripts.OnClick(b) end
local function RowFor(rows, id)
    for _, r in ipairs(rows) do if r.entry and r.entry.id == id and r:IsShown() then return r end end
end
local function ShownGroups()
    local out = {}
    for _, g in ipairs(P().list.groups) do if g:IsShown() then out[#out + 1] = g:GetText() end end
    return out
end

-- The tracker's gear: the pill's button whose tooltip names what it opens.
local function GearButton()
    for _, c in ipairs(Engine.TrackerPill.children) do
        if c.scripts and c.scripts.OnEnter and c.scripts.OnClick then
            GameTooltip.text = nil
            c.scripts.OnEnter(c)
            if GameTooltip.text == "Dashboard" or GameTooltip.text == "Settings" then return c end
        end
    end
end

test("the gear opens the dashboard; the setting keeps the old way", function()
    local gear = assert(GearButton(), "gear button")
    AetherGuideSettingsDialog:Hide()
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), true, "dashboard open")
    eq(AetherGuideSettingsDialog:IsShown(), false, "settings not opened")
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), false, "a second click closes it")
    Engine:SetSetting("gearOpensSettings", true)
    gear.scripts.OnEnter(gear)
    eq(GameTooltip.text, "Settings", "tooltip says settings")
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), false, "no dashboard")
    eq(AetherGuideSettingsDialog:IsShown(), true, "settings opened")
    AetherGuideSettingsDialog:Hide()
    Engine:SetSetting("gearOpensSettings", false)
end)

test("/ag dashboard opens it; Escape closes it; the pill says who you are and drags it", function()
    Engine.slashCommands.dashboard.fn("", "dashboard")
    eq(D:IsShown(), true, "open")
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == "AetherGuideDashboard" then found = true end end
    eq(found, true, "Escape closes it")
    eq(P().who:GetText(), "Thalwyn, level 22 Night Elf Hunter", "who")
    eq(P().hint:GetText(), "Search every guide: a zone, quest, dungeon or profession", "search hint")
    local pill = P().pill
    assert(pill.scripts.OnDragStart and pill.scripts.OnDragStop, "drag by the pill")
    pill.scripts.OnDragStart(pill)
    pill.scripts.OnDragStop(pill)
    local saved = AetherGuideDB.panels.dashboard
    eq(saved[1], "CENTER", "position saved")
end)

test("one panel: the rail lists every kind, For you first and selected", function()
    D:Show()
    eq(D:View(), "foryou", "opens on For you")
    local kinds = P().rail.kinds
    eq(#kinds, #D.KINDS, "every kind listed")
    eq(kinds[1].kindId, "foryou", "For you first")
    eq(kinds[1].selected, true, "selected")
    eq(kinds[1].bar:IsShown(), true, "gold bar")
    eq(kinds[1].count:GetText(), "", "no count on For you")
    eq(kinds[2].bar:IsShown(), false, "others not")
    eq(P().home:IsShown(), true, "home shown")
    eq(P().list:IsShown(), false, "list hidden")
end)

test("rail counts are the guides you have; kinds with none are hidden", function()
    D:Show()
    local counts = D.Counts(D:Entries())
    local leveling = KindButton("leveling")
    eq(leveling.count:GetText(), tostring(counts.leveling), "leveling count")
    assert(counts.leveling >= 5, "your leveling guides")
    eq(leveling:IsShown(), true, "shown")
    eq(leveling.hidden, nil, "not hidden")
    -- Pack guides you don't have don't count.
    local owned = 0
    for _, e in ipairs(D:Entries()) do if e.kind == "class" and e.owned then owned = owned + 1 end end
    eq(counts.class, owned, "class: only owned")
    for _, b in ipairs(P().rail.kinds) do
        if b.kindId ~= "foryou" then
            eq(b:IsShown(), counts[b.kindId] > 0, "shown only with guides: " .. b.kindId)
        end
    end
    eq(KindButton("foryou"):IsShown(), true, "For you always")
end)

test("for you: the guide you're on, the step, the next step and Carry on", function()
    D:Show()
    local c = P().current
    eq(c.title:GetText(), "Westfall", "guide")
    eq(c.step:GetText(), "Step 1 of 3", "step")
    eq(c.next:GetText(), "Next: Accept The Defias Brotherhood from Gryan Stoutmantle.", "next step")
    eq(c.go:IsShown(), true, "Carry on")
    Click(c.go)
    eq(D:IsShown(), false, "Carry on closes it")
end)

test("for you: good picks for your level, one click starts one", function()
    D:Show()
    local home = P().home
    eq(home.head:GetText(), "Good picks for level 22", "heading")
    local first = home.picks[1]
    eq(first.entry.id, duskwood.id, "up next in the campaign")
    eq(first.blurb:GetText(), "Next in the campaign after Westfall", "reason")
    eq(first.levels:GetText(), "23-30", "levels")
    eq(first.btn.label:GetText(), "Start", "Start")
    local dm = RowFor(home.picks, deadmines.id)
    assert(dm, "a dungeon for your level")
    eq(dm.blurb:GetText(), "1 of its quests is on your route", "dungeon reason")
    eq(#D.picks <= 4, true, "four at most")
    for _, p in ipairs(D.picks) do
        assert(p.entry.owned, "only guides you have")
        assert(p.entry.id ~= westfall.id, "not the one you're on")
        assert(p.entry.id ~= darkshore.id, "not a finished one")
    end
    Click(first.btn)
    eq(AetherGuideCharDB.activeGuideId, duskwood.id, "picked")
    eq(D:IsShown(), false, "closed")
    Engine:SelectGuide(westfall.id)
end)

-- D.Picks on its own.
local function E(id, kind, lo, hi, extra)
    local e = { id = id, title = id, kind = kind, minLevel = lo, maxLevel = hi, owned = true, category = "Campaign" }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end
local function Picks(entries, lvl, active, finished, started, classNow)
    finished, started = finished or {}, started or {}
    return D.Picks(entries, lvl, { active = active,
        state = function(e)
            if finished[e.id] then return "Finished", 100, true end
            if started[e.id] then return "Step 2 of 9", 20, false end
            return "Not started", 0, false
        end,
        classNow = classNow or function() return true end })
end

test("D.Picks: next in the chain, class, dungeon on your route, best other fit", function()
    local route = { steps = { { questId = 1 }, { questId = 2 }, { questId = 3 } } }
    local entries = {
        E("cur", "leveling", 18, 25, { nextGuideId = "done1", guide = route }),
        E("done1", "leveling", 20, 25, { nextGuideId = "next2" }),
        E("next2", "leveling", 22, 28),
        E("hunter", "class", 10, 60),
        E("wc", "dungeons", 21, 23),
        E("dm", "dungeons", 17, 26, { guide = { steps = { { questId = 2 }, { questId = 3 }, { questId = 99 } } } }),
        E("sm", "dungeons", 30, 45),
        E("herbs", "professions", nil, nil),
        E("ashen", "leveling", 20, 25),
        E("pack", "leveling", 20, 25, { owned = false }),
    }
    local picks = Picks(entries, 23, "cur", { done1 = true })
    eq(#picks, 4, "four")
    eq(picks[1].entry.id, "next2", "chain skips the finished one")
    eq(picks[1].why, "Next in the campaign after cur", "campaign reason")
    eq(picks[2].entry.id, "hunter", "class")
    eq(picks[2].why, "Class guide for your level", "class reason: only that its levels fit")
    eq(picks[3].entry.id, "dm", "dungeon with route quests beats a closer fit")
    eq(picks[3].why, "2 of its quests are on your route", "dungeon reason")
    eq(picks[4].entry.id, "ashen", "then the best other fit with levels")
    eq(picks[4].why, "Leveling at your level", "other reason")
    for _, p in ipairs(picks) do assert(p.entry.id ~= "pack", "no pack guides") end
    eq(picks[2].mark, D.MarkOf(entries[4]), "a mark")
end)

test("D.Picks: no chain link falls back to the same category; started ones first", function()
    local entries = {
        E("cur", "leveling", 18, 25),
        E("low", "leveling", 10, 20),
        E("near", "leveling", 20, 25),
        E("later", "leveling", 22, 28),
        E("hunter", "class", 10, 60),
        E("wc", "dungeons", 21, 26),
        E("fishing", "professions", nil, nil),
        E("treasure", "exploring", 10, 60),
    }
    local picks = Picks(entries, 23, "cur", {}, { treasure = true }, function() return false end)
    eq(picks[1].entry.id, "near", "same category, the lowest start at or above yours")
    eq(picks[2].entry.id, "wc", "no class pick when it has nothing for you now")
    eq(picks[2].why, "Dungeon for your level", "closest fit")
    eq(picks[3].entry.id, "treasure", "a started guide first among the rest")
    eq(picks[3].why, "You've started this one", "started reason")
    eq(#picks, 4, "filled to four")
end)

test("D.Picks: nothing fits, nothing picked; no guide on, still picks", function()
    eq(#Picks({ E("a", "leveling", 40, 50), E("b", "dungeons", 50, 60) }, 10, nil), 0, "nothing fits")
    eq(#Picks({}, 10, nil), 0, "no guides")
    local picks = Picks({ E("a", "leveling", 8, 12), E("b", "dungeons", 50, 60) }, 10, nil)
    eq(#picks, 1, "one fit")
    eq(picks[1].why, "Leveling at your level", "why")
end)

test("for you says so plainly when nothing fits", function()
    D:Show()
    D.entries = {}
    D:SetView("foryou")
    eq(P().home.none:IsShown(), true, "the note")
    eq(P().home.picks[1]:IsShown(), false, "no rows")
    D.entries = nil
end)

test("a kind: rows at your level first, Show all levels adds the rest dimmed", function()
    D:Show()
    Click(KindButton("leveling"))
    eq(D:View(), "leveling", "view")
    eq(P().list:IsShown(), true, "list shown")
    eq(P().home:IsShown(), false, "home hidden")
    eq(KindButton("leveling").selected, true, "selected in the rail")
    eq(P().list.head:GetText(), "Leveling", "heading")
    local groups = ShownGroups()
    eq(groups[1], "At your level", "first group")
    eq(#groups, 1, "only one group")
    local rows = P().list.rows
    eq(rows[1].entry.id, westfall.id, "the one you're on first")
    eq(rows[1].btn.label:GetText(), "On it", "On it")
    eq(rows[1].state:GetText(), "Step 1 of 3", "state")
    eq(rows[1].levels:GetText(), "18-25", "levels")
    local dusk = assert(RowFor(rows, duskwood.id), "Duskwood")
    eq(dusk.blurb:GetText(), "Darkshire and the Raven Hill crypts.", "blurb")
    eq(dusk.btn.label:GetText(), "Start", "Start")
    local red = assert(RowFor(rows, redridge.id), "Redridge")
    eq(red.btn.label:GetText(), "Carry on", "Carry on")
    eq(RowFor(rows, stv.id), nil, "too high: not yet")
    eq(RowFor(rows, darkshore.id), nil, "finished: not yet")
    eq(RowFor(rows, horde.id), nil, "other faction never")
    local all = P().list.all
    eq(all.label:GetText(), "Show all levels", "pill")
    Click(all)
    eq(all.label:GetText(), "Only my level", "pill flips")
    groups = ShownGroups()
    eq(groups[2], "Other levels and finished", "second group")
    local dims = {}
    for _, l in ipairs(D:Lines()) do if l.entry then dims[l.entry.id] = l.dim or false end end
    eq(dims[stv.id], true, "Stranglethorn with all levels, dimmed")
    eq(dims[darkshore.id], true, "Darkshore (finished), dimmed")
    eq(dims[westfall.id], false, "your level not dimmed")
    eq((D.StateOf({ id = darkshore.id, guide = darkshore })), "Finished", "finished state")
    -- Scrolled down, the dimmed rows show.
    local v = P().list
    for _ = 1, 500 do v.scripts.OnMouseWheel(v, -1) end
    local dimmed = 0
    for _, r in ipairs(rows) do if r:IsShown() and r.dim then dimmed = dimmed + 1 end end
    assert(dimmed > 0, "dimmed rows at the end")
    eq(RowFor(rows, westfall.id) and RowFor(rows, westfall.id).dim, nil, "your level not dimmed")
    -- Another kind starts at your level again.
    Click(KindButton("dungeons"))
    eq(D.showAll, false, "Show all resets")
end)

test("a pack guide says which pack instead of Start", function()
    D:Show()
    Click(KindButton("class"))
    local row
    for _, r in ipairs(P().list.rows) do
        if r:IsShown() and r.entry and not r.entry.owned then row = r; break end
    end
    if not row then Click(P().list.all); for _, r in ipairs(P().list.rows) do
        if r:IsShown() and r.entry and not r.entry.owned then row = r; break end end end
    assert(row, "a class guide from a pack")
    eq(row.btn.label:GetText(), "In a pack", "button")
    eq(row.state:GetText(), D.PackName(row.entry.addon), "the pack's name")
    GameTooltip.text = nil
    row.btn.scripts.OnEnter(row.btn)
    eq(GameTooltip.text, row.entry.title, "tooltip")
    local active = AetherGuideCharDB.activeGuideId
    Click(row.btn)
    eq(AetherGuideCharDB.activeGuideId, active, "didn't switch")
    eq(D:IsShown(), true, "still open")
    local note = P().note:GetText()
    assert(note:find("aetherguide.fantasyglassui.com", 1, true), note)
end)

test("Start on a row picks that guide and closes", function()
    D:Show()
    Click(KindButton("leveling"))
    local row = assert(RowFor(P().list.rows, duskwood.id), "Duskwood")
    Click(row.btn)
    eq(AetherGuideCharDB.activeGuideId, duskwood.id, "picked")
    eq(D:IsShown(), false, "closed")
    Engine:SelectGuide(westfall.id)
    D:Show()
    Click(KindButton("leveling"))
    row = RowFor(P().list.rows, westfall.id)
    Click(row.btn)
    eq(D:IsShown(), false, "On it closes too")
    eq(AetherGuideCharDB.activeGuideId, westfall.id, "same guide")
end)

test("empty kinds say why", function()
    D:Show()
    D.entries = { { id = "x", title = "Late gold", kind = "gold", minLevel = 55, maxLevel = 60, owned = true } }
    D:SetView("gold")
    eq(P().list.empty:IsShown(), true, "empty note")
    eq(P().list.empty:GetText(), "Nothing at your level here. Show all levels to see the rest.", "rest hidden")
    Click(P().list.all)
    eq(P().list.empty:IsShown(), false, "shown with all levels")
    D:SetView("pvp")
    eq(P().list.empty:GetText(), "No guides of this kind in your packs yet.", "none at all")
    D.entries = nil
end)

test("search: every kind, titles and blurbs at once, quests and zones a moment later", function()
    D:Show()
    Click(KindButton("dungeons"))
    D:SetQuery("dusk")
    eq(P().list:IsShown(), true, "list")
    eq(P().list.head:GetText(), "Search", "heading")
    eq(P().list.all:IsShown(), false, "no Show all while searching")
    eq(KindButton("dungeons").selected, false, "no kind selected")
    local found = D:Shown()
    eq(ShownGroups()[1], ("%d found"):format(#found), "count")
    assert(RowFor(P().list.rows, duskwood.id), "a leveling guide found from the dungeons kind")
    D:SetQuery("raven hill")
    assert(RowFor(P().list.rows, duskwood.id), "found by its blurb")
    D:SetQuery("molsen")
    eq(RowFor(P().list.rows, westfall.id), nil, "steps not yet")
    UI.runTimers(1)
    assert(RowFor(P().list.rows, westfall.id), "found by a step's note")
    D:SetQuery("zzqqxx")
    eq(P().list.empty:GetText(), "No guide matches that. Try a zone or quest name.", "nothing")
    D:SetQuery("")
    eq(D:View(), "dungeons", "back to the kind")
    eq(KindButton("dungeons").selected, true, "kind selected again")
end)

test("the mouse wheel scrolls a long list", function()
    D:Show()
    D:SetQuery("e")
    local v = P().list
    local total = #D:Shown()
    assert(total > v.visibleRows, "more than fit: " .. total)
    local first = v.rows[1].entry.id
    v.scripts.OnMouseWheel(v, -1)
    v.scripts.OnMouseWheel(v, -1)
    assert(v.rows[1].entry.id ~= first, "scrolled")
    assert(P().note:GetText():find("Scroll for more", 1, true), "says there's more")
    for _ = 1, 500 do v.scripts.OnMouseWheel(v, -1) end
    local last = D:Shown()[total]
    assert(RowFor(v.rows, last.id), "the last one shows at the end")
    D:SetQuery("")
end)

test("characters: a round button opens them, a second click goes home", function()
    AetherGuideDB.characters = AetherGuideDB.characters or {}
    AetherGuideDB.characters["Brakka-Testrealm"] = { name = "Brakka", realm = "Testrealm", level = 41, class = "WARRIOR",
        guideTitle = "Stranglethorn Vale", step = 120, steps = 260 }
    D:Show()
    Click(P().charactersButton)
    eq(D:View(), "characters", "view")
    eq(P().characters:IsShown(), true, "shown")
    eq(P().home:IsShown(), false, "home hidden")
    eq(P().charactersButton.on, true, "button lit")
    local rows = P().characters.rows
    eq(rows[1].name:GetText(), "Brakka", "highest level first")
    eq(rows[1].level:GetText(), "Level 41", "level")
    eq(rows[1].guide:GetText(), "Stranglethorn Vale", "guide")
    eq(rows[1].step:GetText(), "Step 120 of 260", "step")
    eq(rows[2].name:GetText(), "Thalwyn", "you")
    eq(rows[2].guide:GetText(), "Westfall", "your guide")
    Click(P().charactersButton)
    eq(D:View(), "foryou", "home again")
    eq(P().home:IsShown(), true, "home shown")
end)

test("settings: a row per section opens the settings window there", function()
    D:Show()
    Click(P().settingsButton)
    eq(D:View(), "settings", "view")
    local rows = P().settings.rows
    local shown = 0
    for _, r in ipairs(rows) do if r:IsShown() then shown = shown + 1; assert(r.chevron, "chevron") end end
    local friends = (Engine.FriendProgress and Engine:GetSetting("friendsCard") ~= false) and 1 or 0
    eq(shown, #Engine.SETTING_SECTIONS + (Engine.TalentOrder and 1 or 0) + friends, "one per section, the friends row and the spec row")
    Click(P().settingsButton)
    eq(D:View(), "foryou", "a second click goes home")
    Click(P().settingsButton)
    local quests
    for _, r in ipairs(rows) do if r.def and r.def.title == "Quests" then quests = r end end
    Click(quests)
    eq(D:IsShown(), false, "dashboard closed")
    eq(AetherGuideSettingsDialog:IsShown(), true, "settings open")
    eq((Engine:GetShownSettings()), "quests", "on Quests")
    AetherGuideSettingsDialog:Hide()
end)

test("a spec row when the talent order is there", function()
    local opened = false
    Engine.TalentOrder = { Open = function() opened = true end }
    local cards = D.SettingsCards()
    eq(cards[#cards].spec, true, "spec row")
    cards[#cards].click()
    eq(opened, true, "opens it")
    Engine.TalentOrder = nil
    cards = D.SettingsCards()
    eq(cards[#cards].spec, nil, "none without it")
end)

test("quick switches flip the real settings", function()
    D:Show()
    local rows = P().rail.quick
    eq(#rows, 4, "four switches")
    local byLabel = {}
    for _, r in ipairs(rows) do byLabel[r.label:GetText()] = r.switch end
    eq(byLabel["Use Fantasy Glass UI's colors"], nil, "Fantasy Glass colors left to the settings")
    local compact = byLabel["Compact tracker"]
    AetherGuideDB.compact = false
    Click(compact)
    eq(AetherGuideDB.compact, true, "compact on")
    eq(compact.on, true, "switch shows on")
    Click(compact)
    eq(AetherGuideDB.compact, false, "compact off")
    local auto = byLabel["Take and hand in quests"]
    AetherGuideDB.autoInteract = false
    Click(auto)
    eq(AetherGuideDB.autoInteract, true, "auto quests")
    local arrow = byLabel["Show the arrow"]
    Click(arrow)
    eq(Engine:GetSetting("arrowShown"), false, "arrow off")
    Engine.ArrowWindow:Sync()
    eq(Engine.ArrowWindow.frame:IsShown(), false, "the arrow window hides")
    Click(arrow)
    eq(Engine:GetSetting("arrowShown"), true, "back on")
end)

test("Show Coming up flips the step preview", function()
    D:Show()
    local sw
    for _, r in ipairs(P().rail.quick) do if r.label:GetText() == "Show Coming up" then sw = r.switch end end
    assert(sw, "the switch")
    Engine:SetSetting("stepPreview", false)
    D:Refresh()
    eq(sw.on, false, "shows off")
    Click(sw)
    eq(Engine:GetSetting("stepPreview"), true, "on")
    eq(Engine.StepPreview:Enabled(), true, "the Coming up list is on")
    eq(sw.on, true, "shows on")
    Click(sw)
    eq(Engine:GetSetting("stepPreview"), false, "off again")
end)

-- Captures a tooltip's lines.
local function TipLines(region)
    GameTooltip.text, GameTooltip.added = nil, {}
    GameTooltip.AddLine = function(self, t) self.added[#self.added + 1] = t end
    region.scripts.OnEnter(region)
    return GameTooltip.text, GameTooltip.added
end
local function Has(lines, want)
    for _, l in ipairs(lines) do if l == want then return true end end
    return false
end
local function Find(lines, pat)
    for _, l in ipairs(lines) do if tostring(l):find(pat, 1, true) then return l end end
end

test("get more guides: a row under the kinds opens the packs you don't have", function()
    D:Show()
    local more = P().rail.more
    eq(more:IsShown(), true, "shown: packs are missing here")
    -- It sits right under the last kind shown.
    local last
    for _, b in ipairs(P().rail.kinds) do if b:IsShown() then last = b end end
    assert(last, "kinds shown")
    Click(more)
    eq(D:View(), "getmore", "view")
    eq(P().getmore:IsShown(), true, "shown")
    eq(P().home:IsShown(), false, "home hidden")
    eq(more.selected, true, "selected")
    eq(P().getmore.how:GetText(), "Get guide packs at aetherguide.fantasyglassui.com; once a pack is installed, its guides show here like the others.", "how to get them")
    local packs = D.MissingPacks(D:Entries())
    assert(#packs > 0, "packs missing")
    local row = P().getmore.rows[1]
    eq(row:IsShown(), true, "a row")
    eq(row.title:GetText(), packs[1].name, "pack name")
    eq(row.blurb:GetText(), packs[1].blurb, "what it adds")
    local dc
    for _, p in ipairs(packs) do if p.addon == "AetherGuide_DungeonsAndClasses" then dc = p end end
    assert(dc, "the dungeons and classes pack")
    eq(dc.name, "Dungeons and classes pack", "its name")
    assert(dc.blurb:find("guides for you: ", 1, true), dc.blurb)
    assert(dc.blurb:find("Class", 1, true) and dc.blurb:find("Dungeons", 1, true), dc.blurb)
    for _, t in ipairs(dc.titles) do assert(not t:find("Druid", 1, true), "only your class: " .. t) end
    local title, lines = TipLines(row)
    eq(title, packs[1].name, "tooltip names the pack")
    assert(#lines > 0, "and lists its guides")
    local hidden = D.HiddenKinds(D.Counts(D:Entries()))
    if #hidden > 0 then
        assert(P().getmore.hidden:GetText():find(hidden[1].label, 1, true), "says which kinds are hidden")
    end
    Click(KindButton("foryou"))
    eq(P().getmore:IsShown(), false, "back")
end)

test("get more guides: the packs, the hidden kinds, and no row when you have everything", function()
    local entries = {
        { id = "a", title = "Arathi Basin", kind = "pvp", owned = false, addon = "AetherGuide_Battlegrounds" },
        { id = "b", title = "Alterac Valley", kind = "pvp", owned = false, addon = "AetherGuide_Battlegrounds" },
        { id = "c", title = "Copper run", kind = "gold", owned = false, addon = "AetherGuide_Gold" },
        { id = "d", title = "Westfall", kind = "leveling", owned = true },
    }
    local packs = D.MissingPacks(entries)
    eq(#packs, 2, "two packs")
    eq(packs[1].name, "Battlegrounds pack", "by name")
    eq(packs[1].blurb, "2 guides for you: Battlegrounds", "blurb")
    eq(packs[1].titles[1], "Alterac Valley", "titles sorted")
    eq(packs[2].blurb, "1 guide for you: Gold", "one guide")
    local hidden = {}
    for _, k in ipairs(D.HiddenKinds(D.Counts(entries))) do hidden[k.id] = true end
    eq(hidden.pvp, true, "pvp hidden: none you own")
    eq(hidden.leveling, nil, "leveling shown")
    eq(hidden.foryou, nil, "For you never hidden")
    local all = {}
    for _, k in ipairs(D.KINDS) do all[#all + 1] = { id = k.id, title = k.id, kind = k.id, owned = true } end
    eq(D.WantsMore(all), false, "every kind and no pack missing: no row")
    eq(D.WantsMore(entries), true, "otherwise the row")
    D:Show()
    D.entries = all
    D:RefreshRail()
    eq(P().rail.more:IsShown(), false, "row hidden")
    for _, b in ipairs(P().rail.kinds) do eq(b:IsShown(), true, "every kind shown") end
    D.entries = nil
    D:Hide()
end)

test("preview: hovering a row shows zones, size, time, progress and the first steps", function()
    local names = { [1436] = "Westfall", [1431] = "Duskwood", [1433] = "Redridge Mountains" }
    local getInfo = C_Map.GetMapInfo
    C_Map.GetMapInfo = function(id) return names[id] and { mapID = id, name = names[id] } or nil end
    local reroute = { id = "dash_tour", title = "Tour", category = "Dungeon quests", faction = "Alliance",
        minLevel = 20, maxLevel = 26, steps = {
            { action = "ACCEPT", questId = 301, zoneMapId = 1436, x = 50, y = 50, note = "First." },
            { action = "ACCEPT", questId = 302, zoneMapId = 1431, x = 50, y = 50, note = "Second.", class = "MAGE" },
            { action = "COMPLETE", questId = 301, zoneMapId = 1433, x = 50, y = 50, note = "Third." },
            { action = "TURNIN", questId = 301, zoneMapId = 1436, x = 50, y = 50, note = "Fourth." },
            { action = "ACCEPT", questId = 303, zoneMapId = 1436, x = 50, y = 50, note = "Fifth." },
        } }
    Engine:RegisterGuide(reroute)
    D.entries, D.previewCache = nil, {}
    local e
    for _, x in ipairs(D:Entries()) do if x.id == reroute.id then e = x end end
    assert(e, "entry")
    local p = D.Preview(e)
    local lines = {}
    for _, l in ipairs(p.lines) do lines[#lines + 1] = l.text end
    eq(p.title, "Tour", "title")
    assert(Has(lines, "Zones: Westfall, Duskwood, Redridge Mountains"), "zones in order: " .. table.concat(lines, " | "))
    assert(Has(lines, "5 steps, 3 quests"), "size")
    if Engine.ClassTime then assert(Find(lines, "Time: about "), "the add-on's time estimate") end
    assert(Has(lines, "Your progress: Not started"), "progress")
    assert(Has(lines, "First steps:"), "first steps heading")
    assert(Has(lines, "  First.") and Has(lines, "  Third.") and Has(lines, "  Fourth."), "three steps that apply to you")
    eq(Has(lines, "  Second."), false, "a mage step left out")
    eq(Has(lines, "  Fifth."), false, "only three")
    -- Kept: asked again, the same table; a new step clears it.
    eq(D.Preview(e), p, "cached")
    Engine:FireEvent("STEP_CHANGED")
    assert(D.Preview(e) ~= p, "made again after a step")
    -- Started: your progress and the next steps.
    AetherGuideCharDB.guideProgress[reroute.id] = 3
    D.previewCache = {}
    lines = {}
    for _, l in ipairs(D.Preview(e).lines) do lines[#lines + 1] = l.text end
    assert(Find(lines, "Your progress: Step "), "progress")
    assert(Has(lines, "Your next steps:"), "next steps heading")
    assert(Has(lines, "  Third."), "from where you are")
    eq(Has(lines, "  First."), false, "not the done ones")
    AetherGuideCharDB.guideProgress[reroute.id] = nil
    -- On the row: the tooltip.
    D:Show()
    D:SetQuery("tour")
    local row = assert(RowFor(P().list.rows, reroute.id), "row")
    local title, shown = TipLines(row)
    eq(title, "Tour", "tooltip title")
    assert(Has(shown, "Zones: Westfall, Duskwood, Redridge Mountains"), "tooltip zones")
    D:SetQuery("")
    C_Map.GetMapInfo = getInfo
end)

test("preview: guides not loaded show what the catalog has", function()
    D.previewCache = {}
    local pack = { id = "x_pack", title = "Scholomance walkthrough", category = "Dungeon walkthroughs", kind = "dungeons",
        minLevel = 57, maxLevel = 62, owned = false, unloaded = true, addon = "AetherGuide_DungeonsAndClasses" }
    local lines = {}
    for _, l in ipairs(D.Preview(pack).lines) do lines[#lines + 1] = l.text end
    eq(lines[1], "57-62  ·  Dungeon walkthroughs", "levels and kind")
    assert(Has(lines, D.PackNote(pack)), "which pack and where")
    local installed = { id = "x_inst", title = "Hidden quests", category = "Secret quests", kind = "exploring",
        owned = true, unloaded = true }
    lines = {}
    for _, l in ipairs(D.Preview(installed).lines) do lines[#lines + 1] = l.text end
    eq(lines[1], "Any level  ·  Secret quests", "what it is")
    assert(Has(lines, "Zones and steps show once the guide loads. Start loads it."), "says when it shows more")
    assert(Has(lines, "Your progress: Not started"), "progress")
end)

test("reasons: counted from your quest log, your class quests and your progress", function()
    local entries = {
        E("cur", "leveling", 18, 25, { title = "Westfall", nextGuideId = "next", guide = { steps = { { questId = 1 } } } }),
        E("next", "leveling", 20, 28, { title = "Duskwood" }),
        E("hunter", "class", 10, 60),
        E("dm", "dungeons", 17, 26, { guide = { steps = { { questId = 1 } } } }),
        E("wc", "dungeons", 17, 24, { guide = { steps = { { questId = 11 }, { questId = 12 }, { questId = 13 }, { questId = 14 }, { questId = 14 } } } }),
        E("ashen", "exploring", 20, 25),
    }
    local function Run(classCount, log, state)
        return D.Picks(entries, 22, { active = "cur", questLog = log or {}, classNow = function() return classCount end,
            state = state or function() return "Not started", 0, false end })
    end
    local picks = Run(2, { [11] = true, [12] = true, [13] = true, [14] = true })
    eq(picks[1].why, "Next in the campaign after Westfall", "next guide names the one you're on")
    eq(picks[2].why, "2 class quests you can take now", "class count")
    eq(picks[3].entry.id, "wc", "quests in your log beat quests on your route")
    eq(picks[3].why, "4 of its quests are in your quest log", "quest log count")
    picks = Run(1, { [11] = true })
    eq(picks[2].why, "1 class quest you can take now", "one class quest")
    eq(picks[3].why, "1 of its quests is in your quest log", "one in the log")
    picks = Run(0, {})
    eq(picks[2].entry.id, "dm", "no class pick with none to take")
    eq(picks[2].why, "1 of its quests is on your route", "route count")
    picks = Run(true, {}, function(e)
        if e.id == "ashen" then return "Step 12 of 80", 14, false, 12, 80 end
        return "Not started", 0, false
    end)
    eq(picks[2].why, "Class guide for your level", "levels only: the plain line")
    eq(picks[4].entry.id, "ashen", "started")
    eq(picks[4].why, "Started: step 12 of 80", "where you are")
    -- Not campaign: your route.
    entries[1].category, entries[2].category = "Starter", "Starter"
    eq(Run(0)[1].why, "Next on your route after Westfall", "route wording")
end)

test("reasons: the quest log is read safely", function()
    local Q = C_QuestLog
    C_QuestLog = { GetNumQuestLogEntries = function() return 3, 2 end, GetInfo = function(i)
        return ({ { title = "Westfall", isHeader = true, questID = 0 }, { title = "A", questID = 166 }, { title = "B", questID = 9 } })[i]
    end }
    local log = D.QuestLogIds()
    eq(log[166], true, "a quest")
    eq(log[9], true, "another")
    eq(log[0], nil, "no headers")
    C_QuestLog = { GetNumQuestLogEntries = function() error("nope") end }
    eq(next(D.QuestLogIds()), nil, "an error: empty")
    C_QuestLog = nil
    local title = GetQuestLogTitle
    local num = GetNumQuestLogEntries
    GetNumQuestLogEntries = function() return 1 end
    GetQuestLogTitle = function() return "Red Linen Goods", 1, nil, false, nil, nil, nil, 83 end
    eq(D.QuestLogIds()[83], true, "the older call")
    GetQuestLogTitle, GetNumQuestLogEntries = title, num
    -- On the For you view: The Deadmines' quest in your log.
    C_QuestLog = { GetNumQuestLogEntries = function() return 1 end, GetInfo = function() return { title = "Red Silk Bandanas", questID = 166 } end }
    D:Show()
    local dm = assert(RowFor(P().home.picks, deadmines.id), "the dungeon")
    eq(dm.blurb:GetText(), "1 of its quests is in your quest log", "counted from your log")
    C_QuestLog = Q
    D:Hide()
end)

test("class quests: counted from the guide's pickups you can take", function()
    local g = { id = "dash_hunter_class", title = "Hunter class", steps = {
        { action = "ACCEPT", questId = 990001, zoneMapId = 1436, x = 1, y = 1 },
        { action = "ACCEPT", questId = 990002, zoneMapId = 1436, x = 1, y = 1 },
        { action = "ACCEPT", questId = 990002, zoneMapId = 1436, x = 1, y = 1 },
        { action = "ACCEPT", questId = 990003, zoneMapId = 1436, x = 1, y = 1, minLevel = 40 },
        { action = "TURNIN", questId = 990001, zoneMapId = 1436, x = 1, y = 1 },
    } }
    local e = { id = g.id, guide = g, kind = "class", minLevel = 10, maxLevel = 60 }
    eq(D.ClassQuestCount(e, 22), 2, "two you can take at 22")
    eq(D.ClassQuestsNow(e, 22), true, "yes")
    eq(D.ClassQuestCount({ id = "y", kind = "class", minLevel = 10, maxLevel = 20 }, 22), true, "not loaded: its levels fit")
end)

test("characters: each one's guide, step and what's next for them; a click shows their picks", function()
    AetherGuideDB.characters = {}
    local saved = Engine.Packs:SaveCharacter()
    eq(type(saved.progress), "table", "progress saved with the summary")
    eq(saved.progress[westfall.id], AetherGuideCharDB.guideProgress[westfall.id], "the guide's step")
    eq(saved.level, 22, "level")
    AetherGuideDB.characters["Brakka-Testrealm"] = { name = "Brakka", realm = "Testrealm", level = 23, class = "WARRIOR",
        faction = "Alliance", guideId = westfall.id, guideTitle = "Westfall", step = 2, steps = 3,
        progress = { [westfall.id] = 2, [redridge.id] = 2, [darkshore.id] = 2 } }
    AetherGuideDB.characters["Grubb-Testrealm"] = { name = "Grubb", realm = "Testrealm", level = 15, class = "SHAMAN",
        faction = "Horde" }
    D:Show()
    local picks = D.AltPicks(Engine.Packs:Characters()[1])
    eq(picks[1].entry.id, duskwood.id, "next after their guide")
    eq(picks[1].why, "Next in the campaign after Westfall", "why")
    local started
    for _, p in ipairs(picks) do
        assert(p.entry.id ~= darkshore.id, "not one they finished")
        assert(p.entry.owned, "only guides you have")
        if p.entry.id == redridge.id then started = p end
    end
    assert(started, "the one they started")
    eq(started.why, "Started: step 2 of 3", "their step")
    local horde = D.AltPicks(Engine.Packs:Characters()[3])
    for _, p in ipairs(horde) do eq(p.entry.id ~= westfall.id, true, "their faction's guides") end
    Click(P().charactersButton)
    local rows = P().characters.rows
    eq(rows[1].name:GetText(), "Brakka", "highest level first")
    eq(rows[1].step:GetText(), "Step 2 of 3", "step")
    eq(rows[1].nextHead:GetText(), "Next for them", "heading")
    eq(rows[1].next:GetText(), "Duskwood", "next for them")
    eq(rows[2].name:GetText(), "Thalwyn", "you")
    eq(rows[2].nextHead:GetText(), "Next for you", "yours")
    eq(rows[2].next:GetText(), D.Picks(D:Entries())[1].entry.title, "your first pick")
    eq(P().characters.visibleLines, 0, "closed")
    Click(rows[1])
    eq(rows[1].open, true, "open")
    local lines = {}
    for i = 1, P().characters.visibleLines do lines[i] = P().characters.lines[i]:GetText() end
    eq(lines[1], "Picks for Brakka. Log in on that character to start one.", "says you can't start it here")
    eq(lines[2], "Duskwood  (23-30)  ·  Next in the campaign after Westfall", "a pick")
    eq(rows[2].name:GetText(), "Thalwyn", "the next row moves down")
    Click(rows[1])
    eq(P().characters.visibleLines, 0, "a second click closes it")
    Click(rows[3])
    eq(rows[3].open, true, "Grubb open")
    Click(rows[2])
    eq(D:View(), "foryou", "your own row goes to For you")
    AetherGuideDB.characters = {}
end)

test("catalog categories fall into kinds", function()
    eq(D.KindOf({ category = "Class guides" }), "class", "class")
    eq(D.KindOf({ category = "Dungeon walkthroughs" }), "dungeons", "walkthroughs")
    eq(D.KindOf({ category = "Dungeon quests" }), "dungeons", "dungeon quests")
    eq(D.KindOf({ category = "Gathering routes" }), "professions", "gathering")
    eq(D.KindOf({ category = "Starter Zones (Free)" }), "leveling", "starter")
    eq(D.KindOf({ category = "Hardcore-safe route (12-60)" }), "leveling", "hardcore route")
    -- 4.1 routes-41a: leveling, though one says dungeon and two are about gathering.
    for _, cat in ipairs({ "Dungeon leveling route (12-60)", "No-grind route (12-60)", "Mining route (12-60)",
        "Herbalism route (12-60)" }) do
        eq(D.KindOf({ category = cat }), "leveling", cat)
    end
    eq(D.KindOf({ category = "Zone completionist: Kalimdor" }), "exploring", "completionist")
    eq(D.KindOf({ category = "Endgame pack" }), "endgame", "endgame")
    eq(D.KindOf({ category = "Imported Routes" }), "more", "own routes")
    for _, g in pairs(Engine.AdaptiveCatalog) do
        assert(D.KindOf(g) ~= "more" or g.category == "Forever extras", "no kind for " .. tostring(g.category))
    end
end)

test("D.Filter still sorts a kind for other callers", function()
    local shown, counts = D.Filter(D.Collect(), "leveling", { mine = true })
    eq(shown[1].id, westfall.id, "current first")
    assert(counts.leveling >= 1, "counts")
end)

test("every view, search and Show all, with a theme change, without an error", function()
    D:Show()
    for _, def in ipairs(D.KINDS) do
        D:SetView(def.id)
        if P().list:IsShown() then Click(P().list.all); Click(P().list.all) end
        P().list.scripts.OnMouseWheel(P().list, -1)
    end
    D:SetView("characters"); D:SetView("settings"); D:SetView("getmore"); D:SetView("nonsense")
    eq(D:View(), "foryou", "unknown views go home")
    -- Every row's preview, in every view.
    GameTooltip.AddLine = function() end
    local function HoverAll()
        for _, r in ipairs(P().list.rows) do if r:IsShown() then r.scripts.OnEnter(r); r.btn.scripts.OnEnter(r.btn) end end
        for _, r in ipairs(P().home.picks) do if r:IsShown() then r.scripts.OnEnter(r) end end
        for _, r in ipairs(P().getmore.rows) do if r:IsShown() then r.scripts.OnEnter(r) end end
        for _, r in ipairs(P().characters.rows) do if r:IsShown() then r.scripts.OnEnter(r) end end
        P().rail.more.scripts.OnEnter(P().rail.more)
    end
    for _, def in ipairs(D.KINDS) do
        D:SetView(def.id); HoverAll()
        if P().list:IsShown() then Click(P().list.all); HoverAll() end
    end
    D:SetView("getmore"); HoverAll()
    AetherGuideDB.characters["Brakka-Testrealm"] = { name = "Brakka", realm = "Testrealm", level = 30, class = "WARRIOR", faction = "Alliance" }
    D:SetView("characters"); HoverAll()
    Click(P().characters.rows[1]); HoverAll()
    for _ = 1, 3 do P().characters.scripts.OnMouseWheel(P().characters, -1) end
    for _, q in ipairs({ "a", "westfall", "deadmines", "elwynn", "" }) do D:SetQuery(q); UI.runTimers(1); HoverAll() end
    Engine:FireEvent("GLASS_THEME_APPLIED")
    Engine:FireEvent("STEP_CHANGED")
    Engine:SetSetting("compact", false)
    D:Hide(); D:Show()
    eq(D:View(), "foryou", "opens on For you again")
    D:Hide()
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
