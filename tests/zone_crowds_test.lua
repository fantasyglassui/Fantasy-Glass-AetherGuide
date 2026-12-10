-- Busy zones learned from nameplates (ZoneCrowds.lua).
-- Run from the repo root: lua5.1 tests/zone_crowds_test.lua
local H = dofile("tests/harness.lua")({ "ZoneCrowds.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local ZC = Engine.ZoneCrowds
print("Busy zone tests")

local units = {}
UnitIsPlayer = function(u) return units[u] ~= nil end
UnitGUID = function(u) if u == "player" then return "Player-me" end return units[u] and units[u].guid end
UnitIsEnemy = function(_, u) return units[u] and units[u].enemy or false end
local hour = 20
GetGameTime = function() return hour, 15 end
local now = 1000
GetTime = function() return now end
local instance = false
IsInInstance = function() return instance, instance and "party" or "none" end

local function plate(token, guid, enemy)
    units[token] = { guid = guid, enemy = enemy }
    fire("NAME_PLATE_UNIT_ADDED", token)
end

test("Record and Average keep a running average per zone and hour", function()
    local db = {}
    ZC.Record(db, 1434, 20, 10, 4)
    ZC.Record(db, 1434, 20, 6, 2)
    local a = ZC.Average(db, 1434, 20)
    eq(a.n, 2, "two looks")
    eq(a.players, 8, "players averaged")
    eq(a.enemies, 3, "enemies averaged")
    eq(ZC.Average(db, 1434, 21), nil, "another hour knows nothing")
    for _ = 1, ZC.KEEP + 5 do ZC.Record(db, 1, 0, 1, 0) end
    eq(db[1][0].n, ZC.KEEP, "capped")
    eq(ZC.Average(db, 1, 0).players, 1, "the average holds")
end)

test("Describe: busy only with enough looks, enemies first", function()
    eq(ZC.Describe(nil), nil, "nothing known")
    eq(ZC.Describe({ n = 1, players = 30, enemies = 9 }), nil, "one look isn't enough")
    eq(ZC.Describe({ n = 3, players = 12, enemies = 4 }) ~= nil, true, "enemy players")
    eq(ZC.Describe({ n = 3, players = 12, enemies = 4 }):find("4 enemy players", 1, true) ~= nil, true, "says how many")
    eq(ZC.Describe({ n = 3, players = 12, enemies = 0 }):find("12 other players", 1, true) ~= nil, true, "crowds")
    eq(ZC.Describe({ n = 3, players = 4, enemies = 1 }), nil, "quiet")
end)

test("nameplates are counted per window and saved by zone and hour", function()
    AetherGuideDB = AetherGuideDB or {}
    AetherGuideDB.zoneCrowdLog = {}
    Engine:SetSetting("zoneCrowds", true)
    ZC:Refresh()
    player.map = 1434
    ZC:Tick(now)
    eq(ZC.window.map, 1434, "window opened in the zone")
    plate("nameplate1", "Player-1", true)
    plate("nameplate2", "Player-2", true)
    plate("nameplate3", "Player-3", false)
    plate("nameplate1", "Player-1", true)      -- the same player again
    now = now + ZC.WINDOW
    ZC:Tick(now)
    local a = ZC.Average(AetherGuideDB.zoneCrowdLog, 1434, 20)
    eq(a and a.players, 3, "three players")
    eq(a and a.enemies, 2, "two of them enemies")
end)

test("a short stay and instances don't count", function()
    AetherGuideDB.zoneCrowdLog = {}
    player.map = 1434
    ZC:Flush(now)
    plate("nameplate5", "Player-5", true)
    now = now + 30
    player.map = 1446                           -- passing through
    ZC:Tick(now)
    eq(AetherGuideDB.zoneCrowdLog[1434], nil, "30 seconds isn't a look")
    instance = true
    now = now + ZC.WINDOW
    ZC:Tick(now)
    eq(ZC.window.map, nil, "nothing counted inside an instance")
    instance = false
end)

test("the step line shows when the step's zone has been busy at this hour", function()
    AetherGuideDB.zoneCrowdLog = {}
    ZC.Record(AetherGuideDB.zoneCrowdLog, 1434, 20, 12, 5)
    ZC.Record(AetherGuideDB.zoneCrowdLog, 1434, 20, 10, 3)
    local line = ZC:NoteLine({ zoneMapId = 1434 })
    eq(line ~= nil and line:find("4 enemy players", 1, true) ~= nil, true, "busy line")
    hour = 9
    eq(ZC:NoteLine({ zoneMapId = 1434 }), nil, "another hour")
    hour = 20
    Engine:SetSetting("zoneCrowds", false)
    eq(ZC:NoteLine({ zoneMapId = 1434 }), nil, "setting off")
    Engine:SetSetting("zoneCrowds", true)
end)

test("a secret UnitIsPlayer answer is skipped, not tested", function()
    local secret = setmetatable({}, {})
    local was = UnitIsPlayer
    _G.issecretvalue = function(v) return v == secret end
    UnitIsPlayer = function() return secret end
    AetherGuideDB.zoneCrowdLog = {}
    player.map = 1434
    ZC:Flush(now)
    units["nameplate9"] = { guid = "Player-9", enemy = true }
    fire("NAME_PLATE_UNIT_ADDED", "nameplate9")
    now = now + ZC.WINDOW
    ZC:Flush(now)
    local slot = AetherGuideDB.zoneCrowdLog[1434] and AetherGuideDB.zoneCrowdLog[1434][hour]
    eq(slot and slot.players, 0, "not counted")
    UnitIsPlayer, _G.issecretvalue = was, nil
end)

H.done()
