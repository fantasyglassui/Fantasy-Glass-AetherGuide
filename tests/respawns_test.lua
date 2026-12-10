-- Respawn timers learned in game (Respawns.lua).
-- Run from the repo root: lua5.1 tests/respawns_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Respawns.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local RS = Engine.Respawns
print("Respawn timers")

Engine.GuidanceData = { zoneLevels = {}, questMobs = { [7] = { 6 } } }
Engine.ReferenceWorld.npcs = { [6] = { name = "Kobold Vermin", spawns = "" } }
local here = { cont = 0, x = 100, y = 100 }
local function guid(npc, n) return ("Creature-0-1-2-3-%d-%08X"):format(npc, n) end

test("GUIDs give the NPC id", function()
    eq(Engine.Guidance.NpcId(guid(6, 1)), 6, "creature")
    eq(Engine.Guidance.NpcId("Player-1-0000"), nil, "player")
end)

test("a new one near a kill is a sample; old ones and far ones aren't", function()
    assert(RS:Killed(guid(6, 1), 0, here), "kill noted")
    eq(RS:Killed(guid(99, 1), 0, here), false, "not a quest monster")
    eq(RS:Saw(guid(6, 2), 5, here), nil, "too soon: it was already there")
    eq(RS:Saw(guid(6, 3), 200, { cont = 0, x = 500, y = 500 }), nil, "too far away")
    eq(RS:Saw(guid(6, 4), 300, here), 300, "five minutes")
    eq(RS:Saw(guid(6, 4), 400, here), nil, "the same one again")
end)

test("the usual time shows after three samples", function()
    eq(RS:Time(6), nil, "one sample isn't enough")
    RS:Killed(guid(6, 10), 1000, here); RS:Saw(guid(6, 11), 1290, here)
    RS:Killed(guid(6, 12), 2000, here); RS:Saw(guid(6, 13), 2320, here)
    local t, n = RS:Time(6)
    eq(t, 300, "median"); eq(n, 3, "samples")
    local found
    for _, l in ipairs(Engine:GetNoteLines(H.at("COMPLETE", { questId = 7 }), nil, 1)) do if l:find("come back") then found = l end end
    assert(found and found:find("Kobold Vermin") and found:find("5 min"), tostring(found))
end)

test("the combat log and nameplates feed it", function()
    CombatLogGetCurrentEventInfo = function() return 0, "PARTY_KILL", false, "Player-1", "Me", 0, 0, guid(6, 20) end
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    eq(RS.pending[#RS.pending].npc, 6, "kill from the log")
    UnitExists = function() return true end
    UnitIsDead = function() return false end
    UnitGUID = function() return guid(6, 21) end
    fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
end)

test("time since the last kill, for quests that want one kind of monster", function()
    for i = #RS.pending, 1, -1 do table.remove(RS.pending, i) end
    local realNow = Engine.Guidance.Now
    Engine.Guidance.Now = function() return 5000 end
    RS:Killed(guid(6, 40), 4880, here)
    local npc, ago = RS:LastKill({ 6 })
    eq(npc, 6, "npc"); eq(ago, 120, "two minutes ago")
    local found
    for _, l in ipairs(Engine:GetNoteLines(H.at("COMPLETE", { questId = 7 }), nil, 1)) do if l:find("Last one killed") then found = l end end
    assert(found and found:find("killed 2 min ago; back in about 3 min"), tostring(found))
    Engine.GuidanceData.questMobs[8] = { 1, 2, 3 }
    RS:Killed(guid(6, 41), 4990, here)
    found = nil
    for _, l in ipairs(Engine:GetNoteLines(H.at("COMPLETE", { questId = 8 }), nil, 1)) do if l:find("Last one killed") then found = l end end
    eq(found, nil, "a quest for many kinds of monster: no line")
    Engine:SetSetting("spawnSince", false)
    found = nil
    for _, l in ipairs(Engine:GetNoteLines(H.at("COMPLETE", { questId = 7 }), nil, 1)) do if l:find("Last one killed") then found = l end end
    eq(found, nil, "setting off")
    Engine:SetSetting("spawnSince", true)
    Engine.Guidance.Now = realNow
end)

H.done()
