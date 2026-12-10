-- Rare spawn alerts across zones (RareAlerts.lua, on top of RareWatch.lua).
-- Run from the repo root: lua5.1 tests/rare_alerts_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Rares.lua", "PackData.lua",
    "RareWatch.lua", "RareAlerts.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RW, RA = Engine.RareWatch, Engine.RareAlerts
print("AetherGuide rare spawn alerts")

GetRealmName = function() return "Test" end
strsplit = strsplit or function(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end
    return unpack(out)
end
C_Map.GetMapInfo = function(id) return ({ [2548] = { name = "Riverglades" }, [1429] = { name = "Elwynn Forest" } })[id] end
Engine:RegisterPackData("rareSpawns", {
    [259758] = { name = "Gul'gash", map = 2548, x = 84.5, y = 24.5, level = 40 },
    [61] = { name = "Thuros Lightfingers", map = 1429, x = 50, y = 80 },
})

local said = {}
local realPrint = print
local function Capture() said = {}; print = function(s) said[#said + 1] = s end end
local function Release() print = realPrint end

test("find rares by name or number", function()
    eq(RA:Find("gul'gash"), 259758, "by name, any case")
    eq(select(2, RA:Find("259758")), "Gul'gash", "by number")
    eq(RA:Find("Nobody"), nil, "unknown")
    eq(RA:Find(""), nil, "empty")
end)

test("watch, list and unwatch", function()
    eq(RA:Toggle(259758, "Gul'gash"), true, "on")
    local list = RA:List(1000)
    eq(#list, 1, "one watched")
    eq(list[1].zone, "Riverglades", "zone from the pack")
    eq(list[1].text, "no respawn learned yet", "no timer")
    eq(RA:Toggle(259758, "Gul'gash"), false, "off")
    eq(#RA:List(1000), 0, "none")
end)

test("a learned timer alerts once per kill, in any zone", function()
    RA:Toggle(61, "Thuros Lightfingers")
    RW:Sighting(61, "Thuros Lightfingers", false, 1000)
    RW:Sighting(61, "Thuros Lightfingers", true, 4600)   -- back after an hour
    RW:Sighting(61, "Thuros Lightfingers", false, 5000)  -- killed again
    Capture()
    eq(RA:CheckTimers(6000), 0, "not yet")
    eq(RA:CheckTimers(8700), 1, "up now")
    eq(RA:CheckTimers(9000), 0, "told once")
    Release()
    assert(said[1]:find("Thuros Lightfingers may be up again in Elwynn Forest", 1, true), said[1])
    eq(RA:List(9000)[1].npc, 61, "listed first")
    Engine:SetSetting("rareSpawnAlerts", false)
    RW:Sighting(61, "Thuros Lightfingers", false, 20000)
    eq(RA:CheckTimers(40000), 0, "setting off")
    Engine:SetSetting("rareSpawnAlerts", true)
end)

test("a guild sighting of a watched rare alerts with the zone and spot", function()
    RA:Toggle(259758, "Gul'gash")
    C_AddOns = { IsAddOnLoaded = function(a) return a == "AetherGuide_Treasure" end }
    Capture()
    RW:Heard("S:259758:2548:84.4:27.4:Gul'gash", "Guildie", "GUILD")
    RW:Heard("S:777:2548:10:10:Other", "Guildie", "GUILD")
    Release()
    C_AddOns = nil
    eq(#said, 1, "one alert, for the watched rare")
    assert(said[1]:find("Gul'gash is up in Riverglades at 84, 27 (seen by Guildie)", 1, true), said[1])
    eq(RW:Log()[259758].by, "Guildie", "RareWatch still logs it")
end)

test("rares with a wanted drop are watched too", function()
    Engine:RegisterPackData("rareDrops", { [4000] = { 9999 } })
    RW:Toggle(9999, "Shiny")
    assert(RA:Watched()[4000], "carrier watched")
    RW:Toggle(9999)
end)

test("/ag rarewatch add, list, point and remove", function()
    Engine.SetWaypoint = function(_, step) Engine._way = step end
    Capture()
    Engine.slashCommands.rarewatch.fn("remove Gul'gash")
    Engine.slashCommands.rarewatch.fn("add Gul'gash")
    Engine.slashCommands.rarewatch.fn("")
    Engine.slashCommands.rarewatch.fn("add Nobody")
    Release()
    assert(said[2]:find("is on your rare watch list", 1, true), said[2])
    assert(table.concat(said, "\n"):find("Gul'gash (Riverglades)", 1, true), "listed with its zone")
    assert(said[#said]:find("no rare called Nobody", 1, true), said[#said])
    local n
    for i, r in ipairs(RA:List()) do if r.npc == 259758 then n = i end end
    Capture()
    Engine.slashCommands.rarewatch.fn(tostring(n))
    Release()
    eq(Engine._way.zoneMapId, 2548, "points at its last spot")
    eq(Engine._way.x, 84.4, "the guild's sighting")
end)

test("one guild alert per rare every few minutes, with no escape codes", function()
    C_AddOns = { IsAddOnLoaded = function(a) return a == "AetherGuide_Treasure" end }
    Capture()
    local t = 5000000
    eq(RA:Heard(61, "|TInterface\\x:900|t Thuros", "Guildie", nil, t), true, "first")
    eq(RA:Heard(61, "Thuros", "Guildie", nil, t + 10), false, "again too soon")
    eq(RA:Heard(61, "Thuros", "Guildie", nil, t + RA.HEARD_EVERY + 1), true, "a few minutes later")
    Release()
    C_AddOns = nil
    eq(said[1]:find("|T", 1, true), nil, "no texture code")
end)

H.done()
