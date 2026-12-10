-- Walk vs fly advice (WalkOrFly.lua, 4.5). Run from the repo root: lua5.1 tests/walk_or_fly_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "WalkOrFly.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local WF = Engine.WalkOrFly
print("Walk vs fly advice")

local A = { id = 1, name = "Here", cont = 0, x = 0, y = 0 }
local B = { id = 2, name = "There", cont = 0, x = 3000, y = 0 }

test("a flight that lands near the step beats a long run", function()
    local ctx = { taxi = { A, B }, speed = 7 }
    local fly = WF.FlyCost({ cont = 0, x = 0, y = 0 }, { cont = 0, x = 3000, y = 70 }, ctx)
    -- 3000 * 1.3 / 32 + 20 = 141.9 s flying, plus 10 s on foot at the far end
    eq(math.floor(fly), 151, "fly cost")
    eq(WF.Advice({ cont = 0, x = 0, y = 0 }, { cont = 0, x = 3000, y = 70 }, ctx), nil, "flying wins: no advice")
end)

test("when the step is between the flight masters, running wins and says so", function()
    local ctx = { taxi = { A, B }, speed = 7 }
    local a = WF.Advice({ cont = 0, x = 10, y = 0 }, { cont = 0, x = 900, y = 0 }, ctx)
    assert(a, "advice")
    eq(math.floor(a.walk), 127, "890 yards on foot")
    assert(a.fly > a.walk, "flying is slower")
end)

test("no advice away from a flight master, for a close step, or without a flight", function()
    local ctx = { taxi = { A, B }, speed = 7 }
    eq(WF.Advice({ cont = 0, x = 500, y = 0 }, { cont = 0, x = 900, y = 0 }, ctx), nil, "not at a flight master")
    eq(WF.Advice({ cont = 0, x = 0, y = 0 }, { cont = 0, x = 200, y = 0 }, ctx), nil, "step close by")
    eq(WF.Advice({ cont = 0, x = 0, y = 0 }, { cont = 0, x = 900, y = 0 }, { taxi = { A }, speed = 7 }), nil, "nowhere to fly")
end)

test("known flight times from the transport data are used", function()
    local ctx = { taxi = { A, B }, speed = 7, flightEdges = { [1] = { [2] = { seconds = 60, copper = 0 } } } }
    eq(math.floor(WF.FlyCost({ cont = 0, x = 0, y = 0 }, { cont = 0, x = 3000, y = 0 }, ctx)), 60, "from the data")
    ctx.flightEdges = {}
    eq(WF.FlyCost({ cont = 0, x = 0, y = 0 }, { cont = 0, x = 3000, y = 0 }, ctx), nil, "no route between them")
end)

test("the line under the step at a flight master", function()
    AetherGuideCharDB.travel = { taxi = { [1] = { name = "Here", cont = 0, x = 500, y = 500 }, [2] = { name = "There", cont = 0, x = 500, y = 1500 } } }
    player.map, player.x, player.y = 1429, 0.5, 0.5
    local step = H.at("TURNIN", { x = 50, y = 95 }) -- 450 yards south, between the two
    local line = WF:Line(step)
    assert(line and line:find("quicker than flying", 1, true), tostring(line))
    Engine:SetSetting("walkOrFly", false)
    eq(WF:Line(H.at("TURNIN", { x = 50, y = 96 })), nil, "setting off")
end)

H.done()
