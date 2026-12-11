-- 8.1 phase 18 (ClassTimeline.lua): the ability unlock timeline and the
-- class quest preparation center.
-- Run from the repo root: lua5.1 tests/class_timeline_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua", "PackData.lua",
    "Panels.lua", "CharacterGrowth.lua", "Talents.lua", "PerCharacter.lua", "TalentOrder.lua", "ClassAdvice.lua", "ClassCards.lua",
    "AbilityCenter.lua", "ClassAcademy.lua", "ClassAcademyLessons.lua", "ClassTimeline.lua", "TalentPlanner.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local CT, CA = E.ClassTimeline, E.ClassAcademy
print("AetherGuide class timeline")

AetherGuideCharDB = AetherGuideCharDB or {}
H.player.class, H.player.level = "WARRIOR", 22

local shown = {}
E.CharacterHub.Show = function(key, title, lines) shown = { key = key, title = title, lines = lines } end
local function Texts()
    local out = {}
    for _, l in ipairs(shown.lines or {}) do out[#out + 1] = (type(l) == "table" and l.text or l):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    return table.concat(out, "\n")
end
local function Run(rest) E.slashCommands.academy.fn(rest); return Texts() end

local known = {}
function IsPlayerSpell(id) return known[id] == true end

local SPELLS = { ["Charge"] = { 100, 4 }, ["Cleave"] = { 845, 20 }, ["Execute"] = { 5308, 24 }, ["Slam"] = { 1464, 30 },
    ["Mortal Strike"] = { 12294, 40, 1 }, ["Shield Slam"] = { 23922, 40, 1 }, ["Whirlwind"] = { 1680, 36 } }

test("rows: by level, known from the game, talents and your build, trainer extras", function()
    local rows, extra = CT.BuildRows(SPELLS, {
        known = function(name) return name == "Charge" end,
        inBuild = { ["Mortal Strike"] = true }, onCard = { Execute = true },
        trainer = { [24] = { "Execute", "Rend (Rank 3)", "Battle Shout (Rank 3)" }, [20] = { "Cleave" } } })
    eq(rows[1].name, "Charge"); eq(rows[1].known, true)
    eq(rows[#rows].level, 40)
    eq(extra[24], 2, "two other entries at 24"); eq(extra[20], nil, "Cleave is on the cards")
    local waiting, nextRow = CT.Split(rows, 22)
    eq(#waiting, 1); eq(waiting[1].name, "Cleave")
    eq(nextRow.name, "Execute")
    local _, n2 = CT.Split(rows, 36)
    eq(n2.name, "Mortal Strike", "a talent your build takes counts, Shield Slam doesn't")
end)

test("/ag academy timeline: waiting, next and the levels ahead", function()
    local t = Run("timeline")
    assert(t:find("comes with the Dungeons and classes pack", 1, true), "no pack: " .. t)
    E:RegisterPackData("classCards", { WARRIOR = { spells = SPELLS,
        rotations = { { spec = "arms", lo = 20, hi = 60, lines = {}, spells = { "Execute", "Mortal Strike" } } } } })
    known[100] = true
    t = Run("timeline")
    assert(t:find("Waiting at your trainer now", 1, true) and t:find("Cleave", 1, true), t)
    assert(t:find("Next: Execute (on a rotation card) at level 24.", 1, true), t)
    assert(t:find("Levels 23 to 32", 1, true) and t:find("Level 30: Slam", 1, true), t)
    assert(not t:find("Level 36", 1, true), "past the window")
    t = Run("timeline all")
    assert(t:find("Level 4: Charge (known)", 1, true), t)
    assert(t:find("Mortal Strike (talent, not in your build, on a rotation card)", 1, true), t)
    local items = CA.HomeItems()
    local found
    for _, i in ipairs(items) do if i.text:find("At your trainer: Cleave", 1, true) then found = true end end
    assert(found, "the dashboard line")
end)

-- Class quests: one guide with a ready quest, one in your log, one later,
-- one after another quest, one done and one for another race.
local function Guide()
    return { id = "pack_dc_class_warrior_alliance", kind = "class", class = "WARRIOR", faction = "Alliance", title = "Warrior",
        talentBuilds = { { id = "arms", name = "Arms", picks = {} } },
        steps = {
            { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 40, y = 60, class = "WARRIOR", minLevel = 10 },
            { action = "COMPLETE", questId = 1, objective = "Elunite Ore", objectiveType = "item", zoneMapId = 1439, x = 30, y = 40, class = "WARRIOR" },
            { action = "TURNIN", questId = 1, zoneMapId = 1453, x = 70, y = 50, class = "WARRIOR", dungeon = "The Stockade" },
            { action = "ACCEPT", questId = 2, zoneMapId = 1429, x = 41, y = 61, class = "WARRIOR" },
            { action = "ACCEPT", questId = 3, zoneMapId = 1429, x = 42, y = 62, class = "WARRIOR", minLevel = 26 },
            { action = "ACCEPT", questId = 4, zoneMapId = 1429, x = 43, y = 63, class = "WARRIOR", pre = { 9 } },
            { action = "ACCEPT", questId = 5, zoneMapId = 1429, x = 44, y = 64, class = "WARRIOR" },
            { action = "ACCEPT", questId = 6, zoneMapId = 1429, x = 45, y = 65, class = "WARRIOR", race = "Dwarf" },
            { action = "ACCEPT", questId = 7, zoneMapId = 1429, x = 45, y = 65, class = "WARRIOR", minLevel = 50 },
        } }
end

test("chains: statuses, needs and order", function()
    local done = { [5] = true }
    local list = CT.ChainsFrom({ Guide() }, {
        applies = function(s) return s.race ~= "Dwarf" end,
        done = function(q) return done[q] == true end,
        onQuest = function(q) return q == 2 end, level = 22 })
    local ids = {}
    for i, c in ipairs(list) do ids[i] = c.id .. ":" .. c.status end
    eq(table.concat(ids, ","), "2:active,1:ready,3:later,7:later,4:blocked")
    eq(list[2].items[1], "Elunite Ore"); eq(list[2].dungeon, "The Stockade"); eq(#list[2].zones, 3)
end)

test("/ag academy quests: what each needs, how to get there, click to follow", function()
    E:RegisterGuide(Guide())
    H.completedQuests[5] = true
    H.player.race = "Human"
    local t = Run("quests")
    assert(t:find("you can take it now", 1, true), t)
    assert(t:find("Collect: Elunite Ore.", 1, true), t)
    assert(t:find("Part of it is inside The Stockade: bring a group.", 1, true), t)
    assert(t:find("from level 26", 1, true), t)
    assert(not t:find("from level 50", 1, true), "far later quests wait")
    assert(t:find("after another quest", 1, true) and t:find("Needs: first:", 1, true), t)
    assert(t:find("Getting there (Estimated):", 1, true), "a travel estimate: " .. t)
    local picked
    local real = E.SelectGuide
    E.SelectGuide = function(_, id, idx) picked = id .. "#" .. idx end
    for _, l in ipairs(shown.lines) do if type(l) == "table" and l.onClick then l.onClick(l); break end end
    E.SelectGuide = real
    assert(picked and picked:find("pack_dc_class_warrior_alliance#", 1, true), "follows the class guide")
    local found
    for _, i in ipairs(CA.HomeItems()) do if i.text:find("Class quest: ", 1, true) then found = true end end
    assert(found, "the dashboard line")
end)

H.done()
