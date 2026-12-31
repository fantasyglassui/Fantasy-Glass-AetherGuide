-- Route caches (6.0 final #02, #03): every cache of waypoints, arrow targets,
-- route points and guide preparation is invalidated when the guide, step,
-- guide list, pack, route data, route choices/filters/skips, a setting, the
-- zone or the character's level change (Foundation.lua's E.routeRevision and
-- ROUTE_CACHES_STALE).
-- Run from the repo root: lua5.1 tests/route_caches_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "MyPins.lua", "Wayfinding.lua",
    "Landmarks.lua", "AdventureGPS.lua", "Journey.lua", "RouteLines.lua", "QuestLogTidy.lua", "QuestCombos.lua",
    "RecoveryRoute.lua", "Departure.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
print("AetherGuide route caches")

local clock = 100
GetTime = function() return clock end

local function Rev() return Engine.routeRevision end
local reasons = {}
Engine:RegisterCallback("ROUTE_CACHES_STALE", function(reason) reasons[#reasons + 1] = reason end)

test("every route input bumps the route revision, with its reason", function()
    for event, reason in pairs(Engine.ROUTE_CACHE_CALLBACKS) do
        if event ~= "STEP_CHANGED" then
            local before = Rev()
            reasons = {}
            Engine:FireEvent(event)
            eq(Rev(), before + 1, event)
            eq(reasons[1], reason, event .. " reason")
        end
    end
    for event, reason in pairs(Engine.ROUTE_CACHE_GAME_EVENTS) do
        local before = Rev()
        reasons = {}
        fire(event)
        eq(Rev() > before, true, event)
        eq(reasons[1], reason, event .. " reason")
    end
    -- zone, guide switch, pack load, route settings and level are all there
    eq(Engine.ROUTE_CACHE_GAME_EVENTS.ZONE_CHANGED_NEW_AREA, "zone", "zone")
    eq(Engine.ROUTE_CACHE_GAME_EVENTS.PLAYER_LEVEL_UP, "character", "level")
    eq(Engine.ROUTE_CACHE_CALLBACKS.PACK_REGISTERED, "pack", "pack")
    eq(Engine.ROUTE_CACHE_CALLBACKS.ROUTE_FILTER_CHANGED, "route", "filters")
end)

test("a step in another guide says guide; the next step in the same guide says step", function()
    local g1 = H.newGuide({ H.at("ACCEPT", { questId = 1 }), H.at("TURNIN", { questId = 1 }) })
    local g2 = H.newGuide({ H.at("ACCEPT", { questId = 2 }), H.at("TURNIN", { questId = 2 }) })
    reasons = {}
    Engine:FireEvent("STEP_CHANGED", g1, g1.steps[1], 1)
    Engine:FireEvent("STEP_CHANGED", g1, g1.steps[2], 2)
    Engine:FireEvent("STEP_CHANGED", g2, g2.steps[1], 1)
    eq(table.concat(reasons, ","), "guide,step,guide", "reasons")
end)

test("skips and filters (applicable indices) make the route stale", function()
    local before = Rev()
    Engine:InvalidateApplicableIndices()
    eq(Rev(), before + 1, "skips")
end)

test("the journey ahead is built again when the route changes, not only after 10 seconds", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 11 }), H.at("TURNIN", { questId = 11 }) })
    Engine:SelectGuide(g.id, 1)
    local J = Engine.Journey
    local built = 0
    local items = J.Items
    J.Items = function(self, ...) built = built + 1; return items(self, ...) end
    J:Plan(); J:Plan()
    eq(built, 1, "kept while nothing changed")
    Engine:FireEvent("ROUTE_CHOICE_CHANGED", g)
    J:Plan()
    eq(built, 2, "a route choice")
    fire("PLAYER_LEVEL_UP", 11)
    J:Plan()
    eq(built, 3, "a level")
    fire("ZONE_CHANGED_NEW_AREA")
    J:Plan()
    eq(built, 4, "a zone")
    J.Items = items
end)

test("the closer step ahead and the way back are looked up again when the route changes", function()
    local W, RR = Engine.Wayfinding, Engine.ReturnRoute
    local closer, options = 0, 0
    local oldCloser, oldOptions = W.Closer, RR.Options
    W.Closer = function() closer = closer + 1; return nil end
    RR.Options = function() options = options + 1; return {} end
    clock = clock + 100
    W:CloserNow(); W:CloserNow(); RR:BestNow(); RR:BestNow()
    eq(closer, 1, "closer kept"); eq(options, 1, "way back kept")
    Engine:FireEvent("GUIDES_CHANGED")
    W:CloserNow(); RR:BestNow()
    eq(closer, 2, "closer after the guide list changed"); eq(options, 2, "way back after the guide list changed")
    Engine:SetSetting("backOnRoute", false)
    W:CloserNow(); RR:BestNow()
    eq(closer, 2, "back on route off: no closer step looked up"); eq(options, 3, "way back after a setting")
    Engine:SetSetting("backOnRoute", true)
    W:CloserNow(); RR:BestNow()
    eq(closer, 3, "closer after a setting"); eq(options, 4, "way back after the setting again")
    -- v11 (Registry SetSetting): saving the value a setting already has changes
    -- nothing, so the route caches are kept.
    local rev = Engine.routeRevision
    Engine:SetSetting("backOnRoute", true)
    eq(Engine.routeRevision, rev, "the same value: no route change")
    W:CloserNow(); RR:BestNow()
    eq(closer, 3, "closer kept"); eq(options, 4, "way back kept")
    W.Closer, RR.Options = oldCloser, oldOptions
end)

test("route lines redraw on every route change, not only a new step", function()
    local RL = Engine.RouteLines
    local n = 0
    local old = RL.RefreshAll
    RL.RefreshAll = function() n = n + 1 end
    Engine:FireEvent("ROUTE_FILTER_CHANGED")
    Engine:FireEvent("ROUTE_DATA_REGISTERED", {})
    fire("PLAYER_LEVEL_UP", 12)
    eq(n, 3, "filters, route data, level")
    RL.RefreshAll = old
end)

test("quest combos are found again for another guide, a pack or a level", function()
    local QC = Engine.QuestCombos
    QC.cache = { at = clock, list = { "old" } }
    Engine:FireEvent("STEP_CHANGED", Engine:GetActiveGuide(), nil, 2)
    eq(QC.cache ~= nil, true, "a step in the same guide keeps them")
    Engine:FireEvent("PACK_REGISTERED", { id = "x" })
    eq(QC.cache, nil, "a pack loaded")
    QC.cache = { at = clock, list = { "old" } }
    local g = H.newGuide({ H.at("ACCEPT", { questId = 21 }) })
    Engine:SelectGuide(g.id, 1)
    eq(QC.cache, nil, "another guide")
end)

H.done()
