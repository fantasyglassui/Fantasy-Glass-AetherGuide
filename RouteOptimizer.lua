-- AetherGuide/RouteOptimizer.lua
-- 8.0 route intelligence, part 1: the order of several stops, and keeping
-- it right when your quests change. Built on the trip (Itinerary.lua), which
-- times every pair of stops with the travel planner (Travel.lua).
--
--   * Best order (8021): with a few stops (up to RO.EXACT_MAX) every order is
--     weighed and the quickest one wins for sure. With more, the stops go in
--     one at a time where they add least ("nearest insertion"), then the order
--     is improved by turning stretches round and moving single stops, a round
--     at a time in the background (E:AddJob) so a long trip never stalls a
--     frame. Times can differ each way (boats that sail one way, the
--     Hearthstone only from where you stand), so a whole order is always
--     timed, never just its parts.
--   * Quests as stops (8021): /ag trip add quests puts every quest in your log
--     on the trip: where to do it, or where to hand it in once it's done.
--     The places come from your guide, the game's own quest waypoint, or the
--     shared quest records (DataLayer.lua), in that order.
--   * Rebuilding (8022): when a quest on the trip is done, handed in or
--     dropped, or one is taken while the trip follows your quest log, the
--     trip is rebuilt a few seconds later (several changes at once count as
--     one) and the arrow moves on if it was on a stop that went.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RO = {}
E.RouteOptimizer = RO

RO.EXACT_MAX = 8      -- stops: up to this many, every order is weighed
RO.BIG = 1e6          -- seconds: no way known
RO.ROUNDS = 60        -- improvement rounds at most
RO.DEBOUNCE = 3       -- seconds after the last quest change before rebuilding

local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Pure: orders. n stops, cost(i, j) seconds from i to j (0 = where you start).
---------------------------------------------------------------------------
local function C(cost, i, j)
    local c = cost(i, j)
    if type(c) ~= "number" or c ~= c then return RO.BIG end
    return c
end

function RO.Total(order, cost)
    local t, prev = 0, 0
    for _, s in ipairs(order) do t = t + C(cost, prev, s); prev = s end
    return t
end

-- Every order, by dynamic programming over the sets of stops visited
-- (Held-Karp): n * n * 2^n steps, about 16,000 for 8 stops.
function RO.Exact(n, cost)
    if n == 0 then return {}, 0 end
    local pow = {}
    for j = 1, n do pow[j] = 2 ^ (j - 1) end
    local function Has(mask, j) return math.floor(mask / pow[j]) % 2 == 1 end
    local full = 2 ^ n - 1
    local best, from = {}, {}
    for j = 1, n do
        local m = pow[j]
        best[m] = best[m] or {}; from[m] = from[m] or {}
        best[m][j] = C(cost, 0, j)
    end
    for mask = 1, full do
        local row = best[mask]
        if row then
            for j = 1, n do
                local here = row[j]
                if here then
                    for k = 1, n do
                        if not Has(mask, k) then
                            local m2 = mask + pow[k]
                            local c = here + C(cost, j, k)
                            best[m2] = best[m2] or {}; from[m2] = from[m2] or {}
                            if not best[m2][k] or c < best[m2][k] then best[m2][k] = c; from[m2][k] = j end
                        end
                    end
                end
            end
        end
    end
    local last, total
    for j = 1, n do
        local c = best[full][j]
        if c and (not total or c < total) then last, total = j, c end
    end
    local order, mask, at = {}, full, last
    while at do
        table.insert(order, 1, at)
        local p = from[mask] and from[mask][at]
        mask = mask - pow[at]
        at = p
    end
    return order, total
end

-- Nearest insertion: the stop closest to the way so far goes in where it adds least.
function RO.Insertion(n, cost)
    local order, left = {}, {}
    for j = 1, n do left[j] = true end
    for _ = 1, n do
        local pick, pickC
        for j in pairs(left) do
            local near = C(cost, 0, j)
            for _, s in ipairs(order) do near = math.min(near, C(cost, s, j), C(cost, j, s)) end
            if not pickC or near < pickC or (near == pickC and j < pick) then pick, pickC = j, near end
        end
        left[pick] = nil
        local bestPos, bestAdd
        for pos = 1, #order + 1 do
            local prev = pos == 1 and 0 or order[pos - 1]
            local nextS = order[pos]
            local add = C(cost, prev, pick) + (nextS and (C(cost, pick, nextS) - C(cost, prev, nextS)) or 0)
            if not bestAdd or add < bestAdd then bestPos, bestAdd = pos, add end
        end
        table.insert(order, bestPos, pick)
    end
    return order, RO.Total(order, cost)
