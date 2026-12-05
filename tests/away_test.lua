-- Away pause: the clock pace and splits use stands still while you're AFK.
-- Run from the repo root: lua5.1 tests/away_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Splits.lua", "Away.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Away = Engine.Away
print("AetherGuide away pause")

local t = 1000
Away.raw = function() return t end

test("pace and splits use the away clock", function()
    eq(Engine.Pace.clock, Away.Clock, "pace")
    if Engine.Splits then eq(Engine.Splits.clock, Away.Clock, "splits") end
end)

test("the clock stops while away and carries on after", function()
    local start = Away.Clock()
    t = t + 60
    eq(Away.Clock() - start, 60, "a minute playing")
    Away:SetAway(true)
    t = t + 600
    eq(Away.Clock() - start, 60, "ten minutes away don't count")
    Away:SetAway(false)
    t = t + 30
    eq(Away.Clock() - start, 90, "half a minute more playing")
end)

test("going away twice in a row doesn't double count", function()
    local start = Away.Clock()
    Away:SetAway(true); t = t + 100; Away:SetAway(true); t = t + 100
    Away:SetAway(false)
    eq(Away.Clock() - start, 0, "both stretches away")
end)

test("the setting turns it off", function()
    Engine:SetSetting("awayPause", false)
    local start = Away.Clock()
    Away:SetAway(true); t = t + 50; Away:SetAway(false)
    eq(Away.Clock() - start, 50, "counted")
    Engine:SetSetting("awayPause", true)
end)

test("a session's seconds leave the break out", function()
    Engine.Pace:Start()
    t = t + 300
    Away:SetAway(true); t = t + 900; Away:SetAway(false)
    t = t + 300
    eq(math.floor(Engine.Pace:SessionSeconds()), 600, "10 minutes played, not 25")
end)

H.done()
