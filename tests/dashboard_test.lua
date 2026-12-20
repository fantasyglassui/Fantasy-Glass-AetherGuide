-- The dashboard (4.1, v3): the tracker's gear opens it; a pill with who you
-- are, search, Characters and Settings over one panel in three columns: the
-- rail of kinds, the main area (For you, a kind's rows, search, characters,
-- settings) and Right now (rest, bags, gear, gold, Hearthstone, quick
-- switches, what's new), which folds away when the window is narrow.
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
UI.classicLook() -- the classic dashboard and tracker, still a choice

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

test("the gear opens the dashboard; the setting opens it on its settings", function()
    local gear = assert(GearButton(), "gear button")
    eq(_G.AetherGuideSettingsDialog, nil, "the old settings window is gone")
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), true, "dashboard open")
    eq(D:View(), "foryou", "on its home")
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), false, "a second click closes it")
    Engine:SetSetting("gearOpensSettings", true)
    gear.scripts.OnEnter(gear)
    eq(GameTooltip.text, "Settings", "tooltip says settings")
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), true, "the dashboard")
    eq(D:View(), "settings", "on its settings")
    gear.scripts.OnClick(gear)
    eq(D:IsShown(), false, "a second click closes it")
    Engine:SetSetting("gearOpensSettings", false)
end)

test("/ag settings, /ag config and the minimap menu open the dashboard's settings", function()
    for _, word in ipairs({ "settings", "config" }) do
        D:Hide()
        SlashCmdList["AETHERGUIDE"](word)
        eq(D:IsShown(), true, word .. " opens the dashboard")
        eq(D:View(), "settings", word .. " on settings")
        eq(D.settingsSection, nil, "the list of sections")
    end
    D:Hide()
    Engine.OpenSettings()
    eq(D:View(), "settings", "the menu's Settings")
    D:Hide()
end)

