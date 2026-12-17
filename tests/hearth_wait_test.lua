-- Hearth cooldown in the route (HearthWait.lua, 4.5). Run from the repo root: lua5.1 tests/hearth_wait_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "HearthWait.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local HW = Engine.HearthWait
print("Hearth cooldown advice")

local start = { cont = 0, x = 0, y = 0 }
local goal = { cont = 0, x = 5000, y = 0 }       -- about 12 minutes on foot
local spot = { cont = 0, x = 4900, y = 0, name = "Town" }
local ctx = { taxi = {}, ships = {}, speed = 7 }

test("waiting a few minutes for the hearth beats a long run", function()
    local a = HW.Advice(start, goal, ctx, spot, 240)
    assert(a, "advice")
    eq(a.wait, 240, "wait")
    eq(math.floor(a.goCost), 714, "on foot")
    eq(math.floor(a.hearthCost), 274, "240 s wait, 20 s cast, 100 yards")
end)

test("no advice when the wait is too long, the hearth is ready or goes the wrong way", function()
    eq(HW.Advice(start, goal, ctx, spot, 650), nil, "barely better after the wait")
    eq(HW.Advice(start, goal, ctx, spot, 0), nil, "ready: smart travel handles it")
    eq(HW.Advice(start, goal, ctx, { cont = 0, x = -3000, y = 0 }, 60), nil, "hearth is far from the step")
    eq(HW.Advice(start, goal, ctx, nil, 60), nil, "no hearth spot")
end)

-- The game: a Hearthstone with 4 minutes left, bound near the step.
local clock = 1000
GetTime = function() return clock end
H.items[6948] = 1
C_Container = { GetItemCooldown = function() return clock - 3360, 3600, 1 end }
local realWorld = C_Map.GetWorldPosFromMapPos
C_Map.GetWorldPosFromMapPos = function(_, pos) return 0, { x = pos.x * 10000, y = pos.y * 10000 } end

test("no advice and no error when the other way has no known time", function()
    local T = Engine.Travel
    local plan, dist = T.Plan, T.Dist
    T.Plan = function(self, a, b, c) if c.hearth then return plan(self, a, b, c) end return nil end
    T.Dist = function() return nil end -- another continent: no straight-line distance
    local ok, a = pcall(HW.Advice, start, goal, ctx, spot, 240)
    T.Plan, T.Dist = plan, dist
    assert(ok, tostring(a))
    eq(a, nil, "nothing to compare against")
end)

test("times that aren't finite never reach the text", function()
    for _, v in ipairs({ math.huge, -math.huge, 0/0 }) do
        local ok, s = pcall(Engine.Guidance.Duration, v)
        assert(ok and type(s) == "string", tostring(s))
    end
end)

test("the cooldown left comes from the game", function()
    eq(math.floor(HW.CooldownLeft() + 0.5), 240, "four minutes")
end)

test("the line under the step names nearby steps you can do now", function()
    player.map, player.x, player.y = 1429, 0.1, 0.1 -- (1000, 1000) yards
    AetherGuideCharDB.travel = { taxi = {}, hearth = { cont = 0, x = 6000, y = 1000, name = "Town" } }
    H.onQuest[202] = true
    local g = H.newGuide({
        H.at("TRAVEL", { x = 60.5, y = 10 }),                 -- 1: far away, by the hearth spot
        H.at("ACCEPT", { questId = 201, x = 10.5, y = 10 }), -- 2: 50 yards away, can take it now
        H.at("COMPLETE", { questId = 202, x = 11, y = 10 }), -- 3: 100 yards, on the quest
        H.at("TURNIN", { questId = 203, x = 10.5, y = 10 }), -- 4: not ready, left out
        H.at("ACCEPT", { questId = 204, x = 40, y = 10 }),   -- 5: too far
    })
    Engine:SelectGuide(g.id, 1)
    local line = HW:Line(g.steps[1], g, 1)
    assert(line and line:find("ready in 4 min", 1, true), tostring(line))
    assert(line:find("Steps 2, 3 are close by", 1, true), line)
end)

test("the setting turns it off", function()
    Engine:SetSetting("hearthWait", false)
    clock = clock + 5
    local g = Engine:GetActiveGuide()
    eq(HW:Line(g.steps[1], g, 1), nil, "off")
end)

C_Map.GetWorldPosFromMapPos = realWorld
H.done()
