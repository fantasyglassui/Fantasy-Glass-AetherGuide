-- Wandering NPC helper (Wanderers.lua).
-- Run from the repo root: lua5.1 tests/wanderers_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Wanderers.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local WN = Engine.Wanderers
print("Wandering NPC helper")

Engine.GuidanceData = { zoneLevels = {}, wanderers = {
    [464] = { 1433, 10.18, 71.46, { 10.18, 71.46, 12.27, 69.55 }, "Guard Parker", { 129, 130 } },
} }

test("steps for a walking quest giver say where to wait", function()
    local npc = WN:For(H.at("TURNIN", { questId = 129 }))
    eq(npc, 464, "found")
    eq(WN:For(H.at("COMPLETE", { questId = 129 })), nil, "only accept and turn-in steps")
    local found
    for _, l in ipairs(Engine:GetNoteLines(H.at("ACCEPT", { questId = 130 }), nil, 1)) do if l:find("walks around") then found = l end end
    assert(found and found:find("Guard Parker") and found:find("10.2, 71.5"), tostring(found))
end)

test("where you meet them is learned", function()
    UnitGUID = function() return "Creature-0-1-2-3-464-77" end
    player.map, player.x, player.y = 1433, 0.11, 0.70
    fire("GOSSIP_SHOW")
    fire("QUEST_DETAIL")
    local x, y, n = WN:Usual(464, 1433)
    eq(n, 2, "met twice there")
    local found
    for _, l in ipairs(Engine:GetNoteLines(H.at("ACCEPT", { questId = 130 }), nil, 1)) do if l:find("usually meet") then found = l end end
    assert(found and found:find("11.0, 70.0"), tostring(found))
    UnitGUID = function() return "Creature-0-1-2-3-999-1" end
    eq(WN:Met("Creature-0-1-2-3-999-1"), false, "NPCs that don't walk aren't saved")
end)

H.done()
