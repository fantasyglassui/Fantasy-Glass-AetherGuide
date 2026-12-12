-- AetherGuide/Itinerary.lua
-- Travel itinerary (6.0 #6005): plan a trip through several stops, across
-- maps and continents, in a sensible order. Each leg is timed with the same
-- planner as the arrow (Travel.lua: the flight paths you know, boats and
-- zeppelins, your Hearthstone, or on foot), and the stops are put in the
-- order that takes least time from where you are.
--
--   /ag trip                     your stops in order, with the time of each leg
--   /ag trip add                 add where you stand (add here <name>)
--   /ag trip add pin <n>         add one of your pins (/ag pins)
--   /ag trip add step <n>        add a step of the guide you're on
--   /ag trip add quests          every quest in your log (8.0, RouteOptimizer.lua)
--   /ag trip add inn             the nearest inn on your map (also flight,
--                                mailbox, trainer, vendor)
--   /ag trip add <name>          a place or NPC by name: "Lakeshire",
--                                "Innkeeper Farley", "Weaponsmith"
--   /ag trip remove <n>, /ag trip clear
--   /ag trip go                  the arrow takes you stop by stop
--   /ag trip stop                the arrow goes back to your step
-- Stops are kept per character (up to 12). Only places the add-on has data
-- for can be found by name: services, flight paths, named areas and pins.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local IT = {}
E.Itinerary = IT

IT.MAX = 12
IT.BIG = 1e6          -- seconds: no way known between two stops
IT.HOME = 6

local function Trip()
    if type(AetherGuideCharDB) ~= "table" then return { stops = {} } end
    local t = AetherGuideCharDB.trip
    if type(t) ~= "table" then t = { stops = {} }; AetherGuideCharDB.trip = t end
    if type(t.stops) ~= "table" then t.stops = {} end
    return t
end
IT.Trip = Trip

local function Say(text) E:Print(text) end

local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.max(1, math.floor(s / 60 + 0.5)))
end

