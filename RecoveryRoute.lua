-- AetherGuide/RecoveryRoute.lua
-- 6.0 #6029 Recovery route planner: after a wipe (you died) or a run (a
-- close call you got out of), the safest way back to the route.
--
-- It weighs the places you could pick the route up again: this step, the
-- step's other spot (/ag alt, from the route data) and the next few steps on
-- the same map. Each is checked against the dangerous places the add-on
-- knows (HazardMap.lua: where your characters died or nearly died, your
-- marked hazards, elite patrol paths) and against the spot where it just
-- went wrong. A way that passes near danger can go by a safe point first:
-- the way you came (HardcoreSafeWay.lua's trail) or the step's safe spot.
--   /ag saferoute    the plan, and the arrow on its first leg
-- On a Hardcore character the plan is also said once you're alive again or
-- the fight is over, and a line under the step keeps it for a while.
-- Straight lines only: no terrain or roads. Advice only.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RC = {}
E.RecoveryRoute = RC

RC.FOR = 15 * 60       -- seconds a wipe or a run is fresh
RC.RADIUS = 40         -- yards around a danger spot that count as near it
RC.AHEAD = 6           -- next steps looked at
RC.FULL = 0.9          -- health share counted as rested

E:RegisterSetting({ key = "recoveryRoute", section = "safety", default = false, hardcoreOnly = true,
    label = L["Way back to the route after a death or a run"],
    tooltip = L["After you die or get away from a fight that nearly killed you, say the safest way back to the route, away from where it went wrong. On by itself for Hardcore characters. /ag saferoute asks any time."] })

local function P(v) return E.Plain(v) end
local function Now() return P(GetTime and GetTime()) or 0 end

---------------------------------------------------------------------------
-- Pure parts (tested). Points are world yards { x, y }.
---------------------------------------------------------------------------
local function Dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function SegDist(a, b, p)
    local dx, dy = b.x - a.x, b.y - a.y
    local len = dx * dx + dy * dy
    local t = len > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len)) or 0
    return math.sqrt((a.x + t * dx - p.x) ^ 2 + (a.y + t * dy - p.y) ^ 2)
end

-- Does the straight way a -> b keep clear of every hazard? Hazards within
-- r of a are left out: you're already walking away from them. Returns
-- true, or false and the first hazard in the way.
function RC.Clear(a, b, hazards, r)
    for _, h in ipairs(hazards or {}) do
        if Dist(a, h) > r and SegDist(a, b, h) <= r then return false, h end
    end
    return true
end

-- Rank the places to pick the route up again. here: where you start;
-- incident: where it went wrong (or nil); candidates: { { id, x, y, ... } }
-- in order of preference; vias: safe points to go by. Returns the
-- candidates, best first, each with clear, back (near the incident),
-- via and yards. Pure.
function RC.Rank(here, incident, candidates, hazards, vias, r)
    r = r or RC.RADIUS
    local out = {}
    for i, c in ipairs(candidates or {}) do
        local o = {}
        for k, v in pairs(c) do o[k] = v end
        o.order = i
        o.yards = Dist(here, c)
        o.back = incident ~= nil and Dist(c, incident) <= r
        o.clear = RC.Clear(here, c, hazards, r)
        if not o.clear then
            for _, v in ipairs(vias or {}) do
                if RC.Clear(here, v, hazards, r) and RC.Clear(v, c, hazards, r) then o.via = v; break end
            end
        end
        o.score = (o.clear and 0 or (o.via and 1 or 3)) + (o.back and 2 or 0)
        out[#out + 1] = o
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.order < b.order
    end)
    return out
end

---------------------------------------------------------------------------
-- What went wrong, and where (memory only)
---------------------------------------------------------------------------
RC.incident = nil   -- { kind, map, x, y (map %), by, t, said }

E:RegisterCallback("SURVIVAL_INCIDENT", function(ev)
    if type(ev) ~= "table" then return end
    RC.incident = { kind = ev.k, map = ev.map, x = ev.x, y = ev.y, by = ev.by, t = Now() }
    if ev.k == "close" then RC:Announce() end
end)

function RC:Fresh()
    local i = self.incident
    return i ~= nil and Now() - (i.t or 0) <= RC.FOR
end

---------------------------------------------------------------------------
-- Building the plan
---------------------------------------------------------------------------
local function World(m, x, y)
    local T = E.Travel
    return T and T.ToWorld and m and x and y and T.ToWorld(m, x, y) or nil
end

local function Compass(dx, dy)
    local SW = E.SafeWay
    return SW and SW.Compass and SW.Compass(dx, dy) or nil
