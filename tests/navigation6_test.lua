-- 6.0 phase 1, advanced navigation: Landmarks.lua, AdventureGPS.lua,
-- Journey.lua, SmartDetours.lua, Itinerary.lua, TravelHistory.lua and the
-- bookmark additions to MyPins.lua.
-- Run from the repo root: lua5.1 tests/navigation6_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "MyPins.lua", "Wayfinding.lua",
    "Landmarks.lua", "AdventureGPS.lua", "Journey.lua", "SmartDetours.lua", "Itinerary.lua", "TravelHistory.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local LM, GPS, RR, J, SD, IT, TH, MP = Engine.Landmarks, Engine.AdventureGPS, Engine.ReturnRoute, Engine.Journey,
    Engine.SmartDetours, Engine.Itinerary, Engine.TravelHistory, Engine.MyPins
print("AetherGuide advanced navigation (6.0 phase 1)")

local W, Hh = 1000, 1000 -- a map 1000 yards across

test("landmarks come from services, mailboxes, areas and pins, never made up", function()
    local list = LM.Build({
        services = { { 295, "Innkeeper Farley", "vendor", "Alliance", 43.77, 65.8, "Innkeeper" },
                     { 295, "Innkeeper Farley", "inn", "Alliance", 43.77, 65.8, "Innkeeper" },
                     { 352, "Dungar Longdrink", "flight", "Alliance", 70, 72, "Gryphon Master" },
                     { 151, "Brog Hamfist", "vendor", "Alliance", 44, 66, "General Supplies" } },
        mailboxes = { 42.9, 65.5 },
        areas = { { name = "Goldshire", x = 42, y = 64 } },
        pins = { { x = 0.1, y = 0.1, note = "herbs" } },
    })
    local kinds = {}
    for _, l in ipairs(list) do kinds[l.kind] = (kinds[l.kind] or 0) + 1 end
    eq(kinds.inn, 1, "the inn once (not again as a vendor)"); eq(kinds.flight, 1, "flight master")
    eq(kinds.npc, 1, "a vendor"); eq(kinds.mailbox, 1, "mailbox"); eq(kinds.area, 1, "area"); eq(kinds.pin, 1, "pin")
    local lm = LM.Nearest(list, W, Hh, 0.437, 0.657, 45)
    eq(lm.kind, "inn", "the inn beats the vendor next to it")
    assert(lm.label:find("Innkeeper Farley", 1, true), lm.label)
    eq(LM.Nearest(list, W, Hh, 0.9, 0.9, 45), nil, "nothing near")
    local past = LM.Along(list, W, Hh, 0.70, 0.40, 0.70, 0.72)
    eq(#past, 0, "the flight master is at the far end, not passed")
    past = LM.Along(list, W, Hh, 0.70, 0.60, 0.70, 0.95)
    eq(past[1] and past[1].kind, "flight", "passing the flight master")
end)

test("a path's turns: straightened, with the side and how sharp", function()
    -- East 200 yards, then south 200 yards (a right turn: the map's y grows south).
    local pts = { { x = 0.1, y = 0.1 }, { x = 0.2, y = 0.101 }, { x = 0.3, y = 0.1 }, { x = 0.3, y = 0.2 }, { x = 0.3, y = 0.3 } }
    local simple = GPS.Simplify(pts, W, Hh)
    eq(#simple, 3, "the small wobble is gone")
    eq(GPS.TurnWord(GPS.Bend(W, Hh, pts[1], pts[3], pts[5])), "turn right", "east then south")
    eq(GPS.TurnWord(GPS.Bend(W, Hh, pts[5], pts[3], pts[1])), "turn left", "north then west")
    eq(GPS.TurnWord(10), nil, "straight on"); eq(GPS.TurnWord(-45), "bear left", "a slight bend")
    eq(GPS.TurnWord(170), "turn sharply right", "nearly back")
    local dirs = GPS.Directions(pts, W, Hh, {})
    eq(#dirs, 2, "one turn and the arrival"); eq(dirs[1].kind, "turn", "turn")
    eq(math.floor(dirs[1].at + 0.5), 200, "200 yards on")
    eq(GPS.Sentence(dirs[1]), "In 200 yards, turn right.", "sentence")
    eq(GPS.Sentence(dirs[2], 200), "The step is 200 yards on.", "arrival")
    eq(GPS.LineFor(dirs), "Next: In 200 yards, turn right.", "the line under the step")
end)

test("turns and arrivals name the landmark there", function()
    local pts = { { x = 0.1, y = 0.1 }, { x = 0.3, y = 0.1 }, { x = 0.3, y = 0.3 } }
    local lms = { { x = 0.3, y = 0.11, kind = "inn", label = "the inn" }, { x = 0.2, y = 0.11, kind = "mailbox", label = "the mailbox" },
        { x = 0.31, y = 0.3, kind = "area", label = "Goldshire" } }
    local dirs = GPS.Directions(pts, W, Hh, lms)
    eq(GPS.Sentence(dirs[1]), "In 200 yards, turn right at the inn.", "at the inn")
    eq(GPS.Sentence(dirs[1], 10), "Now turn right at the inn.", "close")
    eq(GPS.Sentence(dirs[2], 200), "The step is 200 yards on, by Goldshire.", "by the area")
    dirs = GPS.Directions(pts, W, Hh, { lms[2] })
    eq(GPS.Sentence(dirs[1]), "In 200 yards, past the mailbox, turn right.", "past the mailbox")
end)

test("off the route: well away from where you left it, and further from the step", function()
    local anchor = { world = { cont = 0, x = 0, y = 0 } }
    local step = { cont = 0, x = 100, y = 0 }
    eq(RR.IsOff(anchor, { cont = 0, x = 50, y = 0 }, step), false, "on the way")
    eq(RR.IsOff(anchor, { cont = 0, x = -300, y = 0 }, step), false, "not far enough yet")
    eq(RR.IsOff(anchor, { cont = 0, x = -600, y = 0 }, step), true, "wandered off")
    eq(RR.IsOff(anchor, { cont = 0, x = 500, y = 200 }, step), true, "past the step and away")
    eq(RR.IsOff(anchor, { cont = 1, x = 0, y = 0 }, step), true, "another continent")
    eq(RR.IsOff(nil, { cont = 0, x = 0, y = 0 }, step), false, "no spot known")
    local best = RR.Best({ { idx = 5, seconds = 200, skipped = 0 }, { idx = 9, seconds = 60, skipped = 4 } })
    eq(best.idx, 9, "the closer step ahead, even with skipped steps counted")
    best = RR.Best({ { idx = 5, seconds = 100, skipped = 0 }, { idx = 9, seconds = 60, skipped = 4 } })
    eq(best.idx, 5, "skipping four steps isn't worth 40 seconds")
    eq(RR.Best({ { idx = 5 } }), nil, "no way known")
end)

test("the return assistant notices and says the way back", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 9001, x = 50, y = 50 }), H.at("TURNIN", { questId = 9001, x = 60, y = 50 }) })
    Engine:SelectGuide(g.id, 1)
    H.player.x, H.player.y = 0.5, 0.5
    RR.anchor = nil
    RR:Tick()
    assert(RR.anchor, "at the step: on the route")
    eq(RR.off, false, "not off")
    H.player.x, H.player.y = 0.5, 1.0
    RR:Tick()
    eq(RR.off, true, "500 yards away from the route")
    local line = RR:Line()
    assert(line and line:find("back to step 1", 1, true) and line:find("/ag return", 1, true), tostring(line))
    H.player.x, H.player.y = 0.5, 0.5
    RR:Tick()
    eq(RR.off, false, "back")
end)

