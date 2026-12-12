-- 9.0 (9115): the guide test fixture library (tests/fixtures/cases.lua).
-- Every case is documented, applies cleanly, does what its doc says, and
-- puts everything back.
-- Run from the repo root: lua5.1 tests/fixture_library_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "TalentOrder.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local Cases = dofile("tests/fixtures/cases.lua")
print("AetherGuide test fixture library")

test("every case has an id, a kind and a doc", function()
    local kinds = { character = 0, quest = 0, client = 0 }
    for _, c in ipairs(Cases.list) do
        assert(type(c.id) == "string" and c.id:match("^[%l%d_]+$"), "id " .. tostring(c.id))
        assert(kinds[c.kind], c.id .. ": kind " .. tostring(c.kind))
        kinds[c.kind] = kinds[c.kind] + 1
        assert(type(c.doc) == "string" and #c.doc >= 40, c.id .. ": a doc of a sentence or two")
        assert(type(c.apply) == "function", c.id .. ": apply")
    end
    for kind, n in pairs(kinds) do assert(n >= 2, "at least two " .. kind .. " cases") end
end)

test("character cases: faction, class and level as their docs say", function()
    local horde = at("ACCEPT", { questId = 1, faction = "Horde" })
    local shaman = at("ACCEPT", { questId = 2, class = "SHAMAN" })
    local undo = Cases.apply("horde_orc_shaman_30", H)
    eq(UnitLevel("player"), 30, "level")
    eq(Engine:IsStepApplicable(horde), true, "Horde step")
    eq(Engine:IsStepApplicable(shaman), true, "shaman step")
    undo()
    eq(Engine:IsStepApplicable(horde), false, "back to the Alliance warrior")
    eq(UnitLevel("player"), 10, "and level 10")
end)

test("quest cases: the quest's state as their docs say", function()
    local q = Cases.QUEST
    local undo = Cases.apply("quest_in_log", H)
    eq(C_QuestLog.IsOnQuest(q), true, "in the log")
    eq(Engine:IsQuestDone(q), false, "not done")
    undo()
    undo = Cases.apply("quest_done", H)
    eq(Engine:IsQuestDone(q), true, "done")
    undo()
    eq(C_QuestLog.IsOnQuest(q), false, "put back")
end)

test("client cases: secret values, the closed combat log and the talent systems", function()
    local undo = Cases.apply("forever_secret_values", H)
    eq(Engine.Plain(Cases.SECRET), nil, "a secret value reads as nil")
    eq(Engine.EventClosed("COMBAT_LOG_EVENT_UNFILTERED"), true, "the combat log is closed")
    eq(Engine:Can("combatLog"), false, "no combat log")
    undo()
    undo = Cases.apply("no_secret_values", H)
    eq(Engine.EventClosed("COMBAT_LOG_EVENT_UNFILTERED"), false, "open on an older build")
    undo()
    undo = Cases.apply("trait_talents", H)
    local talents = Engine.TalentOrder.TraitTalents()
    eq(#talents, 2, "two nodes")
    eq(talents[1].name .. " " .. talents[1].rank, "Improved Fireball 2", "names and ranks from the nodes")
    eq(Engine:Can("traitTalents"), true, "the newer talent system")
    undo()
    undo = Cases.apply("no_talent_system", H)
    eq(Engine:Can("traitTalents") or Engine:Can("classicTalents"), false, "neither")
    undo()
    undo = Cases.apply("no_tts", H)
    eq(Engine:Can("tts"), false, "no speech")
    undo()
end)

H.done()
