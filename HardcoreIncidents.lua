-- AetherGuide/HardcoreIncidents.lua
-- 8.1 phase 06, the advanced Hardcore guardian, part 2: what happened to you.
-- Builds on the survival history (SurvivalHistory.lua), the danger evidence
-- (DangerEvidence.lua), the death report's hits (DeathReport.lua) and the
-- hazard map (HazardMap.lua).
--
--   * Incident log (8052): with "Record dangerous fights" on (off by
--     default), every close call, death and hard fight (your health under
--     40% in a fight) is kept for the account, on your computer, newest 200
--     only, with no character names: where, the step and quest, the danger
--     rating the step had, how low your health went and for how long, and
--     who hit you (up to four enemies, with their level, elite flag and
--     share of the damage).
--   * Heat map (8052): /ag survival heat lists the zones and the squares of
--     the map where you've had the most incidents; with the log on, the
--     world map shades them. Your deaths and close calls the danger evidence
--     already keeps count too.
--   * Near-death analysis (8053): /ag survival last [n] goes through a close
--     call or death: where, which step, how low and how long, what hit you
--     and how hard, and what stands out (several at once, an elite, enemies
--     over your level, a step rated risky before you went). Only what was
--     recorded; what wasn't is said.
--   * Area history (8059): /ag survival here lists past incidents near where
--     you stand (or in a zone you name), with when, what and on which quest.
--   * Survival milestones (8058): levels reached, close calls lived through,
--     dungeon runs come back from, full clears and zones explored, counted
--     from your records. /ag survival milestones lists them and what's next;
--     with "Survival milestones" on (by itself for Hardcore characters) a
--     line in chat when you reach one, and it goes in your chronicle.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local HI = {}
E.HardcoreIncidents = HI

HI.KEEP = 200        -- incidents kept for the account
HI.FOES = 4          -- enemies kept per incident
HI.HARD = 0.4        -- health share that makes a hard fight
HI.LOOK_BACK = 10    -- seconds before the drop that count towards who hit you
HI.NEAR = 5          -- map %: incidents this near count as here
HI.CELL = 5          -- map % per heat square
HI.MATCH = 60        -- seconds: the same incident in two records (one notes its start, one its end)
HI.SHOW = 8
HI.MAX_SQUARES = 60

E:RegisterSetting({ key = "recordIncidents", section = "safety", default = false,
    label = L["Record dangerous fights"],
    tooltip = L["Keep your close calls, deaths and hard fights (under 40% health) for the account with where they happened, the step, how low your health went and who hit you, for /ag survival last, here and heat, and shading on the world map. On your computer only, newest 200, no character names. Off by default."],
    onChange = function() if E.RefreshWorldMapPins then pcall(E.RefreshWorldMapPins, E) end end })
E:RegisterSetting({ key = "survivalMilestones", section = "safety", default = false, hardcoreOnly = true,
    label = L["Survival milestones"],
    tooltip = L["A line in chat when you reach a survival milestone: levels, close calls lived through, dungeon runs, full clears, zones. On by itself for Hardcore characters. /ag survival milestones lists them."] })

local function P(v) return E.Plain(v) end
local function Now() return P(GetTime and GetTime()) or 0 end
local function Clock() return (time and time()) or 0 end
local function Say(text) E:Print(text) end
local function Pct(x) return math.floor((tonumber(x) or 0) * 100 + 0.5) end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end

