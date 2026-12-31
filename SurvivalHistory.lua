-- AetherGuide/SurvivalHistory.lua
-- 6.0 #6026 Survival history and #6031 Hardcore journey journal.
--
-- A close call is a fight where your health drops very low (under the
-- Hardcore style's close-call line: 30%, 20% or 15%) and you live: it ends
-- when you're back over half health or the fight is over. A death is read
-- from the death report (DeathReport.lua), so the killing blow is known.
-- Each gets where it happened (zone, map spot, quest), what caused it (the
-- enemy that hit hardest, with its level and elite flag when it was seen)
-- and how low your health went.
--
-- Watching is always on (in memory only), so the recovery route planner and
-- the danger calibration can hear about it (the SURVIVAL_INCIDENT callback).
-- Keeping it is off until you turn it on: then close calls, deaths and
-- milestones (levels, first visits to a zone, finished guides) are saved for
-- this character, newest 150 only.
--   /ag survival            close calls and deaths, what caused them, where
--   /ag survival on|off     keep the history or stop
--   /ag survival clear      empty it
--   /ag hcjournal [all]       your journey: milestones, close calls, what you survived
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SH = {}
E.SurvivalHistory = SH

SH.KEEP = 150          -- events kept per character
SH.SAFE = 0.5          -- back over this share of health: the close call is over
SH.LOW = 0.2           -- close-call line when the Hardcore style isn't loaded
SH.LOOK_BACK = 10      -- seconds before the drop that count towards the cause
SH.SHOW = 8            -- rows in /ag survival and /ag hcjournal
SH.SHOW_ALL = 40

E:RegisterSetting({ key = "keepSurvivalHistory", section = "safety", default = false,
    label = L["Keep a survival history and journal"],
    tooltip = L["Note your close calls and deaths with where they happened and what caused them, and milestones like new levels and zones. For /ag survival and /ag hcjournal. Kept on your computer, newest 150 only."],
    onChange = function(on) if on then SH:Seed() end end })

local function P(v) return E.Plain(v) end
local function Now() return P(GetTime and GetTime()) or 0 end
local function Clock() return (time and time()) or 0 end

function SH:On() return E:GetSetting("keepSurvivalHistory") == true end

---------------------------------------------------------------------------
-- Saved history
---------------------------------------------------------------------------
function SH:Store()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return { events = {}, zones = {} } end
    if type(cdb.survivalHistory) ~= "table" then cdb.survivalHistory = {} end
    local s = cdb.survivalHistory
    if type(s.events) ~= "table" then s.events = {} end
    if type(s.zones) ~= "table" then s.zones = {} end
    return s
end

-- Add an event, dropping the oldest past the cap. Pure on the list.
function SH.Push(events, ev, keep)
    events[#events + 1] = ev
    while #events > (keep or SH.KEEP) do table.remove(events, 1) end
    return ev
end

function SH:Add(ev)
    if not self:On() or type(ev) ~= "table" then return nil end
    local s = self:Store()
    s.started = s.started or ev.at
    return SH.Push(s.events, ev)
end

-- When the history is turned on, bring in the close calls 5.0 already noted
-- for this character (HardcoreCompanion.lua), so nothing starts from zero.
function SH:Seed()
    local s = self:Store()
    s.started = s.started or Clock()
    if #s.events > 0 then return 0 end
    local log = AetherGuideCharDB and AetherGuideCharDB.closeCalls
    local n = 0
    if type(log) == "table" then
        for i = #log, 1, -1 do
            local c = log[i]
            if type(c) == "table" and c.at then
                SH.Push(s.events, { k = "close", at = c.at, zone = c.zone, map = c.map, x = c.x, y = c.y,
                    q = c.questId, by = c.by, old = true })
                n = n + 1
            end
        end
    end
    if n > 0 then s.started = math.min(s.started, s.events[1].at or s.started) end
    return n
end

---------------------------------------------------------------------------
-- Watching your health (pure part tested)
---------------------------------------------------------------------------

-- state: nil, or { low, t0, where } while a close call is on.
-- share: health share now; fighting: in combat; line: the close-call line;
-- where: a table, or a function that makes one (only called when needed).
-- Returns the new state and a finished close call (the old state) or nil.
function SH.Watch(state, share, fighting, line, now, where)
    if not share then return state, nil end
    if state then
        if share < state.low then state.low = share end
        if share >= SH.SAFE or not fighting then return nil, state end
        return state, nil
    end
    if fighting and share <= (line or SH.LOW) then
        if type(where) == "function" then where = where() end
        return { low = share, t0 = now, where = where }, nil
    end
    return nil, nil
end

function SH.Line()
    local HC = E.HardcoreCompanion
    return HC and tonumber(HC.LOW) or SH.LOW
end

local function MapName(m)
    local info = m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and P(info.name) or nil
end
SH.MapName = MapName

-- Where you are: zone, map spot (map %), quest, step and its danger rating.
function SH:Where()
    local HC = E.HardcoreCompanion
    local w = HC and HC.Where and HC:Where() or {}
    w.zone = w.zone or (GetRealZoneText and P(GetRealZoneText())) or nil
    local step = E.GetActiveStep and E:GetActiveStep()
    local SD = E.StepDanger
    if type(step) == "table" and SD and SD.Rate then
        local ok, rating = pcall(SD.Rate, SD, step)
        if ok then w.rating = rating end
    end
    w.level = P(UnitLevel and UnitLevel("player")) or nil
    return w
end

-- The event for a close call or a death. Pure on its inputs.
function SH.Event(kind, where, cause, enemy, low)
    where = where or {}
    local ev = { k = kind, at = where.at or Clock(), lvl = where.level, zone = where.zone, map = where.map,
        x = where.x, y = where.y, q = where.questId, guide = where.guide, step = where.step, rating = where.rating }
    if type(cause) == "string" and cause ~= "" and cause ~= "?" then ev.by = cause end
    if type(enemy) == "table" then
        if tonumber(enemy.level) and enemy.level > 0 then ev.bl = enemy.level end
        if enemy.elite then ev.be = true end
    end
    if tonumber(low) then ev.low = math.floor(math.max(0, low) * 100 + 0.5) / 100 end
    return ev
end

local function Enemy(name)
    local DE = E.DangerEvidence
    return name and DE and DE.units and DE.units[name] or nil
end

SH.state = nil
SH.last = nil      -- the newest close call or death this session (memory only)

function SH:Incident(ev)
    self.last = ev
    self:Add(ev)
    E:FireEvent("SURVIVAL_INCIDENT", ev)
end

function SH:OnHealth()
    local P = E.Plain
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return end
    local share, line = hp / max, SH.Line()
    -- Active incidents must always see recovery, lower health and combat exit.
    if not self.state and share > line then return end
    if P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then self.state = nil return end
    local fighting = P(UnitAffectingCombat and UnitAffectingCombat("player")) and true or false
    local done
    SH.whereFn = SH.whereFn or function() return SH:Where() end      -- made once, not on every health change
    self.state, done = SH.Watch(self.state, share, fighting, line, Now(), SH.whereFn)
    if done then self:CloseCall(done) end
end

function SH:CloseCall(done)
    local DE, DR = E.DangerEvidence, E.DeathReport
    local by = DE and DE.TopSource and DR and DE.TopSource(DR.hits, (done.t0 or Now()) - SH.LOOK_BACK) or nil
    local ev = SH.Event("close", done.where, by, Enemy(by), done.low)
    self:Incident(ev)
    return ev
end

-- After the death report is made (it knows the killing blow).
function SH:OnDeath(rep)
    self.state = nil
    local s = type(rep) == "table" and rep.summary or {}
    local k, top = s.killer, s.sources and s.sources[1]
    local by = (k and k.source) or (top and top.name)
    local ev = SH.Event("death", self:Where(), by, Enemy(by), 0)
    if k and k.spell then ev.spell = k.spell end
    self:Incident(ev)
    return ev
end

local function HookDeathReport()
    local DR = E.DeathReport
    if not DR or DR.survivalHooked then return false end
    DR.survivalHooked = true
    local base = DR.OnDeath
    function DR:OnDeath(...)
        local rep = base(self, ...)
        local ok, err = pcall(SH.OnDeath, SH, rep)
        if not ok then E:ReportError("survival history", err) end
        return rep
    end
    return true
end
if not HookDeathReport() then
    E:OnGameEvent("PLAYER_DEAD", "SurvivalHistory", function() SH:OnDeath(nil) end)
end

---------------------------------------------------------------------------
-- Milestones
---------------------------------------------------------------------------
function SH:Milestone(kind, fields)
    if not self:On() then return nil end
    local ev = { k = kind, at = Clock(), lvl = P(UnitLevel and UnitLevel("player")) or nil }
    for k, v in pairs(fields or {}) do ev[k] = v end
    return self:Add(ev)
end

function SH:OnZone()
    if not self:On() then return end
    local m = C_Map and C_Map.GetBestMapForUnit and P(C_Map.GetBestMapForUnit("player"))
    if not m then return end
    local s = self:Store()
    if s.zones[m] then return end
    s.zones[m] = true
    self:Milestone("zone", { map = m, zone = MapName(m) or (GetRealZoneText and P(GetRealZoneText())) })
end

---------------------------------------------------------------------------
-- Summing up (pure)
---------------------------------------------------------------------------

-- { close, deaths, causes = { { name, close, deaths } }, zones = { { name, n } },
--   survived = close calls lowest health first }
function SH.Summary(events)
    local out = { close = 0, deaths = 0, causes = {}, zones = {}, survived = {}, levels = 0, newZones = 0, guides = 0 }
    local byCause, byZone = {}, {}
    for _, ev in ipairs(events or {}) do
        if ev.k == "close" or ev.k == "death" then
            local death = ev.k == "death"
            if death then out.deaths = out.deaths + 1 else out.close = out.close + 1 end
            if ev.by then
                local c = byCause[ev.by]
                if not c then c = { name = ev.by, close = 0, deaths = 0, level = ev.bl, elite = ev.be }; byCause[ev.by] = c; out.causes[#out.causes + 1] = c end
                if death then c.deaths = c.deaths + 1 else c.close = c.close + 1 end
            end
            if ev.zone then
                local z = byZone[ev.zone]
                if not z then z = { name = ev.zone, n = 0 }; byZone[ev.zone] = z; out.zones[#out.zones + 1] = z end
                z.n = z.n + 1
            end
            if not death then out.survived[#out.survived + 1] = ev end
        elseif ev.k == "level" then out.levels = out.levels + 1
        elseif ev.k == "zone" then out.newZones = out.newZones + 1
        elseif ev.k == "guide" then out.guides = out.guides + 1 end
    end
    table.sort(out.causes, function(a, b)
        if a.deaths ~= b.deaths then return a.deaths > b.deaths end
        if a.close ~= b.close then return a.close > b.close end
        return a.name < b.name
    end)
    table.sort(out.zones, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    table.sort(out.survived, function(a, b) return (a.low or 1) < (b.low or 1) end)
    return out
end

-- "Hogger (elite, level 11)" or the plain name. Pure apart from L.
function SH.Cause(ev)
    if not ev.by then return nil end
    local DE = E.DangerEvidence
    if DE and DE.Describe then return DE.Describe(ev.by, ev.bl, ev.be) end
    return ev.by
end

local function Pct(low) return math.floor((tonumber(low) or 0) * 100 + 0.5) end

-- One line for an event in the history or the journal. Pure apart from L.
function SH.Text(ev)
    local zone = ev.zone or L["somewhere unknown"]
    local cause = SH.Cause(ev)
    if ev.k == "close" then
        if cause and ev.low then return (L["Survived %s at %d%% health in %s"]):format(cause, Pct(ev.low), zone) end
        if cause then return (L["Survived %s in %s"]):format(cause, zone) end
        if ev.low then return (L["Close call at %d%% health in %s"]):format(Pct(ev.low), zone) end
        return (L["Close call in %s"]):format(zone)
    elseif ev.k == "death" then
        if cause then return (L["Died to %s in %s"]):format(cause, zone) end
        return (L["Died in %s"]):format(zone)
    elseif ev.k == "level" then return (L["Reached level %d"]):format(tonumber(ev.lvl) or 0)
    elseif ev.k == "zone" then return (L["First time in %s"]):format(zone)
    elseif ev.k == "guide" then return (L["Finished %s"]):format(tostring(ev.text or "?"))
    end
    return tostring(ev.k)
end

local function When(at)
    local D = E.Dates
    if D and D.DateTime and at then return D:DateTime(at) end
    return ""
end

local function QuestName(q)
    return q and E.QuestTitle and E:QuestTitle(q) or nil
end

-- Close calls and deaths on one map with a spot: { { x, y (%), ev } }.
function SH:Spots(map)
    local out = {}
    for _, ev in ipairs(self:Store().events) do
        if (ev.k == "close" or ev.k == "death") and ev.map == map and tonumber(ev.x) and tonumber(ev.y) then
            out[#out + 1] = ev
        end
    end
    return out
end

---------------------------------------------------------------------------
-- /ag survival and /ag hcjournal
---------------------------------------------------------------------------
local function Off()
    E:Print(L["The survival history is off. /ag survival on keeps it (on your computer only)."])
end

function SH:ShowHistory(all)
    if not self:On() then return Off() end
    local events = self:Store().events
    local sum = SH.Summary(events)
    if sum.close + sum.deaths == 0 then
        return E:Print(L["No close calls or deaths noted yet. Long may it last."])
    end
    E:Print((L["Survival history: %d close calls and %d deaths."]):format(sum.close, sum.deaths))
    local c = sum.causes[1]
    if c then
        local who = SH.Cause({ by = c.name, bl = c.level, be = c.elite })
        AetherGuide.Out("  " .. (L["Most dangerous: %s (%d close calls, %d deaths)."]):format(who, c.close, c.deaths))
    end
    if sum.zones[1] then AetherGuide.Out("  " .. (L["Riskiest zone: %s (%d)."]):format(sum.zones[1].name, sum.zones[1].n)) end
    local shown, max = 0, all and SH.SHOW_ALL or SH.SHOW
    for i = #events, 1, -1 do
        local ev = events[i]
        if ev.k == "close" or ev.k == "death" then
            shown = shown + 1
            local q = QuestName(ev.q)
            AetherGuide.Out(("  %s  %s%s"):format(When(ev.at), SH.Text(ev), q and (" (" .. q .. ")") or ""))
            if shown >= max then break end
        end
    end
    AetherGuide.Out("  " .. L["/ag survival all lists more; /ag hcjournal tells the whole journey; /ag hazards shows them on the map."])
    if next(SH.SUB) then AetherGuide.Out("  " .. L["/ag survival last goes through your latest close call; here, heat and milestones say more."]) end
end

function SH:ShowJournal(all)
    if not self:On() then return Off() end
    local s = self:Store()
    local sum = SH.Summary(s.events)
    local level = P(UnitLevel and UnitLevel("player")) or 0
    E:Print((L["Your journey: level %d, %d close calls survived, %d deaths."]):format(level, sum.close, sum.deaths))
    if s.started and E.Ago then
        AetherGuide.Out("  " .. (L["On the road for %s, %d new zones, %d guides finished."]):format(E.Ago(Clock() - s.started), sum.newZones, sum.guides))
    end
    if #sum.survived > 0 then
        AetherGuide.Out("  " .. L["Your toughest fights:"])
        for i = 1, math.min(3, #sum.survived) do AetherGuide.Out("    " .. SH.Text(sum.survived[i])) end
    end
    AetherGuide.Out("  " .. L["Milestones, newest first:"])
    local max = all and SH.SHOW_ALL or SH.SHOW
    for i = #s.events, math.max(1, #s.events - max + 1), -1 do
        local ev = s.events[i]
        AetherGuide.Out(("    %s  %s"):format(When(ev.at), SH.Text(ev)))
    end
    if #s.events == 0 then AetherGuide.Out("    " .. L["Nothing yet: milestones show here as you play."]) end
end

SH.SUB = SH.SUB or {}   -- /ag survival <word>: more (HardcoreIncidents.lua)

E:RegisterSlash("survival", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if SH.SUB[word] then return SH.SUB[word](tostring(rest or ""):match("^%s*%S*%s*(.-)%s*$")) end
    if word == "on" or word == "off" then
        E:SetSetting("keepSurvivalHistory", word == "on")
        return E:Print(word == "on" and L["Survival history on: close calls, deaths and milestones are kept for this character."]
            or L["Survival history off. What's kept stays until you clear it."])
    elseif word == "clear" then
        local cdb = AetherGuideCharDB
        if type(cdb) == "table" then cdb.survivalHistory = nil end
        return E:Print(L["Survival history cleared."])
    end
    SH:ShowHistory(word == "all")
end, L["your close calls and deaths, what caused them and where (/ag survival on keeps them)"])

E:RegisterSlash("hcjournal", function(rest)
    SH:ShowJournal(tostring(rest or ""):lower():match("all") ~= nil)
end, L["your journey: milestones, close calls and what you survived"])

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
E:OnPlayerHealth("SurvivalHistory", function(_, unit)
    if P(unit) == "player" then SH:OnHealth() end
end, function(share) return SH.state ~= nil or share <= SH.Line() end)      -- other units' health never reaches it (6.0 final #29)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "SurvivalHistory", function()
    if SH.state then
        local done = SH.state
        SH.state = nil
        if not P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then SH:CloseCall(done) end
    end
end)
E:OnGameEvent("PLAYER_LEVEL_UP", "SurvivalHistory", function(_, level)
    SH:Milestone("level", { lvl = tonumber(P(level)) })
end)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "SurvivalHistory", function() SH:OnZone() end)
E:RegisterCallback("GUIDE_COMPLETED", function(guide)
    if type(guide) == "table" then SH:Milestone("guide", { text = guide.title or guide.id }) end
end)
