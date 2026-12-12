-- AetherGuide/DeathReport.lua
-- Death report (4.5): right after you die, a short report in chat of what
-- happened: what hit you in the last 10 seconds and how hard, the killing
-- blow, how many enemies, and where you were on the route. Read from the
-- combat log as it happens (only hits on you are kept, and only the last
-- few). Reports are kept for the whole account, so a hardcore character's
-- last one can still be read from another character: /ag deaths.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DR = {}
Engine.DeathReport = DR

DR.WINDOW = 10     -- seconds before the death that the report looks at
DR.KEEP_HITS = 40  -- hits on you kept in memory
DR.KEEP = 10       -- reports kept for the account

Engine:RegisterSetting({
    key = "deathReport", section = "safety", default = true,
    label = "Death report",
    tooltip = "After you die, a short report in chat of what hit you in the last 10 seconds, the killing blow and where you were. /ag deaths lists past reports.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Now() return P(GetTime and GetTime()) or os.clock() end

DR.hits = {}   -- { at, source, spell, amount }

local DAMAGE = { SWING_DAMAGE = 12, RANGE_DAMAGE = 15, SPELL_DAMAGE = 15, SPELL_PERIODIC_DAMAGE = 15,
                 DAMAGE_SHIELD = 15, ENVIRONMENTAL_DAMAGE = 13 }

-- One combat log event (its values as a list): a hit on you, or nil. Pure.
function DR.Hit(ev, myGuid)
    local sub = ev[2]
    local at = DAMAGE[sub]
    if not at or ev[8] ~= myGuid then return nil end
    local amount = tonumber(ev[at])
    if not amount then return nil end
    local spell
    if sub == "SWING_DAMAGE" then spell = nil
    elseif sub == "ENVIRONMENTAL_DAMAGE" then spell = ev[12]
    else spell = ev[13] end
    local source = ev[5]
    if sub == "ENVIRONMENTAL_DAMAGE" then source = L["the world"] end
    return { source = source or "?", spell = spell, amount = amount }
end

function DR:Add(hit, t)
    hit.at = t or Now()
    local hits = self.hits
    hits[#hits + 1] = hit
    while #hits > DR.KEEP_HITS do table.remove(hits, 1) end
end

-- The report from the hits before time t. Pure on its input.
-- Returns { total, sources = { { name, amount } }, killer = hit, count }.
function DR.Summary(hits, t)
    local by, order, total, killer = {}, {}, 0, nil
    for _, h in ipairs(hits) do
        if t - h.at <= DR.WINDOW then
            if not by[h.source] then by[h.source] = 0; order[#order + 1] = h.source end
            by[h.source] = by[h.source] + h.amount
            total = total + h.amount
            killer = h
        end
    end
    local sources = {}
    for _, name in ipairs(order) do sources[#sources + 1] = { name = name, amount = by[name] } end
    table.sort(sources, function(a, b) return a.amount > b.amount end)
    return { total = total, sources = sources, killer = killer, count = #sources }
end

function DR:Where()
    local step, idx, guide = Engine:GetActiveStep()
    local zone = P(GetRealZoneText and GetRealZoneText()) or nil
    local danger = Engine.StepDanger and step and select(1, Engine.StepDanger:Rate(step)) or nil
    return { zone = zone, guide = guide and guide.title or nil, step = idx, danger = danger }
end

-- The report's lines. Pure on its input.
function DR.Lines(rep)
    local out = {}
    local s = rep.summary
    if s.killer then
        local how = s.killer.spell and (L["%s's %s, %d damage"]):format(s.killer.source, s.killer.spell, s.killer.amount)
            or (L["%s, %d damage"]):format(s.killer.source, s.killer.amount)
        out[#out + 1] = (L["Killing blow: %s."]):format(how)
    end
    if s.count > 0 then
        local parts = {}
        for i = 1, math.min(3, #s.sources) do
            parts[#parts + 1] = ("%s %d"):format(s.sources[i].name, s.sources[i].amount)
        end
        out[#out + 1] = (L["In the last %d seconds you took %d damage from %d enemies: %s."]):format(DR.WINDOW, s.total,
            s.count, table.concat(parts, ", "))
    else
        out[#out + 1] = L["No hits on you were recorded in the last few seconds."]
    end
    local w = rep.where or {}
    if w.zone then
        if w.step then
            out[#out + 1] = (L["Where: %s, %s step %d (level %d)."]):format(w.zone, tostring(w.guide or "?"), w.step, rep.level or 0)
        else
            out[#out + 1] = (L["Where: %s (level %d)."]):format(w.zone, rep.level or 0)
        end
    end
    return out
end

local function Log()
    if not AetherGuideDB then return {} end
    AetherGuideDB.deathReports = type(AetherGuideDB.deathReports) == "table" and AetherGuideDB.deathReports or {}
    return AetherGuideDB.deathReports
end

function DR:OnDeath(t)
    t = t or Now()
    local rep = {
        summary = DR.Summary(self.hits, t),
        where = self:Where(),
        level = P(UnitLevel and UnitLevel("player")) or 0,
        name = P(UnitName and UnitName("player")) or "?",
        at = (time and time()) or 0,
    }
    -- 5.0 #81: the death counts as danger evidence for the quest, the spot
    -- and the enemy (DangerEvidence.lua).
    local DE = Engine.DangerEvidence
    if DE and DE.Record then
        local k = rep.summary.killer
        local top = rep.summary.sources[1]
        pcall(DE.Record, DE, "d", nil, (k and k.source) or (top and top.name))
    end
    local log = Log()
    table.insert(log, 1, rep)
    while #log > DR.KEEP do table.remove(log) end
    self.hits = {}
    -- Nothing seen: the report is kept for /ag deaths, but chat stays quiet.
    local seen = rep.summary.count > 0 or rep.summary.killer ~= nil
    if Engine:GetSetting("deathReport") and seen then
        Say(AetherGuide:ThemeText("|cffff6666") .. L["what happened:"] .. "|r")
        for _, line in ipairs(DR.Lines(rep)) do AetherGuide.Out("  " .. line) end
    end
    return rep
end

Engine:RegisterSlash("deaths", function()
    local log = Log()
    if #log == 0 then return Say(L["no deaths noted on this account."]) end
    Say(L["deaths on this account, newest first:"])
    for i, rep in ipairs(log) do
        local when = Engine.Dates and Engine.Dates.DateTime and Engine.Dates:DateTime(rep.at) or ""
        AetherGuide.Out(("%d. %s %s"):format(i, tostring(rep.name), when))
        for _, line in ipairs(DR.Lines(rep)) do AetherGuide.Out("    " .. line) end
    end
end, L["what killed your characters, newest first"])

local events = AetherGuide:EventFrame("DeathReport")
AetherGuide.SafeRegister(events, "COMBAT_LOG_EVENT_UNFILTERED")
AetherGuide.SafeRegister(events, "PLAYER_DEAD")
local myGuid
events:SetScript("OnEvent", Engine:Guard("deathReport", function(_, event)
    if event == "PLAYER_DEAD" then
        DR:OnDeath()
        return
    end
    if not CombatLogGetCurrentEventInfo then return end
    myGuid = myGuid or P(UnitGUID and UnitGUID("player"))
    -- Most rows are about someone else: check who before making a table.
    if P((select(8, CombatLogGetCurrentEventInfo()))) ~= myGuid then return end
    local ev = { CombatLogGetCurrentEventInfo() }
    for i = 1, 16 do ev[i] = P(ev[i]) end
    local hit = DR.Hit(ev, myGuid)
    if hit then DR:Add(hit) end
end))
