-- AetherGuide/GatheringIntel.lua
-- 8.2 World Progression, phase 08 (Gathering Intelligence 2.0), first part:
-- what your own gathering teaches, and routes built from it. Built on the
-- gathering spots (Gathering.lua), your gathering heat map
-- (GatheringHeat.lua), regional resources (Resources.lua, /ag resources),
-- the Professions pack's node data and the route order (RouteOptimizer.lua).
--
--   * Gathering notes (setting "Learn from my gathering", off until you turn
--     it on, kept on this computer): every node you gather, with the time,
--     your skill and what it gave. At most GI.MAX_MAPS zones and
--     GI.MAX_NODES kinds of node in each.
--   * Yield (8071): /ag resources yield [node or zone]: what a node gives on
--     average, from your own samples, and how many nodes an hour you
--     gathered in a zone, so items an hour. Always an estimate.
--   * Route designer (8072): /ag resources route <zone>: <node>, <node>
--     builds a loop through the busiest spots of those nodes (the guidance
--     data, or your own gathering where the data has none), in the quickest
--     order; /ag resources routes, route go <n>, route drop <n>.
--   * Expeditions (8073): /ag resources expedition [node, node...]: the
--     zones where several things you want can be gathered together (herbs,
--     ore and the fish you caught there), only what your professions and
--     skill allow. expedition go <n> makes the route.
--   * Skill map (8074): /ag resources skills [herb|ore]: the skill each node
--     needs (the Professions pack's documented rule), where it grows most,
--     and whether you can gather it yet.
--   * How sure (8075): /ag resources records: each gathering note rated by
--     how many samples it has and how old it is, in the shared words
--     (Verified, Estimated, Unverified).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GI = {}
E.GatheringIntel = GI

GI.MAX_MAPS = 120        -- zones kept in the gathering notes
GI.MAX_NODES = 40        -- kinds of node kept per zone
GI.MAX_LOOT = 6          -- kinds of item kept per node
GI.GAP = 600             -- seconds: gathers closer than this are one outing
GI.LOOT_WINDOW = 5       -- seconds after a gather its loot window still counts
GI.SURE_SAMPLES = 20     -- samples for full marks on size
GI.FRESH_DAYS = 14       -- notes this young lose nothing for age
GI.OLD_DAYS = 180        -- and this old keep only GI.OLD_FLOOR
GI.OLD_FLOOR = 0.3
GI.MIN_RATE_SECONDS = 300 -- an hourly rate needs this much gathering time
GI.MIN_RATE_GATHERS = 3
GI.CELL = 5              -- percent of the map: spots this close are one stop
GI.ROUTE_STOPS = 16      -- stops in a designed route at most
GI.MAX_ROUTES = 10       -- designed routes kept
GI.RUN_SPEED = 7         -- yards a second on foot
GI.SHOW = 8

local function Say(text) E:Print(text) end
local function Plain(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function WI() return E.World end
local function Zone(map)
    local W = WI()
    return W and W.ZoneName and W.ZoneName(map) or tostring(map)
end

E:RegisterSetting({
    key = "gatherObservations", section = "professions", default = false,
    label = L["Learn from my gathering"],
    tooltip = L["Note each herb and ore node you gather: when, at what skill and what it gave. Used for yield estimates and gathering routes. Kept on this computer only."],
})

---------------------------------------------------------------------------
-- The notes
---------------------------------------------------------------------------
local function Store()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.gatherObs) ~= "table" then AetherGuideDB.gatherObs = {} end
    return AetherGuideDB.gatherObs
end
GI.Store = Store

local function Count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

-- The key of the entry with the oldest `last` (ties: the smallest key). Pure.
local function Oldest(t)
    local key, at
    for k, v in pairs(t) do
        local l = type(v) == "table" and tonumber(v.last) or 0
        if not at or l < at or (l == at and tostring(k) < tostring(key)) then key, at = k, l end
    end
    return key
end

-- A node's note in a zone's note, made when missing. Pure on m.
function GI.NodeRec(m, node, now)
    local rec = m.nodes[node]
    if type(rec) ~= "table" then
        if Count(m.nodes) >= GI.MAX_NODES then m.nodes[Oldest(m.nodes)] = nil end
        rec = { n = 0, looted = 0, items = 0, sq = 0, first = now, loot = {} }
        m.nodes[node] = rec
    end
    return rec
end

-- 9.0 (N082): a gather begun (it may fail or be cut short). Returns the
-- node's note, or nil. Pure on store.
function GI.Attempt(store, map, node, now)
    if type(store) ~= "table" or type(map) ~= "number" or type(node) ~= "string" or node == "" then return nil end
    local m = store[map]
    if type(m) ~= "table" then
        if Count(store) >= GI.MAX_MAPS then store[Oldest(store)] = nil end
        m = { t = 0, g = 0, nodes = {} }
        store[map] = m
    end
    m.nodes = type(m.nodes) == "table" and m.nodes or {}
    local rec = GI.NodeRec(m, node, tonumber(now) or 0)
    rec.att = (rec.att or 0) + 1
    return rec
end

-- 9.0 (N082): the effort behind a node's yield: { attempts (gathers begun;
-- notes from before count their gathers), gathers, eligible (gathers whose
-- loot was seen: the yield's denominator), seconds (timed), timed (gathers
-- timed), perAttempt, perEligible, perHour, comparable }. comparable: enough
-- timed gathering and loot to set beside another. Pure.
function GI.Effort(rec)
    if type(rec) ~= "table" then return nil end
    local gathers = tonumber(rec.n) or 0
    local attempts = math.max(tonumber(rec.att) or 0, gathers)
    local eligible = tonumber(rec.looted) or 0
    local items = tonumber(rec.items) or 0
    local seconds, timed = tonumber(rec.t) or 0, tonumber(rec.tg) or 0
    local out = { attempts = attempts, gathers = gathers, eligible = eligible, seconds = seconds, timed = timed }
    if attempts > 0 and eligible > 0 then
        out.perEligible = items / eligible
        -- Gathers without seen loot are left out of the yield, so a try counts at the success rate.
        out.perAttempt = out.perEligible * gathers / attempts
    end
    out.comparable = seconds >= GI.MIN_RATE_SECONDS and timed >= GI.MIN_RATE_GATHERS and eligible >= GI.MIN_RATE_GATHERS
    if out.comparable and out.perEligible then out.perHour = out.perEligible * timed * 3600 / seconds end
    return out
