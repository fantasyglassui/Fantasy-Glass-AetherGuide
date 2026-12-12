-- 9.0 (9027): travel with things you can't use: a flight path you don't
-- know or whose fare the data lacks, a flight you can't pay for, a boat or
-- zeppelin that is blocked (the other faction's, or one you marked with
-- /ag route block), and a Hearthstone or mount you don't have.
-- Run from the repo root: lua5.1 tests/inaccessible_travel_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DataLayer.lua", "ReferenceManifest.lua", "ReferenceWorld.lua",
    "Helpers.lua", "TerrainNavigation.lua", "Guidance.lua", "BoatTimes.lua", "Pace.lua", "Travelling.lua", "QuestLogTidy.lua",
    "RouteAhead.lua", "MyPins.lua", "Landmarks.lua", "Itinerary.lua", "ZoneLevels.lua", "Water.lua",
    "RouteOptimizer.lua", "RouteKnowledge.lua", "RouteAnalysis.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local T, RA = E.Travel, E.RouteAnalysis
print("Inaccessible travel (9027)")

local said = {}
E.Print = function(_, text) said[#said + 1] = tostring(text) end
local function has(text, part) assert(tostring(text):find(part, 1, true), ("%q not in:\n%s"):format(part, tostring(text))) end

-- One continent, 10,000 yards across; flight masters at both ends.
local start, goal = { cont = 0, x = 10, y = 0 }, { cont = 0, x = 9990, y = 10 }
local nodeA = { id = 1, name = "Alpha, West", cont = 0, x = 0, y = 0 }
local nodeB = { id = 2, name = "Beta, East", cont = 0, x = 10000, y = 0 }
local function Legs(plan) local k = {}; for _, l in ipairs(plan and plan.legs or {}) do k[#k + 1] = l.kind end; return table.concat(k, ",") end

test("a reference flight with no fare in the data is flown, and the fare is called unknown", function()
    local ctx = { taxi = { nodeA, nodeB }, ships = {}, speed = 7, flightEdges = { [1] = { [2] = { seconds = 330 } } } }
    local ok, plan = pcall(T.Plan, T, start, goal, ctx)
    eq(ok, true, "no error: " .. tostring(plan))
    eq(Legs(plan), "walk,fly,walk", "flies")
    eq(plan.fareUnknown, true, "fare unknown"); eq(plan.fare, 0, "nothing counted")
end)

test("a flight path the character doesn't know (no reference edge) isn't flown, and learning it is suggested", function()
    local ctx = { taxi = { nodeA }, ships = {}, speed = 7, flightEdges = {} }
    local plan = T:Plan(start, goal, ctx)
    eq(plan, nil, "running")
    local all = { taxi = { nodeA, nodeB }, ships = {}, speed = 7, flightEdges = { [1] = { [2] = { seconds = 330, copper = 50 } } }, ignoreMoney = true }
    local list = RA.Access(T, { start = start, goal = goal, plan = nil, ctx = ctx, walkCost = 9980 / 7, allCtx = all,
        known = { [1] = true }, money = 1000, otherShips = {}, mounted = true })
    eq(list[1] and list[1].kind, "flight", "learn it"); has(list[1].text, "Beta")
end)

test("a flight you can't pay for falls back to running", function()
    local realMoney = GetMoney
    GetMoney = function() return 10 end
    local plan = T:Plan(start, goal, { taxi = { nodeA, nodeB }, ships = {}, speed = 7, flightEdges = { [1] = { [2] = { seconds = 330, copper = 500 } } } })
    GetMoney = realMoney
    eq(plan, nil, "running, not a flight you can't pay for")
end)

test("a boat marked blocked is left out; with no other way the check names the block", function()
    local island = { cont = 1, x = 500, y = 500 }
    local boat = { kind = "boat", a = { cont = 0, x = 50, y = 0, name = "Menethil Harbor" }, b = { cont = 1, x = 400, y = 500, name = "Theramore" } }
    local ctx = { taxi = {}, ships = { boat }, speed = 7 }
    eq(Legs(T:Plan(start, island, ctx)), "walk,ship,walk", "the boat, when it sails")
    ctx.blocked = { ["menethil"] = true }
    eq(T:Plan(start, island, ctx), nil, "blocked by name: no way")
    local list = RA.Access(T, { start = start, goal = island, plan = nil, ctx = ctx, walkCost = math.huge, known = {}, otherShips = {}, mounted = true })
    eq(list[1].kind, "blocked", "the block is the reason"); has(list[1].text, "menethil"); has(list[1].text, "/ag route unblock")
    ctx.blocked = nil
    boat.blocked = true
    eq(T:Plan(start, island, ctx), nil, "a ship carrying blocked = true is left out too")
end)

test("a blocked flight master is left out of the flight network", function()
    local ctx = { taxi = { nodeA, nodeB }, ships = {}, speed = 7, flightEdges = { [1] = { [2] = { seconds = 330, copper = 0 } } }, blocked = { [2] = true } }
    eq(T:Plan(start, goal, ctx), nil, "the only flight lands at a blocked node: run")
end)

test("/ag route block and unblock keep a session list the travel context reads", function()
    said = {}
    E.slashCommands.route.fn("block Menethil")
    has(said[#said], "leaves out menethil")
    eq(T.blocked["menethil"], true, "kept")
    local ctx = T:Context()
    eq(ctx.blocked and ctx.blocked["menethil"], true, "in the context")
    E.slashCommands.route.fn("block")
    has(said[#said], "menethil")
    E.slashCommands.route.fn("unblock menethil")
    eq(T.blocked["menethil"], nil, "gone")
    eq(T:Context().blocked, nil, "nothing blocked: no list")
end)

test("no Hearthstone to use: ctx.noHearth or no ready stone means no hearth leg", function()
    local home = { cont = 0, x = 9980, y = 0, name = "Beta" }
    local ctx = { taxi = {}, ships = {}, speed = 7, hearth = home }
    eq(Legs(T:Plan(start, goal, ctx)), "hearth,walk", "with the stone")
    ctx.noHearth = true
    eq(T:Plan(start, goal, ctx), nil, "not usable: run")
    -- No stone in the bags: the game context never offers one.
    local realCount, realGet = GetItemCount, C_Item
    GetItemCount = function() return 0 end
    C_Item = nil
    eq(T:HearthReady(), false, "no stone, not ready")
    GetItemCount, C_Item = realCount, realGet
end)

test("no mount seen: times are on foot and the check says so", function()
    local list = RA.Access(T, { start = start, goal = goal, plan = nil, ctx = { taxi = {}, ships = {}, speed = 7 }, walkCost = 9980 / 7,
        known = {}, otherShips = {}, mounted = false })
    eq(list[1] and list[1].kind, "mount", "no mount"); has(list[1].text, "on foot")
end)

H.done()
