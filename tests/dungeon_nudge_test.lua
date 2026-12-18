-- 9.0 feature 9: dungeon nudges in the campaign (DungeonNudge.lua). When
-- your level fits a dungeon and two or more quests in your log are for it,
-- Today offers its guide once per dungeon per character ("Open the dungeon
-- guide" loads the pack only then, out of combat; "Not now" is remembered).
-- On the tracker, one quiet line only in that dungeon's zone or inside it.
-- The guide you're on never changes by itself.
-- Run from the repo root: lua5.1 tests/dungeon_nudge_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: dungeon nudges")

local level = 18
function UnitLevel() return level end
function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C, DN = E.ConceptA, E.DungeonNudge

-- The quest log: questID rows (a header first, as the game has them).
local log = {}
C_QuestLog.GetNumQuestLogEntries = function() return #log + 1 end
C_QuestLog.GetInfo = function(i)
    if i == 1 then return { isHeader = true, title = "Westfall" } end
    local q = log[i - 1]
    return q and { questID = q, isHeader = false } or nil
end
C_QuestLog.IsOnQuest = function(q) for _, x in ipairs(log) do if x == q then return true end end return false end

-- The campaign's dungeon quest guide for The Deadmines (the same quests and
-- marks as the campaign's generated one), and a leveling guide you're on.
E:RegisterGuide({ id = "test_dungeon_deadmines", title = "The Deadmines quests", category = "Dungeon quests",
    faction = "Alliance", minLevel = 14, maxLevel = 24, steps = {
        { action = "ACCEPT", questId = 166, zoneMapId = 1436, x = 56.3, y = 47.5, dungeon = "The Deadmines", note = "Accept The Defias Brotherhood." },
        { action = "ACCEPT", questId = 2040, zoneMapId = 1453, x = 62.6, y = 34.1, dungeon = "The Deadmines", note = "Accept Underground Assault." },
        { action = "ACCEPT", questId = 373, zoneMapId = 1436, x = 42.5, y = 71.7, dungeon = "The Deadmines", note = "Loot An Unsent Letter." },
    } })
E:RegisterGuide({ id = "test_westfall", title = "Westfall (14-20)", faction = "Alliance", minLevel = 14, maxLevel = 20, steps = {
    { action = "ACCEPT", questId = 9001, zoneMapId = 1436, x = 50, y = 50, note = "Step one." },
    { action = "ACCEPT", questId = 9002, zoneMapId = 1436, x = 51, y = 50, note = "Step two." },
} })
E:SelectGuide("test_westfall")
local function Active() local _, _, g = E:GetActiveStep(); return g and g.id end

local function Today()
    local s, i, g = C:Active()
    return C:GlassToday(g, i, s)
end
local function Nudge(cards)
    for _, c in ipairs(cards) do if c.key == "dungeonReady" then return c end end
end
local function Reset() AetherGuideCharDB.dungeonNudges = nil; DN.ClearLine() end

local loads = 0
local ensure = E.EnsureGuideLoaded
E.EnsureGuideLoaded = function(self, id) loads = loads + 1; return ensure(self, id) end

test("the dungeons come from the walkthrough catalog: level range, one per instance", function()
    local dm
    for _, d in ipairs(DN.Dungeons()) do if d.iid == 36 then dm = d end end
    assert(dm, "The Deadmines")
    eq(dm.name, "The Deadmines", "name")
    eq(dm.minLevel, 16, "from"); eq(dm.maxLevel, 21, "to")
    local dire = 0
    for _, d in ipairs(DN.Dungeons()) do if d.iid == 429 then dire = dire + 1 end end
    eq(dire, 1, "Dire Maul once")
end)

test("two quests in your log at a level that fits: the card, with the quests", function()
    Reset(); level = 18; log = { 166, 2040, 9001 }
    local card = Nudge(Today())
    assert(card, "a card")
    eq(card.title, "Ready for The Deadmines", "title")
    eq(card.lines[1], "You have 2 quests for it (level 16-21).", "count and range")
    eq(#card.lines, 3, "the two quests listed")
    eq(card.actions[1].label, "Open the dungeon guide", "open")
    eq(card.actions[2].label, "Not now", "not now")
    eq(card.actions[1].primary, nil, "Continue guide stays the one blue action")
    eq(loads, 0, "showing the card loads nothing")
end)

test("level must fit", function()
    Reset(); log = { 166, 2040 }
    level = 15; eq(Nudge(Today()), nil, "too low")
    level = 22; eq(Nudge(Today()), nil, "outgrown")
    level = 16; assert(Nudge(Today()), "the first level of the range")
    level = 18
end)

test("one quest is not enough", function()
    Reset(); log = { 166, 9001 }
    eq(Nudge(Today()), nil, "one")
    eq(#DN.Candidates(DN.Dungeons(), 18, DN.Index(), { [166] = true, [2040] = true, [373] = true }), 1, "three is")
end)

test("Not now is remembered: never offered again for that dungeon on this character", function()
    Reset(); log = { 166, 2040 }
    local card = Nudge(Today())
    card.actions[2].run()
    eq(AetherGuideCharDB.dungeonNudges[36].state, "later", "remembered")
    eq(Nudge(Today()), nil, "gone")
    log = { 166, 2040, 373 }
    eq(Nudge(Today()), nil, "still gone with a third quest")
    eq(loads, 0, "Not now loads nothing")
end)

test("Open the dungeon guide: out of combat only, loads the pack on the click, the guide you're on stays", function()
    Reset(); log = { 166, 2040 }
    local card = Nudge(Today())
    local opened
    local DI = E.DungeonIntel
    local realOpen = DI.Open
    DI.Open = function(page) opened = page end
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    card.actions[1].run()
    eq(loads, 0, "nothing loaded in a fight")
    eq(opened, nil, "nothing opened in a fight")
    assert(Nudge(Today()), "still offered after the fight")
    InCombatLockdown = combat
    card.actions[1].run()
    eq(loads, 1, "the pack loads on the click")
    eq(opened, "instance:36", "the dungeon's page")
    eq(Active(), "test_westfall", "the active guide is unchanged")
    eq(Nudge(Today()), nil, "offered once")
    DI.Open = realOpen
end)

test("once per dungeon: another dungeon can still be offered", function()
    Reset(); level = 20; log = { 166, 2040 }
    AetherGuideCharDB.dungeonNudges = { [36] = { state = "opened", at = 1 } }
    eq(Nudge(Today()), nil, "Deadmines answered")
    E:RegisterGuide({ id = "test_dungeon_wc", title = "Wailing Caverns quests", category = "Dungeon quests", faction = "Alliance",
        minLevel = 13, maxLevel = 26, steps = {
            { action = "ACCEPT", questId = 1487, zoneMapId = 1413, x = 46, y = 35.7, dungeon = "Wailing Caverns", note = "a" },
            { action = "ACCEPT", questId = 959, zoneMapId = 1413, x = 63.1, y = 37.6, groupSize = 5, note = "b" },
        } })
    log = { 166, 2040, 1487, 959 }
    local card = Nudge(Today())
    eq(card and card.title, "Ready for Wailing Caverns", "the next dungeon")
end)

test("10-501: before the dungeon pack loads, the catalog's entrance map shows the line at the entrance", function()
    Reset(); level = 18; log = { 166, 2040 }
    IsInInstance = function() return false, "none" end
    local savedBest = C_Map.GetBestMapForUnit
    local dm
    for _, d in ipairs(DN.Dungeons()) do if d.iid == 36 then dm = d end end
    assert(dm and dm.guide == nil, "not loaded: from the catalog")
    eq(dm.entranceMap, 1436, "the catalog's entrance map")
    C_Map.GetBestMapForUnit = function() return 1436 end
    DN.ClearLine()
    eq(DN:TrackerLine(), "2 quests in your log are for The Deadmines.", "at the entrance, pack not loaded")
    C_Map.GetBestMapForUnit = function() return 1429 end
    DN.ClearLine()
    eq(DN:TrackerLine(), nil, "another zone")
    -- Every walkthrough in the catalog with an instance has its entrance map.
    local missing = {}
    for id, g in pairs(E.AdaptiveCatalog) do
        if g.kind == "walkthrough" and g.instanceId and not tonumber(g.entranceMap) then missing[#missing + 1] = id end
    end
    eq(#missing, 0, "catalog walkthroughs without an entrance map: " .. table.concat(missing, ", "))
    C_Map.GetBestMapForUnit = savedBest
end)

test("the tracker: one quiet line only in the dungeon's zone or inside it, not after Not now", function()
    Reset(); level = 18; log = { 166, 2040 }
    local where = { inside = false, iid = nil }
    IsInInstance = function() return where.inside, where.inside and "party" or "none" end
    GetInstanceInfo = function() return "The Deadmines", "party", 1, "Normal", 5, 0, false, where.iid end
    eq(DN:TrackerLine(), nil, "elsewhere: no line")
    -- A loaded walkthrough knows its entrance's map.
    E:RegisterGuide({ id = "test_wt_deadmines", title = "The Deadmines walkthrough", kind = "walkthrough", faction = "Both",
        dungeon = "The Deadmines", instanceId = 36, minLevel = 16, maxLevel = 21,
        entrance = { zoneMapId = 1436, x = 42.5, y = 71.7 },
        steps = { { action = "TRAVEL", zoneMapId = 1436, x = 42.5, y = 71.7, note = "To the door." } } })
    C_Map.GetBestMapForUnit = function() return 1436 end
    DN.ClearLine()
    eq(DN:TrackerLine(), "2 quests in your log are for The Deadmines.", "at the entrance's zone")
    C_Map.GetBestMapForUnit = function() return 1429 end
    DN.ClearLine()
    eq(DN:TrackerLine(), nil, "another zone")
    where.inside, where.iid = true, 36
    DN.ClearLine()
    eq(DN:TrackerLine(), "2 quests in your log are for The Deadmines.", "inside")
    local found = false
    for _, fn in ipairs(E.TrackerQuietLines or {}) do if fn() then found = true end end
    eq(found, true, "the Glass tracker's quiet lines have it")
    DN.Mark(36, "later")
    DN.ClearLine()
    eq(DN:TrackerLine(), nil, "quiet after Not now")
    where.inside = false
    eq(Active(), "test_westfall", "the guide you're on is unchanged")
end)

test("the setting turns it off", function()
    Reset(); log = { 166, 2040 }
    E:SetSetting("dungeonReadyCard", false)
    eq(Nudge(Today()), nil, "no card")
    E:SetSetting("dungeonReadyCard", true)
    assert(Nudge(Today()), "back")
end)

test("bounded saved data: at most KEEP dungeons, a rule in HistoryBounds", function()
    local store = {}
    for i = 1, DN.KEEP + 10 do store[i] = { state = "later", at = i } end
    DN.Trim(store)
    local n = 0
    for _ in pairs(store) do n = n + 1 end
    eq(n, DN.KEEP, "capped")
    eq(store[1], nil, "the oldest went"); assert(store[DN.KEEP + 10], "the newest stays")
    local rule
    for _, r in ipairs(E.HistoryBounds.RULES) do if r.path == "dungeonNudges" then rule = r end end
    assert(rule and rule.scope == "char" and rule.cap >= DN.KEEP, "a rule")
    assert(E.SavedShapes.character.dungeonNudges, "a saved shape")
end)

test("no errors while drawing", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