test("/ag dashboard opens it; Escape closes it; the pill says who you are and drags it", function()
    Engine.slashCommands.dashboard.fn("", "dashboard")
    eq(D:IsShown(), true, "open")
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == "AetherGuideDashboard" then found = true end end
    eq(found, true, "Escape closes it")
    eq(P().who:GetText(), "Level 22 Night Elf Hunter", "who")
    eq(P().hint:GetText(), "Search guides, quests or NPCs", "search hint")
    eq(P().enterTag:GetText(), "Enter starts the top result", "Enter hint")
    eq(P().enterTag:IsShown(), true, "room for it")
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

test("for you: the guide you're on, the step, its next three steps and Carry on", function()
    D:Show()
    local c = P().current
    eq(c.title:GetText(), "Westfall", "guide")
    eq(c.step:GetText(), "Step 1 of 3", "step")
    eq(c.rows[1].n:GetText(), "now", "the step you're on")
    eq(c.rows[1].text:GetText(), "Accept The Defias Brotherhood from Gryan Stoutmantle.", "its words")
    assert(c.rows[1].where:GetText():find("Elwynn Forest", 1, true), "its zone: " .. tostring(c.rows[1].where:GetText()))
    eq(c.rows[2].n:GetText(), "2", "then")
    eq(c.rows[2].text:GetText(), "Accept Patrolling Westfall.", "the next")
    eq(c.rows[3].text:GetText(), "Harvest Watchers near the Molsen farm.", "and the one after")
    eq(c.go:IsShown(), true, "Carry on")
    Click(c.go)
    eq(D:IsShown(), false, "Carry on closes it")
end)

test("for you: good picks for your level, one click starts one", function()
    D:Show()
    local home = P().home
    eq(home.head:GetText(), "Picks for this session", "heading")
    local first = home.picks[1]
    eq(first.entry.id, duskwood.id, "up next in the campaign")
    eq(first.blurb:GetText(), "Next in the campaign after Westfall", "reason")
    eq(first.key.text:GetText(), "1", "its key")
    eq(first.btn.label:GetText(), "Start", "Start")
    -- No levels or time on picks until a route gives them.
    eq(first.gain:IsShown(), false, "no gain")
    eq(first.time:IsShown(), false, "no time")
    eq(first.gain:GetText(), "", "empty")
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
    assert(note:find("free in the AetherGuide download", 1, true), note)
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
    eq(P().list.empty:GetText(), "No guide matches that. Try a zone, quest or NPC name.", "nothing")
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

test("settings: a row per section shows that section's settings right there", function()
    D:Show()
    Click(P().settingsButton)
    eq(D:View(), "settings", "view")
    local v = P().settings
    local rows = v.rows
    local cards = D.SettingsCards()
    local friends = (Engine.FriendProgress and Engine:GetSetting("friendsCard") ~= false) and 1 or 0
    eq(#cards, #Engine.SETTING_SECTIONS + (Engine.DashboardPanels and 1 or 0) + (Engine.TalentOrder and 1 or 0) + friends,
        "one per section, Dashboard panels, the friends row and the spec row")
    local shown = 0
    for _, r in ipairs(rows) do if r:IsShown() then shown = shown + 1; eq(r.chevron:IsShown(), true, "chevron") end end
    eq(shown, math.min(#cards, v.visibleRows), "rows shown")
    eq(v.back:IsShown(), false, "no Back on the list")
    Click(P().settingsButton)
    eq(D:View(), "foryou", "a second click goes home")
    Click(P().settingsButton)
    local quests
    for _, r in ipairs(rows) do if r.def and r.def.title == "Quests" then quests = r end end
    Click(quests)
    eq(D:IsShown(), true, "the dashboard stays open")
    eq(D.settingsSection, "quests", "on Quests")
    eq(v.head:GetText(), "Quests", "its name at the top")
    eq(v.back:IsShown(), true, "Back")
    local section, labels = Engine:GetShownSettings()
    eq(section, "quests", "the tests' view of it")
    local auto
    for _, r in ipairs(rows) do if r:IsShown() and r.spec and r.spec.key == "autoInteract" then auto = r end end
    assert(auto, "the built-in Take and hand in row: " .. table.concat(labels, ", "))
    eq(auto.switch:IsShown(), true, "a switch on the row")
    AetherGuideDB.autoInteract = false
    Click(auto.switch)
    eq(AetherGuideDB.autoInteract, true, "the switch changes it")
    eq(auto.switch.on, true, "and shows it")
    Click(auto.switch)
    eq(AetherGuideDB.autoInteract, false, "and back")
    Click(v.back)
    eq(D.settingsSection, nil, "Back to the sections")
    D:Hide()
end)

test("settings: every registered setting is in its section and works from its row", function()
    local S = Engine.DashboardSettings
    for _, def in ipairs(Engine.settingDefs) do
        local id = Engine:GetSettingSection(def)
        local found
        for _, r in ipairs(S.Rows(id)) do if r.key == def.key then found = r end end
        assert(found, "no row for " .. def.key)
        if def.choices then eq(found.kind, "choice", def.key) else eq(found.kind, "toggle", def.key) end
    end
    D:OpenSettings("display")
    local v = P().settings
    local row
    for _, r in ipairs(v.rows) do if r:IsShown() and r.spec and r.spec.key == "stepPreview" then row = r end end
    if row then
        local before = Engine:GetSetting("stepPreview") == true
        Click(row.switch)
        eq(Engine:GetSetting("stepPreview") == true, not before, "SetSetting through the row")
        Click(row.switch)
    end
    D:Hide()
end)

test("settings: the Look section changes the glass and the tracker", function()
    D:OpenSettings("look")
    local v = P().settings
    local byId = {}
    for _, r in ipairs(v.rows) do if r:IsShown() and r.spec then byId[r.spec.id] = r end end
    local opacity, scale = assert(byId["look:opacity"], "opacity"), assert(byId["look:scale"], "scale")
    eq(opacity.slider:IsShown(), true, "a slider")
    opacity.slider:SetValue(0.5)
    eq(AetherGuideDB.glass.bgAlpha, 0.5, "glass opacity saved")
    eq(opacity.title:GetText(), "Glass opacity: 50%", "says it")
    local tracker, scaled = AetherGuideTrackerFrame, nil
    local realScale = tracker.SetScale
    tracker.SetScale = function(_, x) scaled = x end
    scale.slider:SetValue(1.2)
    eq(AetherGuideDB.glass.scale, 1.2, "tracker scale saved")
    eq(scaled, 1.2, "the tracker grows")
    local tint = assert(byId["look:tint"], "tint")
    Click(tint.buttons[2])
    eq(AetherGuideDB.glass.borderColor[1], 0.72, "border tint")
    local layouts = assert(byId["look:layouts"], "layouts")
    Click(layouts.buttons[1])
    eq(AetherGuideDB.compact, true, "Minimalist makes the tracker compact")
    eq(AetherGuideDB.glass.profileName, "Minimalist Glass", "profile")
    Click(layouts.buttons[2])
    eq(AetherGuideDB.compact, false, "Full")
    Click(assert(byId["look:reset"], "reset").action)
    eq(AetherGuideDB.glass.scale, 1.0, "reset size")
    eq(scaled, 1.0, "tracker back to size")
    tracker.SetScale = realScale
    D:Hide()
end)

test("settings: the inspector and route checks are in Other", function()
    D:OpenSettings("other")
    local v = P().settings
    local insp
    for i = 1, 200 do
        for _, r in ipairs(v.rows) do if r:IsShown() and r.spec and r.spec.id == "action:inspector" then insp = r end end
        if insp then break end
        v.scripts.OnMouseWheel(v, -1)
    end
    assert(insp, "inspector row")
    if AetherGuideInspectorDialog then AetherGuideInspectorDialog:Hide() end -- made when it first opens (10.0)
    Click(insp.action)
    eq(AetherGuideInspectorDialog:IsShown(), true, "the inspector opens")
    AetherGuideInspectorDialog:Hide()
    D:Hide()
end)

test("a spec row when the talent order is there", function()
    local opened = false
    local real = Engine.TalentOrder
    Engine.TalentOrder = { Open = function() opened = true end }
    local cards = D.SettingsCards()
    eq(cards[#cards].spec, true, "spec row")
    cards[#cards].click()
    eq(opened, true, "opens it")
    Engine.TalentOrder = nil
    cards = D.SettingsCards()
    eq(cards[#cards].spec, nil, "none without it")
    Engine.TalentOrder = real
end)

test("quick switches in Right now flip the real settings", function()
    D:Show()
    local rows = P().right.quick
    eq(#rows, 4, "four switches")
    eq(P().quick.rows, rows, "older name")
    local byLabel = {}
    for _, r in ipairs(rows) do byLabel[r.label:GetText()] = r.switch end
    eq(byLabel["Compact tracker"], nil, "compact left to the settings")
    local trainer = assert(byLabel["Trainer visits"], "trainer visits")
    Engine:SetSetting("trainerVisits", false)
    D:Refresh()
    eq(trainer.on, false, "shows off")
    Click(trainer)
    eq(Engine:GetSetting("trainerVisits"), true, "trainer visits on")
    eq(Engine.TrainerVisits.Enabled(), true, "the feature sees it")
    eq(trainer.on, true, "switch shows on")
    Click(trainer)
    eq(Engine:GetSetting("trainerVisits"), false, "off again")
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
    for _, r in ipairs(P().right.quick) do if r.label:GetText() == "Show Coming up" then sw = r.switch end end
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
    eq(P().getmore.how:GetText(), "Every guide pack is free and comes in the AetherGuide download from CurseForge. Update AetherGuide and their guides show here like the others.", "how to get them")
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

test("pack contents: every guide in a pack you don't have, yours first", function()
    local list = D.PackContents("AetherGuide_DungeonsAndClasses")
    assert(#list > 20, "the whole pack: " .. #list)
    local mine, other, sawOther = 0, 0, false
    for _, e in ipairs(list) do
        eq(e.owned, false, "not owned")
        eq(e.addon, "AetherGuide_DungeonsAndClasses", "that pack only")
        if e.forYou then
            mine = mine + 1
            eq(sawOther, false, "yours first")
            if e.class then eq(e.class, "HUNTER", "your class") end
            assert(e.faction ~= "Horde", "your faction")
        else
            other = other + 1
            sawOther = true
        end
    end
    assert(mine > 0 and other > 0, "both kinds")
    local druid
    for _, e in ipairs(list) do if e.class == "DRUID" and e.faction == "Alliance" then druid = e end end
    assert(druid, "another class's guide is listed too")
    eq(D.PackLine(druid), "Class guides  ·  For Druid", "says who it's for")
    eq(#D.PackContents(nil), 0, "no pack, nothing")
    -- On the window: Get more guides, click a pack.
    D:Show()
    Click(P().rail.more)
    local row
    for _, r in ipairs(P().getmore.rows) do if r:IsShown() and r.pack.addon == "AetherGuide_DungeonsAndClasses" then row = r end end
    assert(row, "the pack's row")
    local _, tip = TipLines(row)
    eq(tip[#tip], "Click to see every guide in it.", "the tooltip says how")
    Click(row)
    eq(D:View(), "pack", "the pack's guides")
    eq(P().list:IsShown(), true, "as a list")
    eq(P().list.head:GetText(), "Dungeons and classes pack", "its name")
    eq(P().rail.more.selected, true, "Get more guides stays selected")
    eq(ShownGroups()[1], ("For this character (%d)"):format(mine), "yours")
    local first = P().list.rows[1]
    eq(first.entry.forYou, true, "first row is yours")
    eq(first.btn.label:GetText(), "In a pack", "can't start it")
    Click(first.btn)
    assert(P().note:GetText():find("CurseForge", 1, true), "where to get it")
    local groups = {}
    for _, l in ipairs(D:Lines()) do if l.group then groups[#groups + 1] = l.group end end
    eq(groups[2], ("For other classes or the other faction (%d)"):format(other), "the rest after")
    local v = P().list
    for _ = 1, 500 do v.scripts.OnMouseWheel(v, -1) end
    local last = D:Shown()[#D:Shown()]
    local shownLast = RowFor(v.rows, last.id)
    assert(shownLast, "scrolls to the last one")
    eq(shownLast.dim, true, "dimmed")
    eq(P().list.all.label:GetText(), "Back to packs", "the back pill")
    Click(P().list.all)
    eq(D:View(), "getmore", "back to the packs")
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

---------------------------------------------------------------------------
-- 4.1 dashboard v3
---------------------------------------------------------------------------
test("next steps: only the ones that apply to you, three at most", function()
    local g = { id = "dash_next", title = "Next steps", category = "Complete Campaign (12-60)", faction = "Alliance",
        minLevel = 20, maxLevel = 26, steps = {
            { action = "ACCEPT", questId = 401, zoneMapId = 1436, x = 50, y = 50, note = "One." },
            { action = "ACCEPT", questId = 402, zoneMapId = 1436, x = 50, y = 50, note = "Mage only.", class = "MAGE" },
            { action = "ACCEPT", questId = 403, zoneMapId = 1436, x = 50, y = 50, note = "Two." },
            { action = "ACCEPT", questId = 404, zoneMapId = 1436, x = 50, y = 50, note = "Three." },
            { action = "ACCEPT", questId = 405, zoneMapId = 1436, x = 50, y = 50, note = "Four." },
        } }
    Engine:RegisterGuide(g)
    Engine:SelectGuide(g.id, 1)
    local steps = D.NextSteps()
    eq(#steps, 3, "three")
    eq(steps[1].text, "One.", "now")
    eq(steps[1].now, true, "marked now")
    eq(steps[2].text, "Two.", "the mage step left out")
    eq(steps[3].text, "Three.", "third")
    eq(steps[2].now, false, "not now")
    local dist = Engine.GetDistanceToStep
    Engine.GetDistanceToStep = function() return 229.6 end
    eq(D.NextSteps()[1].where, "Elwynn Forest, 230 yd", "zone and how far, when known")
    eq(D.NextSteps()[2].where, "Elwynn Forest", "only the first says how far")
    Engine.GetDistanceToStep = dist
    Engine:SelectGuide(westfall.id)
    AetherGuideCharDB.guideProgress[g.id] = #g.steps + 1 -- finished: out of the picks
    D.entries = nil
end)

-- Entries for the session length tests.
local function SessionEntries()
    return {
        E("cur", "leveling", 18, 25, { nextGuideId = "next", guide = { steps = { { questId = 1 }, { questId = 2 } } } }),
        E("next", "leveling", 20, 28),
        E("hunter", "class", 10, 60),
        E("dm", "dungeons", 17, 26, { guide = { steps = { { questId = 2 } } } }),
        E("wc", "dungeons", 17, 24),
        E("big", "leveling", 20, 25, { guide = { steps = (function() local t = {} for i = 1, 90 do t[i] = {} end return t end)() } }),
        E("short", "exploring", 20, 25, { guide = { steps = { {}, {}, {}, {}, {} } } }),
        E("begun", "exploring", 10, 60),
    }
end
local function SessionPicks(session, hidden)
    return D.Picks(SessionEntries(), 22, { active = "cur", session = session, hidden = hidden, questLog = {},
        classNow = function() return 2 end,
        state = function(e)
            if e.id == "cur" then return "Step 4 of 11", 27, false, 4, 11 end
            if e.id == "begun" then return "Step 2 of 9", 10, false, 2, 9 end
            return "Not started", 0, false
        end })
end
local function Ids(picks)
    local out = {}
    for _, p in ipairs(picks) do out[#out + 1] = p.entry.id end
    return table.concat(out, ",")
end

test("session length changes the picks", function()
    local hour = SessionPicks("1h")
    eq(Ids(hour), "next,hunter,dm,begun", "1 hour: the usual order")
    eq(Ids(SessionPicks()), Ids(hour), "1 hour is the default")
    local short = SessionPicks("30m")
    eq(Ids(short), "cur,hunter,begun,short", "30 min: carry on, class quests, started, short ones")
    eq(short[1].why, "Carry on: 8 steps left", "how many are left")
    eq(short[4].why, "A short one: 5 steps", "short")
    for _, p in ipairs(short) do assert(p.entry.kind ~= "dungeons", "no dungeons in 30 min") end
    local long = SessionPicks("2h")
    eq(Ids(long), "next,dm,wc,hunter", "2 hours: the campaign, dungeons, class")
    eq(long[2].why, "1 of its quests is on your route", "dungeon reason")
    -- Hidden ones are left out and the next fills in.
    eq(Ids(SessionPicks("1h", { next = true })), "big,hunter,dm,begun", "hidden left out: the campaign's next one fills in")
    eq(Ids(SessionPicks("30m", { cur = true })), "next,hunter,begun,short", "hidden guide you're on: the next one")
    -- On the window: the choice is saved per character and changes the rows.
    D:Show()
    local v = P().home
    eq(v.lengths[2].on, true, "1 hour selected")
    Click(v.lengths[1])
    eq(AetherGuideCharDB.dashLength, "30m", "saved per character")
    eq(v.lengths[1].on, true, "30 min selected")
    eq(v.lengths[2].on, nil, "1 hour not")
    eq(v.picks[1].entry.id, westfall.id, "carry on first")
    eq(v.picks[1].btn.label:GetText(), "On it", "the guide you're on")
    Click(v.lengths[3])
    eq(D.Session(), "2h", "2 hours")
    eq(v.picks[1].entry.id, duskwood.id, "next in the campaign")
    Click(v.lengths[2])
    D:Hide()
end)

test("picks: gain and time only when a route gives them", function()
    D.PickEstimate = function(e, session) if e.id == "next" then return "+1.1 levels", session == "2h" and "1 h 50 min" or "55 min" end end
    local picks = SessionPicks("1h")
    eq(picks[1].gain, "+1.1 levels", "gain")
    eq(picks[1].time, "55 min", "time")
    eq(picks[2].gain, nil, "nothing for the others")
    D.PickEstimate = nil
    eq(SessionPicks("1h")[1].gain, nil, "no hook, nothing")
    D.PickEstimate = function(e) if e.id == duskwood.id then return "+1.1 levels", "55 min" end end
    D:Show()
    local r = P().home.picks[1]
    eq(r.entry.id, duskwood.id, "Duskwood first")
    eq(r.gain:GetText(), "+1.1 levels", "shown")
    eq(r.gain:IsShown(), true, "shown")
    eq(r.time:GetText(), "55 min", "time shown")
    D.PickEstimate = nil
    D:Hide()
end)

test("hide a pick for today; it comes back the next day", function()
    local today = D.Today
    AetherGuideCharDB.dashHidden = nil
    D:Show()
    local v = P().home
    eq(v.hiddenNote:GetText(), "Point at a pick and click its x to hide it for today.", "how")
    local r = v.picks[1]
    local id = r.entry.id
    eq(r.hide:IsShown(), false, "x hidden")
    r.scripts.OnEnter(r)
    eq(r.hide:IsShown(), true, "x on hover")
    r.scripts.OnLeave(r)
    eq(r.hide:IsShown(), false, "gone again")
    r.scripts.OnEnter(r)
    Click(r.hide)
    eq(D.HiddenToday()[id], true, "hidden today")
    eq(AetherGuideCharDB.dashHidden.day, today(), "saved with the date")
    for _, p in ipairs(v.picks) do if p:IsShown() then assert(p.entry.id ~= id, "not picked") end end
    eq(v.hiddenNote:GetText(), "1 pick hidden for today. It comes back tomorrow.", "says so")
    D:HidePick(v.picks[1].entry.id)
    eq(v.hiddenNote:GetText(), "2 picks hidden for today. They come back tomorrow.", "two")
    D.Today = function() return "2099-01-02" end
    eq(next(D.HiddenToday()), nil, "the next day: none")
    D:Refresh()
    eq(v.picks[1].entry.id, id, "back")
    eq(v.hiddenNote:GetText(), "Point at a pick and click its x to hide it for today.", "none hidden")
    D.Today = today
    AetherGuideCharDB.dashHidden = nil
    D:Hide()
end)

test("keys 1-4 start a pick while it's open; Escape closes it", function()
    D:Show()
    local f = D.Frame()
    f.SetPropagateKeyboardInput = function(self, v) self.propagates = v end
    local want = D.picks[2].entry.id
    f.scripts.OnKeyDown(f, "W")
    eq(f.propagates, true, "other keys go on to the game")
    eq(D:IsShown(), true, "still open")
    f.scripts.OnKeyDown(f, "9")
    eq(D:IsShown(), true, "no pick 9")
    D:SetQuery("west")
    f.scripts.OnKeyDown(f, "2")
    eq(f.propagates, true, "not while searching")
    eq(D:IsShown(), true, "still open")
    D:SetQuery("")
    f.scripts.OnKeyDown(f, "2")
    eq(f.propagates, false, "kept")
    eq(AetherGuideCharDB.activeGuideId, want, "the second pick started")
    eq(D:IsShown(), false, "closed")
    Engine:SelectGuide(westfall.id)
    D:Show()
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    f.propagates = nil
    f.scripts.OnKeyDown(f, "1")
    eq(D:IsShown(), true, "not in combat")
    eq(f.propagates, nil, "left alone in combat")
    f.scripts.OnKeyDown(f, "ESCAPE")
    eq(D:IsShown(), true, "in combat Escape goes on to the game, which closes it as one of its windows")
    InCombatLockdown = combat
    f.scripts.OnKeyDown(f, "ESCAPE")
    eq(D:IsShown(), false, "Escape closes")
    eq(f.propagates, false, "and isn't passed on")
    f.SetPropagateKeyboardInput = nil
end)

test("star a guide from its row: the guide menu's favorites; the shelf shows them, then recent", function()
    AetherGuideDB.favoriteGuides = {}
    AetherGuideCharDB.recentGuides = { westfall.id, redridge.id, darkshore.id }
    D:Show()
    local v = P().home
    -- Recent ones, not the one you're on.
    eq(v.chips[1].entry.id, redridge.id, "recent first")
    eq(v.chips[1].starred, false, "a recent one")
    eq(v.chips[2].entry.id, darkshore.id, "then the next")
    for _, c in ipairs(v.chips) do if c:IsShown() then assert(c.entry.id ~= westfall.id, "not the one you're on") end end
    Click(KindButton("leveling"))
    local row = assert(RowFor(P().list.rows, duskwood.id), "Duskwood")
    eq(row.star.starred, false, "not starred")
    Click(row.star)
    eq(row.star.starred, true, "starred")
    eq(D.IsStarred(duskwood.id), true, "saved")
    eq(AetherGuideDB.favoriteGuides[duskwood.id], true, "a favorite, account-wide")
    eq(Engine.GuideLists:IsFavorite(duskwood.id), true, "the guide menu sees it")
    eq(AetherGuideCharDB.dashStars, nil, "no second list")
    D:SetView("foryou")
    eq(v.chips[1].entry.id, duskwood.id, "starred first")
    eq(v.chips[1].starred, true, "with a star")
    eq(v.chips[2].entry.id, redridge.id, "then recent")
    local title, lines = TipLines(v.chips[1])
    eq(title, "Duskwood", "tooltip")
    eq(lines[1], "Favorite", "says favorite")
    -- Search rows have the star too.
    D:SetQuery("duskwood")
    row = assert(RowFor(P().list.rows, duskwood.id), "found")
    eq(row.star.starred, true, "starred in search")
    D:SetQuery("")
    -- One click starts it.
    Click(v.chips[1])
    eq(AetherGuideCharDB.activeGuideId, duskwood.id, "started")
    eq(D:IsShown(), false, "closed")
    Engine:SelectGuide(westfall.id)
    eq(D:ToggleStar(duskwood.id), false, "star off")
    eq(D.IsStarred(duskwood.id), false, "gone")
    eq(Engine.GuideLists:IsFavorite(duskwood.id), false, "gone from the menu too")
    -- A favorite made in the guide menu shows here.
    Engine.GuideLists:ToggleFavorite(redridge.id)
    eq(D.IsStarred(redridge.id), true, "menu favorite is starred here")
    eq(D.Shelf(D:Entries())[1].entry.id, redridge.id, "and on the shelf")
    Engine.GuideLists:ToggleFavorite(redridge.id)
    -- Stars saved per character by test builds move into favorites, once.
    AetherGuideCharDB.dashStars = { stv.id }
    D:Show()
    eq(AetherGuideDB.favoriteGuides[stv.id], true, "moved into favorites")
    eq(AetherGuideCharDB.dashStars, nil, "the old list is gone")
    D:Hide()
    Engine.GuideLists:ToggleFavorite(stv.id)
    AetherGuideCharDB.recentGuides = {}
    D:Show()
    eq(P().home.shelfEmpty:IsShown(), true, "empty shelf says how")
    D:Hide()
end)

test("search: quest and NPC names inside steps, and Enter starts the top result", function()
    local g = { id = "dash_auberdine", title = "Auberdine errands", category = "Complete Campaign (12-60)", faction = "Alliance",
        minLevel = 14, maxLevel = 20, steps = {
            { action = "ACCEPT", questId = 99001, zoneMapId = 1439, x = 36, y = 44, note = "Take the boat to Darkshore." },
            { action = "TURNIN", questId = 99001, zoneMapId = 1439, x = 36, y = 44,
              note = "Hand in Bathran's Hair to Thundris Windweaver in Auberdine." },
            { action = "ACCEPT", questId = 99002, zoneMapId = 1439, x = 36, y = 44, npcName = "Gwennyth Bly'Leggonde",
              note = "Pick up the next one." },
        } }
    Engine:RegisterGuide(g)
    D.entries = nil
    local title = C_QuestLog.GetTitleForQuestID
    C_QuestLog.GetTitleForQuestID = function(q) if q == 99001 then return "Bathran's Hair" end return title(q) end
    local hits = D.StepHits("thundris")
    eq(hits[g.id].line, "Thundris Windweaver: step 2, hand in Bathran's Hair to Thundris Windweaver in Auberdine.", "an NPC in the step")
    eq(D.StepHits("bathran")[g.id].line, "Bathran's Hair: step 1, take the boat to Darkshore.", "a quest's name")
    eq(D.StepHits("gwennyth")[g.id].line, "Gwennyth Bly'Leggonde: step 3, pick up the next one.", "the step's NPC")
    eq(D.StepHits("boat")[g.id].line, "Step 1: Take the boat to Darkshore.", "plain words")
    eq(next(D.StepHits("th")), nil, "too short: nothing")
    eq(D.NameAround("Accept The Defias Brotherhood from Gryan Stoutmantle.", "gryan"), "Gryan Stoutmantle", "a name")
    eq(D.NameAround("Harvest Watchers near the Molsen farm.", "molsen"), nil, "one word isn't a name")
    D:Show()
    D:SetQuery("thundris")
    UI.runTimers(1)
    local row = assert(RowFor(P().list.rows, g.id), "found by the NPC")
    eq(row.blurb:GetText(), "Thundris Windweaver: step 2, hand in Bathran's Hair to Thundris Windweaver in Auberdine.", "says where")
    D:SetQuery("auberdine errands")
    row = assert(RowFor(P().list.rows, g.id), "found by title")
    eq(row.blurb:GetText(), D.BlurbOf(row.entry), "its own blurb when the title matches")
    -- Enter starts the top result, even before the steps are looked through.
    D:SetQuery("windweaver")
    local edit = P().search
    edit.scripts.OnEnterPressed(edit)
    eq(AetherGuideCharDB.activeGuideId, g.id, "started")
    eq(D:IsShown(), false, "closed")
    D:Show()
    D:SetQuery("zzqqxx")
    eq(D:StartTop(), false, "nothing to start")
    eq(D:IsShown(), true, "still open")
    D:SetQuery("")
    eq(D:StartTop(), false, "no search, nothing")
    C_QuestLog.GetTitleForQuestID = title
    Engine:SelectGuide(westfall.id)
    D:Hide()
end)

test("search: a quest you have goes straight to the step that covers it", function()
    local g = { id = "dash_have", title = "Lakeshire errands", category = "Complete Campaign (12-60)", faction = "Alliance",
        minLevel = 15, maxLevel = 25, steps = {
            { action = "ACCEPT", questId = 99101, zoneMapId = 1433, x = 30, y = 40, note = "Take Underbelly Scales from Foreman Oslow." },
            { action = "ACCEPT", questId = 99102, zoneMapId = 1433, x = 31, y = 40, note = "Take the next one." },
            { action = "COMPLETE", questId = 99101, zoneMapId = 1433, x = 40, y = 50, note = "Kill murlocs for their scales." },
            { action = "TURNIN", questId = 99101, zoneMapId = 1433, x = 30, y = 40, note = "Hand in Underbelly Scales." },
        } }
    Engine:RegisterGuide(g)
    D.entries = nil
    local title = C_QuestLog.GetTitleForQuestID
    C_QuestLog.GetTitleForQuestID = function(q) if q == 99101 then return "Underbelly Scales" end return title(q) end
    -- Not in your quest log: the pickup, as before.
    local hit = D.StepHits("underbelly", {})[g.id]
    eq(hit.idx, 1, "the pickup")
    eq(hit.have, nil, "not one you have")
    -- In your quest log: the step after the pickup that covers it.
    hit = D.StepHits("underbelly", { [99101] = true })[g.id]
    eq(hit.idx, 3, "its objectives")
    eq(hit.have, true, "one you have")
    eq(hit.line, "Underbelly Scales: in your quest log, step 3, kill murlocs for their scales.", "says so")
    eq(D.StepHits("murlocs", { [99101] = true })[g.id].have, nil, "only when you typed the quest's name")
    eq((D.ButtonFor({ id = g.id, owned = true }, nil, nil, hit)), "Go to step", "the button")
    -- On the window: the row says so; its button and Enter go there.
    local Q = C_QuestLog.GetNumQuestLogEntries
    local info = C_QuestLog.GetInfo
    C_QuestLog.GetNumQuestLogEntries = function() return 1 end
    C_QuestLog.GetInfo = function() return { title = "Underbelly Scales", questID = 99101 } end
    D:Show()
    D:SetQuery("underbelly scales")
    UI.runTimers(1)
    eq(D:Shown()[1].id, g.id, "first in the list")
    local row = assert(RowFor(P().list.rows, g.id), "found")
    eq(row.blurb:GetText(), "Underbelly Scales: in your quest log, step 3, kill murlocs for their scales.", "the row says where")
    eq(row.btn.label:GetText(), "Go to step", "button")
    GameTooltip.text = nil
    row.btn.scripts.OnEnter(row.btn)
    eq(GameTooltip.text, "Lakeshire errands", "tooltip")
    Click(row.btn)
    eq(AetherGuideCharDB.activeGuideId, g.id, "that guide")
    eq(AetherGuideCharDB.stepIndex, 3, "at that step")
    eq(D:IsShown(), false, "closed")
    Engine:SelectGuide(westfall.id)
    D:Show()
    D:SetQuery("underbelly")
    P().search.scripts.OnEnterPressed(P().search)
    eq(AetherGuideCharDB.activeGuideId, g.id, "Enter: that guide")
    eq(AetherGuideCharDB.stepIndex, 3, "Enter: that step")
    C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetInfo, C_QuestLog.GetTitleForQuestID = Q, info, title
    Engine:SelectGuide(westfall.id)
    AetherGuideCharDB.guideProgress[g.id] = #g.steps + 1
    D.entries = nil
    D:Hide()
end)

test("the dashboard key opens it with the cursor in the search box", function()
    D:Show()
    local edit = P().search
    edit.SetFocus = function(self) self.focused = (self.focused or 0) + 1 end
    D:Hide()
    eq(BINDING_NAME_AETHERGUIDE_DASHBOARD, "Open the dashboard to search", "named in Key Bindings")
    AetherGuide_Binding("dashboard")
    eq(D:IsShown(), true, "open")
    eq(edit.focused, nil, "not yet: the key itself isn't typed")
    UI.runTimers(1)
    eq(edit.focused, 1, "then the cursor goes in")
    eq(P().hint:IsShown(), false, "the hint makes room")
    AetherGuide_Binding("dashboard")
    UI.runTimers(1)
    eq(D:IsShown(), true, "open already: stays open")
    eq(edit.focused, 2, "the cursor goes in again")
    edit.SetFocus = nil
    D:Hide()
end)

test("settings: find a setting by its name, its line or its section", function()
    D:Show()
    Click(P().settingsButton)
    local v = P().settings
    local edit = v.find.edit
    eq(v.find.hint:GetText(), "Find a setting: arrow, sound, auto accept...", "hint")
    local function Type(text) edit:SetText(text); edit.scripts.OnTextChanged(edit) end
    local function Titles()
        local out = {}
        for _, r in ipairs(v.rows) do if r:IsShown() then out[#out + 1] = r.title:GetText() end end
        return out
    end
    Type("trainer")
    local trainer
    for _, r in ipairs(v.rows) do if r:IsShown() and r.title:GetText() == "Trainer visits" then trainer = r end end
    assert(trainer, "a registered setting")
    eq(trainer.blurb:GetText():sub(1, 9), "In Quests", "says its section")
    Type("look")
    eq(Titles()[1], "Look", "a section by name")
    Type("minimap button")
    eq(Titles()[1], "Tracker and display", "a section by its line")
    Type("sound")
    local found = false
    for _, t in ipairs(Titles()) do if t == "Sound" or t:lower():find("sound", 1, true) then found = true end end
    assert(found, "the window's own rows too: " .. table.concat(Titles(), ", "))
    Type("zzqqxx")
    eq(#Titles(), 0, "nothing")
    eq(v.empty:IsShown(), true, "says so")
    Type("")
    eq(#Titles(), math.min(#D.SettingsCards(), v.visibleRows), "every section again")
    eq(v.empty:IsShown(), false, "no note")
    Type("trainer visits")
    eq(Titles()[1], "Trainer visits", "just that one first")
    eq(v.rows[1].switch:IsShown(), true, "found with its switch")
    local before = Engine:GetSetting("trainerVisits") == true
    Click(v.rows[1].switch)
    eq(Engine:GetSetting("trainerVisits") == true, not before, "switched from the search")
    Click(v.rows[1].switch)
    -- Enter opens the first section found.
    Type("arrow")
    edit.scripts.OnEnterPressed(edit)
    eq(D:IsShown(), true, "stays open")
    eq(D.settingsSection ~= nil, true, "Enter opens a section")
    eq(edit:GetText(), "", "the box empties")
    D:Hide()
    D:Show()
    Click(P().settingsButton)
    eq(edit:GetText(), "", "empty again")
    D:Hide()
end)

test("right now: rest, bags, gear, gold this session and Hearthstone", function()
    local function Row(rows, id) for _, r in ipairs(rows) do if r.id == id then return r end end end
    local v = { level = 27, rested = 620, maxXP = 1000, free = 12, durability = 80, money = 141200, startMoney = 100000,
        seconds = 600, bind = "Auberdine", hasHearth = true, hearthLeft = 0 }
    local rows = D.RightNowRows(v)
    eq(Row(rows, "rested").value, "62% of a level", "rested")
    eq(Row(rows, "rested").tone, "good", "rested is good")
    eq(Row(rows, "bags").value, "12 slots free", "bags")
    eq(Row(rows, "bags").tone, nil, "plenty")
    eq(Row(rows, "gear").value, "80%", "gear")
    eq(Row(rows, "gold").value, "4g 12s", "gold, no rate yet")
    eq(Row(rows, "hearth").value, "Auberdine, ready", "hearth ready")
    v.seconds = 14 * 60 + 59
    eq(Row(D.RightNowRows(v), "gold").value, "4g 12s", "under 15 minutes: no rate")
    v.seconds = 15 * 60
    eq(Row(D.RightNowRows(v), "gold").value, "4g 12s, 16g 48s an hour", "after 15 minutes: gold an hour")
    v.money = 90000
    local gold = Row(D.RightNowRows(v), "gold")
    eq(gold.value, "-1g 0s, -4g 0s an hour", "spent")
    eq(gold.tone, "warn", "softly")
    v.rested, v.free, v.durability, v.hearthLeft = 0, 3, 18, 3500
    rows = D.RightNowRows(v)
    eq(Row(rows, "rested").value, "None", "no rest")
    eq(Row(rows, "bags").value, "3 slots free", "few")
    eq(Row(rows, "bags").tone, "warn", "a soft warning")
    eq(Row(rows, "gear").value, "Repair soon: 18%", "repair soon")
    eq(Row(rows, "gear").tone, "warn", "warned")
    eq(Row(rows, "hearth").value, "Auberdine, in 58m", "cooldown")
    v.free, v.durability = 1, 25
    rows = D.RightNowRows(v)
    eq(Row(rows, "bags").value, "1 slot free", "one")
    eq(Row(rows, "gear").value, "25%", "25 is fine")
    v.free, v.hasHearth = 0, false
    rows = D.RightNowRows(v)
    eq(Row(rows, "bags").value, "No free slots", "full")
    eq(Row(rows, "hearth").value, "Auberdine, not in your bags", "no stone")
    v.level = 60
    eq(Row(D.RightNowRows(v), "rested"), nil, "no rest row at 60")
    v.durability, v.free = nil, nil
    eq(Row(D.RightNowRows(v), "gear"), nil, "nothing worn: no row")

    -- Read from the game, through the window.
    local saved = { GetXPExhaustion, UnitXPMax, C_Container.GetContainerNumFreeSlots, GetInventoryItemDurability,
        GetMoney, GetBindLocation, GetItemCooldown, GetItemCount, GetTime, D.Now }
    GetXPExhaustion = function() return 620 end
    UnitXPMax = function() return 1000 end
    C_Container.GetContainerNumFreeSlots = function(bag) if bag == 4 then return 20, 8 end return 1, 0 end
    GetInventoryItemDurability = function(slot) if slot == 5 then return 18, 100 elseif slot == 1 then return 50, 50 end end
    GetMoney = function() return 100000 end
    UI.fire("PLAYER_ENTERING_WORLD", true, false)
    eq(AetherGuideCharDB.dashMoney.money, 100000, "money at login")
    GetMoney = function() return 141200 end
    UI.fire("PLAYER_ENTERING_WORLD", false, true)
    eq(AetherGuideCharDB.dashMoney.money, 100000, "a reload keeps it")
    UI.fire("PLAYER_ENTERING_WORLD", false, false)
    eq(AetherGuideCharDB.dashMoney.money, 100000, "a loading screen keeps it")
    local start = AetherGuideCharDB.dashMoney.at
    D.Now = function() return start + 3600 end
    GetBindLocation = function() return "Auberdine" end
    GetTime = function() return 5000 end
    GetItemCooldown = function(id) if id == 6948 then return 4900, 3600, 1 end return 0, 0, 1 end
    GetItemCount = function() return 1 end
    local itemCount = C_Item.GetItemCount
    C_Item.GetItemCount = GetItemCount
    D:Show()
    local r = P().right
    local byLabel = {}
    for _, s in ipairs(r.status) do if s.label:IsShown() then byLabel[s.label:GetText()] = s end end
    eq(byLabel["Rested"].value:GetText(), "62% of a level", "rested")
    eq(byLabel["Bags"].value:GetText(), "! 4 slots free", "bags, without the special bag (a warning gets !, 5.0 #109)")
    eq(byLabel["Bags"].tone, "warn", "few: softly")
    eq(byLabel["Gear"].value:GetText(), "! Repair soon: 18%", "the most worn piece")
    eq(byLabel["Gear"].tone, "warn", "warned softly")
    eq(byLabel["Gold this session"].value:GetText(), "4g 12s, 4g 12s an hour", "gold and gold an hour")
    eq(byLabel["Hearthstone"].value:GetText(), "Auberdine, in 58m", "Hearthstone cooldown")
    GetItemCooldown = function() return 0, 0, 1 end
    GetMoney = function() return 150000 end
    UI.fire("PLAYER_MONEY")
    eq(byLabel["Gold this session"].value:GetText(), "5g 0s, 5g 0s an hour", "follows your money")
    eq(byLabel["Hearthstone"].value:GetText(), "Auberdine, ready", "ready")
    GetXPExhaustion, UnitXPMax, C_Container.GetContainerNumFreeSlots, GetInventoryItemDurability,
        GetMoney, GetBindLocation, GetItemCooldown, GetItemCount, GetTime, D.Now = unpack(saved, 1, 10)
    C_Item.GetItemCount = itemCount
    D:Hide()
end)

test("new since you last played: packs and guides with a new version", function()
    eq(#D.NewSince({ a = { title = "A", version = "1.0" } }, nil), 0, "first time: nothing")
    local news = D.NewSince({
        ["pack:dc"] = { title = "Dungeons and classes pack", version = "1.2.0" },
        ["pack:gold"] = { title = "Gold pack", version = "1.0.0" },
        ["pack:new"] = { title = "Battlegrounds pack", version = "1.0.0" },
    }, { ["pack:dc"] = "1.1.0", ["pack:gold"] = "1.0.0" })
    eq(#news, 2, "the changed one and the new one")
    eq(D.NewLine(news[1]), "Battlegrounds pack 1.0.0, new", "new")
    eq(D.NewLine(news[2]), "Dungeons and classes pack, now 1.2.0", "updated")
    -- On the window: the first open of a session compares and remembers.
    D.news, AetherGuideCharDB.dashSeenVersions = nil, nil
    D:Show()
    eq(P().right.news:IsShown(), false, "nothing new the first time")
    local seen = AetherGuideCharDB.dashSeenVersions
    local id = next(seen)
    assert(id, "versions remembered")
    seen[id] = "0.0.1"
    D.news = nil
    D:Hide(); D:Show()
    eq(P().right.news:IsShown(), true, "the card")
    eq(P().right.news.head:GetText(), "New since you last played", "heading")
    assert(P().right.news.body:GetText():find(", now ", 1, true), P().right.news.body:GetText())
    eq(AetherGuideCharDB.dashSeenVersions[id] ~= "0.0.1", true, "remembered again")
    D:Hide(); D:Show()
    eq(P().right.news:IsShown(), true, "stays for this session")
    D.news = {}
    D:Refresh()
    eq(P().right.news:IsShown(), false, "nothing new: no card")
    D:Hide()
end)

test("narrow: Right now folds away behind a button in the pill", function()
    local screen = GetScreenWidth
    D:Show()
    eq(D.narrow, false, "wide enough")
    eq(P().right:IsShown(), true, "Right now beside the guides")
    eq(P().rightToggle:IsShown(), false, "no button")
    D:Hide()
    GetScreenWidth = function() return 880 end
    D:Show()
    eq(D.Frame():GetWidth(), 840, "fits the screen")
    eq(D.narrow, true, "narrow")
    eq(P().right:IsShown(), false, "folded away")
    eq(P().rightToggle:IsShown(), true, "the button")
    Click(P().rightToggle)
    eq(P().right:IsShown(), true, "shown over the guides")
    eq(P().right.solid:IsShown(), true, "on a solid back")
    eq(P().rightToggle.on, true, "button lit")
    Click(P().rightToggle)
    eq(P().right:IsShown(), false, "folded again")
    D:Hide()
    GetScreenWidth = screen
    D:Show()
    eq(D.narrow, false, "wide again")
    -- Made narrower by hand (the corner), and back.
    local f = D.Frame()
    f.scripts.OnSizeChanged(f, 850)
    eq(D.narrow, true, "narrow by hand")
    eq(P().right:IsShown(), false, "folded")
    eq(P().enterTag:IsShown(), false, "no room for the Enter hint")
    P().grip.scripts.OnMouseUp(P().grip)
    f.scripts.OnSizeChanged(f, 960)
    eq(D.narrow, false, "wide")
    eq(P().right:IsShown(), true, "back")
    eq(D.IsNarrow(899), true, "under 900")
    eq(D.IsNarrow(900), false, "900 is wide enough")
    AetherGuideDB.panels.dashboardWidth = nil
    D:Hide()
end)

test("the pill: your way to 60, characters with a count", function()
    eq(D.LevelProgress(1, 0, 400), 0, "level 1")
    eq(D.LevelProgress(60, 0, 0), 100, "60")
    local mid = D.LevelProgress(30, 0, nil)
    assert(mid > 10 and mid < 50, "by experience: " .. mid)
    AetherGuideDB.characters = { ["A-Testrealm"] = { name = "A", level = 10 }, ["B-Testrealm"] = { name = "B", level = 20 } }
    local pace = Engine.Pace.TimeToLevelText
    Engine.Pace.TimeToLevelText = function(_, target) return ("about 37h 5m to %d"):format(target) end
    D:Show()
    assert(P().charactersButton.label:GetText():find("Characters", 1, true), "Characters")
    eq(P().charactersButton.badge >= 2, true, "how many")
    eq(P().eta:GetText(), "about 37h 5m to 60", "time to 60")
    eq(P().eta:IsShown(), true, "shown")
    assert(P().levelBar.pct ~= nil, "the bar")
    Engine.Pace.TimeToLevelText = function() return nil end
    D:Refresh()
    eq(P().eta:IsShown(), false, "no pace yet: only the bar")
    Engine.Pace.TimeToLevelText = pace
    AetherGuideDB.characters = {}
    D:Hide()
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
        for _, r in ipairs(P().home.picks) do
            if r:IsShown() then r.scripts.OnEnter(r); r.hide.scripts.OnEnter(r.hide); r.hide.scripts.OnLeave(r.hide); r.btn.scripts.OnEnter(r.btn) end
        end
        for _, c in ipairs(P().home.chips) do if c:IsShown() then c.scripts.OnEnter(c) end end
        for _, b in ipairs(P().home.lengths) do b.scripts.OnEnter(b) end
        P().rightToggle.scripts.OnEnter(P().rightToggle)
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
    for _, q in ipairs({ "a", "westfall", "deadmines", "elwynn", "gryan", "" }) do D:SetQuery(q); UI.runTimers(1); HoverAll() end
    -- Every session length, every settings search, narrow and wide.
    for _, s in ipairs(D.SESSIONS) do D:SetSession(s.id); HoverAll() end
    D:SetSession("1h")
    D:SetView("settings")
    for _, q in ipairs({ "a", "arrow", "quests", "zz", "" }) do D:SetSettingsQuery(q) end
    for _ = 1, 3 do P().settings.scripts.OnMouseWheel(P().settings, -1) end
    D:ApplyLayout(760); D:ToggleRight(); D:SetView("foryou"); HoverAll(); D:ApplyLayout(960)
    UI.fire("PLAYER_MONEY"); UI.fire("BAG_UPDATE_DELAYED"); UI.fire("UPDATE_INVENTORY_DURABILITY"); UI.fire("PLAYER_XP_UPDATE")
    UI.fire("PLAYER_REGEN_DISABLED")
    UI.runTimers(3)
    Engine:FireEvent("GLASS_THEME_APPLIED")
    Engine:FireEvent("STEP_CHANGED")
    Engine:SetSetting("compact", false)
    D:Hide(); D:Show()
    eq(D:View(), "foryou", "opens on For you again")
    D:Hide()
end)

test("Dashboard 2.0: the top shows what you're doing, how far, and what to do next", function()
    D:Show()
    local c = P().current
    local a = D.activity
    eq(a.kind, "guide", "on a guide")
    eq(c.title:GetText(), "Westfall", "its name")
    eq(c.bar:IsShown(), true, "a progress bar")
    eq(c.bar.pct, a.pct, "how far")
    eq(D.homePanels[1], "now", "first on the home")
    local labels = {}
    for _, b in ipairs(c.actions) do if b:IsShown() then labels[#labels + 1] = b.label:GetText() end end
    eq(table.concat(labels, ","), "Goals,Timeline,Your character", "what to do next")
    local ran
    local real = Engine.slashCommands.timeline.fn
    Engine.slashCommands.timeline.fn = function() ran = true end
    Click(c.actions[2])
    Engine.slashCommands.timeline.fn = real
    eq(ran, true, "an action runs its command")
    D:Hide()
end)

test("Dashboard 2.0: in a dungeon the top is its plan", function()
    local oldIn, oldInfo = IsInInstance, GetInstanceInfo
    IsInInstance = function() return true, "party" end
    GetInstanceInfo = function() return "The Deadmines", "party" end
    D:Show()
    local c = P().current
    eq(D.activity.kind, "dungeon", "dungeon")
    eq(c.title:GetText(), "In The Deadmines", "where")
    eq(c.actions[1].label:GetText(), "Dungeon plan", "its plan first")
    eq(c.line:GetText(), "Guide: Westfall", "the guide you're on under it")
    D:Hide()
    IsInInstance, GetInstanceInfo = oldIn, oldInfo
    eq(D.Activity(22, false).kind, "guide", "outside again")
end)

test("Dashboard 2.0: at 60 the top is the path at 60", function()
    level = 60
    local a = D.Activity(60, false)
    eq(a.kind, "endgame", "endgame")
    eq(a.actions[1].label, "Path at 60", "/ag at60 first")
    assert(a.line and a.line ~= "", "the next thing on the path")
    level = 22
    eq(D.Activity(22, false).kind, "guide", "back to leveling")
end)

test("Dashboard 2.0: with no guide, start the first pick", function()
    local id = AetherGuideCharDB.activeGuideId
    AetherGuideCharDB.activeGuideId = nil
    local a = D.Activity(22, false)
    eq(a.kind, "start", "start")
    eq(a.actions[1].id, "pick1", "the first pick")
    AetherGuideCharDB.activeGuideId = id
end)

test("dashboard widgets: hide and move the home's panels, saved per character", function()
    D:Show()
    local home = P().home
    eq(home.customize:IsShown(), true, "Customize on the home")
    Click(home.customize)
    eq(D:View(), "settings", "it opens the settings")
    eq(D.settingsSection, "panels", "on Dashboard panels")
    local v = P().settings
    local function Row(id)
        for _, r in ipairs(v.rows) do if r:IsShown() and r.spec and r.spec.panel == id then return r end end
    end
    local picks = assert(Row("picks"), "a row for the picks")
    eq(picks.switch.on, true, "shown")
    Click(picks.switch)
    eq(AetherGuideCharDB.dashPanels ~= nil, true, "saved for this character")
    local shelf = assert(Row("shelf"), "the shelf")
    eq(shelf.up:IsShown(), true, "can go up")
    Click(shelf.up)
    D:SetView("foryou")
    eq(home.head:IsShown(), false, "no picks")
    eq(#D.picks, 0, "and the keys 1-4 have nothing to start")
    local order = table.concat(D.homePanels, ",")
    assert(not order:find("picks", 1, true), order)
    local iNow, iShelf
    for i, id in ipairs(D.homePanels) do if id == "now" then iNow = i elseif id == "shelf" then iShelf = i end end
    assert(iShelf and iNow and iShelf > iNow, order)
    D:OpenSettings("panels")
    local back
    for _, r in ipairs(v.rows) do if r:IsShown() and r.spec and r.spec.id == "panel:reset" then back = r end end
    Click(assert(back, "Put back").action)
    eq(AetherGuideCharDB.dashPanels, nil, "back as it was")
    D:SetView("foryou")
    eq(home.head:IsShown(), true, "picks again")
    D:Hide()
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

test("a broken card in the 5-second refresh is reported, not thrown", function()
    D:Show()
    local f = _G.AetherGuideDashboard
    local was = D.RefreshRight
    D.RefreshRight = function() error("broken card") end
    local ok = pcall(f.scripts.OnUpdate, f, 6)
    D.RefreshRight = was
    eq(ok, true, "no error out of OnUpdate")
    local last = Engine.errorLog[#Engine.errorLog]
    eq(last and last.where, "dashboard refresh", "reported")
    table.remove(Engine.errorLog)
end)

test("guide rows carry the Checked and Played badges from GuideChecks.lua", function()
    local old = Engine.guideChecks
    Engine.guideChecks = { checked = { a = true, b = true }, played = { b = "2026-12-10" } }
    eq(D.BadgeOf({ id = "a" }), "Checked", "checked")
    eq(D.BadgeOf({ id = "b" }), "Played", "played wins")
    eq(D.BadgeOf({ id = "c" }), nil, "neither")
    Engine.guideChecks = old
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
