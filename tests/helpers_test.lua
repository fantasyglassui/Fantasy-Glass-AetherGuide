-- Helpers: stuck on a step, auction search for buy steps.
-- Run from the repo root: lua5.1 tests/helpers_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Helpers.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Hp = Engine.Helpers
print("AetherGuide helpers")

test("stuck only after ten minutes without getting closer", function()
    local w, stuck = Hp.Track(nil, "g:1", 0, 500)
    eq(stuck, false, "start")
    w, stuck = Hp.Track(w, "g:1", 300, 400)
    eq(stuck, false, "got closer at 5 min")
    w, stuck = Hp.Track(w, "g:1", 800, 395)
    eq(stuck, false, "8 min since getting closer is not ten")
    w, stuck = Hp.Track(w, "g:1", 901, 395)
    eq(stuck, true, "ten minutes")
    w, stuck = Hp.Track(w, "g:2", 902, 395)
    eq(stuck, false, "a new step starts over")
end)

test("the auction line and command", function()
    local g = H.newGuide({ H.at("BUY", { itemId = 2589, count = 5 }) })
    Engine:SelectGuide(g.id, 1)
    Engine.ItemName = function() return "Linen Cloth" end
    Hp.atAuction = false
    eq(Hp:AuctionLine(g.steps[1]), nil, "not at the auction house")
    Hp.atAuction = true
    assert(Hp:AuctionLine(g.steps[1]):find("Linen Cloth", 1, true), "named")
    local searched
    QueryAuctionItems = function(name) searched = name end
    Engine.slashCommands.ah.fn("")
    eq(searched, "Linen Cloth", "searched")
    Hp.atAuction = false
end)

test("bind advice when you're at the route's next inn", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 501 }), H.at("ACCEPT", { questId = 502 }),
        H.at("HEARTH", { hearth = "SET", note = "Bind here" }) })
    Engine:SelectGuide(g.id, 1)
    local get = Engine.GetDistanceToStep
    Engine.GetDistanceToStep = function(_, s) return s.action == "HEARTH" and 10 or 300 end
    local line = Engine.Helpers:BindLine(g.steps[1], g, 1)
    assert(line and line:find("step 3", 1, true), tostring(line))
    Engine.GetDistanceToStep = function() return 500 end
    eq(Engine.Helpers:BindLine(g.steps[1], g, 1), nil, "far from the inn")
    Engine.GetDistanceToStep = get
end)

H.done()