end

local function Round(y) return math.max(10, math.floor(y / 10 + 0.5) * 10) end

local function StepLabel(guide, i)
    local s = guide.steps[i]
    local note = E.GetStepNote and E:GetStepNote(s, guide, i) or s.note
    note = type(note) == "string" and note:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or ""
    if #note > 50 then note = note:sub(1, 47) .. "..." end
    return note
end

-- Where you start: your body when you're a ghost, else where you stand.
function RC:Start()
    local R = E.ReferenceWorld
    local m, x, y
    if R and R.PlayerPoint then m, x, y = R:PlayerPoint() end
    if not m then return nil end
    local w = World(m, x, y)
    if not w then return nil end
    return { map = m, mx = x, my = y, x = w.x, y = w.y, cont = w.cont }
end

-- The plan: { lines = { text }, target = { map, x, y (0-1), label } } or nil and why.
function RC:Plan()
    local step, idx, guide = E:GetActiveStep()
    if not (guide and step) then return nil, L["No guide is active."] end
    local here = self:Start()
    local dead = P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))
    local inc = self:Fresh() and self.incident or nil
    -- Dead: the way back starts at your body (where it went wrong).
    if dead and inc and inc.kind == "death" and inc.map and inc.x then
        local w = World(inc.map, inc.x / 100, inc.y / 100)
        if w then here = { map = inc.map, mx = inc.x / 100, my = inc.y / 100, x = w.x, y = w.y, cont = w.cont } end
    end
    if not here then return nil, L["Your spot can't be read here."] end
    local lines = {}
    if dead then
        local ghost = P(UnitIsGhost and UnitIsGhost("player"))
        lines[#lines + 1] = ghost and L["Run back to your body first; the plan starts from there."]
            or L["Release your spirit, then run back to your body; the plan starts from there."]
    else
        local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
        if hp and max and max > 0 and hp / max < RC.FULL then
            lines[#lines + 1] = (L["Rest to full health first (you're at %d%%)."]):format(math.floor(hp / max * 100 + 0.5))
        end
    end
    -- The danger on this map, in world yards.
    local hazards = {}
    local HM = E.HazardMap
    for _, h in ipairs(HM and HM:OnMap(here.map) or {}) do
        local w = World(here.map, h.x / 100, h.y / 100)
        if w and w.cont == here.cont then hazards[#hazards + 1] = { x = w.x, y = w.y, h = h } end
    end
    local incW = inc and inc.map == here.map and World(inc.map, (inc.x or 0) / 100, (inc.y or 0) / 100) or nil
    if incW then hazards[#hazards + 1] = { x = incW.x, y = incW.y, h = { kind = inc.kind == "death" and "death" or "close", by = inc.by } } end
    -- Where to pick the route up.
    local cands = {}
    local function Add(id, m, x, y, label, i)
        if m ~= here.map then return end
        local w = World(m, x, y)
        if w and w.cont == here.cont then cands[#cands + 1] = { id = id, x = w.x, y = w.y, map = m, mx = x, my = y, label = label, idx = i } end
    end
    local sm, sx, sy = E:GetStepPoint(step)
    Add("step", sm, sx, sy, StepLabel(guide, idx), idx)
    local GE = E.GuideEngine
    local alt = GE and GE.AltSpot and GE:AltSpot(step)
    if alt then Add("alt", tonumber(alt.m), alt.x / 100, alt.y / 100, L["the step's other spot"], idx) end
    local ahead = E.GetUpcomingSteps and E:GetUpcomingSteps(guide, idx + 1, RC.AHEAD, RC.AHEAD * 4) or {}
    for _, i in ipairs(ahead) do
        local m, x, y = E:GetStepPoint(guide.steps[i])
        if m and not (m == sm and x == sx and y == sy) then Add("later", m, x, y, StepLabel(guide, i), i) end
    end
    if #cands == 0 then
        lines[#lines + 1] = L["The route goes on in another zone: no danger spots to steer around from here."]
        return { lines = lines }
    end
    -- Safe points to go by: the way you came, the step's safe spot.
    local vias = {}
    local SW = E.SafeWay
    for i = #(SW and SW.trail or {}), 1, -1 do
        local p = SW.trail[i]
        if p.cont == here.cont and p.map == here.map then
            vias[#vias + 1] = { x = p.wx, y = p.wy, map = p.map, mx = p.x, my = p.y, label = L["the way you came"] }
            if #vias >= 6 then break end
        end
    end
    local SS = E.SafeSpot
    local spot = SS and SS.ForStep and SS:ForStep(step)
    if spot and spot.map == here.map then
        local w = World(spot.map, spot.x / 100, spot.y / 100)
        if w then vias[#vias + 1] = { x = w.x, y = w.y, map = spot.map, mx = spot.x / 100, my = spot.y / 100, label = spot.name or L["the safe spot"] } end
    end
    local ranked = RC.Rank(here, incW, cands, hazards, vias)
    local best = ranked[1]
    local dir = Compass(best.x - here.x, best.y - here.y)
    local far = dir and (L["about %d yards %s"]):format(Round(best.yards), dir) or (L["about %d yards away"]):format(Round(best.yards))
    local target = { map = best.map, x = best.mx, y = best.my, label = best.label }
    if not best.clear and not best.via then
        lines[#lines + 1] = L["Every way back passes near a danger spot. Wait for it to clear, go with a friend, or /ag danger skip leaves this quest out."]
    else
        if best.via then
            local vdir = Compass(best.via.x - here.x, best.via.y - here.y)
            lines[#lines + 1] = vdir and (L["Go by %s first (%s): the straight way passes near danger."]):format(best.via.label, vdir)
                or (L["Go by %s first: the straight way passes near danger."]):format(best.via.label)
            target = { map = best.via.map, x = best.via.mx, y = best.via.my, label = best.via.label }
        end
        local via = best.via ~= nil
        if best.id == "step" then
            lines[#lines + 1] = (via and L["Then back to this step, %s."] or L["Go back to this step, %s. The way there is clear of known danger."]):format(far)
        elseif best.id == "alt" then
            lines[#lines + 1] = (via and L["Then use the step's other spot instead, %s (/ag alt)."]
                or L["Use the step's other spot instead, %s (/ag alt): it's away from the danger."]):format(far)
        else
            lines[#lines + 1] = (via and L["Then do step %d first (%s), %s, and come back to this one later."]
                or L["Do step %d first (%s), %s, and come back to this one later."]):format(best.idx, best.label, far)
        end
    end
    if incW and best.back then
        local side = Compass(best.x - incW.x, best.y - incW.y)
        if side then
            lines[#lines + 1] = inc.by and (L["Come at it from the %s, away from where %s got you."]):format(side, inc.by)
                or (L["Come at it from the %s, away from where it went wrong."]):format(side)
        end
    end
    return { lines = lines, target = target }
end

function RC:Show(setArrow)
    local plan, why = self:Plan()
    if not plan then return E:Print(why) end
    E:Print(L["The safest way back to the route:"])
    for i, line in ipairs(plan.lines) do print(("  %d. %s"):format(i, line)) end
    print("  " .. L["Straight lines only: watch for cliffs, water and enemies."])
    if setArrow and plan.target and plan.target.map then
        E:SetWaypoint({ action = "TRAVEL", zoneMapId = plan.target.map, x = plan.target.x * 100, y = plan.target.y * 100,
            note = L["Back to the route"] }, true)
    end
    return plan
end

-- Once per wipe or run, on a Hardcore character (or with the setting on).
function RC:Announce()
    local i = self.incident
    if not i or i.said or not E:HardcoreOnly("recoveryRoute") then return end
    if P(UnitAffectingCombat and UnitAffectingCombat("player")) or P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return end
    i.said = true
    local ok, err = pcall(self.Show, self, false)
    if not ok then E:ReportError("recovery route", err) end
end

E:RegisterSlash("saferoute", function() RC:Show(true) end,
    L["after a death or a run, the safest way back to the route"])

local lineAt, lineText
E:RegisterNoteLine("recoveryRoute", function()
    if not E:HardcoreOnly("recoveryRoute") or not RC:Fresh() then return nil end
    if P(UnitAffectingCombat and UnitAffectingCombat("player")) then return nil end
    if lineAt and Now() - lineAt < 5 then return lineText end
    local plan = RC:Plan()
    local first = plan and plan.lines[#plan.lines >= 2 and 2 or 1]
    lineAt = Now()
    lineText = first and E:ThemeText("|cff99ddff") .. (L["Back to the route: %s /ag saferoute"]):format(first) .. "|r" or nil
    return lineText
end, 7)

E:OnGameEvent("PLAYER_ALIVE", "RecoveryRoute", function() RC:Announce() end)
E:OnGameEvent("PLAYER_UNGHOST", "RecoveryRoute", function() RC:Announce() end)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "RecoveryRoute", function() if RC.incident and RC.incident.kind == "close" then RC:Announce() end end)
E:RegisterCallback("ROUTE_CACHES_STALE", function() lineAt = nil end)
