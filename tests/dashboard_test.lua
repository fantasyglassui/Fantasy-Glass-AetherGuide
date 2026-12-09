-- The dashboard (4.0): the tracker's gear opens it; you're on, this session,
-- quick switches, and the Guides, Characters and Settings tabs.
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
    minLevel = 23, maxLevel = 30, steps = { { action = "ACCEPT", questId = 5, zoneMapId = 1431, x = 70, y = 70, note = "Darkshire." } } }
local darkshore = { id = "dash_darkshore", title = "Darkshore", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 12, maxLevel = 20, steps = { { action = "ACCEPT", questId = 6, zoneMapId = 1439, x = 36, y = 44 } } }
local stv = { id = "dash_stv", title = "Stranglethorn Vale", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 30, maxLevel = 40, steps = { { action = "ACCEPT", questId = 7, zoneMapId = 1434, x = 27, y = 77 } } }
local horde = { id = "dash_barrens", title = "The Barrens", category = "Complete Campaign (12-60)", faction = "Horde",
    minLevel = 12, maxLevel = 25, steps = { { action = "ACCEPT", questId = 8, zoneMapId = 1413, x = 50, y = 50 } } }
for _, g in ipairs({ westfall, duskwood, darkshore, stv, horde }) do Engine:RegisterGuide(g) end
Engine:SelectGuide(westfall.id, 1)
AetherGuideCharDB.guideProgress[darkshore.id] = 2 -- finished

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

test("/ag dashboard opens it; Escape closes it; the pill says who you are", function()
    Engine.slashCommands.dashboard.fn("", "dashboard")
    eq(D:IsShown(), true, "open")
    local found = false
    for _, n in ipairs(UISpecialFrames) do if n == "AetherGuideDashboard" then found = true end end
    eq(found, true, "Escape closes it")
    eq(D.Parts().who:GetText(), "Thalwyn, level 22 Night Elf Hunter", "who")
end)

test("it remembers the last tab", function()
    D:SetTab("characters")
    D:Hide(); D:Show()
    eq(D:Tab(), "characters", "tab kept")
    local P = D.Parts()
    eq(P.characters:IsShown(), true, "characters shown")
    eq(P.guides:IsShown(), false, "guides hidden")
    D:SetTab("guides")
end)

test("you're on: the guide, the step, the next step and Carry on", function()
    D:Show()
    local c = D.Parts().current
    eq(c.title:GetText(), "Westfall", "guide")
    eq(c.step:GetText(), "Step 1 of 3", "step")
    eq(c.next:GetText(), "Next: Accept The Defias Brotherhood from Gryan Stoutmantle.", "next step")
    c.go.scripts.OnClick(c.go)
    eq(D:IsShown(), false, "Carry on closes it")
end)

test("this session: only the numbers the engine keeps", function()
    local labels = {}
    for _, s in ipairs(D.SessionStats()) do labels[s.label] = s.value end
    assert(labels["experience an hour"], "xp an hour")
    assert(labels["played today"], "played today")
    eq(labels["quests handed in"], "0", "quests")
    eq(labels["talent points to spend"], "3", "talent points")
    local talents = Engine.Talents
    Engine.Talents = nil
    labels = {}
    for _, s in ipairs(D.SessionStats()) do labels[s.label] = true end
    eq(labels["talent points to spend"], nil, "left out without Talents")
    Engine.Talents = talents
end)

