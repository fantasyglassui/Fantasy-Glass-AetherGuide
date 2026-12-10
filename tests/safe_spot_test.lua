-- Escape route: each hardcore step's nearest inn or flight master.
-- Run from the repo root: lua5.1 tests/safe_spot_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreSafeWay.lua", "SafeSpot.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SS = Engine.SafeSpot
print("AetherGuide safe spot")

local services = {
    inn = { { 295, "Innkeeper Farley", "inn", "Alliance", 70, 50 } },
    flight = { { 352, "Dungar Longdrink", "flight", "Alliance", 50, 90 }, { 9, "Horde Bat", "flight", "Horde", 51, 50 } },
}
Engine.ReferenceWorld = { Services = function(_, mid, kind, side)
    local out = {}
    for _, s in ipairs(services[kind] or {}) do if s[4] == side then out[#out + 1] = s end end
    return out
end, services = true }

test("the nearest inn or flight master of your faction", function()
    local spot = SS:ForStep(H.at("COMPLETE", { questId = 1 }))
    eq(spot.name, "Innkeeper Farley", "the inn, 200 yards east (the Horde bat doesn't count)")
    eq(math.floor(spot.yards + 0.5), 200, "yards")
    eq(spot.dir, "east", "east")
    eq(SS.Text(spot), "Safe spot: the inn (Innkeeper Farley), about 200 yards east.", "text")
end)

test("only on hardcore characters", function()
    local step = H.at("COMPLETE", { questId = 2 })
    Engine.SafeWay.IsHardcore = function() return false end
    eq(SS:Line(step), nil, "not hardcore")
    Engine.SafeWay.IsHardcore = function() return true end
    assert(SS:Line(step):find("Innkeeper Farley", 1, true), "hardcore")
    Engine:SetSetting("safeSpot", false)
    eq(SS:Line(step), nil, "off")
end)

H.done()
