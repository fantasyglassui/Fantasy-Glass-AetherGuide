-- Durability forecast: will your gear break before the next repair on the route?
-- Run from the repo root: lua5.1 tests/durability_forecast_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Reminders.lua", "ClassTime.lua",
    "DurabilityForecast.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local DF = Engine.DurabilityForecast
print("AetherGuide durability forecast")

local dur = 80
GetInventoryItemDurability = function(slot) if slot == 5 then return dur, 100 end end
local clock = 100
GetTime = function() return clock end

test("rate and time left", function()
    eq(DF.Rate({ lost = 10, seconds = 600 }), nil, "still learning")
    eq(DF.Rate({ lost = 10, seconds = 3600 }), 10, "10 points an hour")
    eq(DF.MinutesLeft(50, 10), 300, "five hours")
    eq(DF.MinutesLeft(50, 0), nil, "no wear")
    eq(DF.IsRepairer(16388), true, "vendor + repair")
    eq(DF.IsRepairer(4), false, "vendor only")
end)

test("wear is counted, deaths and repairs aren't", function()
    AetherGuideCharDB.durabilityWear = nil
    DF.last = nil
    DF:Observe(80, clock)
    dur = 75; DF:Observe(75, clock + 10)
    eq(DF:Store().lost, 5, "five points of wear")
    fire("PLAYER_DEAD"); DF:Observe(65, clock + 20)
    eq(DF:Store().lost, 5, "a death isn't wear")
    DF:Observe(100, clock + 500)
    eq(DF:Store().lost, 5, "a repair isn't wear")
    DF:Observe(98, clock + 600)
    eq(DF:Store().lost, 7, "wear again")
    for _ = 1, 4 do DF:Tick() end
    eq(DF:Store().seconds, 120, "play time")
end)

test("a line only when gear breaks before the next repair", function()
    -- A repairer at the last step's spot; the route runs far away first.
    Engine.ReferenceWorld = {
        Services = function(_, mid, kind) return mid == 1429 and { { 54, "Corina Steele", "vendor", "Alliance", 90, 90 } } or {} end,
        NPC = function(_, id) return id == 54 and { npcFlags = 16388 } or nil end,
    }
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 1, x = 10, y = 10 }),
        H.at("COMPLETE", { questId = 1, x = 10, y = 90 }),
        H.at("COMPLETE", { questId = 2, x = 50, y = 10 }),
        H.at("TURNIN", { questId = 1, x = 90, y = 90 }),
    })
    eq((DF:NextRepair(g, 1)), 4, "the repairer is at step 4")
    AetherGuideCharDB.durabilityWear = { lost = 60, seconds = 3600 } -- 60 points an hour
    dur = 2                                                          -- two minutes left
    local line = DF:Line(g.steps[1], g, 1)
    assert(line and line:find("Corina Steele", 1, true), tostring(line))
    dur = 100
    eq(DF:Line(g.steps[1], g, 1), nil, "lasts long enough")
    dur = 2
    eq(DF:Line(g.steps[4], g, 4), nil, "at the repairer")
    AetherGuideCharDB.durabilityWear = { lost = 60, seconds = 60 }
    eq(DF:Line(g.steps[1], g, 1), nil, "still learning")
    AetherGuideCharDB.durabilityWear = { lost = 60, seconds = 3600 }
    Engine:SetSetting("durabilityForecast", false)
    eq(DF:Line(g.steps[1], g, 1), nil, "off")
end)

H.done()
