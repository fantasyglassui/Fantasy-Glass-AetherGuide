-- Travel summary (TravelSummary.lua, 4.5). Run from the repo root: lua5.1 tests/travel_summary_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Away.lua", "Rest.lua", "TravelSummary.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local TS = Engine.TravelSummary
print("Travel summary")

test("each second goes in one place", function()
    eq(TS.Classify({ taxi = true, dt = 1 }), "flying", "flight path")
    eq(TS.Classify({ yards = 7, dt = 1 }), "moving", "running")
    eq(TS.Classify({ yards = 7, dt = 1, combat = true }), "questing", "moving in a fight")
    eq(TS.Classify({ yards = 0, dt = 1 }), "questing", "standing at a quest giver")
    eq(TS.Classify({ yards = 7, dt = 1, away = true }), nil, "away")
    eq(TS.Classify({ dt = 1, dead = true }), nil, "dead")
end)

test("the line", function()
    eq(TS.Part({ flying = 0, moving = 10, questing = 20 }), nil, "under a minute")
    local line = TS.Part({ flying = 600, moving = 1500, questing = 3900 })
    assert(line:find("travelling", 1, true) and line:find("flying", 1, true) and line:find("questing", 1, true), line)
    assert(not TS.Part({ flying = 0, moving = 300, questing = 300 }):find("flying", 1, true), "no flying part")
end)

test("ticks while you run, then stand", function()
    local clock = 0
    GetTime = function() return clock end
    player.map, player.x, player.y = 1429, 0.1, 0.1
    TS:Tick()
    for _ = 1, 30 do clock = clock + 1; player.x = player.x + 0.007; TS:Tick() end -- 7 yards a second
    for _ = 1, 40 do clock = clock + 1; TS:Tick() end
    eq(math.floor(TS.totals.moving + 0.5), 30, "running")
    eq(math.floor(TS.totals.questing + 0.5), 40, "standing")
end)

test("it joins the session line, and the setting takes it out", function()
    TS.totals = { flying = 120, moving = 300, questing = 600 }
    local line = Engine.Rest:ThisSession()
    assert(line and line:find("travelling", 1, true), tostring(line))
    eq(TS:Line() ~= nil, true, "on")
    Engine:SetSetting("travelSummary", false)
    eq(TS:Line(), nil, "off")
end)

H.done()