test("the journey groups steps by zone", function()
    local function It(idx, zone, q, x) return { idx = idx, zone = zone, step = { questId = q }, world = x and { cont = 0, x = x, y = 0 } } end
    local s = J.Stretches({ It(1, "Elwynn", 1, 0), It(2, "Elwynn", 1, 100), It(3, "Elwynn", 2, 300),
        It(4, "Westfall", 3, 2000), It(5, "Westfall", 4), It(6, "Elwynn", 5, 0) })
    eq(#s, 3, "Elwynn, Westfall, Elwynn again")
    eq(s[1].steps, 3, "steps"); eq(s[1].quests, 2, "two quests"); eq(s[1].yards, 300, "walking")
    eq(s[1].first, 1, "first"); eq(s[1].last, 3, "last")
    local from, to = J.Ends(s[1], s[2])
    eq(from.x, 300, "from the last step with a place"); eq(to.x, 2000, "to the first")
end)

test("the journey lines for the guide you're on", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 9101 }), H.at("COMPLETE", { questId = 9101, x = 55 }),
        H.at("TURNIN", { questId = 9101, x = 60 }) })
    Engine:SelectGuide(g.id, 1)
    local lines = J:Lines(10)
    assert(lines[1]:find("The next 3 steps", 1, true), lines[1])
end)

