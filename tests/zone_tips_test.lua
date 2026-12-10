-- Zone mastery tips from the route data (ZoneTips.lua, RouteData.lua).
-- Run from the repo root: lua5.1 tests/zone_tips_test.lua
local H = dofile("tests/harness.lua")({ "RouteData.lua", "ZoneTips.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local ZT = Engine.ZoneTips
print("Zone tip tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = s end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

Engine:RegisterRouteData({
    zoneTips = {
        { m = 1436, q = { 12, 102 }, t = "Murloc kills count for both.", s = 4 },
        { m = 1436, q = { 12, 999 }, t = "Needs a quest the guide doesn't have.", s = 9 },
        { m = 1436, q = { 102 }, t = "Skip Patrolling Westfall if you're short of time.", s = 6 },
        { m = 1436, t = "no quests: ignored", q = {} },
        { t = "no map: ignored", q = { 12 } },
    },
})

test("tips are kept by zone and quest, bad ones left out", function()
    eq(#Engine.RouteData.zoneTips, 3, "three good tips")
    eq(#Engine.RouteData.tipsByQuest[12], 2, "two for quest 12")
end)

test("a tip shows only on a guide with all its quests, most time saved first", function()
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 12, zoneMapId = 1436 }),
        H.at("ACCEPT", { questId = 102, zoneMapId = 1436 }),
        H.at("TURNIN", { questId = 12, zoneMapId = 1436 }) })
    local for12 = ZT:ForQuest(12, g)
    eq(#for12, 1, "the one that fits"); eq(for12[1].s, 4, "not the one needing quest 999")
    local for102 = ZT:ForQuest(102, g)
    eq(for102[1].s, 6, "most time saved first")
    eq(#ZT:ForMap(1436, g), 2, "two tips in the zone"); eq(#ZT:ForMap(1429, g), 0, "none elsewhere")
    Engine:SetSetting("zoneTips", true)
    local line = ZT:NoteLine(g.steps[1], g)
    eq(line ~= nil and line:find("Murloc kills count for both.", 1, true) ~= nil, true, "under the pickup")
    eq(ZT:NoteLine(g.steps[3], g), nil, "not on the turn-in")
    Engine:SetSetting("zoneTips", false)
    eq(ZT:NoteLine(g.steps[1], g), nil, "off in settings")
    Engine:SetSetting("zoneTips", true)
end)

test("/ag zonetips lists the zone's tips", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 102, zoneMapId = 1436 }) })
    Engine:SelectGuide(g.id)
    Quiet(function() Engine.slashCommands["zonetips"].fn("") end)
    eq(#said, 2, "a header and one tip")
    eq(said[2]:find("Skip Patrolling Westfall", 1, true) ~= nil, true, "the tip")
end)

H.done()