end

-- Can two efforts be set side by side? true, or false and why. Pure.
function GI.Comparable(a, b)
    for _, e in ipairs({ a, b }) do
        if type(e) ~= "table" then return false, L["no notes"] end
        if e.seconds < GI.MIN_RATE_SECONDS or e.timed < GI.MIN_RATE_GATHERS then return false, L["too little timed gathering"] end
        if e.eligible < GI.MIN_RATE_GATHERS then return false, L["too few gathers with their loot seen"] end
    end
    return true
end

function GI.EffortText(e)
    if not e then return "" end
    return (L["%d tries, %d with loot seen, %d min timed"]):format(e.attempts, e.eligible, math.floor(e.seconds / 60 + 0.5))
end

-- Note one gather of `node` on `map` at `now`, at `skill`. Returns the
-- node's note, or nil when the input can't be used. Pure on store.
function GI.Note(store, map, node, now, skill)
    if type(store) ~= "table" or type(map) ~= "number" or type(node) ~= "string" or node == "" then return nil end
    now = tonumber(now) or 0
    local m = store[map]
    if type(m) ~= "table" then
        if Count(store) >= GI.MAX_MAPS then store[Oldest(store)] = nil end
        m = { t = 0, g = 0, nodes = {} }
        store[map] = m
    end
    m.nodes = type(m.nodes) == "table" and m.nodes or {}
    -- Time spent gathering: the gaps between gathers of one outing.
    local gap
    if m.last and now >= m.last and now - m.last <= GI.GAP then
        gap = now - m.last
        m.t = (m.t or 0) + gap
        m.g = (m.g or 0) + 1
    end
    m.last = now
    local rec = GI.NodeRec(m, node, now)
    rec.n = rec.n + 1
    -- 9.0 (N082): the time behind this node's own gathers, so yields from
    -- different outings can be put side by side.
    if gap then rec.t, rec.tg = (rec.t or 0) + gap, (rec.tg or 0) + 1 end
    rec.last = now
    skill = tonumber(skill)
    if skill and (not rec.skill or skill < rec.skill) then rec.skill = skill end
    return rec
end

-- What one gather gave: items = { [id] = n }. Pure on rec.
function GI.NoteLoot(rec, items)
    if type(rec) ~= "table" or type(items) ~= "table" then return false end
    local total = 0
    rec.loot = type(rec.loot) == "table" and rec.loot or {}
    for id, n in pairs(items) do
        id, n = tonumber(id), tonumber(n)
        if id and n and n > 0 then
            total = total + n
            rec.loot[id] = (rec.loot[id] or 0) + n
        end
    end
    if total <= 0 then return false end
    rec.looted = (rec.looted or 0) + 1
    rec.items = (rec.items or 0) + total
    rec.sq = (rec.sq or 0) + total * total
    rec.lo = rec.lo and math.min(rec.lo, total) or total
    rec.hi = rec.hi and math.max(rec.hi, total) or total
    -- Keep the kinds of item it gave most often.
    while Count(rec.loot) > GI.MAX_LOOT do
        local low, lowN
        for k, v in pairs(rec.loot) do
            if not lowN or v < lowN or (v == lowN and k > low) then low, lowN = k, v end
        end
        rec.loot[low] = nil
    end
    return true
end

---------------------------------------------------------------------------
-- 8075 How sure a note is: sample size and age. Pure.
---------------------------------------------------------------------------
-- Confidence 0..1 for n samples, the newest `ageDays` old.
function GI.Confidence(n, ageDays)
    n = tonumber(n) or 0
    if n <= 0 then return 0 end
    local size = n >= GI.SURE_SAMPLES and 1 or math.sqrt(n / GI.SURE_SAMPLES)
    local age = tonumber(ageDays) or 0
    local fresh
    if age <= GI.FRESH_DAYS then fresh = 1
    elseif age >= GI.OLD_DAYS then fresh = GI.OLD_FLOOR
    else fresh = 1 - (1 - GI.OLD_FLOOR) * (age - GI.FRESH_DAYS) / (GI.OLD_DAYS - GI.FRESH_DAYS) end
    return size * fresh
end

function GI.AgeDays(last, now)
    last, now = tonumber(last), tonumber(now) or Now()
    if not last then return nil end
    return math.max(0, math.floor((now - last) / 86400))
end

-- The words for a confidence, with why: "Estimated (12 samples, 3 days old)".
function GI.SureText(c, n, ageDays)
    local word = E.ConfidenceLabel and E:ConfidenceLabel(c) or tostring(c)
    local age = ageDays == nil and "" or (ageDays == 0 and L["today"] or (L["%d days old"]):format(ageDays))
    if age == "" then return ("%s (%s)"):format(word, (L["%d samples"]):format(n or 0)) end
    return ("%s (%s, %s)"):format(word, (L["%d samples"]):format(n or 0), age)
end