test("a detour's added time is the way there and on, minus the way straight", function()
    local me, goal = { cont = 0, x = 0, y = 0 }, { cont = 0, x = 700, y = 0 }
    local added = SD.Added(me, { cont = 0, x = 350, y = 0 }, goal, 7, 0)
    eq(math.floor(added + 0.5), 0, "on the way: nothing added")
    added = SD.Added(me, { cont = 0, x = 0, y = 70 }, goal, 7, 10)
    assert(added > 10 and added < 25, "a little off the way: " .. added)
    eq(SD.Added(me, { cont = 1, x = 0, y = 0 }, goal, 7, 0), nil, "another continent")
    local ranked = SD.Rank({ { name = "far", world = { cont = 0, x = 0, y = 2000 }, stay = 0 },
        { name = "near", world = { cont = 0, x = 100, y = 20 }, stay = 30 },
        { name = "the step", world = { cont = 0, x = 690, y = 0 }, stay = 0 },
        { name = "closer", world = { cont = 0, x = 200, y = 5 }, stay = 0 } }, me, goal, 7, 180)
    eq(#ranked, 2, "too far and the step itself left out")
    eq(ranked[1].name, "closer", "the least added first")
end)

test("trip stops go in the quickest order", function()
    -- Stops on a line at 300, 100, 200 yards: from 0 the order is 2, 3, 1.
    local x = { [0] = 0, 300, 100, 200 }
    local order, total = IT.Order(3, function(i, j) return math.abs(x[i] - x[j]) end)
    eq(table.concat(order, ","), "2,3,1", "nearest first"); eq(total, 300, "total")
    -- A trap for nearest-first: 2-opt fixes it.
    local p = { [0] = { 0, 0 }, { 1, 0 }, { -1.5, 0 }, { 3, 0 }, { -3, 0 } }
    local function c(i, j) return math.abs(p[i][1] - p[j][1]) end
    local o, t = IT.Order(4, c)
    assert(t <= 9.0001, "total " .. t .. " order " .. table.concat(o, ","))
    eq(select(2, IT.Order(2, function(i, j) if j == 2 and i == 0 then return nil end return 1 end)), 2, "no way known goes last")
end)

test("trip places are found by name in the add-on's data", function()
    local src = {
        services = { [1429] = { { 295, "Innkeeper Farley", "inn", "Alliance", 43.77, 65.8, "Innkeeper" },
                                { 1, "Grom Hammer", "vendor", "Horde", 10, 10, "Weaponsmith" } } },
        flightNodes = { { name = "Lakeshire, Redridge", factionMask = 1, npcCandidates = { { mapId = 1433, x = 25.5, y = 59.4 } } },
                        { name = "Crossroads, The Barrens", factionMask = 2, npcCandidates = { { mapId = 1413, x = 51, y = 30 } } } },
        areas = { [1429] = { { name = "Goldshire", x = 42, y = 64 } } },
    }
    local f = IT.Search("farley", src, "Alliance")
    eq(#f, 1, "the innkeeper"); eq(f[1].map, 1429, "map")
    eq(#IT.Search("weaponsmith", src, "Alliance"), 0, "the other faction's vendor")
    f = IT.Search("lakeshire", src, "Alliance")
    eq(f[1].name, "Lakeshire flight master", "flight path by town"); eq(f[1].exact, true, "exact")
    eq(#IT.Search("crossroads", src, "Alliance"), 0, "Horde flight path")
    eq(IT.Search("goldshire", src, "Alliance")[1].name, "Goldshire", "named area")
end)

test("a trip: add, plan, go and arrive stop by stop", function()
    AetherGuideCharDB.trip = nil
    Engine.Travel.PlayerWorld = function() return { cont = 0, x = H.player.x * 1000, y = H.player.y * 1000 } end
    MP.Here = function() return 1429, H.player.x, H.player.y end
    H.player.x, H.player.y = 0.1, 0.1
    Engine.slashCommands.trip.fn("add here far")
    H.player.x, H.player.y = 0.5, 0.5
    Engine.slashCommands.trip.fn("add here mid")
    for _ = 1, 10 do Engine:RunJobsOnce(1) end
    H.player.x, H.player.y = 0.6, 0.6
    Engine.slashCommands.trip.fn("go")
    for _ = 1, 10 do Engine:RunJobsOnce(1) end
    local stops = AetherGuideCharDB.trip.stops
    eq(stops[1].name, "mid", "the closer stop first")
    assert(MP.target and MP.target.label:find("mid", 1, true), "the arrow points at it")
    H.player.x, H.player.y = 0.5, 0.5
    Engine:GetTravelHint({})
    eq(#stops, 1, "arrived: one stop left")
    assert(MP.target and MP.target.label:find("far", 1, true), "on to the next")
    H.player.x, H.player.y = 0.1, 0.1
    Engine:GetTravelHint({})
    eq(#AetherGuideCharDB.trip.stops, 0, "trip done"); eq(MP.target, nil, "arrow back on the step")
end)

test("travel history is off until turned on, capped and clearable", function()
    eq(Engine:GetSetting("travelHistory"), false, "off by default")
    AetherGuideCharDB.travelLog = nil
    TH:Tick()
    eq(AetherGuideCharDB.travelLog, nil, "nothing kept while off")
    local d = { zones = {}, routes = {} }
    for i = 1, TH.MAX_ROUTES + 5 do TH.AddRoute(d, { from = "a", to = "b", how = "walk", at = i }) end
    eq(#d.routes, TH.MAX_ROUTES, "routes capped"); eq(d.routes[1].at, 6, "oldest dropped")
    for i = 1, TH.MAX_ZONES + 3 do TH.Zone(d, i, "z" .. i, i) end
    local n = 0
    for _ in pairs(d.zones) do n = n + 1 end
    eq(n, TH.MAX_ZONES, "zones capped"); eq(d.zones[1], nil, "least recent zone dropped")
    eq(TH.How({ taxi = true }), "fly", "flight"); eq(TH.How({ hearth = true }), "hearth", "hearth")
    eq(TH.How({ otherContinent = true }), "ship", "boat"); eq(TH.How({}), "walk", "on foot")
    local top = TH.TopRoutes({ routes = { { from = "a", to = "b", how = "fly", secs = 60 }, { from = "a", to = "b", how = "fly", secs = 80 },
        { from = "b", to = "c", how = "walk" } } })
    eq(top[1].count, 2, "the route taken twice"); eq(top[1].secs, 140, "flight time")
end)

test("travel history records zones and trips while on", function()
    C_Map.GetMapInfo = function(m) return { name = m == 1429 and "Elwynn Forest" or "Westfall", mapType = 3, parentMapID = 13 } end
    Engine:SetSetting("travelHistory", true)
    AetherGuideCharDB.travelLog = nil
    local t = 100
    GetTime = function() return t end
    H.player.map, H.player.x, H.player.y = 1429, 0.5, 0.5
    TH:Tick()
    t = t + 2; H.player.x = 0.51
    TH:Tick()
    t = t + 2; H.player.map = 1436
    TH:Tick()
    local d = AetherGuideCharDB.travelLog
    eq(d.zones[1429].visits, 1, "one visit"); assert(d.zones[1429].yards > 9, "walked")
    eq(d.routes[#d.routes].to, "Westfall", "the trip"); eq(d.routes[#d.routes].how, "walk", "on foot")
    assert(#TH:Lines() > 0, "lines")
    Engine.slashCommands.travels.fn("clear")
    eq(AetherGuideCharDB.travelLog, nil, "cleared")
    Engine:SetSetting("travelHistory", false)
    H.player.map = 1429
end)

test("pins: named by landmark, sorted by distance, renamed and deleted", function()
    AetherGuideDB.myPins = nil
    local list = { { mapId = 1, x = 0.9, y = 0 }, { mapId = 1, x = 0.1, y = 0 }, { mapId = 2, x = 0, y = 0 } }
    local by = MP.ByDistance(list, function(p) return p.mapId == 1 and p.x * 1000 or nil end)
    eq(by[1].n, 2, "closest first"); eq(by[3].n, 3, "unknown distance last")
    eq(MP.Name({ note = "a", place = "b", zone = "c" }), "a", "your note first")
    eq(MP.Name({ place = "b", zone = "c" }), "b", "then the landmark")
    MP.Here = function() return 1429, 0.4, 0.6 end
    Engine.slashCommands.pin.fn("")
    Engine.slashCommands.pin.fn("cave")
    Engine.slashCommands.pins.fn("rename 1 the old mine")
    eq(AetherGuideDB.myPins[1].note, "the old mine", "renamed")
    Engine.slashCommands.pins.fn("delete 1")
    eq(#AetherGuideDB.myPins, 1, "deleted"); eq(AetherGuideDB.myPins[1].note, "cave", "the other stays")
    eq(#MP.Items(), 1, "on the dashboard")
    Engine.slashCommands.pins.fn("clear")
end)

H.done()