function HI:On() return E:GetSetting("recordIncidents") == true end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Who hit you from t0 to t1 (DeathReport's hits): foes, best first, as
-- { { n = name, d = damage, s = share, l = level, e = elite } }, the total
-- damage and how many hit you. units: name -> { level, elite }. Pure.
function HI.Foes(hits, t0, t1, units, keep)
    local by, order, total = {}, {}, 0
    for _, h in ipairs(hits or {}) do
        local at = tonumber(h.at) or 0
        if h.source and (not t0 or at >= t0) and (not t1 or at <= t1) then
            local f = by[h.source]
            if not f then f = { n = h.source, d = 0 }; by[h.source] = f; order[#order + 1] = f end
            local dmg = tonumber(h.amount) or 0
            f.d, total = f.d + dmg, total + dmg
        end
    end
    table.sort(order, function(a, b) if a.d ~= b.d then return a.d > b.d end return a.n < b.n end)
    local out = {}
    for i = 1, math.min(keep or HI.FOES, #order) do
        local f = order[i]
        f.s = total > 0 and math.floor(f.d / total * 100 + 0.5) / 100 or 0
        local u = units and units[f.n]
        if u then f.l = tonumber(u.level); f.e = u.elite and true or nil end
        out[#out + 1] = f
    end
    return out, total, #order
end

-- An incident to keep. where: SurvivalHistory's place (zone, map, x, y,
-- questId, step, guide, rating, level, at). Pure.
function HI.Make(kind, where, foes, total, count, low, seconds)
    where = where or {}
    local ev = { k = kind, at = where.at or Clock(), lvl = where.level, zone = where.zone, m = where.map,
        x = where.x, y = where.y, q = where.questId, step = where.step, guide = where.guide, r = where.rating,
        b = where.build or (E.DangerEvidence and E.DangerEvidence.GameBuild and E.DangerEvidence.GameBuild()) or nil }
    if type(foes) == "table" and #foes > 0 then
        ev.foes = foes
        ev.by, ev.bl, ev.be = foes[1].n, foes[1].l, foes[1].e
    end
    if tonumber(total) and total > 0 then ev.dmg = math.floor(total + 0.5) end
    if tonumber(count) and count > 0 then ev.nf = count end
    if tonumber(low) then ev.low = math.floor(math.max(0, low) * 100 + 0.5) / 100 end
    if tonumber(seconds) and seconds > 0 then ev.dur = math.floor(seconds + 0.5) end
    return ev
end

-- Push onto a capped list (newest last). Pure on the list.
function HI.Push(list, ev, keep)
    list[#list + 1] = ev
    while #list > (keep or HI.KEEP) do table.remove(list, 1) end
    return ev
end

local DE_KIND = { d = "death", c = "close" }

-- Every incident from the three records, once: mine (this log), survival
-- (SurvivalHistory's events), evidence (DangerEvidence's events). The same
-- incident in two of them (same kind, within HI.MATCH seconds) is kept from
-- the richest. Each gets src = "log"|"survival"|"evidence". Oldest first. Pure.
function HI.Merge(mine, survival, evidence)
    local out = {}
    local function Same(ev)
        for _, o in ipairs(out) do
            if o.k == ev.k and math.abs((o.at or 0) - (ev.at or 0)) <= HI.MATCH
                and (not (o.m and ev.m) or tonumber(o.m) == tonumber(ev.m)) then return o end
        end
    end
    for _, ev in ipairs(mine or {}) do
        local c = {}
        for k, v in pairs(ev) do c[k] = v end
        c.src = "log"
        out[#out + 1] = c
    end
    for _, ev in ipairs(survival or {}) do
        if ev.k == "close" or ev.k == "death" then
            local e = { k = ev.k, at = ev.at, lvl = ev.lvl, zone = ev.zone, m = ev.map, x = ev.x, y = ev.y, q = ev.q,
                step = ev.step, guide = ev.guide, r = ev.rating, by = ev.by, bl = ev.bl, be = ev.be, low = ev.low, b = ev.b, src = "survival" }
            local o = Same(e)
            if o then o.zone = o.zone or e.zone else out[#out + 1] = e end
        end
    end
    for _, ev in ipairs(evidence or {}) do
        local k = DE_KIND[ev.k]
        if k then
            local e = { k = k, at = ev.at, lvl = ev.pl, m = ev.m, x = ev.x, y = ev.y, q = ev.q, by = ev.by, bl = ev.bl, be = ev.be, b = ev.b, src = "evidence" }
            if not Same(e) then out[#out + 1] = e end
        end
    end
    table.sort(out, function(a, b) return (a.at or 0) < (b.at or 0) end)
    return out
end

-- Incidents within r (map %) of x, y on map m. Pure.
function HI.Near(list, m, x, y, r)
    local out = {}
    m, x, y, r = tonumber(m), tonumber(x), tonumber(y), r or HI.NEAR
    if not (m and x and y) then return out end
    for _, ev in ipairs(list or {}) do
        if tonumber(ev.m) == m and tonumber(ev.x) and tonumber(ev.y)
            and math.sqrt((ev.x - x) ^ 2 + (ev.y - y) ^ 2) <= r then out[#out + 1] = ev end
    end
    return out
end

-- The squares of one map with incidents: { { x, y (square centre, map %), n,
-- deaths, close, hard } }, busiest first. Pure.
function HI.Heat(list, m, cell)
    cell = cell or HI.CELL
    local by, out = {}, {}
    for _, ev in ipairs(list or {}) do
        if tonumber(ev.m) == tonumber(m) and tonumber(ev.x) and tonumber(ev.y) then
            local cx, cy = math.floor(ev.x / cell), math.floor(ev.y / cell)
            local key = cx .. ":" .. cy
            local sq = by[key]
            if not sq then
                sq = { x = (cx + 0.5) * cell, y = (cy + 0.5) * cell, n = 0, deaths = 0, close = 0, hard = 0 }
                by[key] = sq
                out[#out + 1] = sq
            end
            sq.n = sq.n + 1
            if ev.k == "death" then sq.deaths = sq.deaths + 1 elseif ev.k == "close" then sq.close = sq.close + 1 else sq.hard = sq.hard + 1 end
        end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end if a.y ~= b.y then return a.y < b.y end return a.x < b.x end)
    return out
end

-- Incidents per map: { { m, zone, n, deaths, close, hard } }, most first. Pure.
function HI.Zones(list)
    local by, out = {}, {}
    for _, ev in ipairs(list or {}) do
        local key = tonumber(ev.m) or ev.zone
        if key then
            local z = by[key]
            if not z then z = { m = tonumber(ev.m), zone = ev.zone, n = 0, deaths = 0, close = 0, hard = 0 }; by[key] = z; out[#out + 1] = z end
            z.zone = z.zone or ev.zone
            z.n = z.n + 1
            if ev.k == "death" then z.deaths = z.deaths + 1 elseif ev.k == "close" then z.close = z.close + 1 else z.hard = z.hard + 1 end
        end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return tostring(a.zone or a.m) < tostring(b.zone or b.m) end)
    return out
end

local KIND = { close = L["Close call"], death = L["Death"], hard = L["Hard fight"] }
HI.KIND = KIND
local SRC = { log = L["your incident log"], survival = L["your survival history"], evidence = L["the danger evidence (deaths and close calls)"] }
HI.SRC = SRC

local function Describe(name, level, elite)
    local DE = E.DangerEvidence
    if DE and DE.Describe then return DE.Describe(name, level, elite) end
    return tostring(name)
end

-- What stands out in an incident: { texts }. Pure apart from L.
function HI.StandsOut(ev)
    local out = {}
    local n = tonumber(ev.nf) or (ev.foes and #ev.foes) or 0
    if n >= 2 then out[#out + 1] = (L["%d enemies hit you at once"]):format(n) end
    local elite, top = ev.be, tonumber(ev.bl)
    for _, f in ipairs(ev.foes or {}) do
        if f.e then elite = true end
        if tonumber(f.l) and (not top or f.l > top) then top = f.l end
    end
    if elite then out[#out + 1] = L["an elite was in the fight"] end
    local lvl = tonumber(ev.lvl)
    if top and lvl and top - lvl >= 3 then out[#out + 1] = (L["enemies up to %d levels over you"]):format(top - lvl) end
    if ev.r == "high" then out[#out + 1] = L["the step was rated high danger before you went"]
    elseif ev.r == "medium" then out[#out + 1] = L["the step was rated medium danger before you went"] end
    if tonumber(ev.dur) and ev.dur <= 6 and ev.k ~= "hard" then out[#out + 1] = (L["it went fast: %d seconds"]):format(ev.dur) end
    return out
end

-- The analysis of one incident (8053): lines. ctx = { title(q), map(m),
-- when(at), near = other incidents near it }. Only what was recorded. Pure apart from L.
function HI.Analyze(ev, ctx)
    ctx = ctx or {}
    local lines = {}
    local place = ev.zone or (ev.m and ctx.map and ctx.map(ev.m)) or L["somewhere unknown"]
    if tonumber(ev.x) and tonumber(ev.y) then place = ("%s (%.0f, %.0f)"):format(place, ev.x, ev.y) end
    local when = ctx.when and ev.at and ctx.when(ev.at) or ""
    if tonumber(ev.lvl) then
        lines[#lines + 1] = (L["%s %s in %s, at level %d."]):format(KIND[ev.k] or ev.k, when, place, ev.lvl)
    else
        lines[#lines + 1] = (L["%s %s in %s."]):format(KIND[ev.k] or ev.k, when, place)
    end
    local quest = ev.q and ctx.title and ctx.title(ev.q) or nil
    if ev.step and ev.guide then
        lines[#lines + 1] = (L["You were on step %d of %s%s."]):format(ev.step, tostring(ev.guide), quest and (" (" .. quest .. ")") or "")
    elseif quest then
        lines[#lines + 1] = (L["You were on %s."]):format(quest)
    end
    if ev.low and ev.dur then
        lines[#lines + 1] = (L["Your health fell to %d%%; the fight went on %d seconds after it dropped."]):format(Pct(ev.low), ev.dur)
    elseif ev.low and ev.k ~= "death" then
        lines[#lines + 1] = (L["Your health fell to %d%%."]):format(Pct(ev.low))
    end
    if ev.foes and #ev.foes > 0 then
        lines[#lines + 1] = (tonumber(ev.nf) or #ev.foes) > 1 and (L["%d enemies hit you:"]):format(tonumber(ev.nf) or #ev.foes) or L["What hit you:"]
        for _, f in ipairs(ev.foes) do
            lines[#lines + 1] = "  " .. (L["%s: %d%% of the damage"]):format(Describe(f.n, f.l, f.e), Pct(f.s))
        end
    elseif ev.by then
        lines[#lines + 1] = (L["What hit hardest: %s."]):format(Describe(ev.by, ev.bl, ev.be))
    else
        lines[#lines + 1] = L["What hit you wasn't recorded."]
    end
    local stand = HI.StandsOut(ev)
    if #stand > 0 then lines[#lines + 1] = (L["What stands out: %s."]):format(table.concat(stand, "; ")) end
    if tonumber(ctx.near) and ctx.near > 0 then
        lines[#lines + 1] = (L["%d other incidents near this spot (/ag survival here)."]):format(ctx.near)
    end
    local DE = E.DangerEvidence
    if DE and DE.AgeText then lines[#lines + 1] = (L["How old: %s."]):format(DE.AgeText(ev.at, ev.b)) end
    if ev.lab and HI.LabelText then lines[#lines + 1] = (L["Your label: %s."]):format(HI.LabelText(ev.lab)) end
    lines[#lines + 1] = (L["Recorded by %s."]):format(SRC[ev.src or "log"] or tostring(ev.src))
    if ev.src ~= "log" then lines[#lines + 1] = L["Health over time and every enemy weren't recorded: /ag survival record on keeps them next time."] end
    return lines
end

---------------------------------------------------------------------------
-- Milestones (8058), pure parts
---------------------------------------------------------------------------
HI.MILESTONES = {}
local function M(kind, n, text) HI.MILESTONES[#HI.MILESTONES + 1] = { id = kind .. n, kind = kind, n = n, text = text } end
for _, n in ipairs({ 10, 20, 30, 40, 50, 60 }) do M("level", n, L["Survived to level %d"]) end
for _, n in ipairs({ 1, 5, 10, 25, 50, 100 }) do M("close", n, n == 1 and L["Lived through your first close call"] or L["Lived through %d close calls"]) end
for _, n in ipairs({ 1, 5, 10, 25 }) do M("runs", n, n == 1 and L["Came back from your first dungeon run"] or L["Came back from %d dungeon runs"]) end
for _, n in ipairs({ 1, 5, 10 }) do M("full", n, n == 1 and L["Cleared your first dungeon in full"] or L["Cleared %d dungeons in full"]) end
for _, n in ipairs({ 5, 10, 20, 30 }) do M("zones", n, L["Explored %d zones"]) end

function HI.MilestoneText(m) return (m.text:find("%d", 1, true) and m.text:format(m.n)) or m.text end

-- facts = { level, close, runs, full, zones }. Returns reached milestones
-- and the next one of each kind with how far you are: { { m, have } }. Pure.
function HI.Milestones(facts)
    local reached, nextOf, order = {}, {}, {}
    for _, m in ipairs(HI.MILESTONES) do
        local have = tonumber(facts and facts[m.kind])
        if have and have >= m.n then reached[#reached + 1] = m
        elseif have and not nextOf[m.kind] then
            nextOf[m.kind] = { m = m, have = have }
            order[#order + 1] = nextOf[m.kind]
        end
    end
    return reached, order
end

-- The ones reached that aren't in got (id -> time) yet. Pure.
function HI.NewlyReached(facts, got)
    local out = {}
    local reached = HI.Milestones(facts)
    for _, m in ipairs(reached) do if not (got and got[m.id]) then out[#out + 1] = m end end
    return out
end

---------------------------------------------------------------------------
-- Saved log and the merged list
---------------------------------------------------------------------------
function HI:Store()
    local db = AetherGuideDB
    if type(db) ~= "table" then return {} end
    if type(db.hcIncidents) ~= "table" then db.hcIncidents = {} end
    return db.hcIncidents
end

function HI:Add(ev)
    if not self:On() or type(ev) ~= "table" then return nil end
    self.merged = nil
    return HI.Push(self:Store(), ev)
end

HI.merged = nil
function HI:All()
    if self.merged and Now() - self.merged.at < 5 then return self.merged.list end
    local SH, DE = E.SurvivalHistory, E.DangerEvidence
    local surv = SH and SH.On and SH:On() and SH:Store().events or nil
    local evid = DE and DE.Store and E:GetSetting("learnDanger") ~= false and DE:Store().events or nil
    local list = HI.Merge(type(AetherGuideDB) == "table" and AetherGuideDB.hcIncidents or nil, surv, evid)
    self.merged = { at = Now(), list = list }
    return list
end
function HI:Changed() self.merged = nil end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
local function Units()
    local DE = E.DangerEvidence
    return DE and DE.units or nil
end

local function Hits()
    local DR = E.DeathReport
    return DR and DR.hits or {}
end

-- A close call or death from the survival history (always watched, in memory).
HI.t0 = nil
function HI:OnIncident(ev)
    self.merged = nil
    if not self:On() or type(ev) ~= "table" then return end
    local now = Now()
    local t0 = self.t0 or (now - ((E.DeathReport and E.DeathReport.WINDOW) or 10))
    self.t0 = nil
    local foes, total, count = HI.Foes(Hits(), t0 - HI.LOOK_BACK, nil, Units())
    local where = { at = ev.at, level = ev.lvl, zone = ev.zone, map = ev.map, x = ev.x, y = ev.y, questId = ev.q,
        step = ev.step, guide = ev.guide, rating = ev.rating }
    local rec = HI.Make(ev.k, where, foes, total, count, ev.low, ev.k == "close" and (now - t0) or nil)
    if not rec.by and ev.by then rec.by, rec.bl, rec.be = ev.by, ev.bl, ev.be end
    self:Add(rec)
    self.hard = nil   -- a close call or death isn't also a hard fight
end

local SH = E.SurvivalHistory
if SH and SH.CloseCall and not SH.incidentHooked then
    SH.incidentHooked = true
    local base = SH.CloseCall
    function SH:CloseCall(done)
        HI.t0 = type(done) == "table" and tonumber(done.t0) or nil
        return base(self, done)
    end
end
E:RegisterCallback("SURVIVAL_INCIDENT", function(ev) HI:OnIncident(ev) end)

-- Hard fights: health under HI.HARD in a fight, that didn't become a close call.
HI.hard = nil
function HI:OnHealth()
    if not self:On() or not (SH and SH.Watch) then return end
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return end
    if P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then self.hard = nil return end
    local fighting = P(UnitAffectingCombat and UnitAffectingCombat("player")) and true or false
    local done
    HI.whereFn = HI.whereFn or function() return SH:Where() end
    self.hard, done = SH.Watch(self.hard, hp / max, fighting, HI.HARD, Now(), HI.whereFn)
    if done then self:HardFight(done) end
end

function HI:HardFight(done)
    if (done.low or 1) <= SH.Line() then return nil end   -- a close call: the survival history has it
    local now = Now()
    local foes, total, count = HI.Foes(Hits(), (done.t0 or now) - HI.LOOK_BACK, nil, Units())
    return self:Add(HI.Make("hard", done.where, foes, total, count, done.low, now - (done.t0 or now)))
end

E:OnGameEvent("UNIT_HEALTH", "HardcoreIncidents", function(_, unit)
    if P(unit) == "player" then HI:OnHealth() end
end, "player")
E:OnGameEvent("PLAYER_REGEN_ENABLED", "HardcoreIncidents", function()
    local done = HI.hard
    HI.hard = nil
    if done and HI:On() and not P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then HI:HardFight(done) end
end)

---------------------------------------------------------------------------
-- Showing it
---------------------------------------------------------------------------
local function MapName(m)
    local HG = E.HardcoreGuardian
    if HG and HG.MapName then return HG.MapName(m) end
    return m and ("#" .. tostring(m)) or L["somewhere unknown"]
end
local function When(at)
    local D = E.Dates
    if D and D.DateTime and at then return D:DateTime(at) end
    return ""
end
local function Title(q) return q and E.QuestTitle and E:QuestTitle(q) or nil end

local function Here()
    local R = E.ReferenceWorld
    if not (R and R.PlayerPoint) then return nil end
    local m, x, y = R:PlayerPoint()
    if not m then return nil end
    return m, x * 100, y * 100
end
HI.Here = Here

-- The kinds of incidents only: close calls, deaths, hard fights.
local function Incidents(list)
    local out = {}
    for _, ev in ipairs(list or {}) do if KIND[ev.k] then out[#out + 1] = ev end end
    return out
end

function HI:Last(n)
    local list = Incidents(self:All())
    return list[#list - (math.max(1, tonumber(n) or 1) - 1)], #list
end

function HI:ShowLast(rest)
    local n = tonumber(tostring(rest or ""):match("(%d+)")) or 1
    local ev, total = self:Last(n)
    if not ev then
        if total == 0 then return Say(L["No close calls, deaths or hard fights recorded yet. /ag survival record on keeps them."]) end
        return Say((L["Only %d incidents are recorded."]):format(total))
    end
    local near = ev.m and ev.x and #HI.Near(self:All(), ev.m, ev.x, ev.y) - 1 or 0
    local lines = HI.Analyze(ev, { title = Title, map = MapName, when = When, near = near })
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
    if total > 1 then AetherGuide.Out("  " .. (L["/ag survival last %d goes one further back (%d recorded)."]):format(math.min(total, n + 1), total)) end
end

function HI.Row(ev)
    local who = ev.by and Describe(ev.by, ev.bl, ev.be) or L["unknown"]
    local q = Title(ev.q)
    local row = (L["%s %s: %s%s"]):format(When(ev.at), KIND[ev.k] or ev.k, who, q and (" (" .. q .. ")") or "")
    -- 9.0 (9212): how old it is and whether it's from this game build.
    local DE = E.DangerEvidence
    if DE and DE.AgeText then row = row .. " - " .. DE.AgeText(ev.at, ev.b) end
    if ev.lab and HI.LabelText then row = row .. " [" .. HI.LabelText(ev.lab) .. "]" end
    return row
end

-- Incidents in a zone named (part of its name), or near you.
function HI:Place(zoneText)
    local list = Incidents(self:All())
    if zoneText and zoneText ~= "" then
        local want, out, name = zoneText:lower(), {}, nil
        for _, ev in ipairs(list) do
            local z = ev.zone or (ev.m and MapName(ev.m)) or ""
            if z:lower():find(want, 1, true) then out[#out + 1] = ev; name = name or z end
        end
        return out, name or zoneText
    end
    local m, x, y = Here()
    if not m then return {}, nil end
    return HI.Near(list, m, x, y), MapName(m)
end

function HI:ShowPlace(rest)
    local zoneText = tostring(rest or ""):match("^%s*(.-)%s*$")
    local list, name = self:Place(zoneText)
    if not name then return Say(L["Couldn't tell where you are."]) end
    if #list == 0 then
        return Say(zoneText ~= "" and (L["No incidents recorded in %s."]):format(name) or L["No incidents recorded near here. That isn't proof it's safe."])
    end
    local d, c, h = 0, 0, 0
    for _, ev in ipairs(list) do if ev.k == "death" then d = d + 1 elseif ev.k == "close" then c = c + 1 else h = h + 1 end end
    Say((zoneText ~= "" and L["%s: %d deaths, %d close calls and %d hard fights recorded."] or L["Near you in %s: %d deaths, %d close calls and %d hard fights recorded."]):format(name, d, c, h))
    for i = #list, math.max(1, #list - HI.SHOW + 1), -1 do AetherGuide.Out("  " .. HI.Row(list[i])) end
    AetherGuide.Out("  " .. L["/ag survival last goes through the newest one."])
end

function HI:ShowHeat(rest)
    local zoneText = tostring(rest or ""):match("^%s*(.-)%s*$")
    local list = Incidents(self:All())
    if #list == 0 then return Say(L["No incidents recorded yet. /ag survival record on keeps them."]) end
    local zones = HI.Zones(list)
    Say(L["Where your incidents happened:"])
    for i = 1, math.min(5, #zones) do
        local z = zones[i]
        AetherGuide.Out(("  %s: %d (%d deaths, %d close calls, %d hard fights)"):format(z.zone or MapName(z.m), z.n, z.deaths, z.close, z.hard))
    end
    local m = Here()
    if zoneText ~= "" then
        for _, z in ipairs(zones) do
            if tostring(z.zone or MapName(z.m)):lower():find(zoneText:lower(), 1, true) then m = z.m; break end
        end
    end
    local sq = m and HI.Heat(list, m) or {}
    if #sq > 0 then
        AetherGuide.Out("  " .. (L["Busiest spots in %s:"]):format(MapName(m)))
        for i = 1, math.min(5, #sq) do
            AetherGuide.Out("    " .. (L["around %.0f, %.0f: %d"]):format(sq[i].x, sq[i].y, sq[i].n))
        end
    end
    if not self:On() then AetherGuide.Out("  " .. L["Only deaths and close calls are counted; /ag survival record on adds hard fights and shades the world map."]) end
end

---------------------------------------------------------------------------
-- The world map's shading (with the log on)
---------------------------------------------------------------------------
local overlay, squares, marks = nil, {}, {}
function HI:Draw()
    for _, s in ipairs(squares) do s:Hide() end
    for _, m in ipairs(marks) do m:Hide() end
    if not (self:On() and WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then return end
    local map = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local canvas = WorldMapFrame.ScrollContainer and (WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer)
    if not (map and canvas) then return end
    if not overlay then
        overlay = CreateFrame("Frame", "AetherGuideIncidentHeat", canvas)
        overlay:SetAllPoints(canvas)
        overlay:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 6)
    end
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w <= 0 then return end
    local sq = HI.Heat(Incidents(self:All()), map)
    local most = sq[1] and sq[1].n or 1
    -- Small dots that keep their size on screen at any zoom (10.0).
    local scale = E.MapPins and E.MapPins.Zoom and E.MapPins.Zoom() or 1
    for i = 1, math.min(HI.MAX_SQUARES, #sq) do
        local v = sq[i]
        local s = squares[i]
        if not s then s = overlay:CreateTexture(nil, "ARTWORK"); squares[i] = s end
        s:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\RoundFill")
        s:SetVertexColor(0.9, 0.15, 0.1, 0.55 + 0.4 * (v.n / most))
        local px = math.floor(5 + 4 * (v.n / most) + 0.5)
        s.dotSize = px
        s:SetSize(px / scale, px / scale)
        s:ClearAllPoints()
        s:SetPoint("CENTER", overlay, "TOPLEFT", v.x * w / 100, -v.y * h / 100)
        s:Show()
        local A = E.Access
        if A and A.Marks and A:Marks() and A.HeatMark and overlay.CreateFontString then
            local mk = marks[i]
            if not mk then
                mk = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                if A.StyleText then A:StyleText(mk) end
                marks[i] = mk
            end
            mk:SetText(A.HeatMark(v.n, most))
            mk:ClearAllPoints()
            mk:SetPoint("CENTER", s, "CENTER", 0, 0)
            mk:Show()
        end
    end
end

local refresh = E.RefreshWorldMapPins
if refresh and not E.incidentHeatHooked then
    E.incidentHeatHooked = true
    function E:RefreshWorldMapPins(...)
        refresh(self, ...)
        pcall(HI.Draw, HI)
    end
end

---------------------------------------------------------------------------
-- Milestones in the game
---------------------------------------------------------------------------
function HI:Facts(level)
    local cdb = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or {}
    local facts = { level = tonumber(level) or Level(), close = 0, runs = 0, full = 0, zones = 0 }
    local S = E.SurvivalHistory
    if S and S.On and S:On() then
        local st = S:Store()
        facts.close = S.Summary(st.events).close
        for _ in pairs(st.zones or {}) do facts.zones = facts.zones + 1 end
    end
    if type(cdb.closeCalls) == "table" then facts.close = math.max(facts.close, #cdb.closeCalls) end
    for _, r in ipairs(type(cdb.dungeonRuns) == "table" and cdb.dungeonRuns or {}) do
        facts.runs = facts.runs + 1
        if type(r) == "table" and r.full then facts.full = facts.full + 1 end
    end
    return facts
end

function HI:MilestoneStore()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return { got = {} } end
    if type(cdb.hcMilestones) ~= "table" then cdb.hcMilestones = {} end
    local s = cdb.hcMilestones
    if type(s.got) ~= "table" then s.got = {} end
    return s
end

-- Note milestones newly reached; the first time, the ones already behind
-- you are noted quietly. Returns the new ones.
function HI:CheckMilestones(level)
    if not E:HardcoreOnly("survivalMilestones") then return {} end
    local s = self:MilestoneStore()
    local new = HI.NewlyReached(self:Facts(level), s.got)
    local quiet = not s.seeded
    s.seeded = true
    for _, m in ipairs(new) do
        s.got[m.id] = Clock()
        if not quiet then
            local text = HI.MilestoneText(m)
            Say((L["Survival milestone: %s."]):format(text))
            if E.ChronicleAdd then pcall(E.ChronicleAdd, E, "milestone", text) end
        end
    end
    return quiet and {} or new
end

function HI:ShowMilestones(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("survivalMilestones", word == "on")
        return Say(word == "on" and L["Survival milestones on: a line in chat when you reach one."] or L["Survival milestones off."])
    end
    local reached, nextList = HI.Milestones(self:Facts())
    local got = self:MilestoneStore().got
    Say((L["Survival milestones: %d of %d."]):format(#reached, #HI.MILESTONES))
    for i = #reached, math.max(1, #reached - 7), -1 do
        local m = reached[i]
        local at = got[m.id]
        AetherGuide.Out("  " .. HI.MilestoneText(m) .. (at and ("  " .. When(at)) or ""))
    end
    if #nextList > 0 then
        AetherGuide.Out("  " .. L["Next:"])
        for _, x in ipairs(nextList) do
            AetherGuide.Out("    " .. (L["%s (%d so far)"]):format(HI.MilestoneText(x.m), x.have))
        end
    end
    AetherGuide.Out("  " .. L["Counted from your level, survival history (/ag survival on) and dungeon runs."])
end

E:OnGameEvent("PLAYER_LEVEL_UP", "HardcoreIncidents", function(_, level) HI:CheckMilestones(tonumber(P(level))) end)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "HardcoreIncidents", function() HI:CheckMilestones() end)
E:RegisterCallback("SURVIVAL_INCIDENT", function() HI:CheckMilestones() end)
E:RegisterCallback("DUNGEON_RUN_FINISHED", function() HI:CheckMilestones() end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "HardcoreIncidents", function() HI:CheckMilestones() end)

---------------------------------------------------------------------------
-- 9.0 (9218): your own labels on the incidents you chose to record: the
-- cause as you see it, how sure you are, and what you were doing. Only the
-- records in your own log (/ag survival record on) can carry one; it's
-- kept with the record, so clearing the log clears the labels.
--   /ag survival label <n> <cause> [sure|unsure] [solo|group|dungeon|escort|travel|quest]
--   /ag survival label <n> clear
--   /ag survival causes
---------------------------------------------------------------------------
HI.CAUSES = { adds = L["too many enemies at once"], patrol = L["a patrol"], elite = L["an elite"], level = L["enemies above my level"],
    fall = L["a fall"], drown = L["drowning"], lag = L["lag or a disconnect"], mistake = L["my mistake"], player = L["another player"],
    other = L["something else"] }
HI.CAUSE_ORDER = { "adds", "patrol", "elite", "level", "fall", "drown", "lag", "mistake", "player", "other" }
HI.CONTEXTS = { solo = L["solo"], group = L["in a group"], dungeon = L["in a dungeon"], escort = L["on an escort"],
    travel = L["travelling"], quest = L["questing"] }
HI.CONTEXT_ORDER = { "solo", "group", "dungeon", "escort", "travel", "quest" }

-- Words -> { c = cause, u = "sure"|"unsure"|nil, x = { contexts } }, or
-- nil and the word that wasn't understood. Pure.
function HI.ParseLabel(words)
    local lab, x = {}, {}
    for w in tostring(words or ""):lower():gmatch("%S+") do
        if HI.CAUSES[w] and not lab.c then lab.c = w
        elseif w == "sure" or w == "unsure" then lab.u = w
        elseif HI.CONTEXTS[w] then x[w] = true
        else return nil, w end
    end
    if not lab.c then return nil, "" end
    local list = {}
    for _, k in ipairs(HI.CONTEXT_ORDER) do if x[k] then list[#list + 1] = k end end
    if #list > 0 then lab.x = list end
    return lab
end

function HI.LabelText(lab)
    if type(lab) ~= "table" then return "" end
    local parts = { HI.CAUSES[lab.c] or tostring(lab.c) }
    parts[#parts + 1] = lab.u == "sure" and L["sure"] or (lab.u == "unsure" and L["not sure"] or L["how sure not said"])
    for _, k in ipairs(lab.x or {}) do parts[#parts + 1] = HI.CONTEXTS[k] or k end
    return table.concat(parts, ", ")
end

-- The stored record behind a merged one (same kind and time), or nil. Pure.
function HI.Stored(store, ev)
    for i = #(store or {}), 1, -1 do
        local s = store[i]
        if type(s) == "table" and s.k == ev.k and s.at == ev.at then return s end
    end
end

-- Labels counted by cause: { { cause, n, unsure } }, most first. Pure.
function HI.Causes(list)
    local by = {}
    for _, ev in ipairs(list or {}) do
        local lab = ev.lab
        if type(lab) == "table" and lab.c then
            local t = by[lab.c] or { cause = lab.c, n = 0, unsure = 0 }
            by[lab.c] = t
            t.n = t.n + 1
            if lab.u ~= "sure" then t.unsure = t.unsure + 1 end
        end
    end
    local out = {}
    for _, c in ipairs(HI.CAUSE_ORDER) do if by[c] then out[#out + 1] = by[c] end end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end

function HI:Label(rest)
    local n, words = tostring(rest or ""):match("^%s*(%d+)%s*(.-)%s*$")
    if not n then return Say(L["/ag survival label <n> <cause> [sure or unsure] [where]: n as in /ag survival last <n>."]) end
    local ev = self:Last(tonumber(n))
    if not ev then return Say(L["No incident with that number."]) end
    local stored = ev.src == "log" and HI.Stored(self:Store(), ev) or nil
    if not stored then return Say(L["Only incidents in your own log can be labelled (/ag survival record on keeps them)."]) end
    if words:lower() == "clear" then
        stored.lab = nil
        self.merged = nil
        return Say(L["Label removed."])
    end
    local lab, bad = HI.ParseLabel(words)
    if not lab then
        Say(bad ~= "" and (L["Not a cause or context: %s."]):format(bad) or L["Name a cause first."])
        local c = {}
        for _, k in ipairs(HI.CAUSE_ORDER) do c[#c + 1] = k end
        return AetherGuide.Out("  " .. (L["Causes: %s. Then sure or unsure, and solo, group, dungeon, escort, travel or quest."]):format(table.concat(c, ", ")))
    end
    stored.lab = lab
    self.merged = nil
    Say((L["Labelled: %s."]):format(HI.LabelText(lab)))
end

function HI:ShowCauses()
    local list = HI.Causes(self:Store())
    if #list == 0 then return Say(L["No labelled incidents. /ag survival label <n> <cause> adds one."]) end
    Say(L["Your incidents by the cause you gave:"])
    for _, t in ipairs(list) do
        AetherGuide.Out("  " .. (L["%s: %d (%d not sure)"]):format(HI.CAUSES[t.cause] or t.cause, t.n, t.unsure))
    end
    AetherGuide.Out("  " .. L["These are your own labels, not checked by AetherGuide."])
end

---------------------------------------------------------------------------
-- /ag survival sub-commands and the dashboard
---------------------------------------------------------------------------
if SH then
    SH.SUB = SH.SUB or {}
    SH.SUB.last = function(rest) HI:ShowLast(rest) end
    SH.SUB.here = function(rest) HI:ShowPlace(rest) end
    SH.SUB.heat = function(rest) HI:ShowHeat(rest) end
    SH.SUB.milestones = function(rest) HI:ShowMilestones(rest) end
    SH.SUB.label = function(rest) HI:Label(rest) end
    SH.SUB.causes = function() HI:ShowCauses() end
    SH.SUB.record = function(rest)
        local word = tostring(rest or ""):lower():match("^%s*(%S*)")
        if word == "on" or word == "off" then
            E:SetSetting("recordIncidents", word == "on")
            return Say(word == "on" and L["Recording dangerous fights: close calls, deaths and hard fights are kept for the account, on your computer."]
                or L["Not recording dangerous fights any more. What's kept stays until /ag survival record clear."])
        elseif word == "clear" then
            if type(AetherGuideDB) == "table" then AetherGuideDB.hcIncidents = nil end
            HI.merged = nil
            return Say(L["Dangerous fights cleared."])
        end
        Say(HI:On() and (L["Recording dangerous fights: %d kept."]):format(#HI:Store()) or L["Not recording dangerous fights. /ag survival record on starts."])
    end
end

local HG = E.HardcoreGuardian
if HG and HG.ITEMS then
    HG.ITEMS[#HG.ITEMS + 1] = function()
        local reached = HI.Milestones(HI:Facts())
        if #reached == 0 then return nil end
        return { text = (L["Milestones %d"]):format(#reached), click = HG.Run("survival", "milestones"),
            tip = function()
                local lines = {}
                for i = #reached, math.max(1, #reached - 4), -1 do lines[#lines + 1] = HI.MilestoneText(reached[i]) end
                return L["Survival milestones"], lines
            end }
    end
    HG.ITEMS[#HG.ITEMS + 1] = function()
        local m, x, y = Here()
        if not m then return nil end
        local near = HI.Near(Incidents(HI:All()), m, x, y)
        if #near == 0 then return nil end
        return { text = (L["Incidents here %d"]):format(#near), click = HG.Run("survival", "here"),
            tip = function() return L["Past incidents near you"], { HI.Row(near[#near]) } end }
    end
end

-- The incident heat map as a table (9266): incidents by zone, with deaths,
-- close calls and hard fights. /ag see chart incidents.
if E.Access and E.Access.RegisterChart then
    E.Access:RegisterChart("incidents", { label = "Where your incidents happened", data = function()
        local rows = {}
        for i, z in ipairs(HI.Zones(Incidents(HI:All()))) do
            if i > 10 then break end
            rows[#rows + 1] = { tostring(z.zone or MapName(z.m)), tostring(z.n), tostring(z.deaths), tostring(z.close), tostring(z.hard) }
        end
        return { { label = L["Zone"] }, { label = L["Incidents"], right = true }, { label = L["Deaths"], right = true },
            { label = L["Close calls"], right = true }, { label = L["Hard fights"], right = true } }, rows,
            #rows == 0 and L["No incidents recorded yet. /ag survival record on keeps them."] or nil
    end })
end
