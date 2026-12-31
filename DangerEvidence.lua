-- AetherGuide/DangerEvidence.lua
-- 5.0 #81-84: danger from real evidence.
--
-- Deaths (DeathReport.lua) and close calls (HardcoreCompanion.lua) are kept
-- for the whole account with the quest and objective you were on, where on
-- the map, and what hit you (name, level and elite, from the nameplates and
-- targets seen). Each character's first try at a quest's objective counts as
-- an attempt, so a quest can be rated by deaths per attempt.
--
--   * Quest danger (#81): the evidence is blended with the shipped danger
--     score (StepDanger.lua); the more tries there are, the more it weighs.
--     A line under a step names what killed or nearly killed you there.
--   * Dangerous enemies (#82): /ag danger enemies lists them with where you
--     saw them (and a known patrol path, when the data has one).
--   * Safer route choices (#83): on a hardcore character, when a quest is
--     rated deadly and the route has another path, another spot, or the step
--     is optional, a line says which is safer (/ag danger choose, /ag danger
--     skip, /ag alt).
--   * Safer travel (#84): HardcoreTravel.lua treats spots with deaths and
--     close calls as hazards: a checked path around them wins, then the
--     reference terrain path if it goes around, else a warning.
--   * /ag danger export: a text to copy and share, with no character names,
--     dates or anything personal, so the shipped data can grow. Shipped
--     evidence in the same shape (ReferenceWorld.evidence) is read too.
-- Advice only: nothing is skipped or picked unless you ask.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DE = {}
E.DangerEvidence = DE

DE.KEEP = 400          -- deaths and close calls kept for the account
DE.SPOTS = 8           -- sightings kept per enemy
DE.K = 3               -- tries at which the evidence weighs as much as the shipped score
DE.CLOSE_WEIGHT = 0.3  -- a close call counts as this share of a death
DE.SCALE = 25          -- evidence points per death per try (1 death in 5 tries: 5 points, high)
DE.MAX_POINTS = 10
DE.NEAR = 3            -- map % : a spot this near counts (about 100 yards in most zones)
DE.HAZARD_YARDS = 45   -- radius of a death or close call spot for hardcore travel
DE.SHOW = 6            -- rows in /ag danger quests and enemies
DE.LOOK = 400          -- steps looked at ahead for /ag danger quests
DE.SAFER = 0.6         -- another path must score under this share of yours to be safer

E:RegisterSetting({ key = "learnDanger", section = "safety", default = true,
    label = L["Learn danger from deaths and close calls"],
    tooltip = L["Note what killed or nearly killed your characters, on which quest and where, for the whole account. Quest danger, the enemy list and hardcore travel use it."] })
E:RegisterSetting({ key = "saferChoices", section = "safety", default = true,
    label = L["Suggest safer choices (Hardcore)"],
    tooltip = L["On a hardcore character, when a quest is rated deadly and the route has another path, another spot or the step is optional, say which is safer."] })

local function Say(text) E:Print(text) end
local function P(v) return E.Plain(v) end
local function Round1(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- The key for a quest, or a quest's objective.
function DE.Key(q, obj)
    q = tonumber(q)
    if not q then return nil end
    if type(obj) == "string" and obj ~= "" then return q .. "|" .. obj end
    return tostring(q)
end

local function Rec(t, k)
    local r = t[k]
    if not r then r = { deaths = 0, close = 0, attempts = 0, killers = {} }; t[k] = r end
    return r
end

local function AddSpot(spots, m, x, y, max)
    m, x, y = tonumber(m), tonumber(x), tonumber(y)
    if not (m and x and y) then return end
    for _, s in ipairs(spots) do
        if s.m == m and math.abs(s.x - x) <= 1 and math.abs(s.y - y) <= 1 then s.n = (s.n or 1) + 1; return end
    end
    spots[#spots + 1] = { m = m, x = x, y = y, n = 1 }
    while #spots > (max or DE.SPOTS) do table.remove(spots, 1) end
end
DE.AddSpot = AddSpot

-- Everything summed up: per quest, per objective and per enemy.
-- events: { { k = "d"|"c", q, o, m, x, y, by, bl, be, env } }
-- attempts: { [key] = n }; seen: { [name] = { level, elite, spots } }
-- shipped: the same shape ParseExport returns, or nil. Pure.
function DE.Aggregate(events, attempts, seen, shipped)
    local out = { quests = {}, objectives = {}, enemies = {}, spots = {} }
    local function Enemy(name)
        local r = out.enemies[name]
        if not r then r = { name = name, deaths = 0, close = 0, quests = {}, spots = {} }; out.enemies[name] = r end
        return r
    end
    for _, ev in ipairs(events or {}) do
        local death = ev.k == "d"
        local function Count(r)
            if death then r.deaths = r.deaths + 1 else r.close = r.close + 1 end
            if ev.by and not ev.env then r.killers[ev.by] = (r.killers[ev.by] or 0) + (death and 1 or DE.CLOSE_WEIGHT) end
        end
        local qk = DE.Key(ev.q)
        if qk then Count(Rec(out.quests, qk)) end
        local ok = DE.Key(ev.q, ev.o)
        if ok and ok ~= qk then Count(Rec(out.objectives, ok)) end
        if ev.by and not ev.env then
            local r = Enemy(ev.by)
            if death then r.deaths = r.deaths + 1 else r.close = r.close + 1 end
            if tonumber(ev.bl) and tonumber(ev.bl) ~= 0 then r.level = tonumber(ev.bl) end
            if ev.be then r.elite = true end
            if qk then r.quests[tonumber(ev.q)] = true end
            AddSpot(r.spots, ev.m, ev.x, ev.y)
        end
        if ev.m and ev.x and ev.y then
            out.spots[#out.spots + 1] = { m = tonumber(ev.m), x = tonumber(ev.x), y = tonumber(ev.y), death = death, by = ev.by,
                at = tonumber(ev.at), b = ev.b }
        end
    end
    for key, n in pairs(attempts or {}) do
        local t = tostring(key):find("|", 1, true) and out.objectives or out.quests
        Rec(t, tostring(key)).attempts = tonumber(n) or 0
    end
    for name, s in pairs(seen or {}) do
        local r = out.enemies[name]
        if r and type(s) == "table" then
            r.level = r.level or tonumber(s.level)
            r.elite = r.elite or s.elite == true
            for _, sp in ipairs(s.spots or {}) do AddSpot(r.spots, sp.m, sp.x, sp.y) end
        end
    end
    if type(shipped) == "table" then
        for _, kind in ipairs({ "quests", "objectives" }) do
            for key, s in pairs(shipped[kind] or {}) do
                local r = Rec(out[kind], tostring(key))
                r.deaths, r.close = r.deaths + (s.d or 0), r.close + (s.c or 0)
                r.attempts = r.attempts + (s.a or 0)
                if s.by then r.killers[s.by] = (r.killers[s.by] or 0) + (s.d or 0) + (s.c or 0) * DE.CLOSE_WEIGHT end
            end
        end
        for name, s in pairs(shipped.enemies or {}) do
            local r = Enemy(name)
            r.deaths, r.close = r.deaths + (s.d or 0), r.close + (s.c or 0)
            r.level = r.level or s.l
            r.elite = r.elite or s.e == true
            for _, sp in ipairs(s.spots or {}) do AddSpot(r.spots, sp.m, sp.x, sp.y) end
        end
    end
    return out
end

-- 9.0 (9212): how old a hazard observation is, and whether it was made on
-- the game build you play now. The game build (GetBuildInfo's build
-- number), or nil.
function DE.GameBuild()
    if not GetBuildInfo then return nil end
    local ok, _, b = pcall(GetBuildInfo)
    b = ok and P(b) or nil
    return b ~= nil and tostring(b) or nil
end

-- { days, same = true|false|nil (nil: the build wasn't recorded), text }.
-- at: time() of the observation; build: the build it was made on; now and
-- current: stand-ins for tests. Pure apart from L.
function DE.Age(at, build, now, current)
    at = tonumber(at)
    now = tonumber(now) or (time and time()) or 0
    local out = {}
    local when
    if at and at > 0 then
        out.days = math.max(0, math.floor((now - at) / 86400))
        when = out.days == 0 and L["seen today"] or (out.days == 1 and L["seen yesterday"] or (L["seen %d days ago"]):format(out.days))
    else
        when = L["when it was seen isn't recorded"]
    end
    if build == nil or build == "" then
        out.text = (L["%s, game build not recorded"]):format(when)
    elseif current ~= nil and tostring(build) == tostring(current) then
        out.same = true
        out.text = (L["%s, on this game build"]):format(when)
    elseif current ~= nil then
        out.same = false
        out.text = (L["%s, on an older game build (%s): check it still holds"]):format(when, tostring(build))
    else
        out.text = (L["%s, on game build %s"]):format(when, tostring(build))
    end
    return out
end

function DE.AgeText(at, build) return DE.Age(at, build, nil, DE.GameBuild()).text end

-- Tries behind a record: the attempts, or at least every death and close call.
function DE.Tries(rec)
    if not rec then return 0 end
    return math.max(rec.attempts or 0, (rec.deaths or 0) + (rec.close or 0))
end

-- Deaths per try, a close call counting as part of one. Pure.
function DE.Rate(rec)
    local n = DE.Tries(rec)
    if n == 0 then return 0 end
    return ((rec.deaths or 0) + DE.CLOSE_WEIGHT * (rec.close or 0)) / n
end

-- How much the evidence weighs against the shipped score: 0 to almost 1.
function DE.Weight(rec)
    local n = DE.Tries(rec)
    return n / (n + DE.K)
end

function DE.EvidencePoints(rec)
    return math.min(DE.MAX_POINTS, DE.Rate(rec) * DE.SCALE)
end

-- The shipped score blended with the evidence. Returns points, weight. Pure.
function DE.Blend(shipped, rec)
    shipped = tonumber(shipped) or 0
    if not rec or DE.Tries(rec) == 0 then return shipped, 0 end
    local w = DE.Weight(rec)
    return (1 - w) * shipped + w * DE.EvidencePoints(rec), w
end

-- The enemy behind most of a record's deaths and close calls, and its share.
function DE.TopKiller(rec)
    local best, n = nil, 0
    for name, c in pairs(rec and rec.killers or {}) do
        if c > n or (c == n and best and name < best) then best, n = name, c end
    end
    return best, n
end

-- The enemy that hit hardest in hits (DeathReport's list) from time t0. Pure.
function DE.TopSource(hits, t0, t1)
    local by, best, most = {}, nil, 0
    for _, h in ipairs(hits or {}) do
        if (not t0 or (h.at or 0) >= t0) and (not t1 or (h.at or 0) <= t1) and h.source then
            by[h.source] = (by[h.source] or 0) + (h.amount or 0)
            if by[h.source] > most then best, most = h.source, by[h.source] end
        end
    end
    return best, most
end

-- Spots (map %, on map m) within r of x, y. Pure.
function DE.SpotsNear(spots, m, x, y, r)
    local out = {}
    m, x, y, r = tonumber(m), tonumber(x), tonumber(y), r or DE.NEAR
    if not (m and x and y) then return out end
    for _, s in ipairs(spots or {}) do
        if s.m == m and math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2) <= r then out[#out + 1] = s end
    end
    return out
end

local function SegDist(ax, ay, bx, by, px, py)
    local dx, dy = bx - ax, by - ay
    local len = dx * dx + dy * dy
    local t = len > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / len)) or 0
    return math.sqrt((ax + t * dx - px) ^ 2 + (ay + t * dy - py) ^ 2)
end
DE.SegDist = SegDist

-- Does a line of points { {x, y} } (any one unit) keep at least r from every
-- spot { x, y }? Returns true, or false and the first spot it passes. Pure.
function DE.PathClear(points, spots, r)
    for i = 1, #(points or {}) - 1 do
        local a, b = points[i], points[i + 1]
        for _, s in ipairs(spots or {}) do
            if SegDist(a.x, a.y, b.x, b.y, s.x, s.y) <= r then return false, s end
        end
    end
    if points and #points == 1 then
        for _, s in ipairs(spots or {}) do
            if math.sqrt((points[1].x - s.x) ^ 2 + (points[1].y - s.y) ^ 2) <= r then return false, s end
        end
    end
    return true
end

-- The safest of a choice group's options. options: { { id, points } } with
-- mine = the id you're on. Returns the safer option, or nil when none is
-- clearly safer (under DE.SAFER of yours). Pure.
function DE.SaferOption(options, mine)
    local cur, best
    for _, o in ipairs(options or {}) do
        if o.id == mine then cur = o elseif not best or o.points < best.points then best = o end
    end
    if not (cur and best) then return nil end
    if best.points < cur.points * DE.SAFER then return best end
    return nil
end

-- "elite, level 11" style description. Pure.
function DE.Describe(name, level, elite)
    level = tonumber(level)
    if elite and level and level > 0 then return (L["%s (elite, level %d)"]):format(name, level) end
    if elite then return (L["%s (elite)"]):format(name) end
    if level and level > 0 then return (L["%s (level %d)"]):format(name, level) end
    return tostring(name)
end

---------------------------------------------------------------------------
-- Export and import: plain lines, nothing personal.
--   q;questId;deaths;close;tries;top killer
--   o;questId;deaths;close;tries;top killer;objective text
--   e;name;level;elite (1/0);deaths;close;map,x,y map,x,y
---------------------------------------------------------------------------
DE.EXPORT_HEAD = "AetherGuide danger evidence v1"

local function Clean(s) return (tostring(s or ""):gsub("[;\n\r|]", " ")) end

function DE.Export(agg)
    local lines = { DE.EXPORT_HEAD }
    local qs = {}
    for key, r in pairs(agg.quests or {}) do
        if r.deaths + r.close > 0 or r.attempts > 0 then qs[#qs + 1] = key end
    end
    table.sort(qs, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    for _, key in ipairs(qs) do
        local r = agg.quests[key]
        lines[#lines + 1] = ("q;%s;%d;%d;%d;%s"):format(key, r.deaths, r.close, DE.Tries(r), Clean(DE.TopKiller(r)))
    end
    local os_ = {}
    for key, r in pairs(agg.objectives or {}) do
        if r.deaths + r.close > 0 then os_[#os_ + 1] = key end
    end
    table.sort(os_)
    for _, key in ipairs(os_) do
        local r = agg.objectives[key]
        local q, obj = key:match("^(%d+)|(.*)$")
        if q then
            lines[#lines + 1] = ("o;%s;%d;%d;%d;%s;%s"):format(q, r.deaths, r.close, DE.Tries(r), Clean(DE.TopKiller(r)), Clean(obj))
        end
    end
    local es = {}
    for name in pairs(agg.enemies or {}) do es[#es + 1] = name end
    table.sort(es)
    for _, name in ipairs(es) do
        local r = agg.enemies[name]
        local spots = {}
        for _, s in ipairs(r.spots) do spots[#spots + 1] = ("%d,%d,%d"):format(s.m, math.floor(s.x + 0.5), math.floor(s.y + 0.5)) end
        lines[#lines + 1] = ("e;%s;%d;%d;%d;%d;%s"):format(Clean(name), tonumber(r.level) or 0, r.elite and 1 or 0,
            r.deaths, r.close, table.concat(spots, " "))
    end
    return table.concat(lines, "\n")
end

-- The shipped-evidence table from one or more exports (summed). Pure.
function DE.ParseExport(text, into)
    local out = into or { quests = {}, objectives = {}, enemies = {} }
    local function Add(t, key, d, c, a, by)
        local r = t[key] or { d = 0, c = 0, a = 0 }
        r.d, r.c, r.a = r.d + (tonumber(d) or 0), r.c + (tonumber(c) or 0), r.a + (tonumber(a) or 0)
        if by and by ~= "" then r.by = by end
        t[key] = r
    end
    for line in tostring(text or ""):gmatch("[^\n]+") do
        line = line:gsub("\r", "")
        local kind = line:sub(1, 2)
        if kind == "q;" then
            local q, d, c, a, by = line:match("^q;(%d+);(%d+);(%d+);(%d+);(.*)$")
            if q then Add(out.quests, q, d, c, a, by) end
        elseif kind == "o;" then
            local q, d, c, a, by, obj = line:match("^o;(%d+);(%d+);(%d+);(%d+);([^;]*);(.+)$")
            if q then Add(out.objectives, q .. "|" .. obj, d, c, a, by) end
        elseif kind == "e;" then
            local name, lvl, elite, d, c, spots = line:match("^e;([^;]+);(%d+);([01]);(%d+);(%d+);(.*)$")
            if name then
                local r = out.enemies[name] or { d = 0, c = 0, spots = {} }
                r.d, r.c = r.d + tonumber(d), r.c + tonumber(c)
                if tonumber(lvl) > 0 then r.l = tonumber(lvl) end
                if elite == "1" then r.e = true end
                for m, x, y in spots:gmatch("(%d+),(%d+),(%d+)") do AddSpot(r.spots, m, x, y) end
                out.enemies[name] = r
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Saved evidence (account-wide) and the summary, cached
---------------------------------------------------------------------------
function DE:Store()
    local db = AetherGuideDB
    if type(db) ~= "table" then return { events = {}, attempts = {}, seen = {} } end
    db.dangerEvidence = type(db.dangerEvidence) == "table" and db.dangerEvidence or {}
    local s = db.dangerEvidence
    for _, k in ipairs({ "events", "attempts", "seen" }) do if type(s[k]) ~= "table" then s[k] = {} end end
    return s
end

function DE:Shipped()
    local R = E.ReferenceWorld
    return R and type(R.evidence) == "table" and R.evidence or nil
end

DE.cache = nil
function DE:Changed()
    self.cache = nil
    self.notes = {}
    if E.ResetTravelHint then E:ResetTravelHint() end
end

function DE:Stats()
    if self.cache then return self.cache end
    local s = self:Store()
    self.cache = DE.Aggregate(s.events, s.attempts, s.seen, self:Shipped())
    return self.cache
end

-- The record for a step: its objective's when that has any evidence, else its quest's.
function DE:StepRecord(step)
    if type(step) ~= "table" or not tonumber(step.questId) then return nil end
    local st = self:Stats()
    local obj = type(step.objective) == "string" and st.objectives[DE.Key(step.questId, step.objective)] or nil
    if obj and obj.deaths + obj.close > 0 then return obj end
    return st.quests[DE.Key(step.questId)]
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
DE.units = {}   -- name -> { level, elite } from plates and targets this session

local ELITE = { elite = true, rareelite = true, worldboss = true }

function DE:Where()
    local step, idx, guide = E:GetActiveStep()
    local w = { guideId = guide and guide.id, step = idx }
    if type(step) == "table" then
        w.questId = tonumber(step.questId)
        w.objective = type(step.objective) == "string" and step.objective or nil
    end
    local R = E.ReferenceWorld
    if R and R.PlayerPoint then
        local m, x, y = R:PlayerPoint()
        if m and x and y then w.map, w.x, w.y = m, Round1(x * 100), Round1(y * 100) end
    end
    return w
end

-- Note a death ("d") or close call ("c"). where may come from HardcoreCompanion
-- (taken when your health dropped); missing parts are filled in now.
function DE:Record(kind, where, killer)
    if E:GetSetting("learnDanger") == false then return nil end
    local here = self:Where()
    where = where or {}
    local ev = {
        k = kind == "d" and "d" or "c",
        q = tonumber(where.questId) or here.questId,
        o = where.objective or (where.questId == nil and here.objective) or nil,
        m = where.map or here.map, x = where.x or here.x, y = where.y or here.y,
        pl = P(UnitLevel and UnitLevel("player")) or nil,
        at = (time and time()) or 0,
        b = DE.GameBuild(),
    }
    if type(killer) == "string" and killer ~= "" and killer ~= "?" then
        ev.by = killer
        if killer == L["the world"] then ev.env = true end
        local u = self.units[killer]
        if u then ev.bl, ev.be = u.level, u.elite or nil end
    end
    local s = self:Store()
    table.insert(s.events, ev)
    while #s.events > DE.KEEP do table.remove(s.events, 1) end
    self:Changed()
    return ev
end

-- Each character's first try at a quest's objective counts once.
function DE:Attempt(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not tonumber(step.questId) then return end
    if E:GetSetting("learnDanger") == false then return end
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return end
    cdb.dangerTried = type(cdb.dangerTried) == "table" and cdb.dangerTried or {}
    local s = self:Store()
    local changed = false
    for _, key in ipairs({ DE.Key(step.questId), DE.Key(step.questId, step.objective) }) do
        if not cdb.dangerTried[key] then
            cdb.dangerTried[key] = true
            s.attempts[key] = (tonumber(s.attempts[key]) or 0) + 1
            changed = true
        end
    end
    if changed then self:Changed() end
end

-- A unit seen: remember its level and elite flag; for an enemy that has
-- killed or nearly killed you, where you saw it.
function DE:SeeUnit(unit)
    if not (UnitExists and AetherGuide.Plain(UnitExists(unit))) or (UnitIsPlayer and AetherGuide.Plain(UnitIsPlayer(unit))) then return end
    if not (UnitCanAttack and AetherGuide.Plain(UnitCanAttack("player", unit))) then return end
    local name = P(UnitName and UnitName(unit))
    if type(name) ~= "string" then return end
    local level = P(UnitLevel and UnitLevel(unit))
    local elite = ELITE[P(UnitClassification and UnitClassification(unit)) or ""] == true
    self.units[name] = { level = level, elite = elite }
    local st = self:Stats().enemies[name]
    if not st then return end
    local s = self:Store()
    local seen = s.seen[name] or { spots = {} }
    seen.level, seen.elite = level, elite or nil
    local here = self:Where()
    if here.map then AddSpot(seen.spots, here.map, math.floor(here.x + 0.5), math.floor(here.y + 0.5)) end
    s.seen[name] = seen
end

-- Who's hitting you hardest now (for a close call starting).
function DE:CurrentThreat(from)
    local DR = E.DeathReport
    if not DR then return nil end
    local now = P(GetTime and GetTime()) or 0
    return DE.TopSource(DR.hits, from or (now - (DR.WINDOW or 10)))
end

---------------------------------------------------------------------------
-- Quest danger (#81): blended into StepDanger, and a line naming the killer
---------------------------------------------------------------------------
local function HookStepDanger()
    local SD = E.StepDanger
    if not SD or SD.evidenceHooked then return end
    SD.evidenceHooked = true
    local base = SD.Rate
    function SD:Rate(step, evidenceAlreadyShown)
        local rating, points, why = base(self, step)
        if E:GetSetting("learnDanger") == false then return rating, points, why end
        local rec = DE:StepRecord(step)
        if not rec or DE.Tries(rec) == 0 then return rating, points, why end
        local blended = DE.Blend(points, rec)
        if evidenceAlreadyShown then return SD.Rating(blended), blended, why end
        why = why or {}
        local n = DE.Tries(rec)
        if rec.deaths > 1 then why[#why + 1] = (L["%d deaths in %d tries"]):format(rec.deaths, n)
        elseif rec.deaths == 1 then why[#why + 1] = (L["1 death in %d tries"]):format(n)
        elseif rec.close > 1 then why[#why + 1] = (L["%d close calls in %d tries"]):format(rec.close, n)
        elseif rec.close == 1 then why[#why + 1] = (L["1 close call in %d tries"]):format(n) end
        return SD.Rating(blended), blended, why
    end
end
HookStepDanger()
E:RegisterCallback("ENGINE_READY", HookStepDanger)

-- Rating, points, reasons for a step, with or without StepDanger loaded.
function DE:RateStep(step)
    local SD = E.StepDanger
    if SD and SD.Rate then return SD:Rate(step) end
    local rec = self:StepRecord(step)
    local p = DE.Blend(0, rec)
    return (p >= 5 and "high") or (p >= 2 and "medium") or "low", p, {}
end

-- The line naming what killed or nearly killed you on this step. Pure on its input.
function DE.KillerLine(rec, enemy)
    if not rec or rec.deaths + rec.close == 0 then return nil end
    local name = DE.TopKiller(rec)
    local who = name and DE.Describe(name, enemy and enemy.level, enemy and enemy.elite) or nil
    if rec.deaths > 0 then
        if who then return (L["Deadly: %s killed %d of your characters here (%d tries)."]):format(who, rec.deaths, DE.Tries(rec)) end
        return (L["Deadly: %d of your characters died here (%d tries)."]):format(rec.deaths, DE.Tries(rec))
    end
    if rec.close == 1 then
        if who then return (L["Careful: %s nearly killed you here once."]):format(who) end
        return L["Careful: you nearly died here once."]
    end
    if who then return (L["Careful: %s nearly killed you here %d times."]):format(who, rec.close) end
    return (L["Careful: you nearly died here %d times."]):format(rec.close)
end

DE.notes = {}
E:RegisterNoteLine("dangerEvidence", function(step)
    if E:GetSetting("learnDanger") == false or type(step) ~= "table" or not step.questId then return nil end
    local key = tostring(step)
    if DE.notes[key] ~= nil then return DE.notes[key] or nil end
    local rec = DE:StepRecord(step)
    local name = rec and DE.TopKiller(rec)
    local line = DE.KillerLine(rec, name and DE:Stats().enemies[name])
    if line then line = E:ThemeText(rec.deaths > 0 and "|cffff6666" or "|cffffcc66") .. line .. "|r" end
    DE.notes[key] = line or false
    return line
end, 8)

---------------------------------------------------------------------------
-- Safer route choices (#83)
---------------------------------------------------------------------------
local function Hardcore()
    local SW = E.SafeWay
    if SW and SW.IsHardcore then return SW:IsHardcore() end
    return E.IsHardcoreProfile and E:IsHardcoreProfile() or false
end

-- Danger points of a path: the sum over its quest steps.
function DE:PathPoints(guide, optionId)
    local seen, total = {}, 0
    for _, s in ipairs(guide.steps or {}) do
        if s.choice == optionId and s.questId and not seen[s.questId] then
            seen[s.questId] = true
            local _, p = self:RateStep(s)
            total = total + (tonumber(p) or 0)
        end
    end
    return total
end

-- What's safer for this step, if it's rated deadly:
-- { kind = "optional" } | { kind = "choice", group, option } | { kind = "alt", spot } or nil.
function DE:Safer(step, guide)
    if type(step) ~= "table" or type(guide) ~= "table" or not step.questId then return nil end
    local rating = self:RateStep(step)
    if rating ~= "high" then return nil end
    if step.optional then return { kind = "optional" } end
    local B = E.Branches
    if step.choice and B and type(guide.choices) == "table" then
        for _, group in ipairs(guide.choices) do
            local mine = false
            for _, o in ipairs(group.options or {}) do if o.id == step.choice then mine = true end end
            if mine then
                local opts = {}
                for _, o in ipairs(group.options) do opts[#opts + 1] = { id = o.id, text = o.text, points = self:PathPoints(guide, o.id) } end
                local best = DE.SaferOption(opts, step.choice)
                if best then return { kind = "choice", group = group, option = best } end
            end
        end
    end
    local GE = E.GuideEngine
    local alt = GE and GE.AltSpot and GE:AltSpot(step)
    if alt and step.zoneMapId and step.x and step.y then
        local spots = self:Stats().spots
        if #DE.SpotsNear(spots, step.zoneMapId, step.x, step.y) > 0 and #DE.SpotsNear(spots, alt.m, alt.x, alt.y) == 0 then
            return { kind = "alt", spot = alt }
        end
    end
    return nil
end

-- The line for a safer choice. Pure on its input.
function DE.SaferText(s)
    if not s then return nil end
    if s.kind == "optional" then return L["Hardcore: this optional quest is rated deadly. /ag danger skip leaves it out."] end
    if s.kind == "choice" then
        return (L["Hardcore: the %s path is safer than this one. /ag danger choose takes it."]):format(tostring(s.option.text or s.option.id))
    end
    if s.kind == "alt" then return L["Hardcore: your characters died or nearly died near this spot. The other spot is safer: /ag alt."] end
    return nil
end

E:RegisterNoteLine("saferChoice", function(step, guide, idx)
    if E:GetSetting("saferChoices") == false or not Hardcore() then return nil end
    guide = guide or E:GetActiveGuide()
    if type(step) ~= "table" or not step.questId or not guide then return nil end
    local key = "safer:" .. tostring(step)
    if DE.notes[key] ~= nil then return DE.notes[key] or nil end
    local text = DE.SaferText(DE:Safer(step, guide))
    if text then text = E:ThemeText("|cffffcc66") .. text .. "|r" end
    DE.notes[key] = text or false
    return text
end, 9)

---------------------------------------------------------------------------
-- Safer travel (#84): hazards for HardcoreTravel
---------------------------------------------------------------------------

-- Spots with deaths or close calls on start's continent, near the way to
-- goal, as HardcoreTravel hazards { cont, x, y, radius, by, death }.
function DE:TravelHazards(start, goal)
    if E:GetSetting("learnDanger") == false or not (start and goal) then return {} end
    local T = E.Travel
    if not (T and T.ToWorld) then return {} end
    local reach = math.sqrt((start.x - goal.x) ^ 2 + (start.y - goal.y) ^ 2) + 150
    local out = {}
    for _, s in ipairs(self:Stats().spots) do
        local w = T.ToWorld(s.m, s.x / 100, s.y / 100)
        -- A spot at either end isn't on the way: the step's own lines speak for the objective.
        local atEnd = w and (math.sqrt((w.x - start.x) ^ 2 + (w.y - start.y) ^ 2) <= DE.HAZARD_YARDS
            or math.sqrt((w.x - goal.x) ^ 2 + (w.y - goal.y) ^ 2) <= DE.HAZARD_YARDS)
        if w and not atEnd and w.cont == start.cont and SegDist(start.x, start.y, goal.x, goal.y, w.x, w.y) <= reach then
            out[#out + 1] = { cont = w.cont, x = w.x, y = w.y, radius = DE.HAZARD_YARDS, by = s.by, death = s.death }
        end
    end
    return out
end

-- Does a plan's walking go near any hazard? Returns the hazard or nil. Pure.
function DE.PlanHits(legs, hazards)
    for _, leg in ipairs(legs or {}) do
        if leg.kind == "walk" and leg.from and leg.to then
            for _, h in ipairs(hazards or {}) do
                if leg.from.cont == h.cont and SegDist(leg.from.x, leg.from.y, leg.to.x, leg.to.y, h.x, h.y) <= h.radius then return h end
            end
        end
    end
    return nil
end

-- The reference terrain path to the step when it goes around every hazard
-- spot, as a travel hint, or nil (none, still being worked out, or it doesn't).
function DE:ReferenceDetour(step, hazards)
    local R, N = E.ReferenceWorld, E.TerrainNavigation
    if not (R and R.Enabled and R:Enabled() and R.PlayerPoint and N and N.Hint and E.GetStepPoint) then return nil end
    local mapId, nx, ny = E:GetStepPoint(step)
    local pm, px, py = R:PlayerPoint()
    if not (mapId and pm == mapId) then return nil end
    local ok, hint = pcall(N.Hint, N, pm, px, py, nx, ny)
    if not ok or type(hint) ~= "table" or type(hint.referencePoints) ~= "table" then return nil end
    local T = E.Travel
    local pts = {}
    for _, p in ipairs(hint.referencePoints) do
        local w = T.ToWorld(pm, p.x, p.y)
        if w then pts[#pts + 1] = { x = w.x, y = w.y } end
    end
    if #pts < 2 or not DE.PathClear(pts, hazards, DE.HAZARD_YARDS) then return nil end
    hint.kind = "evidenceDetour"
    hint.text = L["Hardcore: this way goes around a spot where your characters died or nearly died. It isn't checked by hand: watch for cliffs and enemies."]
    return hint
end

-- A line about the danger on the way, for a plan that can't go around it.
function DE.TravelWarning(h)
    if not h then return nil end
    if h.by then
        return (h.death and L["%s killed one of your characters on this way. Go around if you can."]
            or L["%s nearly killed you on this way. Go around if you can."]):format(h.by)
    end
    return h.death and L["One of your characters died on this way. Go around if you can."]
        or L["You nearly died on this way. Go around if you can."]
end

---------------------------------------------------------------------------
-- /ag danger
---------------------------------------------------------------------------
local function QuestName(guide, q)
    local SC = E.SkipChain
    return SC and SC.QuestName and SC.QuestName(guide, q) or ("#" .. tostring(q))
end

local function MapName(m)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and info.name or ("map " .. tostring(m))
end

local RATING = { low = L["low"], medium = L["medium"], high = L["high"] }

-- The riskiest quests ahead on the route: { { questId, rating, points, why, idx } }.
function DE:QuestsAhead(guide, idx)
    local out, seen = {}, {}
    if not (guide and guide.steps) then return out end
    local ahead = {}
    if E.GetUpcomingSteps then
        ahead = E:GetUpcomingSteps(guide, idx or 1, DE.LOOK, DE.LOOK * 2)
    else
        for i = idx or 1, math.min(#guide.steps, (idx or 1) + DE.LOOK - 1) do
            if E:IsStepApplicable(guide.steps[i]) and not E:IsStepSkipped(guide.id, i) then ahead[#ahead + 1] = i end
        end
    end
    for _, i in ipairs(ahead) do
        local s = guide.steps[i]
        if s.questId and not seen[s.questId] and (s.action == "COMPLETE" or s.action == "ACCEPT") then
            seen[s.questId] = true
            local rating, points, why = self:RateStep(s)
            if rating ~= "low" then out[#out + 1] = { questId = s.questId, rating = rating, points = points, why = why, idx = i } end
        end
    end
    table.sort(out, function(a, b)
        if a.points ~= b.points then return a.points > b.points end
        return a.idx < b.idx
    end)
    return out
end

-- Enemies by how deadly they've been: deaths first, then close calls. Pure.
function DE.EnemyList(agg)
    local list = {}
    for _, r in pairs(agg.enemies or {}) do
        if r.deaths + r.close > 0 then list[#list + 1] = r end
    end
    table.sort(list, function(a, b)
        if a.deaths ~= b.deaths then return a.deaths > b.deaths end
        if a.close ~= b.close then return a.close > b.close end
        return a.name < b.name
    end)
    return list
end

local function PatrolOf(name)
    local R = E.ReferenceWorld
    for _, p in pairs(R and R.patrols or {}) do
        if p.name == name then return p end
    end
    return nil
end

local function SkipQuest(guide, q)
    local cdb = AetherGuideCharDB
    cdb.skippedSteps = cdb.skippedSteps or {}
    cdb.skippedSteps[guide.id] = cdb.skippedSteps[guide.id] or {}
    -- Kept with the zone skip's list, so /ag hcskip undo brings them back too.
    cdb.hardcoreZoneSkips = type(cdb.hardcoreZoneSkips) == "table" and cdb.hardcoreZoneSkips or {}
    cdb.hardcoreZoneSkips[guide.id] = cdb.hardcoreZoneSkips[guide.id] or {}
    local n = 0
    for i, s in ipairs(guide.steps) do
        if s.questId == q and not cdb.skippedSteps[guide.id][i] then
            cdb.skippedSteps[guide.id][i] = true
            table.insert(cdb.hardcoreZoneSkips[guide.id], i)
            n = n + 1
        end
    end
    if E.InvalidateApplicableIndices then E:InvalidateApplicableIndices() end
    if E.EvaluateProgress then pcall(E.EvaluateProgress, E) end
    return n
end

function DE:Command(rest)
    local word = ((rest or ""):lower():match("^%s*(%S*)")) or ""
    local step, idx, guide = E:GetActiveStep()
    if word == "quests" then
        if not guide then return Say(L["No guide is active."]) end
        local list = self:QuestsAhead(guide, idx)
        if #list == 0 then return Say(L["no risky quests ahead on your route (the data isn't complete)."]) end
        Say(L["the riskiest quests ahead on your route:"])
        for i = 1, math.min(DE.SHOW, #list) do
            local r = list[i]
            local why = r.why and #r.why > 0 and (" (" .. table.concat(r.why, ", ") .. ")") or ""
            local rec = self:Stats().quests[DE.Key(r.questId)]
            local killer = rec and DE.TopKiller(rec)
            local by = killer and (" " .. (L["Most dangerous: %s."]):format(killer)) or ""
            AetherGuide.Out(("  %d. %s, step %d: %s%s.%s"):format(i, QuestName(guide, r.questId), r.idx, RATING[r.rating] or r.rating, why, by))
        end
        AetherGuide.Out("  " .. L["The data isn't complete: no warning doesn't mean it's safe."])
    elseif word == "enemies" then
        local list = DE.EnemyList(self:Stats())
        if #list == 0 then return Say(L["no enemy has killed or nearly killed your characters yet."]) end
        Say(L["enemies that killed or nearly killed your characters:"])
        for i = 1, math.min(DE.SHOW, #list) do
            local r = list[i]
            local where = {}
            for j = #r.spots, math.max(1, #r.spots - 2), -1 do
                local s = r.spots[j]
                where[#where + 1] = ("%s %.0f, %.0f"):format(MapName(s.m), s.x, s.y)
            end
            local more = #r.spots > 3 and (L[" and %d more"]):format(#r.spots - 3) or ""
            AetherGuide.Out(("  %d. %s: "):format(i, DE.Describe(r.name, r.level, r.elite))
                .. (L["killed %d, nearly killed %d."]):format(r.deaths, r.close))
            if #where > 0 then AetherGuide.Out("     " .. (L["Seen at %s."]):format(table.concat(where, "; ") .. more)) end
            local p = PatrolOf(r.name)
            if p then AetherGuide.Out("     " .. L["It walks a known patrol path: the patrol warning names it near your steps."]) end
        end
    elseif word == "export" then
        local text = DE.Export(self:Stats())
        if E.OpenCopyText then
            E.OpenCopyText(L["Danger evidence to share"], text)
        else
            for line in text:gmatch("[^\n]+") do AetherGuide.Out(line) end
        end
        Say(L["copy this and share it so the shipped danger data can grow. It has no names or dates."])
    elseif word == "skip" then
        if not (guide and step and step.questId) then return Say(L["This step has no quest to skip."]) end
        if E.CampaignRouteReview and E.CampaignRouteReview:Handles(guide) then return E:SkipStep() end
        local n = SkipQuest(guide, step.questId)
        Say((L["skipped %d steps of this quest. /ag hcskip undo brings them back."]):format(n))
    elseif word == "choose" then
        local s = guide and step and self:Safer(step, guide)
        if not (s and s.kind == "choice") then return Say(L["no safer path for this step."]) end
        if E.Branches:SetChoice(guide, s.group.group, s.option.id) then
            Say((L["you're on the %s path now."]):format(tostring(s.option.text or s.option.id)))
        end
    else
        local d, c = 0, 0
        for _, ev in ipairs(self:Store().events) do if ev.k == "d" then d = d + 1 else c = c + 1 end end
        Say((L["danger evidence on this account: %d deaths and %d close calls."]):format(d, c))
        AetherGuide.Out("  " .. L["/ag danger quests: the riskiest quests ahead on your route"])
        AetherGuide.Out("  " .. L["/ag danger enemies: what killed or nearly killed you, and where"])
        AetherGuide.Out("  " .. L["/ag danger export: a text to share so the shipped data grows"])
        AetherGuide.Out("  " .. L["/ag danger skip, /ag danger choose: take the safer option on a deadly step"])
    end
end

E:RegisterSlash("danger", function(rest) DE:Command(rest) end,
    L["danger from your deaths and close calls: quests, enemies, export, skip, choose"])

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
E:RegisterCallback("STEP_CHANGED", function(_, step)
    DE.notes = {}
    if type(step) == "table" then DE:Attempt(step) end
end)
E:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "learnDanger" or key == "saferChoices" or key == "hardcoreStyle" then DE:Changed() end
end)

local events = E:EventFrame("DangerEvidence")
E.SafeRegister(events, "NAME_PLATE_UNIT_ADDED")
E.SafeRegister(events, "PLAYER_TARGET_CHANGED")
events:SetScript("OnEvent", E:Guard("dangerEvidence", function(_, event, unit)
    if E:GetSetting("learnDanger") == false then return end
    if event == "PLAYER_TARGET_CHANGED" then unit = "target" else unit = P(unit) end
    if unit then DE:SeeUnit(unit) end
end))
