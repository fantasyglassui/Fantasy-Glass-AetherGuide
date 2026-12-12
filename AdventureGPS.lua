-- AetherGuide/AdventureGPS.lua
-- 6.0 phase 1: finding your way.
--
--   * Adventure GPS (#6001): the arrow and its distance were there; this adds
--     the next turn when the way isn't straight. The terrain path the arrow
--     follows (TerrainNavigation.lua) is straightened out, and the first real
--     bend becomes a line under the step: "Next: in 120 yards, turn left at
--     the inn." /ag gps gives the whole way: flights, boats and every turn,
--     with the landmarks you pass (Landmarks.lua).
--   * Return-to-route assistant (#6004): the add-on remembers the last spot
--     where you were on the route (at the step, or where you finished one).
--     When you've wandered well away from it, a line says how long the way
--     back takes and how (a flight, your Hearthstone, or running past a
--     landmark). /ag return compares going back to the step with picking the
--     route up at a closer step ahead (Wayfinding.lua's /ag closer), and
--     /ag return left points the arrow at where you left the route.
-- Nothing is saved: the spot where you left the route lasts until you log out.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GPS = {}
E.AdventureGPS = GPS

GPS.TURN_MIN = 30        -- degrees: a smaller bend is still "straight on"
GPS.SIMPLIFY = 20        -- yards: the terrain grid zig-zags less than this
GPS.NOW = 15             -- yards: a turn this close is "now"

E:RegisterSetting({ key = "gpsTurns", section = "map", default = true,
    label = L["Say the next turn under the step"],
    tooltip = L["When the arrow follows a path around cliffs or water, a line says where the next turn is and which way. /ag gps lists the whole way."],
    onChange = function() GPS.line = nil; if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end end })

---------------------------------------------------------------------------
-- Turns on a path (pure; points are { x, y } on one map, 0-1; w, h are the
-- map's size in yards)
---------------------------------------------------------------------------
local function Yards(w, h, a, b) return math.sqrt(((a.x - b.x) * w) ^ 2 + ((a.y - b.y) * h) ^ 2) end

local function SegDist(w, h, p, a, b)
    local LM = E.Landmarks
    if LM and LM.ToSegment then return (LM.ToSegment(w, h, p.x, p.y, a.x, a.y, b.x, b.y)) end
    return Yards(w, h, p, a)
end

-- Fewer points, same shape (Douglas-Peucker, without recursion).
function GPS.Simplify(points, w, h, tol)
    tol = tol or GPS.SIMPLIFY
    local n = #points
    if n <= 2 then return points end
    local keep = { [1] = true, [n] = true }
    local stack = { { 1, n } }
    while #stack > 0 do
        local seg = table.remove(stack)
        local a, b = seg[1], seg[2]
        local far, at = 0, nil
        for i = a + 1, b - 1 do
            local d = SegDist(w, h, points[i], points[a], points[b])
            if d > far then far, at = d, i end
        end
        if at and far > tol then
            keep[at] = true
            stack[#stack + 1] = { a, at }
            stack[#stack + 1] = { at, b }
        end
    end
    local out = {}
    for i = 1, n do if keep[i] then out[#out + 1] = points[i] end end
    return out
end

-- The bend at b coming from a and going to c, in degrees: positive turns
-- right (the map's y grows southward), negative left.
function GPS.Bend(w, h, a, b, c)
    local a1 = math.atan2((b.y - a.y) * h, (b.x - a.x) * w)
    local a2 = math.atan2((c.y - b.y) * h, (c.x - b.x) * w)
    local d = a2 - a1
    while d > math.pi do d = d - 2 * math.pi end
    while d <= -math.pi do d = d + 2 * math.pi end
    return d * 180 / math.pi
end

GPS.WORDS = {
    { 60, L["bear left"], L["bear right"] },
    { 135, L["turn left"], L["turn right"] },
    { 181, L["turn sharply left"], L["turn sharply right"] },
}
function GPS.TurnWord(deg)
    local a = math.abs(deg)
    if a < GPS.TURN_MIN then return nil end
    for _, w in ipairs(GPS.WORDS) do
        if a < w[1] then return deg < 0 and w[2] or w[3] end
    end
end

-- The way as instructions: { { kind = "turn", at, word, lm, past }, ...,
-- { kind = "arrive", at, lm } }. at = yards from the start along the path;
-- lm = landmark at the turn (or at the end); past = landmarks on the way
-- there. landmarks: Landmarks.lua's list for the map (may be empty).
function GPS.Directions(points, w, h, landmarks)
    local LM = E.Landmarks
    local pts = GPS.Simplify(points, w, h)
    local out, along, last = {}, 0, 1
    local function Past(fromIdx, toIdx)
        local past = {}
        if not (LM and landmarks and #landmarks > 0) then return past end
        local seen = {}
        for i = fromIdx, toIdx - 1 do
            local a, b = pts[i], pts[i + 1]
            for _, lm in ipairs(LM.Along(landmarks, w, h, a.x, a.y, b.x, b.y)) do
                if not seen[lm] then seen[lm] = true; past[#past + 1] = lm end
            end
        end
        return past
    end
    local function At(p)
        if not (LM and landmarks) then return nil end
        return (LM.Nearest(landmarks, w, h, p.x, p.y, LM.NEAR))
    end
    for i = 2, #pts do
        along = along + Yards(w, h, pts[i - 1], pts[i])
        if i < #pts then
            local word = GPS.TurnWord(GPS.Bend(w, h, pts[i - 1], pts[i], pts[i + 1]))
            if word then
                out[#out + 1] = { kind = "turn", at = along, word = word, lm = At(pts[i]), past = Past(last, i) }
                last = i
            end
        end
    end
    out[#out + 1] = { kind = "arrive", at = along, lm = #pts > 0 and At(pts[#pts]) or nil, past = Past(last, #pts) }
    return out
end

function GPS.Round(yards)
    if yards < 100 then return math.max(10, math.floor(yards / 10 + 0.5) * 10) end
    return math.floor(yards / 50 + 0.5) * 50
end

-- One instruction as a sentence. dist: yards to it from where you are (or
-- from the turn before, in a list). Pure.
function GPS.Sentence(d, dist)
    dist = dist or d.at
    local past = d.past and d.past[1] and d.past[1].label
    if d.kind == "arrive" then
        if d.lm then return (L["The step is %d yards on, by %s."]):format(GPS.Round(dist), d.lm.label) end
        if past then return (L["The step is %d yards on, past %s."]):format(GPS.Round(dist), past) end
        return (L["The step is %d yards on."]):format(GPS.Round(dist))
    end
    if dist < GPS.NOW then
        if d.lm then return (L["Now %s at %s."]):format(d.word, d.lm.label) end
        return (L["Now %s."]):format(d.word)
    end
    local r = GPS.Round(dist)
    if d.lm then return (L["In %d yards, %s at %s."]):format(r, d.word, d.lm.label) end
    if past then return (L["In %d yards, past %s, %s."]):format(r, past, d.word) end
    return (L["In %d yards, %s."]):format(r, d.word)
end

---------------------------------------------------------------------------
-- The way the arrow goes now
---------------------------------------------------------------------------
local function Hint(step)
    if not (step and E.GetTravelHint) then return nil end
    local ok, hint = pcall(E.GetTravelHint, E, step)
    return ok and type(hint) == "table" and hint or nil
end
GPS.Hint = Hint

-- Directions along the arrow's terrain path, or nil when it goes straight.
function GPS:Way(hint)
    if not (hint and hint.referenceMap and type(hint.referencePoints) == "table" and #hint.referencePoints >= 2) then return nil end
    local LM = E.Landmarks
    if not LM then return nil end
    local w, h = LM.Scale(hint.referenceMap)
    if not (w and h) then return nil end
    local lms = (LM and LM:Enabled()) and LM:ForMap(hint.referenceMap) or nil
    return GPS.Directions(hint.referencePoints, w, h, lms)
end

-- The line under the step: the next turn, or what the step is by when the
-- way is straight and short.
function GPS.LineFor(dirs)
    if not dirs or #dirs == 0 then return nil end
    local d = dirs[1]
    if d.kind == "turn" then return (L["Next: %s"]):format(GPS.Sentence(d)) end
    if d.lm and d.at <= 400 then return (L["Next: %s"]):format(GPS.Sentence(d)) end
    return nil
end

function GPS:Tick()
    local line
    if E:GetSetting("gpsTurns") ~= false and not (UnitOnTaxi and E.Plain(UnitOnTaxi("player"))) then
        local step = E.GetActiveStep and E:GetActiveStep()
        local hint = Hint(step)
        local ok, dirs = pcall(self.Way, self, hint)
        if ok then line = GPS.LineFor(dirs) end
    end
    if line ~= self.line then
        self.line = line
        if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    end
end

E:RegisterNoteLine("gpsTurn", function()
    if E:GetSetting("gpsTurns") == false then return nil end
    return GPS.line
end, 14)

local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.max(1, math.floor(s / 60 + 0.5)))
end
GPS.FormatTime = FormatTime

local function Speed() return E.Travel and E.Travel.Speed and E.Travel:Speed() or 7 end

-- Everything /ag gps says, as lines.
function GPS:Lines()
    local out = {}
    local step, idx = E:GetActiveStep()
    if not step then return { L["Pick a guide first."] } end
    local LM = E.Landmarks
    local here = LM and LM:Here()
    if here then out[#out + 1] = (L["You're at %s."]):format(here) end
    local d = E:GetDistanceToStep(step)
    if d then
        out[#out + 1] = (L["Step %d is %d yards away, about %s at your speed."]):format(idx, math.floor(d + 0.5), FormatTime(d / Speed()))
    else
        local where = E:GetStepWhere(step)
        out[#out + 1] = (L["Step %d is in %s."]):format(idx, where and where.zone or "?")
    end
    local hint = Hint(step)
    if hint and hint.text then out[#out + 1] = hint.text end
    if hint and hint.plan and E.Travel and E.Travel.Describe then
        for _, l in ipairs(E.Travel:Describe(hint.plan)) do out[#out + 1] = "  " .. l end
    end
    local dirs = self:Way(hint)
    if dirs then
        local prev = 0
        for i, dir in ipairs(dirs) do
            out[#out + 1] = ("  %d. %s"):format(i, GPS.Sentence(dir, dir.at - prev))
            prev = dir.at
        end
    elseif d then
        local W = E.Wayfinding
        local state = W and W.PathState and W:PathState()
        out[#out + 1] = state == "incomplete" and L["No path found on this map: the arrow points straight there."]
            or L["The way is straight: follow the arrow."]
        local map, x, y = E:GetStepPoint(step)
        local lm = LM and LM:Near(map, x, y)
        if lm then out[#out + 1] = (L["The step is by %s."]):format(lm.label) end
    end
    -- How sure the arrow is, and why (6.0 final #8).
    local W = E.Wayfinding
    if W and W.ConfidenceNow then
        local level, why = W:ConfidenceNow()
        if level then
            out[#out + 1] = (L["How sure the arrow is: %s."]):format(W.LEVEL_TEXT[level])
            for _, r in ipairs(why) do out[#out + 1] = "  " .. r end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9133): a landmark card for each verified leg: the few things you
-- pass, in order. A flight or a boat names where you board and get off; a
-- leg on foot lists the landmarks along the checked terrain path. A leg the
-- data doesn't vouch for gets no card, and says so.
---------------------------------------------------------------------------
GPS.CARD_MAX = 5

-- The landmarks of a set of directions, in the order you reach them, each
-- once, at most max. Pure.
function GPS.LandmarkSequence(dirs, max)
    max = max or GPS.CARD_MAX
    local out, seen = {}, {}
    local function add(lm)
        if lm and not seen[lm.label] and #out < max then seen[lm.label] = true; out[#out + 1] = lm.label end
    end
    for _, d in ipairs(dirs or {}) do
        for _, lm in ipairs(d.past or {}) do add(lm) end
        add(d.lm)
    end
    return out
end

-- Cards: { { title, marks = { labels }, verified } } for a plan's legs and
-- the walk on this map. plan = the travel planner's plan (or nil); dirs =
-- directions along the checked terrain path (or nil); pathChecked = the
-- path is from the terrain data. Pure.
function GPS.LegCards(plan, dirs, pathChecked)
    local cards = {}
    local Short = E.Travel and E.Travel.ShortName or tostring
    local function verified(leg) return leg.conf ~= nil and E:ConfidenceLevel(leg.conf) == "verified" end
    for _, leg in ipairs(plan and plan.legs or {}) do
        if leg.kind == "fly" or leg.kind == "ship" then
            local title = leg.kind == "fly" and (L["Flight from %s to %s"]):format(Short(leg.fromName), Short(leg.toName))
                or (L["Boat or zeppelin from %s to %s"]):format(Short(leg.fromName), Short(leg.toName))
            if verified(leg) then
                cards[#cards + 1] = { title = title, verified = true, marks = {
                    (leg.kind == "fly" and L["the flight master at %s"] or L["the dock at %s"]):format(Short(leg.fromName)),
                    (leg.kind == "fly" and L["the flight master at %s"] or L["the dock at %s"]):format(Short(leg.toName)) } }
            else
                cards[#cards + 1] = { title = title, verified = false, marks = {} }
            end
        elseif leg.kind == "hearth" then
            cards[#cards + 1] = { title = (L["Hearthstone to %s"]):format(Short(leg.toName)), verified = true,
                marks = { (L["the inn at %s"]):format(Short(leg.toName)) } }
        end
    end
    if dirs then
        local marks = GPS.LandmarkSequence(dirs)
        cards[#cards + 1] = { title = L["On foot on this map"], verified = pathChecked == true and #marks > 0,
            marks = pathChecked and marks or {} }
    end
    return cards
end

function GPS.CardLines(cards)
    local out = {}
    for _, c in ipairs(cards or {}) do
        if c.verified then
            out[#out + 1] = c.title .. ": " .. table.concat(c.marks, " > ")
        elseif c.title then
            out[#out + 1] = c.title .. ": " .. L["not verified, so no landmark card."]
        end
    end
    if #out == 0 then out[1] = L["No verified leg with landmarks on the way to this step."] end
    return out
end

function GPS:CardsNow()
    local step = E:GetActiveStep()
    if not step then return { L["Pick a guide first."] } end
    local hint = Hint(step)
    local dirs = self:Way(hint)
    local W = E.Wayfinding
    local checked = W and W.PathState and W:PathState() == "checked"
    return GPS.CardLines(GPS.LegCards(hint and hint.plan, dirs, checked))
end

E:RegisterSlash("gps", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "landmarks" then
        E:Print(L["Landmarks on each verified leg:"])
        for _, l in ipairs(GPS:CardsNow()) do AetherGuide.Out("  " .. l) end
        return
    elseif word == "floors" then
        local FL = E.Floors
        local lines = FL and FL.LedgerLines and FL.LedgerLines(FL:LedgerNow()) or {}
        if #lines == 0 then return E:Print(L["No floor changes in the next steps."]) end
        E:Print(L["Floor changes on the way:"])
        for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
        return
    end
    E:Print(L["The way to your step:"])
    for _, l in ipairs(GPS:Lines()) do AetherGuide.Out("  " .. l) end
    -- 9.0 (9131): the way in apart from the spot inside.
    local W = E.Wayfinding
    local step, _, guide = E:GetActiveStep()
    local split = W and W.EntranceNow and W:EntranceNow(step, guide)
    for _, l in ipairs(split and W.EntranceLines(split) or {}) do AetherGuide.Out("  " .. l) end
end, L["the way to your step: distance, flights and every turn, with landmarks (also: landmarks, floors)"])

---------------------------------------------------------------------------
-- Return-to-route assistant (#6004)
---------------------------------------------------------------------------
local RR = {}
E.ReturnRoute = RR
E.AdventureGPS.Return = RR

RR.ON_ROUTE = 200        -- yards from the step: you're on the route
RR.AWAY = 400            -- yards from where you left it before it counts
RR.EXTRA = 250           -- and this much further from the step than you were
RR.SKIP_COST = 20        -- seconds a skipped step counts for, picking where to rejoin

E:RegisterSetting({ key = "returnToRoute", section = "map", default = true,
    label = L["Help me back to the route"],
    tooltip = L["When you've wandered well away from the route, a line says the quickest way back. /ag return compares the ways and /ag return left points at where you left it."],
    onChange = function() RR.off = nil; if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end end })

local function Dist(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end
RR.Dist = Dist

-- Are you off the route? Pure: anchor = { world } where you left it, me and
-- step = world points. True when you're well away from that spot and the
-- step is much further than it was from there.
function RR.IsOff(anchor, me, step)
    if not (anchor and anchor.world and me) then return false end
    local away = Dist(anchor.world, me)
    if not away then return true end              -- another continent now
    if away < RR.AWAY then return false end
    local was = Dist(anchor.world, step)
    local now = Dist(me, step)
    if not (was and now) then return now == nil end
    return now >= was + RR.EXTRA
end

-- The best place to rejoin. Pure: options = { { idx, seconds, skipped } };
-- seconds nil = no way known. Returns the option.
function RR.Best(options)
    local best, bestCost
    for _, o in ipairs(options or {}) do
        if o.seconds then
            local cost = o.seconds + (o.skipped or 0) * RR.SKIP_COST
            if not bestCost or cost < bestCost then best, bestCost = o, cost end
        end
    end
    return best
end

local function Me()
    local T = E.Travel
    return T and T.PlayerWorld and T:PlayerWorld() or nil
end

local function StepWorld(step)
    local c, x, y = E:GetStepWorldPos(step)
    return x and { cont = c, x = x, y = y } or nil
end

local function MapPoint()
    local R = E.ReferenceWorld
    if R and R.PlayerPoint then return R:PlayerPoint() end
end

RR.anchor = nil   -- { guide, idx, world, map, x, y, at }

function RR:SetAnchor(guide, idx)
    local me = Me()
    if not (guide and me) then return end
    local map, x, y = MapPoint()
    self.anchor = { guide = guide.id, idx = idx, world = me, map = map, x = x, y = y, at = GetTime and GetTime() or 0 }
end

local function Busy()
    if UnitOnTaxi and E.Plain(UnitOnTaxi("player")) then return true end
    if UnitIsDeadOrGhost and E.Plain(UnitIsDeadOrGhost("player")) then return true end
    if IsInInstance then local inside = IsInInstance(); if E.Plain(inside) then return true end end
    return false
end

-- One way back: { idx, seconds, skipped, first (text), plan }.
function RR:Option(g, idx, me, skipped)
    local step = g.steps[idx]
    local goal = step and StepWorld(step)
    if not (goal and me) then return { idx = idx, skipped = skipped } end
    local T = E.Travel
    local plan
    if T and T.Plan then
        local ok, p = pcall(T.Plan, T, me, goal, T:Context())
        if ok then plan = p end
    end
    local o = { idx = idx, skipped = skipped, plan = plan }
    if plan then
        o.seconds = plan.cost
        local h = T:FirstHint(plan, me)
        o.first = h and h.text
    else
        local d = Dist(me, goal)
        o.seconds = d and d / Speed() or nil
    end
    if not o.first then
        local LM = E.Landmarks
        local map, x, y = E:GetStepPoint(step)
        local lm = LM and LM:Near(map, x, y, 80)
        if lm then o.first = (L["Head back to %s."]):format(LM:SpotName(map, x, y, true)) end
    end
    return o
end

-- The ways back: the step you're on, and a closer step ahead if there's one.
function RR:Options()
    local _, idx, g = E:GetActiveStep()
    local me = Me()
    if not (g and idx and me) then return {} end
    local out = { self:Option(g, idx, me, 0) }
    local W = E.Wayfinding
    local closer = W and W.Closer and W:Closer(g, idx)
    if closer and closer ~= idx then
        local skipped = #E:GetUpcomingSteps(g, idx, closer - idx, closer - idx)
        out[#out + 1] = self:Option(g, closer, me, skipped)
    end
    return out
end

local optionsCache = { at = -100 }
function RR:BestNow()
    local now = GetTime and GetTime() or 0
    local rev = E.routeRevision or 0
    if now - optionsCache.at < 5 and optionsCache.rev == rev then return optionsCache.best, optionsCache.list end
    optionsCache.at, optionsCache.rev = now, rev
    local list = self:Options()
    optionsCache.list, optionsCache.best = list, RR.Best(list)
    return optionsCache.best, optionsCache.list
end

RR.off = false
function RR:Tick()
    if E:GetSetting("returnToRoute") == false or Busy() then
        if self.off then self.off = false; if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end end
        return
    end
    local step, idx, g = E:GetActiveStep()
    if not (step and g) then self.off = false; return end
    local me, goal = Me(), StepWorld(step)
    local d = Dist(me, goal)
    if d and d <= RR.ON_ROUTE then self:SetAnchor(g, idx) end
    local a = self.anchor
    local off = a ~= nil and a.guide == g.id and RR.IsOff(a, me, goal) or false
    if off ~= self.off then
        self.off = off
        optionsCache.at = -100
        if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    end
end

function RR:Line()
    if not self.off or E:GetSetting("returnToRoute") == false then return nil end
    local best = self:BestNow()
    if not best or not best.seconds then return L["Off the route: /ag return shows the way back."] end
    local _, idx = E:GetActiveStep()
    local what = best.idx == idx and (L["back to step %d"]):format(best.idx) or (L["to step %d, the closest ahead"]):format(best.idx)
    local line = (L["Off the route: about %s %s."]):format(FormatTime(best.seconds), what)
    if best.first then line = line .. " " .. best.first end
    return line .. " " .. L["(/ag return)"]
end

E:RegisterNoteLine("returnToRoute", function() return RR:Line() end, 16)

local function Ago(at)
    local now = GetTime and GetTime() or 0
    return FormatTime(math.max(60, now - (at or now)))
end

E:RegisterSlash("return", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    local _, idx, g = E:GetActiveStep()
    if not g then return E:Print(L["Pick a guide first."]) end
    optionsCache.at = -100
    if word == "left" then
        local a = RR.anchor
        local MP = E.MyPins
        if not (a and a.map and MP and MP:PointAt(a.map, a.x, a.y, L["where you left the route"])) then
            return E:Print(L["The add-on doesn't know where you left the route this session."])
        end
        return E:Print(L["The arrow points at where you left the route. /ag pins off goes back to the step."])
    end
    local best, list = RR:BestNow()
    if word == "go" then
        if best and best.idx ~= idx then
            E:SelectGuide(g.id, best.idx)
            return E:Print((L["On to step %d: it's the quickest place to pick the route up."]):format(best.idx))
        end
        return E:Print(L["The step you're on is the quickest way back: follow the arrow."])
    end
    local a = RR.anchor
    if a and a.guide == g.id then
        local LM = E.Landmarks
        local name = LM and a.map and LM:SpotName(a.map, a.x, a.y, true)
        E:Print((L["You left the route %s ago%s."]):format(Ago(a.at), name and (L[" at %s"]):format(name) or ""))
    else
        E:Print(L["The way back to the route:"])
    end
    for _, o in ipairs(list or {}) do
        local label = o.idx == idx and (L["Step %d (the one you're on)"]):format(o.idx)
            or (L["Step %d (%d steps on)"]):format(o.idx, o.skipped or 0)
        local how = o.seconds and (L["about %s"]):format(FormatTime(o.seconds)) or L["no way known from here"]
        local mark = (best == o) and L[" (quickest)"] or ""
        AetherGuide.Out(("  %s: %s%s%s"):format(label, how, mark, o.first and (". " .. o.first) or ""))
    end
    if best and best.idx ~= idx then AetherGuide.Out("  " .. L["/ag return go picks it up there."]) end
    if a and a.guide == g.id and a.map then AetherGuide.Out("  " .. L["/ag return left points the arrow at where you left the route."]) end
end, L["the quickest way back to the route (go, left)"])

---------------------------------------------------------------------------
E:RegisterNavigationTask("adventureGps", 1, function()
    return E:GetSetting("gpsTurns") ~= false or E:GetSetting("returnToRoute") ~= false
end, function()
    GPS:Tick()
    RR:Tick()
end)

E:RegisterCallback("STEP_CHANGED", function(guide, _, idx)
    optionsCache.at = -100
    if guide and idx and E:GetSetting("returnToRoute") ~= false and not Busy() then RR:SetAnchor(guide, idx) end
    if RR.off then RR.off = false end
end)