-- Every note, rated: { { map, node, n, looted, last, age, c } }, surest first. Pure.
function GI.Records(store, now)
    local out = {}
    for map, m in pairs(store or {}) do
        for node, rec in pairs(type(m) == "table" and m.nodes or {}) do
            local age = GI.AgeDays(rec.last, now)
            out[#out + 1] = { map = map, node = node, n = rec.n or 0, looted = rec.looted or 0, last = rec.last,
                age = age, c = GI.Confidence(rec.looted and rec.looted > 0 and rec.looted or rec.n, age) }
        end
    end
    table.sort(out, function(a, b)
        if a.c ~= b.c then return a.c > b.c end
        if a.node ~= b.node then return a.node < b.node end
        return a.map < b.map
    end)
    return out
end

---------------------------------------------------------------------------
-- 8071 Yield. Pure.
---------------------------------------------------------------------------
-- What a node gives a gather: { mean, lo, hi, spread, n, items = { {id, per} } } or nil.
function GI.Yield(rec)
    if type(rec) ~= "table" or not rec.looted or rec.looted <= 0 then return nil end
    local n = rec.looted
    local mean = rec.items / n
    local var = math.max(0, (rec.sq or 0) / n - mean * mean)
    local items = {}
    for id, c in pairs(rec.loot or {}) do items[#items + 1] = { id = id, per = c / n } end
    table.sort(items, function(a, b) if a.per ~= b.per then return a.per > b.per end return a.id < b.id end)
    return { mean = mean, lo = rec.lo, hi = rec.hi, spread = math.sqrt(var), n = n, items = items }
end

-- Nodes you gathered an hour on a zone's note, or nil when too little was timed.
function GI.Rate(m)
    if type(m) ~= "table" then return nil end
    local t, g = tonumber(m.t) or 0, tonumber(m.g) or 0
    if t < GI.MIN_RATE_SECONDS or g < GI.MIN_RATE_GATHERS then return nil end
    return g * 3600 / t
end

-- A zone's prediction: { rate, perGather, perHour, n, c, nodes = { {node, yield, c} } }. Pure.
function GI.Predict(m, now)
    if type(m) ~= "table" then return nil end
    local out = { nodes = {}, n = 0, items = 0, rate = GI.Rate(m) }
    local newest
    for node, rec in pairs(m.nodes or {}) do
        local y = GI.Yield(rec)
        local age = GI.AgeDays(rec.last, now)
        out.nodes[#out.nodes + 1] = { node = node, yield = y, gathers = rec.n or 0,
            c = GI.Confidence(y and y.n or 0, age), age = age }
        if y then out.n, out.items = out.n + y.n, out.items + y.mean * y.n end
        if rec.last and (not newest or rec.last > newest) then newest = rec.last end
    end
    table.sort(out.nodes, function(a, b) if a.gathers ~= b.gathers then return a.gathers > b.gathers end return a.node < b.node end)
    if out.n > 0 then out.perGather = out.items / out.n end
    if out.perGather and out.rate then out.perHour = out.perGather * out.rate end
    out.c = GI.Confidence(out.n, GI.AgeDays(newest, now))
    -- An hourly rate rests on the time measured too: no more sure than its gathers.
    if out.perHour then out.c = E.CombineConfidence and E:CombineConfidence(out.c, GI.Confidence(m.g, GI.AgeDays(m.last, now))) or out.c end
    return out
end

-- Everywhere a node was noted: { { map, yield, c, gathers } }, most gathered first. Pure.
function GI.NodeAcross(store, node, now)
    local out = {}
    for map, m in pairs(store or {}) do
        local rec = type(m) == "table" and m.nodes and m.nodes[node]
        if rec then
            local y = GI.Yield(rec)
            out[#out + 1] = { map = map, yield = y, gathers = rec.n or 0, c = GI.Confidence(y and y.n or rec.n, GI.AgeDays(rec.last, now)),
                rate = GI.Rate(m) }
        end
    end
    table.sort(out, function(a, b) if a.gathers ~= b.gathers then return a.gathers > b.gathers end return a.map < b.map end)
    return out
end

-- Mean items of `id` one gather of `node` gives, over every zone, and the
-- samples behind it. Pure.
function GI.PerGatherOf(store, node, id)
    local got, n = 0, 0
    for _, m in pairs(store or {}) do
        local rec = type(m) == "table" and m.nodes and m.nodes[node]
        if rec and (rec.looted or 0) > 0 then
            got, n = got + ((rec.loot or {})[id] or 0), n + rec.looted
        end
    end
    if n == 0 then return nil, 0 end
    return got / n, n
end

---------------------------------------------------------------------------
-- 8074 Skill map. Pure.
---------------------------------------------------------------------------
-- The kind of a node: from the spots data, else its name.
function GI.KindOf(name, kinds)
    local k = kinds and kinds[name]
    if k then return k end
    name = tostring(name or "")
    if name:find("Vein$") or name:find("Deposit$") then return "ore" end
    return "herb"
end

-- { { node, kind, skill, can, short, zones = { {map, n} }, seen } }, by skill.
-- nodeSkill = { [node] = skill } (pack); kinds = { [node] = kind };
-- mine = { herb = skill, ore = skill }; zonesOf(node) -> { {map, n} };
-- seen(node) -> the lowest skill you gathered it at. want: "herb"/"ore"/nil.
function GI.SkillMap(nodeSkill, kinds, mine, zonesOf, seen, want)
    local out = {}
    for node, skill in pairs(nodeSkill or {}) do
        local kind = GI.KindOf(node, kinds)
        if not want or want == kind then
            local have = mine and mine[kind]
            local row = { node = node, kind = kind, skill = tonumber(skill) or 0, have = have,
                zones = zonesOf and zonesOf(node) or {}, seen = seen and seen(node) or nil }
            row.can = have ~= nil and have >= row.skill
            row.short = have and math.max(0, row.skill - have) or nil
            out[#out + 1] = row
        end
    end
    table.sort(out, function(a, b) if a.skill ~= b.skill then return a.skill < b.skill end return a.node < b.node end)
    return out
end

---------------------------------------------------------------------------
-- 8072 Route designer. Pure.
---------------------------------------------------------------------------
-- Spots ({ x, y in 0-1, name, w = weight }) to stops: the spots in each
-- square of GI.CELL percent make one stop at their middle. The busiest
-- `max` stops, each { x, y (0-100), n, names = { [name] = n } }.
function GI.Cluster(points, cell, max)
    cell = cell or GI.CELL
    local by, list = {}, {}
    for _, p in ipairs(points or {}) do
        local x, y = tonumber(p.x or p[1]), tonumber(p.y or p[2])
        if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            local key = math.floor(x * 100 / cell) .. ":" .. math.floor(y * 100 / cell)
            local c = by[key]
            if not c then c = { key = key, sx = 0, sy = 0, n = 0, names = {} }; by[key] = c; list[#list + 1] = c end
            local w = tonumber(p.w) or 1
            c.sx, c.sy, c.n = c.sx + x * w, c.sy + y * w, c.n + w
            local name = p.name or p[3]
            if name then c.names[name] = (c.names[name] or 0) + w end
        end
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.key < b.key end)
    local out = {}
    for i = 1, math.min(#list, max or GI.ROUTE_STOPS) do
        local c = list[i]
        out[i] = { x = c.sx / c.n * 100, y = c.sy / c.n * 100, n = c.n, names = c.names }
    end
    return out
end

-- The stops as a loop in the quickest order: { stops, yards, seconds }.
-- w, h: the map's size in yards. solve(n, cost) -> order (RouteOptimizer).
function GI.Design(stops, w, h, solve, speed)
    w, h, speed = tonumber(w) or 1000, tonumber(h) or tonumber(w) or 1000, speed or GI.RUN_SPEED
    local n = #(stops or {})
    if n == 0 then return { stops = {}, yards = 0, seconds = 0 } end
    local function Yards(a, b)
        local dx, dy = (a.x - b.x) / 100 * w, (a.y - b.y) / 100 * h
        return math.sqrt(dx * dx + dy * dy)
    end
    -- Start at the busiest stop (the first); the loop comes back to it.
    local cost = function(i, j)
        if i == 0 then return j == 1 and 0 or 1e6 end
        return Yards(stops[i], stops[j])
    end
    -- Nearest stop next, from the first.
    local near = { 1 }
    local used = { [1] = true }
    for _ = 2, n do
        local last, best, bd = near[#near], nil, nil
        for j = 1, n do
            if not used[j] then
                local d = Yards(stops[last], stops[j])
                if not bd or d < bd then best, bd = j, d end
            end
        end
        used[best] = true
        near[#near + 1] = best
    end
    local function Loop(order)
        local y = 0
        for i = 2, #order do y = y + Yards(stops[order[i - 1]], stops[order[i]]) end
        if #order > 1 then y = y + Yards(stops[order[#order]], stops[order[1]]) end
        return y
    end
    -- The optimizer weighs the way out, not the way back: the shorter loop wins.
    local order, yards = near, Loop(near)
    if solve and n > 1 then
        local o = solve(n, cost)
        if type(o) == "table" and #o == n and o[1] == 1 then
            local y = Loop(o)
            if y < yards then order, yards = o, y end
        end
    end
    local out = {}
    for i, k in ipairs(order) do out[i] = stops[k] end
    return { stops = out, yards = yards, seconds = yards / speed }
end

-- A stop's label: "Peacebloom ×3, Silverleaf".
function GI.StopLabel(stop)
    local list = {}
    for name, c in pairs(stop.names or {}) do list[#list + 1] = { name = name, c = c } end
    table.sort(list, function(a, b) if a.c ~= b.c then return a.c > b.c end return a.name < b.name end)
    local parts = {}
    for i = 1, math.min(3, #list) do
        local c = math.floor(list[i].c + 0.5)
        parts[i] = c > 1 and ("%s ×%d"):format(list[i].name, c) or list[i].name
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- 8073 Expeditions. Pure.
---------------------------------------------------------------------------
-- rows = { { map, nodes = { [node] = { kind, n } }, low, high } } (Resources);
-- wants = { node or fish names }; ok(node) -> true when you can gather it,
-- or false, why; fish = { [map] = { [name] = n } } (your catches). Returns
-- { { map, got = { {name, n, kind} }, spots, low, high } }, most objectives first.
function GI.Expedition(rows, wants, ok, fish, level)
    local out = {}
    for _, r in ipairs(rows or {}) do
        local got, spots = {}, 0
        for _, want in ipairs(wants or {}) do
            local rec = r.nodes and r.nodes[want]
            if rec and rec.n > 0 and (not ok or ok(want)) then
                got[#got + 1] = { name = want, n = rec.n, kind = rec.kind }
                spots = spots + rec.n
            elseif fish and fish[r.map] then
                local w = tostring(want):lower()
                for name, n in pairs(fish[r.map]) do
                    if tostring(name):lower():find(w, 1, true) then
                        got[#got + 1] = { name = name, n = n, kind = "fish" }
                        break
                    end
                end
            end
        end
        local fits = true
        if level and r.low and (r.low > level + 5 or (r.high or r.low) < level - 15) then fits = false end
        if #got > 0 then
            out[#out + 1] = { map = r.map, got = got, spots = spots, low = r.low, high = r.high, fits = fits }
        end
    end
    table.sort(out, function(a, b)
        if #a.got ~= #b.got then return #a.got > #b.got end
        if a.fits ~= b.fits then return a.fits end
        if a.spots ~= b.spots then return a.spots > b.spots end
        return a.map < b.map
    end)
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function GI.NodeSkills()
    local PD = E.ProfData
    if PD and PD.Ensure then pcall(PD.Ensure, PD) end
    return PD and PD.data and PD.data.nodeSkill or {}
end

local function Kinds()
    local RS = E.Resources
    return RS and RS.NodeNames and RS:NodeNames() or {}
end

function GI.MySkills()
    local B = E.Branches
    local get = B and B.GetProfessionSkill
    if not get then return {} end
    local out = {}
    local okH, h = pcall(get, B, "Herbalism")
    local okM, m = pcall(get, B, "Mining")
    if okH and tonumber(h) then out.herb = tonumber(h) end
    if okM and tonumber(m) then out.ore = tonumber(m) end
    return out
end

-- Can you gather a node now? true, or false and why.
function GI.CanGather(node, mine, skills, kinds)
    local kind = GI.KindOf(node, kinds)
    local have = (mine or {})[kind]
    if not have then return false, kind == "ore" and L["needs Mining"] or L["needs Herbalism"] end
    local need = (skills or {})[node]
    if need and have < need then return false, (L["needs skill %d"]):format(need) end
    return true
end

-- Every node name you might mean: from the spots data, the pack and your notes.
function GI.AllNodes()
    local out = {}
    for name in pairs(Kinds()) do out[name] = true end
    for name in pairs(GI.NodeSkills()) do out[name] = true end
    local PD = E.ProfData
    for _, name in ipairs(PD and PD.data and PD.data.nodes or {}) do out[name] = true end
    for _, m in pairs(Store()) do for name in pairs(type(m) == "table" and m.nodes or {}) do out[name] = true end end
    return out
end

-- The node that best fits what you typed, or nil.
function GI.FindNode(text)
    local W = WI()
    if not (W and W.Match) then return nil end
    local best, bs
    for name in pairs(GI.AllNodes()) do
        local s = W.Match(name, text)
        if s and (not bs or s > bs or (s == bs and name < best)) then best, bs = name, s end
    end
    if bs and bs >= 0.5 then return best end
end

function GI.FindZone(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local D = E.Discovery
    if text == "" or text:lower() == "here" then return D and D.CurrentZone and D:CurrentZone() or nil end
    return D and D.FindZone and D:FindZone(text) or nil
end

-- Split "a, b, c" into node names you might mean (unknown words kept as typed).
function GI.ParseNodes(text)
    local out, seen = {}, {}
    for part in tostring(text or ""):gmatch("[^,]+") do
        part = part:gsub("^%s+", ""):gsub("%s+$", "")
        if part ~= "" then
            local name = GI.FindNode(part) or part
            if not seen[name] then seen[name] = true; out[#out + 1] = name end
        end
    end
    return out
end

-- The spots of these nodes on a map: data spots, and your busiest squares.
-- 9.0 (N086): your squares close to a data spot of the same node are the
-- same place and merge into it; data spots never merge with each other.
-- { {x, y, name, w} }, and which nodes have spots only you found.
function GI.Spots(map, names)
    local want = {}
    for _, n in ipairs(names or {}) do want[n] = true end
    local out, fromData = {}, {}
    local GA = E.Gathering
    local okN, nodes = pcall(function() return GA and GA:Nodes(map) or {} end)
    for _, p in ipairs(okN and nodes or {}) do
        if want[p[3]] then out[#out + 1] = { x = p[1], y = p[2], name = p[3], w = 1 }; fromData[p[3]] = true end
    end
    local mine = {}
    local heat = type(AetherGuideDB) == "table" and type(AetherGuideDB.gatherHeat) == "table" and AetherGuideDB.gatherHeat[map]
    local GH = E.GatheringHeat
    local FT = E.FieldTools
    for key, v in pairs(type(heat) == "table" and heat or {}) do
        local cx, cy = tostring(key):match("^(%d+):(%d+)$")
        for name, c in pairs(type(v) == "table" and v.k or {}) do
            if want[name] and cx and (FT or not fromData[name]) then
                local cell = GH and GH.CELL or 2
                out[#out + 1] = { x = (tonumber(cx) + 0.5) * cell / 100, y = (tonumber(cy) + 0.5) * cell / 100, name = name, w = c, mine = true }
            end
        end
    end
    for _, p in ipairs(out) do if not p.mine then p.doc = true end end
    if FT and FT.Dedupe then out = FT.Dedupe(out) end
    for _, p in ipairs(out) do if p.mine then mine[p.name] = true end end
    return out, mine
end

local function Solver()
    local RO = E.RouteOptimizer
    if RO and RO.Solve then return function(n, cost) local o = RO.Solve(n, cost); return o end end
end

local function Routes()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.gatherRoutes) ~= "table" then AetherGuideDB.gatherRoutes = {} end
    return AetherGuideDB.gatherRoutes
end
GI.Routes = Routes

-- Design a route and keep it: the route, or nil and why.
function GI:Make(map, names, previewOnly)
    if not map then return nil, L["Couldn't find that zone. Try /ag resources route Elwynn Forest: Peacebloom, Silverleaf"] end
    if #names == 0 then return nil, L["Name the nodes to gather, separated by commas."] end
    local spots, mine = GI.Spots(map, names)
    if #spots == 0 then return nil, (L["No spots of those nodes known in %s, from the data or your own gathering."]):format(Zone(map)) end
    local W = WI()
    local w, h = 1000, 1000
    if W and W.MapYards then w, h = W.MapYards(map) end
    local plan = GI.Design(GI.Cluster(spots), w, h, Solver())
    local route = { map = map, nodes = names, at = Now(), yards = math.floor(plan.yards + 0.5), stops = {},
        name = ("%s: %s"):format(Zone(map), table.concat(names, ", ")) }
    for i, s in ipairs(plan.stops) do
        route.stops[i] = { x = math.floor(s.x * 10 + 0.5) / 10, y = math.floor(s.y * 10 + 0.5) / 10, label = GI.StopLabel(s) }
    end
    route.mine = next(mine) ~= nil or nil
    if previewOnly then return route end
    local list = Routes()
    table.insert(list, 1, route)
    while #list > GI.MAX_ROUTES do table.remove(list) end
    return route
end

function GI:Go(route)
    local T = E.Trip
    if not (T and T.Start) then return 0 end
    local stops = {}
    for i, s in ipairs(route.stops or {}) do
        stops[i] = { map = route.map, x = s.x, y = s.y, label = (L["stop %d: %s"]):format(i, s.label or "?") }
    end
    return T:Start(route.name, stops, "gather")
end

local function Minutes(sec) return math.max(1, math.floor((sec or 0) / 60 + 0.5)) end

function GI:PrintRoute(route, i)
    Say((L["Route %d: %s"]):format(i or 1, route.name))
    AetherGuide.Out("  " .. (L["%d stops, about %d yards a loop: about %d min a loop on foot (estimated)."]):format(
        #route.stops, route.yards or 0, Minutes((route.yards or 0) / GI.RUN_SPEED)))
    for k, s in ipairs(route.stops) do
        if k > 6 then AetherGuide.Out("  ..."); break end
        AetherGuide.Out(("  %d. %.0f, %.0f: %s"):format(k, s.x, s.y, s.label or "?"))
    end
    if route.mine then AetherGuide.Out("  " .. L["Some stops come from your own gathering: the data has no spots for those nodes there."]) end
    local m = Store()[route.map]
    local p = m and GI.Predict(m)
    if p and p.rate then
        AetherGuide.Out("  " .. (L["You gathered about %d nodes an hour in this zone (%s)."]):format(math.floor(p.rate + 0.5), GI.SureText(p.c, p.n, nil)))
    end
end

---------------------------------------------------------------------------
-- Noticing gathers and their loot
---------------------------------------------------------------------------
function GI.On() return E:GetSetting("gatherObservations") == true end

local GH = E.GatheringHeat
if GH and GH.Done then
    local done = GH.Done
    function GH:Done(guid)
        local target = self.pending and self.pending[guid or "last"]
        local ok = done(self, guid)
        if ok and type(target) == "string" and GI.On() then pcall(GI.Gathered, GI, target) end
        return ok
    end
end

if GH and GH.Sent then
    local sent = GH.Sent
    function GH:Sent(target, guid, spellId)
        sent(self, target, guid, spellId)
        if GI.On() and type(target) == "string" and target ~= "" and self.pending and self.pending[guid or "last"] == target then
            local map = E.MyPins and E.MyPins.Here and E.MyPins:Here()
            if map then pcall(GI.Attempt, Store(), map, target, Now()) end
        end
    end
end

function GI:Gathered(node)
    local map = E.MyPins and E.MyPins.Here and E.MyPins:Here()
    if not map then return end
    local kind = GI.KindOf(node, Kinds())
    local rec = GI.Note(Store(), map, node, Now(), GI.MySkills()[kind])
    if rec then self.pendingLoot = { rec = rec, at = (GetTime and GetTime()) or 0 } end
end

-- The loot window's items: { [id] = n }.
function GI.ReadLoot()
    local out = {}
    if not (GetNumLootItems and GetLootSlotLink) then return out end
    for i = 1, (tonumber(Plain(GetNumLootItems())) or 0) do
        local link = Plain(GetLootSlotLink(i))
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        local qty = 1
        if GetLootSlotInfo then
            local _, _, q = GetLootSlotInfo(i)
            qty = tonumber(Plain(q)) or 1
        end
        if id then out[id] = (out[id] or 0) + qty end
    end
    return out
end

E:OnGameEvent("LOOT_OPENED", "GatheringIntel", function()
    local p = GI.pendingLoot
    GI.pendingLoot = nil
    if not p then return end
    local now = (GetTime and GetTime()) or 0
    if now - p.at > GI.LOOT_WINDOW then return end
    if IsFishingLoot and IsFishingLoot() then return end
    pcall(GI.NoteLoot, p.rec, GI.ReadLoot())
end)

---------------------------------------------------------------------------
-- What you read
---------------------------------------------------------------------------
local function Off()
    if not GI.On() then AetherGuide.Out("  " .. L["Learning from your gathering is off: turn on \"Learn from my gathering\" in the professions settings."]) end
end

function GI:ShowYield(arg)
    local store = Store()
    local now = Now()
    local node = arg ~= "" and GI.FindNode(arg)
    local map = arg ~= "" and not node and GI.FindZone(arg) or nil
    if arg == "" then map = GI.FindZone("") end
    if node and not map then
        local list = GI.NodeAcross(store, node, now)
        Say((L["What %s gave you:"]):format(node))
        if #list == 0 then AetherGuide.Out("  " .. L["Nothing noted yet."]); return Off() end
        for i = 1, math.min(GI.SHOW, #list) do
            local r = list[i]
            local text
            if r.yield then
                text = (L["%s: %.1f items a node (%d to %d)"]):format(Zone(r.map), r.yield.mean, r.yield.lo or 0, r.yield.hi or 0)
            else
                text = (L["%s: gathered %d times, loot not seen"]):format(Zone(r.map), r.gathers)
            end
            local rec = store[r.map] and store[r.map].nodes and store[r.map].nodes[node]
            AetherGuide.Out("  " .. text .. ", " .. GI.SureText(r.c, r.yield and r.yield.n or r.gathers, nil) .. " · " .. GI.EffortText(GI.Effort(rec)))
        end
        return Off()
    end
    if not map then
        Say(arg == "" and L["Type /ag resources yield and a node or a zone (or nothing for the zone you're in)."] or L["No node or zone by that name."])
        return
    end
    local p = GI.Predict(store[map], now)
    Say((L["Gathering yield in %s:"]):format(Zone(map)))
    if not p or #p.nodes == 0 then AetherGuide.Out("  " .. L["Nothing noted yet."]); return Off() end
    for i = 1, math.min(GI.SHOW, #p.nodes) do
        local r = p.nodes[i]
        if r.yield then
            local PD = E.ProfData
            local top = r.yield.items[1]
            local what = top and PD and PD.ItemName and PD:ItemName(top.id) or "?"
            AetherGuide.Out("  " .. (L["%s: %.1f items a node (%d to %d), mostly %s; %s"]):format(r.node, r.yield.mean, r.yield.lo or 0,
                r.yield.hi or 0, what, GI.SureText(r.c, r.yield.n, r.age)) .. " · " .. GI.EffortText(GI.Effort(store[map].nodes[r.node])))
        else
            AetherGuide.Out("  " .. (L["%s: gathered %d times, loot not seen"]):format(r.node, r.gathers))
        end
    end
    if p.perHour then
        AetherGuide.Out("  " .. (L["About %d nodes an hour, so about %d items an hour (%s)."]):format(math.floor(p.rate + 0.5),
            math.floor(p.perHour + 0.5), E:ConfidenceLabel(p.c)))
    else
        AetherGuide.Out("  " .. L["Gather here a while longer for an hourly estimate."])
    end
    AetherGuide.Out("  " .. L["From your own gathering: an estimate, not a promise."])
    Off()
end

function GI:ShowRecords(arg)
    local list = GI.Records(Store(), Now())
    if arg ~= "" then
        local keep = {}
        local node = GI.FindNode(arg)
        local map = not node and GI.FindZone(arg)
        for _, r in ipairs(list) do if (node and r.node == node) or (map and r.map == map) then keep[#keep + 1] = r end end
        list = keep
    end
    Say(L["Your gathering notes, surest first:"])
    if #list == 0 then AetherGuide.Out("  " .. L["Nothing noted yet."]); return Off() end
    local counts = {}
    for _, r in ipairs(list) do local lv = E:ConfidenceLevel(r.c); counts[lv] = (counts[lv] or 0) + 1 end
    for i = 1, math.min(12, #list) do
        local r = list[i]
        AetherGuide.Out(("  %s, %s: %s"):format(r.node, Zone(r.map), GI.SureText(r.c, r.looted > 0 and r.looted or r.n, r.age)))
    end
    AetherGuide.Out("  " .. (L["%d verified, %d estimated, %d unverified. More samples and fresher notes count for more."]):format(
        counts.verified or 0, counts.estimated or 0, counts.unverified or 0))
    Off()
end

function GI:ShowSkills(arg)
    local want = (arg == "herb" or arg == "herbs" or arg == "herbalism") and "herb"
        or ((arg == "ore" or arg == "mining") and "ore") or nil
    local skills = GI.NodeSkills()
    if not next(skills) then Say(L["The skill each node needs comes with the Professions pack. Install it to see the map."]); return end
    local RS = E.Resources
    local rows = RS and RS.Rows and RS:Rows() or {}
    local store = Store()
    local list = GI.SkillMap(skills, Kinds(), GI.MySkills(), function(node)
        local out = {}
        for i, r in ipairs(RS and RS.Rank and RS.Rank(rows, node, nil) or {}) do
            if i > 2 then break end
            out[#out + 1] = { map = r.map, n = r.n }
        end
        return out
    end, function(node)
        local lo
        for _, m in pairs(store) do
            local rec = type(m) == "table" and m.nodes and m.nodes[node]
            if rec and rec.skill and (not lo or rec.skill < lo) then lo = rec.skill end
        end
        return lo
    end, want)
    Say(L["The skill each node needs (the game's rule, from the Professions pack):"])
    for _, r in ipairs(list) do
        local zones = {}
        for _, z in ipairs(r.zones) do zones[#zones + 1] = ("%s %d"):format(Zone(z.map), z.n) end
        local state
        if r.have == nil then state = r.kind == "ore" and L["needs Mining"] or L["needs Herbalism"]
        elseif r.can then state = L["you can"]
        else state = (L["%d more points"]):format(r.short) end
        local line = ("  %3d  %s (%s): %s"):format(r.skill, r.node, state, #zones > 0 and table.concat(zones, ", ") or L["no spots in the data"])
        if r.seen then line = line .. " · " .. (L["you gathered it at %d"]):format(r.seen) end
        AetherGuide.Out(line)
    end
end

function GI:Wants(arg)
    if arg ~= "" then return GI.ParseNodes(arg) end
    -- What your plans are short of, gathered from nodes.
    local S = E.GatheringSupply
    local out, seen = {}, {}
    if S and S.ShortNodes then
        for _, node in ipairs(S:ShortNodes()) do if not seen[node] then seen[node] = true; out[#out + 1] = node end end
    end
    if #out > 0 then return out, true end
    -- Else everything you can gather now.
    local mine, skills, kinds = GI.MySkills(), GI.NodeSkills(), Kinds()
    for node in pairs(GI.AllNodes()) do
        if GI.CanGather(node, mine, skills, kinds) and skills[node] then out[#out + 1] = node end
    end
    table.sort(out)
    return out, false
end

local function FishByZone()
    -- { [map] = { [fish name] = n } } from your catches (zone names to maps).
    local book = type(AetherGuideDB) == "table" and type(AetherGuideDB.fishing) == "table" and AetherGuideDB.fishing or {}
    local out = {}
    for zone, fish in pairs(book) do
        local map = GI.FindZone(zone)
        if map then
            out[map] = out[map] or {}
            for id, e in pairs(type(fish) == "table" and fish or {}) do
                local PD = E.ProfData
                local name = PD and PD.ItemName and PD:ItemName(id) or tostring(id)
                out[map][name] = (out[map][name] or 0) + (type(e) == "table" and tonumber(e.n) or 0)
            end
        end
    end
    return out
end

GI.lastExpedition = nil
function GI:ShowExpedition(arg)
    local go = arg:match("^go%s*(%d*)$")
    if go then
        local ex = self.lastExpedition
        local pick = ex and ex.list[tonumber(go) or 1]
        if not pick then Say(ex and L["No expedition by that number."] or L["Ask for an expedition first: /ag resources expedition"]); return end
        local names = {}
        for _, g in ipairs(pick.got) do if g.kind ~= "fish" then names[#names + 1] = g.name end end
        local route, why = self:Make(pick.map, names)
        if not route then Say(why); return end
        self:PrintRoute(route, 1)
        if self:Go(route) > 0 then Say(L["The arrow takes you stop by stop: /ag trip stop ends it."]) end
        return
    end
    local wants, fromPlans = self:Wants(arg)
    if #wants == 0 then Say(L["Name what to gather (/ag resources expedition Peacebloom, Copper Vein), or learn Herbalism or Mining."]); return end
    local mine, skills, kinds = GI.MySkills(), GI.NodeSkills(), Kinds()
    local blocked = {}
    local ok = function(node)
        local yes, why = GI.CanGather(node, mine, skills, kinds)
        if not yes and kinds[node] then blocked[node] = why end
        return yes
    end
    local RS = E.Resources
    local W = WI()
    local list = GI.Expedition(RS and RS.Rows and RS:Rows() or {}, wants, ok, FishByZone(), W and W.Level and W.Level())
    self.lastExpedition = { list = list }
    Say(fromPlans and L["Expeditions for what your crafting plans are short of:"] or L["Expeditions: zones where you can gather several of these together:"])
    if #list == 0 then AetherGuide.Out("  " .. L["No zone has any of those that you can gather."]) end
    for i = 1, math.min(5, #list) do
        local r = list[i]
        local parts = {}
        for _, g in ipairs(r.got) do
            parts[#parts + 1] = g.kind == "fish" and (L["%s (you caught %d)"]):format(g.name, g.n) or ("%s %d"):format(g.name, g.n)
        end
        local lv = r.low and (" " .. (L["levels %d-%d"]):format(r.low, r.high or r.low)) or ""
        AetherGuide.Out(("  %d. %s%s: %s"):format(i, Zone(r.map), lv, table.concat(parts, ", ")))
    end
    local names = {}
    for node, why in pairs(blocked) do names[#names + 1] = ("%s (%s)"):format(node, why) end
    table.sort(names)
    if #names > 0 then AetherGuide.Out("  " .. (L["Not yet: %s."]):format(table.concat(names, ", "))) end
    if #list > 0 then AetherGuide.Out("  " .. L["/ag resources expedition go <n> makes a route through the first zone's spots (or the one you pick)."]) end
end

function GI:RouteCommand(arg)
    local word, rest = arg:match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    local list = Routes()
    if word == "go" or word == "drop" then
        local i = tonumber(rest) or 1
        local route = list[i]
        if not route then Say(L["No route by that number: /ag resources routes lists yours."]); return end
        if word == "drop" then table.remove(list, i); Say((L["Route dropped: %s."]):format(route.name)); return end
        self:PrintRoute(route, i)
        if self:Go(route) > 0 then Say(L["The arrow takes you stop by stop: /ag trip stop ends it."])
        else Say(L["Couldn't place those stops in the world."]) end
        return
    end
    if arg == "" then Say(L["Type /ag resources route <zone>: <node>, <node> (or just the nodes, for the zone you're in)."]); return end
    local zoneText, nodesText = arg:match("^(.-):%s*(.*)$")
    local map, names
    if zoneText then
        map, names = GI.FindZone(zoneText), GI.ParseNodes(nodesText)
    else
        map = GI.FindZone("")
        names = GI.ParseNodes(arg)
    end
    local route, why = self:Make(map, names)
    if not route then Say(why); return end
    self:PrintRoute(route, 1)
    AetherGuide.Out("  " .. L["Kept: /ag resources route go 1 starts it, /ag resources routes lists your routes."])
end

function GI:ShowRoutes()
    local list = Routes()
    if #list == 0 then Say(L["No gathering routes yet: /ag resources route <zone>: <node>, <node>"]); return end
    Say(L["Your gathering routes:"])
    for i, r in ipairs(list) do
        AetherGuide.Out(("  %d. %s, %s"):format(i, r.name, (L["%d stops, about %d min a loop"]):format(#(r.stops or {}), Minutes((r.yards or 0) / GI.RUN_SPEED))))
    end
end

---------------------------------------------------------------------------
-- /ag resources <word>: the words this phase adds (Resources.lua keeps the rest)
---------------------------------------------------------------------------
GI.words = {
    yield = function(a) GI:ShowYield(a) end,
    records = function(a) GI:ShowRecords(a) end,
    skills = function(a) GI:ShowSkills(a) end,
    skill = function(a) GI:ShowSkills(a) end,
    route = function(a) GI:RouteCommand(a) end,
    routes = function() GI:ShowRoutes() end,
    expedition = function(a) GI:ShowExpedition(a) end,
}

-- Other files add words too (GatheringSupply.lua).
function GI:AddWord(word, fn) if not self.words[word] then self.words[word] = fn; return true end return false end

function GI:Run(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S+)%s*(.-)%s*$")
    local fn = word and self.words[word:lower()]
    if not fn then return false end
    local ok, err = pcall(fn, arg or "")
    if not ok and E.ReportError then E:ReportError("resources " .. word, err) end
    return true
end

local cmd = E.slashCommands and E.slashCommands.resources
if cmd then
    local base = cmd.fn
    cmd.fn = function(rest, ...)
        if GI:Run(rest) then return end
        return base(rest, ...)
    end
    cmd.help = L["regional resource intelligence: compare zones for herbs and ore; also yield, route, routes, expedition, skills, records, scarce, space, supply, dupes and export"]
end
