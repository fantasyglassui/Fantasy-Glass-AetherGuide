-- Where to log out, and your session in a line (Rest.lua).
-- Run from the repo root: lua5.1 tests/rest_test.lua
local H = dofile("tests/harness.lua")({ "Pace.lua", "Rest.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Rest = Engine.Rest
print("Rest tests")

local out = {}
local realPrint = print
local function capture(fn) out = {}; print = function(s) out[#out + 1] = s end; fn(); print = realPrint; return out end

local resting = false
IsResting = function() return resting end
UnitFactionGroup = function() return "Alliance" end
C_Map = C_Map or {}
C_Map.GetMapInfo = function(mid) return { name = mid == 1429 and "Elwynn Forest" or "Somewhere" } end
local waypoint
Engine.SetWaypoint = function(_, step) waypoint = step end

-- Distances: yards from the player, by step position.
local dist = {}
Engine.GetDistanceToStep = function(_, s) return dist[(s.x or 0) .. "," .. (s.y or 0)] end

-- Reference data: one innkeeper on this map.
Engine.ReferenceWorld = {
    PlayerPoint = function() return 1429, 0.40, 0.60 end,
    Nearest = function(_, mid, x, y, kind, side)
        if mid == 1429 and kind == "inn" and side == "Alliance" then return { 6740, "Innkeeper Farley", "inn", "Alliance", 43.77, 65.8 } end
    end,
}

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 1 }),
    H.at("HEARTH", { hearth = "SET", zoneMapId = 1429, x = 43.7, y = 65.8, npcName = "Innkeeper Farley" }),
})
Engine:SelectGuide(guide.id)

test("an inn on the route comes first when it's close", function()
    dist["43.7,65.8"] = 300
    local inn = Rest:NearestInn()
    eq(inn.fromRoute, true, "from the route")
    eq(inn.name, "Innkeeper Farley", "name")
    eq(Rest:InnLine(inn):find("about 300 yards", 1, true) ~= nil, true, Rest:InnLine(inn))
end)

test("otherwise the nearest innkeeper in the reference data", function()
    dist["43.7,65.8"] = 5000
    dist["43.77,65.8"] = 1234
    local inn = Rest:NearestInn()
    eq(inn.fromRoute, false, "reference")
    eq(inn.name, "Innkeeper Farley", "name")
    eq(Rest:InnLine(inn):find("Elwynn Forest", 1, true) ~= nil, true, "names the zone")
    eq(Rest:InnLine(inn):find("1230 yards", 1, true) ~= nil, true, "rounded to tens")
end)

test("logging out away from an inn says where one is; resting says nothing", function()
    Engine:SetSetting("sessionLine", false)
    resting = false
    eq(#capture(function() Rest:OnCamping() end), 1, "one line about the inn")
    resting = true
    eq(#capture(function() Rest:OnCamping() end), 0, "resting: nothing to say")
    resting = false
    Engine:SetSetting("logoutInn", false)
    eq(#capture(function() Rest:OnCamping() end), 0, "turned off")
    Engine:SetSetting("logoutInn", true)
    Engine:SetSetting("sessionLine", true)
end)

test("/ag inn points the arrow there", function()
    waypoint = nil
    capture(function() Engine.slashCommands.inn.fn("") end)
    eq(waypoint and waypoint.zoneMapId, 1429, "waypoint set")
    eq(waypoint and waypoint.x, 43.77, "at the inn")
end)

test("the session line: time, levels, quests, experience", function()
    eq(Rest:SessionLine(4800, 14, 17, 12, 45200), "1h 20m played, level 14 to 17, 12 quests, 45.2k XP", "full")
    eq(Rest:SessionLine(600, 20, 20, 1, 0), "10m played, 1 quest", "no level, no xp")
end)

test("handing in quests counts toward the session, and it's saved with them", function()
    Engine.Pace:Start()
    local s = Engine.Pace:Session()
    s.quests = 0
    H.fire("QUEST_TURNED_IN", 1)
    H.fire("QUEST_TURNED_IN", 2)
    eq(s.quests, 2, "counted")
    Engine.Pace:SaveSession()
    eq(Engine.Pace.Log()[1].quests, 2, "saved with the session, even with no experience")
end)

test("logging back in shows the last session once", function()
    local lines = capture(function() Rest:OnLogin() end)
    eq(#lines, 1, "one line")
    eq(lines[1]:find("last time:", 1, true) ~= nil, true, lines[1])
end)

H.done()