end

-- Nearest first: always the closest stop next.
function RO.Nearest(n, cost)
    local order, left, at = {}, {}, 0
    for j = 1, n do left[j] = true end
    for _ = 1, n do
        local pick, pickC
        for j = 1, n do
            if left[j] then
                local c = C(cost, at, j)
                if not pickC or c < pickC then pick, pickC = j, c end
            end
        end
        order[#order + 1] = pick
        left[pick], at = nil, pick
    end
    return order, RO.Total(order, cost)
end

-- One round of improvement: the best stretch to turn round (2-opt) or single
-- stop to move (or-opt). Returns the better order and its total, or nil.
function RO.Improve(order, total, cost)
    local n = #order
    local bestO, bestT = nil, total - 0.01
    for i = 1, n - 1 do
        for k = i + 1, n do
            local o = {}
            for a = 1, i - 1 do o[#o + 1] = order[a] end
            for a = k, i, -1 do o[#o + 1] = order[a] end
            for a = k + 1, n do o[#o + 1] = order[a] end
            local t = RO.Total(o, cost)
            if t < bestT then bestO, bestT = o, t end
        end
    end
    for i = 1, n do
        for pos = 1, n do
            if pos ~= i then
                local o = {}
                for a = 1, n do if a ~= i then o[#o + 1] = order[a] end end
                table.insert(o, pos, order[i])
                local t = RO.Total(o, cost)
                if t < bestT then bestO, bestT = o, t end
            end
        end
    end
    return bestO, bestO and bestT
end

-- The whole thing at once (tests, and when there's no job runner).
-- Returns order, total and how it was found ("exact" or "improved").
function RO.Solve(n, cost)
    if n <= RO.EXACT_MAX then
        local o, t = RO.Exact(n, cost)
        return o, t, "exact"
    end
    local best, bestT = RO.Heuristic(n, cost)
    return best, bestT, "improved"
end

-- The quick way on its own, whatever n is: insertion and nearest first,
-- each improved for up to RO.ROUNDS rounds; the better one wins.
function RO.Heuristic(n, cost)
    local best, bestT
    for _, start in ipairs({ RO.Insertion, RO.Nearest }) do
        local o, t = start(n, cost)
        for _ = 1, RO.ROUNDS do
            local o2, t2 = RO.Improve(o, t, cost)
            if not o2 then break end
            o, t = o2, t2
        end
        if not bestT or t < bestT then best, bestT = o, t end
    end
    return best or {}, bestT or 0
end

---------------------------------------------------------------------------
-- 9.0 (9026): benchmark. Small trips are also solved by trying every order
-- one by one (RO.Brute, n! orders), so the exact solver (Held-Karp) and the
-- quick way can be checked against the true best, with the time each took.
-- The trips are made-up travel times from a fixed generator, so every run
-- (and every computer) weighs the same trips. /ag lab optimize prints it.
---------------------------------------------------------------------------
RO.BENCH_SIZES = { 4, 5, 6, 7, 8 }
RO.BENCH_SEEDS = 6
RO.BRUTE_MAX = 8      -- n! orders: 40,320 at 8

function RO.Brute(n, cost)
    if n == 0 then return {}, 0 end
    local best, bestO, used, o = nil, nil, {}, {}
    local function Go(k, t)
        if best and t >= best then return end
        if k > n then best = t; bestO = { unpack(o) }; return end
        local prev = k == 1 and 0 or o[k - 1]
        for j = 1, n do
            if not used[j] then
                used[j] = true; o[k] = j
                Go(k + 1, t + C(cost, prev, j))
                used[j] = false
            end
        end
        o[k] = nil
    end
    Go(1, 0)
    return bestO, best
end

-- Travel times between 30 and 600 seconds, different each way. Pure: the
-- same (n, seed) always gives the same trip.
function RO.BenchTrip(n, seed)
    local state = (seed * 7919 + n * 104729) % 2147483647
    if state == 0 then state = 1 end
    local function Next()
        state = (state * 16807) % 2147483647
        return state / 2147483647
    end
    local m = {}
    for i = 0, n do
        m[i] = {}
        for j = 1, n do m[i][j] = (i == j) and 0 or math.floor(30 + Next() * 570) end
    end
    return function(i, j) return m[i][j] end
end

local function Clock()
    if debugprofilestop then return debugprofilestop() end
    return os.clock() * 1000
end

-- rows = { { n, seed, brute, exact, heuristic, gap (share over the best),
--   bruteMs, exactMs, heuristicMs } }. opts = { sizes, seeds, clock }.
function RO.Benchmark(opts)
    opts = opts or {}
    local clock = opts.clock or Clock
    local rows = {}
    for _, n in ipairs(opts.sizes or RO.BENCH_SIZES) do
        for seed = 1, opts.seeds or RO.BENCH_SEEDS do
            local cost = RO.BenchTrip(n, seed)
            local row = { n = n, seed = seed }
            local t0 = clock()
            if n <= RO.BRUTE_MAX then
                local _, bt = RO.Brute(n, cost)
                row.brute = bt
            end
            local t1 = clock()
            local _, et = RO.Exact(n, cost)
            local t2 = clock()
            local _, ht = RO.Heuristic(n, cost)
            local t3 = clock()
            row.exact, row.heuristic = et, ht
            row.bruteMs, row.exactMs, row.heuristicMs = row.brute and (t1 - t0) or nil, t2 - t1, t3 - t2
            local best = row.brute or et
            row.gap = best > 0 and (ht - best) / best or 0
            row.exactOk = row.brute == nil or math.abs(et - row.brute) < 1e-6
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- Per size: { n, cases, exactOk (all exact = best), heuristicBest (cases
-- the quick way found the best), worstGap, meanGap, ms = { brute, exact, heuristic } }.
function RO.BenchSummary(rows)
    local by, order = {}, {}
    for _, r in ipairs(rows) do
        local s = by[r.n]
        if not s then
            s = { n = r.n, cases = 0, exactOk = true, heuristicBest = 0, worstGap = 0, gapSum = 0, ms = { brute = 0, exact = 0, heuristic = 0 } }
            by[r.n] = s; order[#order + 1] = s
        end
        s.cases = s.cases + 1
        s.exactOk = s.exactOk and r.exactOk
        if r.gap < 1e-9 then s.heuristicBest = s.heuristicBest + 1 end
        s.worstGap = math.max(s.worstGap, r.gap)
        s.gapSum = s.gapSum + r.gap
        if r.bruteMs then s.ms.brute = s.ms.brute + r.bruteMs else s.ms.brute = nil end
        s.ms.exact, s.ms.heuristic = s.ms.exact + r.exactMs, s.ms.heuristic + r.heuristicMs
    end
    for _, s in ipairs(order) do
        s.meanGap = s.gapSum / s.cases
        for k, v in pairs(s.ms) do s.ms[k] = v / s.cases end
    end
    return order
end

function RO.BenchLines(summary)
    local out = {}
    for _, s in ipairs(summary) do
        out[#out + 1] = (L["%d stops, %d trips: exact %s; quick way best in %d, worst %.1f%% over, mean %.1f%%; ms each: every order %s, exact %.2f, quick %.2f"]):format(
            s.n, s.cases, s.exactOk and L["always the best"] or L["NOT always the best"], s.heuristicBest,
            s.worstGap * 100, s.meanGap * 100, s.ms.brute and ("%.2f"):format(s.ms.brute) or "-", s.ms.exact, s.ms.heuristic)
    end
    return out
end

-- The same, a step a frame in the background: done(order, total, how).
RO.gen = 0
function RO:SolveLater(n, cost, done)
    RO.gen = RO.gen + 1
    local gen, o, t, rounds, starts, best, bestT = RO.gen, nil, nil, 0, 0, nil, nil
    local function Step()
        if gen ~= RO.gen then return true end
        if n <= RO.EXACT_MAX then
            local eo, et = RO.Exact(n, cost)
            done(eo, et, "exact")
            return true
        end
        -- Two starting orders (insertion, then nearest first), each improved a
        -- round a frame; the better one wins.
        if not o then
            starts = starts + 1
            o, t = (starts == 1 and RO.Insertion or RO.Nearest)(n, cost)
            rounds = 0
            return false
        end
        rounds = rounds + 1
        local o2, t2 = RO.Improve(o, t, cost)
        if o2 and rounds < RO.ROUNDS then o, t = o2, t2; return false end
        if o2 then o, t = o2, t2 end
        if not bestT or t < bestT then best, bestT = o, t end
        o, t = nil, nil
        if starts < 2 then return false end
        done(best, bestT, "improved")
        return true
    end
    if not (E.AddJob and E:AddJob("routeOrder" .. gen, Step, { owner = "RouteOptimizer" })) then
        while not Step() do end
    end
end

---------------------------------------------------------------------------
-- The trip uses it (Itinerary.lua keeps its own simpler order as the fallback).
---------------------------------------------------------------------------
local IT = E.Itinerary
if IT then
    IT.SimpleOrder = IT.SimpleOrder or IT.Order
    IT.Order = function(n, cost)
        local o, t = RO.Solve(n, cost)
        return o, t
    end
end

---------------------------------------------------------------------------
-- Quests as stops
---------------------------------------------------------------------------
local function Plain(v) return E.Plain(v) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

function RO.LogQuests()
    local T = E.QuestLogTidy
    if T and T.LogQuests then
        local ok, list = pcall(T.LogQuests, T)
        if ok and type(list) == "table" then return list end
    end
    return {}
end

local function InLog(q, log)
    for _, e in ipairs(log) do if tonumber(e.questID) == q then return e end end
end

local function GuideObjective(q)
    local g = E.GetActiveGuide and E:GetActiveGuide()
    if not (g and g.steps) then return nil end
    for i, s in ipairs(g.steps) do
        if tonumber(s.questId) == q and s.action == "COMPLETE"
            and (not E.IsStepApplicable or E:IsStepApplicable(s))
            and not (E.IsStepSkipped and E:IsStepSkipped(g.id, i)) then
            return s
        end
    end
end

-- Where to go for a quest: { map, x, y, from } or nil. Pure apart from the
-- sources it asks: the guide, the game's waypoint, the shared quest records.
function RO.QuestPlace(q, complete)
    q = tonumber(q)
    if not q then return nil end
    if complete then
        local step = E.GetRouteQuestStep and E:GetRouteQuestStep(q, "TURNIN")
        local m, x, y
        if step then m, x, y = E:GetStepPoint(step) end
        if m then return { map = m, x = x, y = y, from = "guide" } end
    else
        local step = GuideObjective(q)
        local m, x, y
        if step then m, x, y = E:GetStepPoint(step) end
        if m then return { map = m, x = x, y = y, from = "guide" } end
    end
    if C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, m, x, y = pcall(C_QuestLog.GetNextWaypoint, q)
        m, x, y = Plain(m), Plain(x), Plain(y)
        if ok and type(m) == "number" and m > 0 and type(x) == "number" and type(y) == "number"
            and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            return { map = m, x = x, y = y, from = "game" }
        end
    end
    if not complete and E.Entity then
        local r = E:Entity("quest", q)
        if r and tonumber(r.map) and tonumber(r.x) and tonumber(r.y) then
            return { map = tonumber(r.map), x = tonumber(r.x) / 100, y = tonumber(r.y) / 100, from = "records", conf = r.confidence }
        end
    end
    return nil
end

local function Title(q, entry)
    return (entry and entry.title) or (E.QuestTitle and E:QuestTitle(q)) or ("#" .. tostring(q))
end

function RO.QuestStop(q, entry)
    local complete = entry and entry.complete or false
    local p = RO.QuestPlace(q, complete)
    if not p then return nil end
    local name = complete and (L["Hand in: %s"]):format(Title(q, entry)) or Title(q, entry)
    return { name = name, map = p.map, x = p.x, y = p.y, questId = q, questDone = complete or nil }
end

-- Every quest in the log that isn't on the trip yet. Returns added, without a place.
function RO:AddQuests()
    if not IT then return 0, 0 end
    local trip = IT.Trip()
    local have = {}
    for _, s in ipairs(trip.stops) do if s.questId then have[s.questId] = true end end
    local list, missing = {}, 0
    for _, e in ipairs(RO.LogQuests()) do
        local q = tonumber(e.questID)
        if q and not have[q] then
            local stop = RO.QuestStop(q, e)
            if stop then list[#list + 1] = stop else missing = missing + 1 end
        end
    end
    trip.fromQuests = true
    return IT:AddStops(list), missing
end

---------------------------------------------------------------------------
-- Rebuilding when quests change (8022). Pure core: what to change.
-- stops: the trip's stops; log: the quest log ({ questID, complete, title });
-- done(q): handed in already; follow: add quests that aren't on the trip.
-- Returns { remove = { index... } (highest first), swap = { [index] = stop },
-- add = { stop... } }.
---------------------------------------------------------------------------
function RO.Changes(stops, log, done, follow, makeStop, room)
    local out = { remove = {}, swap = {}, add = {} }
    local on = {}
    for i = #stops, 1, -1 do
        local s = stops[i]
        local q = tonumber(s.questId)
        if q then
            on[q] = true
            local entry = InLog(q, log)
            if done(q) or not entry then
                out.remove[#out.remove + 1] = i
            elseif entry.complete and not s.questDone then
                local new = makeStop(q, entry)
                if new then out.swap[i] = new end
            end
        end
    end
    if follow then
        local free = (room or 0) + #out.remove
        for _, e in ipairs(log) do
            local q = tonumber(e.questID)
            if q and not on[q] and not done(q) and free > 0 then
                local new = makeStop(q, e)
                if new then out.add[#out.add + 1] = new; free = free - 1 end
            end
        end
    end
    return out
end

RO.dirty = nil
local function Now() return (GetTime and GetTime()) or 0 end

function RO:Rebuild()
    RO.dirty = nil
    if not IT then return nil end
    local trip = IT.Trip()
    local any = trip.fromQuests
    for _, s in ipairs(trip.stops) do if s.questId then any = true; break end end
    if not any then return nil end
    local ch = RO.Changes(trip.stops, RO.LogQuests(), Done, trip.fromQuests, RO.QuestStop, IT.MAX - #trip.stops)
    local removed, swapped = {}, 0
    for i, stop in pairs(ch.swap) do trip.stops[i] = stop; swapped = swapped + 1 end
    for _, i in ipairs(ch.remove) do
        local s = table.remove(trip.stops, i)
        removed[#removed + 1] = s.name
    end
    for _, s in ipairs(ch.add) do
        if #trip.stops < IT.MAX then trip.stops[#trip.stops + 1] = s end
    end
    if #removed + swapped + #ch.add == 0 then return ch end
    IT.legs = nil
    local parts = {}
    if #removed > 0 then parts[#parts + 1] = (L["%d done or dropped"]):format(#removed) end
    if swapped > 0 then parts[#parts + 1] = (L["%d ready to hand in"]):format(swapped) end
    if #ch.add > 0 then parts[#parts + 1] = (L["%d new"]):format(#ch.add) end
    Say((L["Your trip changed with your quests (%s): working out the order again."]):format(table.concat(parts, ", ")))
    if #trip.stops == 0 then
        trip.going = nil
        if E.MyPins and E.MyPins.Stop and E.MyPins.target and E.MyPins.target.onArrive then E.MyPins:Stop() end
        return ch
    end
    IT:Plan(function() if trip.going then IT:GoNext() end end)
    return ch
end

function RO:Changed()
    RO.dirty = Now()
    if E.ResetTravelHint then E:ResetTravelHint() end
end

for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE" }) do
    E:OnGameEvent(ev, "RouteOptimizer", function(event)
        if event == "QUEST_LOG_UPDATE" then
            -- Fires often: only a trip with quest stops cares about it.
            if not IT then return end
            local trip = IT.Trip()
            local any = trip.fromQuests
            if not any then for _, s in ipairs(trip.stops) do if s.questId then any = true; break end end end
            if not any then return end
            if not RO.dirty then RO.dirty = Now() end
            return
        end
        RO:Changed()
    end)
end

E:RegisterNavigationTask("routeRebuild", 1, function() return RO.dirty ~= nil end, function()
    if RO.dirty and Now() - RO.dirty >= RO.DEBOUNCE then RO:Rebuild() end
end)
