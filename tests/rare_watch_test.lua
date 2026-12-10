-- Learned rare timers, wanted-drop alerts and guild rare sightings.
-- Run from the repo root: lua5.1 tests/rare_watch_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Rares.lua", "PackData.lua", "RareWatch.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local RW = Engine.RareWatch
print("AetherGuide rare watch")

GetRealmName = function() return "Test" end
strsplit = strsplit or function(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end
    return unpack(out)
end
local unit = {}
UnitExists = function(u) return unit[u] ~= nil end
UnitClassification = function(u) return unit[u] and unit[u].class end
UnitGUID = function(u) return unit[u] and ("Creature-0-1-2-3-" .. unit[u].npc .. "-0000") end
UnitName = function(u) return unit[u] and unit[u].name end
UnitIsDead = function(u) return unit[u] and unit[u].dead end

test("a kill then a sighting teaches the respawn; the shortest gap counts", function()
    RW:Sighting(61, "Thuros", false, 1000)
    local _, learned = RW:Sighting(61, "Thuros", true, 4600)
    eq(learned, 3600, "an hour")
    eq(select(2, RW:Sighting(61, "Thuros", true, 4700)), nil, "seen again: nothing new")
    RW:Sighting(61, "Thuros", false, 5000)
    RW:Sighting(61, "Thuros", false, 5100) -- the same corpse
    eq(#RW:Log()[61].kills, 2, "one new kill")
    RW:Sighting(61, "Thuros", true, 7000)
    local est = RW:Estimate(RW:Log()[61])
    eq(est.shortest, 2000, "shortest"); eq(est.times, 2, "two gaps")
end)

test("timer text after a kill", function()
    RW:Sighting(61, "Thuros", false, 10000)
    local t = RW:TimerText(RW:Log()[61], 10600)
    assert(t:find("maybe back in"), t)
    assert(RW:TimerText(RW:Log()[61], 20000):find("may be up now"), "up now")
    eq(RW:Timers(10600)[1].npc, 61, "listed")
end)

test("a rare seen on a nameplate is logged and a wanted drop alerts once", function()
    Engine:RegisterPackData("rareDrops", { [79] = { 1203 } })
    RW:Toggle(1203, "Aegis of Stormwind")
    unit.nameplate1 = { class = "rare", npc = 79, name = "Narg the Taskmaster" }
    fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    assert(RW:Log()[79] and RW:Log()[79].seen, "seen")
    eq(RW:Alert(79, "Narg", nil), false, "throttled the second time")
    eq(#RW:WantedFrom(79), 1, "one wanted item")
    unit.nameplate2 = { class = "normal", npc = 80, name = "Kobold" }
    fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    eq(RW:Log()[80], nil, "not a rare")
end)

test("looting a rare teaches its drops", function()
    unit.target = { class = "rare", npc = 99, name = "R", dead = true }
    GetNumLootItems = function() return 1 end
    GetLootSlotLink = function() return "|Hitem:555::|h[x]|h" end
    fire("LOOT_OPENED")
    assert(RW:Drops(99)[555], "learned")
    assert(RW:CarriersOf(555)[99], "carrier")
end)

test("guild sightings count only on the guild channel with the pack", function()
    eq(Engine:PackInstalled(RW.PACK), false, "no pack in the test")
    RW:Heard("K:123:1429:50:50:Somebody", "Guildie", "GUILD")
    eq(RW:Log()[123], nil, "ignored without the pack")
    C_AddOns = { IsAddOnLoaded = function(a) return a == "AetherGuide_Treasure" end }
    RW:Heard("K:123:1429:50.5:40:Somebody", "Guildie", "PARTY")
    eq(RW:Log()[123], nil, "party ignored")
    RW:Heard("K:123:1429:50.5:40:Some: body", "Guildie", "GUILD")
    eq(RW:Log()[123].by, "Guildie", "from the guild"); eq(RW:Log()[123].name, "Some: body", "name with a colon")
    C_AddOns = nil
end)

test("/ag rares lines carry the timer", function()
    RW:Sighting(61, "Thuros", false, Engine.Now())
    local line = Engine.Rares:Line({ id = 61, name = "Thuros", minLevel = 10, maxLevel = 10, yards = 100 }, 1)
    assert(line:find("killed"), line)
end)

test("/ag raretimes and /ag want run", function()
    assert(pcall(Engine.slashCommands.raretimes.fn, ""), "raretimes")
    assert(pcall(Engine.slashCommands.want.fn, ""), "list")
    assert(pcall(Engine.slashCommands.want.fn, "|Hitem:777::|h[Thing]|h"), "add")
    assert(RW:Wanted()[777], "added")
    assert(pcall(Engine.slashCommands.want.fn, "777"), "remove")
    eq(RW:Wanted()[777], nil, "removed")
end)

test("the guild can't fill the log with made-up rares or escape codes", function()
    C_AddOns = { IsAddOnLoaded = function(a) return a == "AetherGuide_Treasure" end }
    RW:Heard("K:124:1429:50:40:|cffff0000Red|r", "Guildie", "GUILD")
    eq(RW:Log()[124].name:find("|", 1, true), nil, "name cleaned")
    local was = RW.MAX_HEARD
    local n = 0
    for _ in pairs(RW:Log()) do n = n + 1 end
    RW.MAX_HEARD = n
    RW:Heard("K:99999:1429:50:40:Fake", "Guildie", "GUILD")
    eq(RW:Log()[99999], nil, "full: a new one is turned away")
    RW:Heard("K:124:1429:50:40:Red", "Guildie", "GUILD")
    eq(RW:Log()[124].name, "Red", "a known one still updates")
    RW.MAX_HEARD = was
    C_AddOns = nil
end)

H.done()
