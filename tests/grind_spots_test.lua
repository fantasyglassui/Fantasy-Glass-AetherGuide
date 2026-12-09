-- Grinding spots (#117): ranking by level and class, the level-up stop line,
-- learning your class's rate at a spot, and /ag grind.
-- Run from the repo root: lua5.1 tests/grind_spots_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Pace.lua", "RouteData.lua", "GrindSpots.lua" })
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
local GS = Engine.GrindSpots
print("AetherGuide grinding spots")

Engine:RegisterRouteData({ grindSpots = {
    { m = 1429, x = 50, y = 50, lo = 10, hi = 11, n = 12, mobs = "Kobold Miner" },
    { m = 1429, x = 80, y = 80, lo = 10, hi = 11, n = 12, mobs = "Far Kobold" },
    { m = 1429, x = 20, y = 20, lo = 12, hi = 13, n = 30, mobs = "Murloc Raider" },
    { m = 1429, x = 30, y = 30, lo = 30, hi = 32, n = 30, mobs = "Too High" },
    { m = 1429, x = 500, y = 30, lo = 10, hi = 11, n = 30, mobs = "Bad position" },
} })

test("only good spots are kept", function()
    eq(#Engine.RouteData.grindSpots, 4, "the one off the map is dropped")
end)

test("level window by class: pet classes go higher", function()
    local up = GS.Window("WARRIOR"); eq(up, 1, "warrior up to +1")
    up = GS.Window("HUNTER"); eq(up, 2, "hunter up to +2")
end)

test("best spot: right level, close by", function()
    player.level, player.x, player.y = 11, 0.5, 0.5
    local best = GS:Best(3)
    eq(best[1].spot.mobs, "Kobold Miner", "near and at level")
    for _, r in ipairs(best) do assert(r.spot.mobs ~= "Too High", "level 30 is out") end
end)

test("a hunter can take the level 12-13 spot, a warrior at 10 can't", function()
    local spots = Engine.RouteData.grindSpots
    local list = GS.Rank(spots, 10, "WARRIOR", nil, nil, {})
    for _, r in ipairs(list) do assert(r.spot.lo <= 11, "warrior: " .. r.spot.mobs) end
    local hunter = GS.Rank(spots, 10, "HUNTER", nil, nil, {})
    local seen = false
    for _, r in ipairs(hunter) do if r.spot.mobs == "Murloc Raider" then seen = true end end
    assert(seen, "hunter sees the murlocs")
end)

test("a learned class rate ranks a spot up", function()
    local spots = Engine.RouteData.grindSpots
    local rates = { [GS.Key(spots[2])] = { xp = 30000, sec = 3600 } }
    local list = GS.Rank(spots, 11, "WARRIOR", nil, nil, rates)
    eq(list[1].spot.mobs, "Far Kobold", "30k an hour wins")
    eq(math.floor(list[1].rate), 30000, "rate")
end)

test("the rate is learned from XP near a spot", function()
    local s = Engine.RouteData.grindSpots[1]
    GS:OnXP(100, 11, 1000, s)
    GS:OnXP(300, 11, 1060, s)
    GS:OnXP(500, 11, 1500, s) -- a long gap: a break, not counted
    GS:OnXP(600, 11, 1530, nil)
    local r = GS:Rates()[GS.Key(s)]
    eq(r.xp, 200, "one counted gain"); eq(r.sec, 60, "a minute")
end)

test("the line on a level-up stop names the spot", function()
    local g = H.newGuide({ at("GRIND", { level = 12 }), at("ACCEPT", { questId = 1 }) })
    local lines = Engine:GetNoteLines(g.steps[1], g, 1)
    local found
    for _, l in ipairs(lines) do if l:find("Grinding spot", 1, true) then found = l end end
    assert(found and found:find("Kobold Miner", 1, true), tostring(found))
    for _, l in ipairs(Engine:GetNoteLines(g.steps[2], g, 2)) do assert(not l:find("Grinding spot", 1, true), "not on a pickup") end
    Engine:SetSetting("grindSpots", false)
    for _, l in ipairs(Engine:GetNoteLines(g.steps[1], g, 1)) do assert(not l:find("Grinding spot", 1, true), "off") end
    Engine:SetSetting("grindSpots", true)
end)

test("/ag grind and /ag grind go run", function()
    assert(pcall(Engine.slashCommands.grind.fn, ""), "list")
    assert(pcall(Engine.slashCommands.grind.fn, "go"), "go")
end)

H.done()