---------------------------------------------------------------------------
-- Pure: the order of the stops
---------------------------------------------------------------------------
-- n stops; cost(i, j) seconds from i to j, where 0 is where you start.
-- Returns the order (a list of stop numbers) and its total. Nearest stop
-- first, then improved by reversing stretches of it (2-opt) while that helps.
function IT.Order(n, cost)
    local order, left = {}, {}
    for i = 1, n do left[i] = true end
    local at = 0
    for _ = 1, n do
        local best, bestC
        for j = 1, n do
            if left[j] then
                local c = cost(at, j) or IT.BIG
                if not bestC or c < bestC then best, bestC = j, c end
            end
        end
        order[#order + 1] = best
        left[best] = nil
        at = best
    end
    local function Total(o)
        local t, prev = 0, 0
        for _, s in ipairs(o) do t = t + (cost(prev, s) or IT.BIG); prev = s end
        return t
    end
    local total = Total(order)
    local better = true
    local rounds = 0
    while better and rounds < 50 do
        better, rounds = false, rounds + 1
        for i = 1, n - 1 do
            for k = i + 1, n do
                local o = {}
                for a = 1, i - 1 do o[#o + 1] = order[a] end
                for a = k, i, -1 do o[#o + 1] = order[a] end
                for a = k + 1, n do o[#o + 1] = order[a] end
                local t = Total(o)
                if t + 0.01 < total then order, total, better = o, t, true end
            end
        end
    end
    return order, total
end

---------------------------------------------------------------------------
-- Finding stops
---------------------------------------------------------------------------
local function Side() return UnitFactionGroup and E.Plain(UnitFactionGroup("player")) or nil end

local function World(map, x, y)
    local T = E.Travel
    return T and T.ToWorld and T.ToWorld(map, x, y) or nil
end

local function Me()
    local T = E.Travel
    return T and T.PlayerWorld and T:PlayerWorld() or nil
end

local function Here()
    local MP = E.MyPins
    if MP and MP.Here then return MP:Here() end
end

local KINDS = { inn = "inn", innkeeper = "inn", flight = "flight", flights = "flight", trainer = "trainer",
    vendor = "vendor", mailbox = "mailbox", mail = "mailbox" }

-- The nearest service of a kind on the map you're on, as a stop.
function IT:NearestKind(kind)
    local map, x, y = Here()
    if not map then return nil end
    if kind == "mailbox" then
        local G = E.Guidance
        local d = G and G.Data and G:Data()
        local m = d and d.mailboxes and d.mailboxes[map]
        local best, bd
        for i = 1, #(m or {}) - 1, 2 do
            local dd = (m[i] / 100 - x) ^ 2 + (m[i + 1] / 100 - y) ^ 2
            if not bd or dd < bd then best, bd = i, dd end
        end
        if best then return { name = L["the mailbox"], map = map, x = m[best] / 100, y = m[best + 1] / 100 } end
        return nil
    end
    local R = E.ReferenceWorld
    local class
    if kind == "trainer" and UnitClass then class = select(1, UnitClass("player")) end
    local s = R and R.Nearest and R:Nearest(map, x, y, kind, Side(), class)
    if not s then return nil end
    local name = s[2]
    if type(s[7]) == "string" and s[7] ~= "" then name = ("%s (%s)"):format(s[2], s[7]) end
    return { name = name, map = map, x = s[5] / 100, y = s[6] / 100 }
end

-- Places whose name holds the words: services, flight paths and named areas
-- on any map. Pure on the data: src = { services = { [map] = {...} },
-- flightNodes = {...}, areas = { [map] = {...} } }; side = "Alliance"/"Horde".
function IT.Search(words, src, side)
    words = tostring(words or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local out = {}
    if words == "" then return out end
    local function Has(s) return type(s) == "string" and s:lower():find(words, 1, true) ~= nil end
    for map, list in pairs(src.services or {}) do
        for _, s in ipairs(list) do
            if (s[4] == "" or s[4] == "Both" or s[4] == side or not side) and (Has(s[2]) or Has(s[7])) then
                local name = s[2]
                if type(s[7]) == "string" and s[7] ~= "" then name = ("%s (%s)"):format(s[2], s[7]) end
                out[#out + 1] = { name = name, map = map, x = s[5] / 100, y = s[6] / 100, exact = s[2]:lower() == words }
            end
        end
    end
    local mask = side == "Alliance" and 1 or side == "Horde" and 2 or nil
    for _, n in ipairs(src.flightNodes or {}) do
        local c = n.npcCandidates and n.npcCandidates[1]
        if c and Has(n.name) and (not mask or n.factionMask == mask or n.factionMask == 3) then
            out[#out + 1] = { name = (L["%s flight master"]):format((tostring(n.name):match("^([^,]+)"))), map = c.mapId,
                x = c.x / 100, y = c.y / 100, exact = (tostring(n.name):match("^([^,]+)") or ""):lower() == words }
        end
    end
    for map, list in pairs(src.areas or {}) do
        for _, a in ipairs(list) do
            if Has(a.name) then out[#out + 1] = { name = a.name, map = map, x = a.x / 100, y = a.y / 100, exact = a.name:lower() == words } end
        end
    end
    return out
end

-- The best match: an exact name first, then the one closest to you.
function IT:Find(words)
    local R = E.ReferenceWorld
    local src = {}
    src.services = R and R.Data and R:Data("services") or nil
    local t = R and R.Data and R:Data("transport")
    src.flightNodes = t and t.flightNodes or nil
    local P = E.Places
    if P then
        if P.EnsureData then pcall(P.EnsureData, P) end
        src.areas = P.areas
    end
    local found = IT.Search(words, src, Side())
    local me = Me()
    local best, bestScore
    for _, f in ipairs(found) do
        local w = World(f.map, f.x, f.y)
        local d = (w and me and w.cont == me.cont) and math.sqrt((w.x - me.x) ^ 2 + (w.y - me.y) ^ 2) or IT.BIG
        local score = d + (f.exact and 0 or IT.BIG * 2)
        if w and (not bestScore or score < bestScore) then best, bestScore = f, score end
    end
    return best, #found
end

---------------------------------------------------------------------------
-- Planning the order (a background job: it times every pair of stops)
---------------------------------------------------------------------------
IT.legs = nil      -- { [i] = { seconds, text } } for the saved order: leg to stop i
IT.planning = false
IT.gen = 0         -- a newer plan makes an older one give up

local function Leg(a, b, ctx)
    local T = E.Travel
    if not (a and b) then return IT.BIG, nil end
    if T and T.Plan and T.Context then
        local ok, plan = pcall(T.Plan, T, a, b, ctx or T:Context())
        if ok and plan then
            local h = T:FirstHint(plan, a)
            return plan.cost, h and h.text
        end
    end
    if a.cont ~= b.cont then return IT.BIG, nil end
    local speed = T and T.Speed and T:Speed() or 7
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / speed, L["on foot"]
end
IT.Leg = Leg

function IT:Plan(done)
    IT.gen = IT.gen + 1
    local gen = IT.gen
    local trip = Trip()
    local stops = trip.stops
    local points = { [0] = Me() }
    for i, s in ipairs(stops) do points[i] = World(s.map, s.x, s.y) end
    local n = #stops
    local cost, text = {}, {}
    local row = 0
    local T = E.Travel
    local okCtx, ctx = false, nil
    if T and T.Context then okCtx, ctx = pcall(T.Context, T) end
    if not okCtx then ctx = nil end
    local function Finish(order)
        if gen ~= IT.gen then return end
        local sorted, legs, prev = {}, {}, 0
        for k, i in ipairs(order) do
            sorted[k] = stops[i]
            legs[k] = { seconds = cost[prev][i], text = text[prev][i] }
            prev = i
        end
        for k = 1, n do stops[k] = sorted[k] end
        IT.legs, IT.planning = legs, false
        if done then done() end
    end
    -- 8.0 (RouteOptimizer.lua): the order is worked out in the background too.
    local function Order()
        local function Cost(i, j) return cost[i] and cost[i][j] end
        local RO = E.RouteOptimizer
        if RO and RO.SolveLater then RO:SolveLater(n, Cost, function(order) Finish(order) end)
        else Finish(IT.Order(n, Cost)) end
    end
    IT.planning = true
    local function Step()
        if gen ~= IT.gen then return true end
        if row > n then Order(); return true end
        cost[row], text[row] = {}, {}
        for j = 1, n do
            if j ~= row then cost[row][j], text[row][j] = Leg(points[row], points[j], ctx) end
        end
        row = row + 1
        if row > n then Order(); return true end
        return false
    end
    if not E.AddJob or not E:AddJob("itinerary" .. gen, Step, { owner = "Itinerary" }) then
        while not Step() do end
    end
end

---------------------------------------------------------------------------
-- Following the trip
---------------------------------------------------------------------------
local function Label(k, s) return (L["Trip stop %d: %s"]):format(k, s.name) end

function IT:GoNext()
    local stops = Trip().stops
    local s = stops[1]
    local MP = E.MyPins
    if not (s and MP) then Trip().going = nil; return false end
    Trip().going = true
    return MP:PointAt(s.map, s.x, s.y, Label(1, s), { onArrive = function() IT:Arrived() end })
end

function IT:Arrived()
    local trip = Trip()
    local s = table.remove(trip.stops, 1)
    if IT.legs then table.remove(IT.legs, 1) end
    if #trip.stops == 0 then
        trip.going = nil
        IT.legs = nil
        return Say((L["You're at %s: that was the last stop. The arrow is back on your step."]):format(s and s.name or "?"))
    end
    local nextLeg = IT.legs and IT.legs[1]
    Say((L["You're at %s. Next: %s%s."]):format(s and s.name or "?", trip.stops[1].name,
        (nextLeg and nextLeg.seconds and nextLeg.seconds < IT.BIG) and (" " .. (L["(about %s)"]):format(FormatTime(nextLeg.seconds))) or ""))
    IT:GoNext()
end

function IT:Lines()
    local trip = Trip()
    local out = {}
    local total = 0
    for k, s in ipairs(trip.stops) do
        local leg = IT.legs and IT.legs[k]
        local line = ("%d. %s"):format(k, s.name)
        if s.zone then line = line .. ", " .. s.zone end
        if leg and leg.seconds and leg.seconds < IT.BIG then
            line = line .. " - " .. (L["about %s"]):format(FormatTime(leg.seconds))
            if leg.text then line = line .. ": " .. leg.text end
            total = total + leg.seconds
        elseif leg then
            line = line .. " - " .. L["no way known from the stop before"]
        end
        out[#out + 1] = line
    end
    if total > 0 then out[#out + 1] = (L["In all about %s."]):format(FormatTime(total)) end
    return out
end

local function Show()
    if #Trip().stops == 0 then return Say(L["No stops yet. Try /ag trip add inn, /ag trip add pin 1 or /ag trip add Lakeshire."]) end
    Say(L["Your trip, in the quickest order:"])
    for _, l in ipairs(IT:Lines()) do AetherGuide.Out("  " .. l) end
    AetherGuide.Out("  " .. (Trip().going and L["/ag trip stop points the arrow back at your step."] or L["/ag trip go: the arrow takes you stop by stop."]))
end

local function AddStop(stop)
    local stops = Trip().stops
    if #stops >= IT.MAX then return Say(L["That's 12 stops already: /ag trip remove 1 makes room."]) end
    local LM = E.Landmarks
    stop.zone = stop.zone or (LM and LM.MapName and LM.MapName(stop.map)) or nil
    stops[#stops + 1] = stop
    IT.legs = nil
    Say((L["Added to your trip: %s."]):format(stop.name))
    IT:Plan(function()
        Show()
        if Trip().going then IT:GoNext() end
    end)
end

-- Several stops at once (7.0: reputation and collection routes). Stops
-- already on the trip are left as they are; returns how many were added.
function IT:AddStops(list)
    local stops = Trip().stops
    local LM = E.Landmarks
    local n = 0
    for _, stop in ipairs(list or {}) do
        if #stops >= IT.MAX then break end
        if type(stop) == "table" and stop.map and stop.x and stop.y then
            stop.zone = stop.zone or (LM and LM.MapName and LM.MapName(stop.map)) or nil
            stops[#stops + 1] = stop
            n = n + 1
        end
    end
    if n > 0 then
        IT.legs = nil
        IT:Plan(function() if Trip().going then IT:GoNext() end end)
    end
    return n
end

E:RegisterSlash("trip", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local trip = Trip()
    -- An expedition, scenic way or atlas trip is going: next and stop are for it.
    local other = E.Trip
    if other and other.Slash and other.Current and other:Current() and not trip.going
        and (word == "" or word == "next" or word == "skip" or word == "stop" or word == "off") then
        return other.Slash(rest)
    end
    if word == "add" then
        local a1, a2 = arg:match("^(%S*)%s*(.-)$")
        a1 = (a1 or ""):lower()
        if arg == "" or a1 == "here" then
            local map, x, y = Here()
            if not map then return Say(L["Your spot can't be read here."]) end
            local LM = E.Landmarks
            local name = (a1 == "here" and a2 ~= "" and a2) or (LM and LM:SpotName(map, x, y)) or L["Here"]
            return AddStop({ name = name, map = map, x = x, y = y })
        elseif a1 == "pin" then
            local p = AetherGuideDB and AetherGuideDB.myPins and AetherGuideDB.myPins[tonumber(a2) or 0]
            if not p then return Say(L["there's no pin with that number."]) end
            return AddStop({ name = E.MyPins.Name(p), map = p.mapId, x = p.x, y = p.y, zone = p.zone })
        elseif a1 == "step" then
            local g = E:GetActiveGuide()
            local n = tonumber(a2)
            local s = g and n and g.steps[n]
            local map, x, y
            if s then map, x, y = E:GetStepPoint(s) end
            if not map then return Say(L["That step has no place to go to."]) end
            local J = E.Journey
            return AddStop({ name = (L["Step %d: %s"]):format(n, J and J.Describe(s) or s.action), map = map, x = x, y = y })
        elseif a1 == "quests" and E.RouteOptimizer then
            local added, missing = E.RouteOptimizer:AddQuests()
            if added == 0 and missing == 0 then return Say(L["No quests in your log that aren't on the trip already."]) end
            Say((L["Added %d of your quests to the trip; the trip now follows your quest log."]):format(added))
            if missing > 0 then Say((L["%d quests have no known place, so they were left out."]):format(missing)) end
            return
        elseif KINDS[a1] and a2 == "" then
            local stop = IT:NearestKind(KINDS[a1])
            if not stop then return Say(L["None of those on the map you're on."]) end
            return AddStop(stop)
        end
        local stop, count = IT:Find(arg)
        if not stop then return Say((L["No place called \"%s\" in the add-on's data."]):format(arg)) end
        if count > 1 then Say((L["%d places match: taking the best one."]):format(count)) end
        return AddStop(stop)
    elseif word == "remove" or word == "delete" then
        local n = tonumber(arg)
        if not (n and trip.stops[n]) then return Say(L["No stop with that number: /ag trip lists them."]) end
        local s = table.remove(trip.stops, n)
        if IT.legs then IT.legs = nil end
        Say((L["Removed from your trip: %s."]):format(s.name))
        if n == 1 and trip.going then IT:GoNext() end
        return
    elseif word == "clear" then
        trip.stops, trip.going, trip.fromQuests, IT.legs = {}, nil, nil, nil
        local MP = E.MyPins
        if MP and MP.target and MP.target.onArrive then MP:Stop() end
        return Say(L["Your trip is cleared."])
    elseif word == "go" then
        if #trip.stops == 0 then return Say(L["No stops yet. Try /ag trip add inn, /ag trip add pin 1 or /ag trip add Lakeshire."]) end
        IT:Plan(function()
            if IT:GoNext() then Say((L["The arrow points at your first stop: %s."]):format(trip.stops[1].name))
            else Say(L["The arrow can't point there from here."]) end
        end)
        return
    elseif word == "stop" then
        trip.going = nil
        local MP = E.MyPins
        if MP then MP:Stop() end
        return Say(L["the arrow is back on your step."])
    end
    if #trip.stops == 0 or (IT.legs and #IT.legs == #trip.stops) then return Show() end
    IT:Plan(Show)
end, L["plan a trip through several stops in the quickest order (add, remove, go, stop, clear)"])

---------------------------------------------------------------------------
-- The dashboard's home: Your trip
---------------------------------------------------------------------------
function IT.HomeItems()
    local out = {}
    for k, s in ipairs(Trip().stops) do
        if k > IT.HOME then break end
        out[#out + 1] = {
            text = ("%d. %s"):format(k, s.name),
            icon = "Interface\\Icons\\INV_Misc_Map_01",
            tip = function()
                local lines = { s.zone or "" }
                local leg = IT.legs and IT.legs[k]
                if leg and leg.seconds and leg.seconds < IT.BIG then lines[#lines + 1] = (L["about %s"]):format(FormatTime(leg.seconds)) end
                lines[#lines + 1] = L["Click to start the trip here."]
                return s.name, lines
            end,
            click = function()
                local stops = Trip().stops
                if k > 1 then table.insert(stops, 1, table.remove(stops, k)); IT.legs = nil end
                if IT:GoNext() then Say((L["The arrow points at your first stop: %s."]):format(stops[1].name)) end
            end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "trip", order = 60, head = L["Your trip"], items = IT.HomeItems })
end

-- After a reload, carry on with the trip you were on.
E:OnGameEvent("PLAYER_ENTERING_WORLD", "Itinerary", function()
    local MP = E.MyPins
    if Trip().going and #Trip().stops > 0 and MP and not MP.target then IT:GoNext() end
end)