test("quick settings flip the real settings", function()
    D:Show()
    local rows = D.Parts().quick.rows
    eq(#rows, 4, "four switches")
    local byLabel = {}
    for _, r in ipairs(rows) do byLabel[r.label:GetText()] = r.switch end
    local compact = byLabel["Compact tracker"]
    AetherGuideDB.compact = false
    compact.scripts.OnClick(compact)
    eq(AetherGuideDB.compact, true, "compact on")
    eq(compact.on, true, "switch shows on")
    compact.scripts.OnClick(compact)
    eq(AetherGuideDB.compact, false, "compact off")
    local fg = byLabel["Use Fantasy Glass UI's colors"]
    local before = Engine:GetSetting("matchFantasyGlass") ~= false
    fg.scripts.OnClick(fg)
    eq(Engine:GetSetting("matchFantasyGlass") ~= false, not before, "fgui flipped")
    fg.scripts.OnClick(fg)
    local auto = byLabel["Take and hand in quests"]
    AetherGuideDB.autoInteract = false
    auto.scripts.OnClick(auto)
    eq(AetherGuideDB.autoInteract, true, "auto quests")
    local arrow = byLabel["Show the arrow"]
    arrow.scripts.OnClick(arrow)
    eq(Engine:GetSetting("arrowShown"), false, "arrow off")
    Engine.ArrowWindow:Sync()
    eq(Engine.ArrowWindow.frame:IsShown(), false, "the arrow window hides")
    arrow.scripts.OnClick(arrow)
    eq(Engine:GetSetting("arrowShown"), true, "back on")
end)

test("catalog categories fall into kinds", function()
    eq(D.KindOf({ category = "Class guides" }), "class", "class")
    eq(D.KindOf({ category = "Dungeon walkthroughs" }), "dungeons", "walkthroughs")
    eq(D.KindOf({ category = "Dungeon quests" }), "dungeons", "dungeon quests")
    eq(D.KindOf({ category = "Gathering routes" }), "professions", "gathering")
    eq(D.KindOf({ category = "Starter Zones (Free)" }), "leveling", "starter")
    eq(D.KindOf({ category = "Hardcore-safe route (12-60)" }), "leveling", "hardcore route")
    eq(D.KindOf({ category = "Zone completionist: Kalimdor" }), "exploring", "completionist")
    eq(D.KindOf({ category = "Endgame pack" }), "endgame", "endgame")
    eq(D.KindOf({ category = "Imported Routes" }), "more", "own routes")
    -- Every category the catalog has goes somewhere other than More.
    for _, g in pairs(Engine.AdaptiveCatalog) do
        assert(D.KindOf(g) ~= "more" or g.category == "Forever extras", "no kind for " .. tostring(g.category))
    end
end)

local function ids(list) local t = {} for _, e in ipairs(list) do t[e.id] = e end return t end

test("for you: your faction and level, not finished, the current guide first", function()
    AetherGuideDB.dashboardKind = "foryou"
    AetherGuideDB.dashboardMine = true
    D:Show()
    local shown = D:Shown()
    eq(shown[1].id, westfall.id, "current first")
    local s = ids(shown)
    assert(s[duskwood.id], "Duskwood fits")
    eq(s[darkshore.id], nil, "Darkshore finished")
    eq(s[stv.id], nil, "Stranglethorn too high")
    eq(s[horde.id], nil, "other faction")
    -- A pack guide for your level shows too, after the ones you have.
    Engine.AdaptiveCatalog = Engine.AdaptiveCatalog or {}
    Engine.AdaptiveCatalog.pack_test_wc = { id = "pack_test_wc", title = "Wailing Caverns", category = "Dungeon walkthroughs",
        faction = "Alliance", minLevel = 17, maxLevel = 24, addon = "AetherGuide_DungeonsAndClasses", unloaded = true }
    D:Show()
    shown = D:Shown()
    s = ids(shown)
    assert(s.pack_test_wc, "a pack guide for your level")
    eq(s.pack_test_wc.owned, false, "marked as a pack")
    local seenPack = false
    for _, e in ipairs(shown) do
        if not e.owned then seenPack = true elseif seenPack then error("a guide you have after a pack guide: " .. e.id) end
    end
    Engine.AdaptiveCatalog.pack_test_wc = nil
end)

test("leveling with and without For my level; states on the cards", function()
    AetherGuideDB.dashboardKind = "leveling"
    AetherGuideDB.dashboardMine = true
    D:Show()
    local s = ids(D:Shown())
    eq(s[stv.id], nil, "too high with the filter")
    assert(s[darkshore.id], "finished but your level")
    local mine = D.Parts().guides.mine
    mine.scripts.OnClick(mine)
    eq(AetherGuideDB.dashboardMine, false, "filter off")
    s = ids(D:Shown())
    assert(s[stv.id], "all levels")
    eq((D.StateOf(s[westfall.id])), "Step 1 of 3", "current step")
    eq((D.StateOf(s[darkshore.id])), "Finished", "finished")
    eq((D.StateOf(s[stv.id])), "Not started", "not started")
    mine.scripts.OnClick(mine)
end)

test("cards: two columns, the current one outlined", function()
    AetherGuideDB.dashboardKind = "leveling"
    D:Show()
    local cards = D.Parts().guides.cards
    eq(cards[1].entry.id, westfall.id, "first card")
    eq(cards[1].current, true, "outlined")
    eq(cards[1].title:GetText(), "Westfall", "title")
    eq(cards[1].levelText:GetText(), "18-25", "levels")
    eq(cards[1].state:GetText(), "Step 1 of 3", "state")
    eq(cards[2].current, false, "others not")
    local x1, x2 = cards[1].points[1][4], cards[2].points[1][4]
    assert(x2 > x1, "second column to the right")
end)

test("kinds have counts; a pack you don't have shows a badge and explains itself", function()
    AetherGuideDB.dashboardKind = "class"
    AetherGuideDB.dashboardMine = true
    D:Show()
    local shown = D:Shown()
    local at
    for i, e in ipairs(shown) do
        assert(not e.class or e.class == "HUNTER", "your class only: " .. e.id)
        if e.id == "pack_dc_class_hunter_alliance" then at = i end
    end
    assert(at, "hunter, alliance")
    eq(shown[at].owned, false, "not installed")
    local card = D.Parts().guides.cards[at]
    eq(card.pack:IsShown(), true, "pack badge")
    local active = AetherGuideCharDB.activeGuideId
    card.scripts.OnClick(card)
    eq(AetherGuideCharDB.activeGuideId, active, "didn't switch")
    eq(D:IsShown(), true, "still open")
    local note = D.Parts().guides.note:GetText()
    assert(note:find("Dungeons and classes pack", 1, true) and note:find("aetherguide.fantasyglassui.com", 1, true), note)
    local chip
    for _, b in ipairs(D.Parts().guides.chips) do if b.kindId == "class" then chip = b end end
    eq(chip.label:GetText(), "Class  " .. #shown, "count on the chip")
end)

test("search: titles at once, quests and zones a moment later", function()
    AetherGuideDB.dashboardKind = "leveling"
    D:Show()
    D:SetQuery("dusk")
    local s = ids(D:Shown())
    assert(s[duskwood.id], "title match")
    eq(s[westfall.id], nil, "no match")
    D:SetQuery("molsen")
    eq(#D:Shown(), 0, "steps not yet")
    UI.runTimers(1)
    s = ids(D:Shown())
    assert(s[westfall.id], "found by a step's note")
    D:SetQuery("")
end)

test("clicking a card picks that guide and closes", function()
    AetherGuideDB.dashboardKind = "leveling"
    AetherGuideDB.dashboardMine = true
    D:Show()
    local card
    for _, c in ipairs(D.Parts().guides.cards) do if c.entry and c.entry.id == duskwood.id then card = c end end
    assert(card, "Duskwood card")
    card.scripts.OnClick(card)
    eq(AetherGuideCharDB.activeGuideId, duskwood.id, "picked")
    eq(D:IsShown(), false, "closed")
    Engine:SelectGuide(westfall.id)
end)

test("characters: from the saved summary", function()
    AetherGuideDB.characters = AetherGuideDB.characters or {}
    AetherGuideDB.characters["Brakka-Testrealm"] = { name = "Brakka", realm = "Testrealm", level = 41, class = "WARRIOR",
        guideTitle = "Stranglethorn Vale", step = 120, steps = 260 }
    D:Show()
    D:SetTab("characters")
    local rows = D.Parts().characters.rows
    eq(rows[1].name:GetText(), "Brakka", "highest level first")
    eq(rows[1].level:GetText(), "Level 41", "level")
    eq(rows[1].guide:GetText(), "Stranglethorn Vale", "guide")
    eq(rows[1].step:GetText(), "Step 120 of 260", "step")
    eq(rows[2].name:GetText(), "Thalwyn", "you")
    eq(rows[2].guide:GetText(), "Westfall", "your guide")
end)

test("settings: a card per section opens the settings window there", function()
    D:Show()
    D:SetTab("settings")
    local cards = D.Parts().settings.cards
    local shown = 0
    for _, c in ipairs(cards) do if c:IsShown() then shown = shown + 1 end end
    eq(shown, #Engine.SETTING_SECTIONS + (Engine.TalentOrder and 1 or 0), "one per section, and the spec card")
    local quests
    for _, c in ipairs(cards) do if c.def and c.def.title == "Quests" then quests = c end end
    quests.scripts.OnClick(quests)
    eq(D:IsShown(), false, "dashboard closed")
    eq(AetherGuideSettingsDialog:IsShown(), true, "settings open")
    eq((Engine:GetShownSettings()), "quests", "on Quests")
    AetherGuideSettingsDialog:Hide()
end)

test("a spec card when the talent order is there", function()
    local opened = false
    Engine.TalentOrder = { Open = function() opened = true end }
    local cards = D.SettingsCards()
    eq(cards[#cards].spec, true, "spec card")
    cards[#cards].click()
    eq(opened, true, "opens it")
    Engine.TalentOrder = nil
    cards = D.SettingsCards()
    eq(cards[#cards].spec, nil, "none without it")
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
