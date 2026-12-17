-- AetherGuide/QuestPrep.lua
-- 8.1 phase 04, advanced quest completion help, part 2: getting ready for
-- the hard ones. On top of the escort helper (Escorts.lua, EscortReady.lua),
-- the group size line (GroupSize.lua), the party's quest sharing (Party.lua)
-- and the quest radar (QuestIntel.lua).
--   * Escort preparation (8032): /ag quest escort [quest] says who you
--     escort and where they stand, the escort's path and the creatures the
--     data documents near its start or path, where it ends, and whether
--     you're ready now (health, mana, monsters in sight, other escorts or
--     timers in your log, group members without the quest). Only what the
--     data documents: it doesn't list ambushes, so neither do we.
--   * Group quest readiness (8035): /ag quest group [quest] checks a group
--     or elite quest against your group: how many it's meant for and how
--     many are here, levels, who's offline, in another zone or without it.
--   * Elite quest alternatives (8036): /ag quest elite [quest] says why a
--     quest is hard (elite creatures, group size, level) and what else to do:
--     the level to come back at, quests you can take now that aren't elite,
--     and what skipping it would also close.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QM = E.QuestMastery
if not QM then return end

QM.ALT_SHOW = 5        -- alternatives listed
QM.ALT_RANGE = 3       -- alternatives within this many levels of yours
QM.HARD_GAP = 3        -- quest this many levels above you counts as hard

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local Title, Done, OnQuest, PlayerLevel = QM.Title, QM.Done, QM.OnQuest, QM.PlayerLevel

---------------------------------------------------------------------------
-- What makes a quest hard
---------------------------------------------------------------------------
-- The group size the game's quest log suggests, for a quest in your log.
function QM.SuggestedGroup(q)
    q = tonumber(q)
    if not q then return nil end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, tonumber(Plain(C_QuestLog.GetNumQuestLogEntries())) or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and tonumber(Plain(info.questID)) == q then
                local n = tonumber(Plain(info.suggestedGroup))
                return n and n > 1 and n or nil
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, tonumber(Plain(GetNumQuestLogEntries())) or 0 do
            local _, _, group, isHeader, _, _, _, qid = GetQuestLogTitle(i)
            if not Plain(isHeader) and tonumber(Plain(qid)) == q then
                local n = tonumber(Plain(group))
                return n and n > 1 and n or nil
            end
        end
    end
    return nil
end

-- The route's group size for a quest (GroupSize.lua), or nil.
local function RouteGroup(q)
    local GS = E.GroupSize
    if not (GS and GS.For) then return nil end
    local step = E.GetRouteQuestStep and E:GetRouteQuestStep(q, "ACCEPT")
    return step and GS:For(step, E:GetActiveGuide()) or nil
end

-- { level, gap, elite = { npc ids }, group, why = { texts }, hard }. look =
-- { facts(q), risk(q), questLevel(q), level, suggested(q), routeGroup(q),
-- npcName(id) }. Pure on look.
function QM.Hardness(q, look)
    local f = look.facts(q) or {}
    local risk = look.risk and look.risk(q)
    local lvl = look.questLevel(q)
    local out = { level = lvl, elite = f.e or {}, why = {} }
    out.gap = lvl and (lvl - (look.level or 0)) or nil
    out.group = look.suggested and look.suggested(q) or nil
    out.group = out.group or (look.routeGroup and look.routeGroup(q)) or nil
    if #out.elite > 0 then
        local names = {}
        for i, id in ipairs(out.elite) do if i <= 3 then names[#names + 1] = look.npcName(id) end end
        out.why[#out.why + 1] = (L["elite creatures to kill: %s"]):format(table.concat(names, ", "))
    elseif risk and risk.elite then
        out.why[#out.why + 1] = L["the quest data marks a creature it involves as elite"]
        out.riskElite = true
    end
    if out.group then out.why[#out.why + 1] = (L["meant for %d players"]):format(out.group) end
    if out.gap and out.gap >= QM.HARD_GAP then out.why[#out.why + 1] = (L["%d levels above you"]):format(out.gap) end
    out.hard = #out.why > 0
    out.groupish = #out.elite > 0 or out.riskElite or (out.group or 0) > 1
    return out
end

function QM.HardLook()
    local R = E.ReferenceWorld
    return {
        facts = QM.Facts, questLevel = function(q) return E:QuestLevel(q) end, level = PlayerLevel(),
        risk = function(q) if R and R.Risk then local ok, r = pcall(R.Risk, R, q); return ok and r or nil end end,
        suggested = QM.SuggestedGroup, routeGroup = RouteGroup, npcName = QM.NpcName,
    }
end

---------------------------------------------------------------------------
-- 8035 Group quest readiness (pure on facts)
---------------------------------------------------------------------------
-- facts = { need (players), level (quest level), you = { level },
-- members = { { name, level, online, sameZone, hasQuest (true/false/nil) } } }.
-- Returns { ready, short, lines }.
function QM.GroupReadiness(facts)
    local lines, ready = {}, true
    local members = facts.members or {}
    local here = 1
    for _, m in ipairs(members) do if m.online ~= false and m.sameZone ~= false then here = here + 1 end end
    local need = facts.need or 1
    local short = math.max(0, need - here)
    if need > 1 then
        if short > 0 then
            ready = false
            lines[#lines + 1] = (L["It's meant for %d players and %d of you are here: %d short."]):format(need, here, short)
        else
            lines[#lines + 1] = (L["It's meant for %d players and %d of you are here."]):format(need, here)
        end
    elseif facts.elite then
        if here <= 1 then
            ready = false
            lines[#lines + 1] = L["It has elite creatures and you're on your own: bring help."]
        else
            lines[#lines + 1] = (L["It has elite creatures; %d of you are here."]):format(here)
        end
    end
    local low = {}
    local qlvl = tonumber(facts.level)
    if qlvl then
        if (facts.you and facts.you.level or 0) < qlvl - 2 then low[#low + 1] = L["you"] end
        for _, m in ipairs(members) do
            if m.level and m.level < qlvl - 2 then low[#low + 1] = m.name end
        end
        if #low > 0 then
            ready = false
            lines[#lines + 1] = (L["Below the quest's level %d: %s."]):format(qlvl, table.concat(low, ", "))
        end
    end
    local off, away, without = {}, {}, {}
    for _, m in ipairs(members) do
        if m.online == false then off[#off + 1] = m.name
        elseif m.sameZone == false then away[#away + 1] = m.name end
        if m.hasQuest == false then without[#without + 1] = m.name end
    end
    if #off > 0 then lines[#lines + 1] = (L["Offline: %s."]):format(table.concat(off, ", ")) end
    if #away > 0 then ready = false; lines[#lines + 1] = (L["In another zone: %s."]):format(table.concat(away, ", ")) end
    if #without > 0 then
        ready = false
        lines[#lines + 1] = (L["Without the quest: %s. Share it (shift-click it in your log, then Share)."]):format(table.concat(without, ", "))
    end
    if ready then lines[#lines + 1] = L["Your group looks ready."] end
    return { ready = ready, short = short, lines = lines }
end

local function UnitMap(unit)
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, m = pcall(C_Map.GetBestMapForUnit, unit)
    return ok and tonumber(Plain(m)) or nil
end

function QM.GroupFacts(q, hard)
    local P = E.Party
    local missing = {}
    if P and P.Missing then
        local ok, list = pcall(P.Missing, P, q)
        for _, n in ipairs(ok and type(list) == "table" and list or {}) do missing[n] = true end
    end
    local myMap = UnitMap("player")
    local members = {}
    local n = GetNumSubgroupMembers and tonumber(Plain(GetNumSubgroupMembers())) or 0
    for i = 1, math.min(n, 4) do
        local u = "party" .. i
        local name = Plain(UnitName and UnitName(u))
        if type(name) == "string" then
            local online = UnitIsConnected and Plain(UnitIsConnected(u))
            if online == nil then online = true end
            local map = UnitMap(u)
            members[#members + 1] = { name = name, level = tonumber(Plain(UnitLevel and UnitLevel(u))),
                online = online and true or false,
                sameZone = (map and myMap) and map == myMap or nil,
                hasQuest = missing[name] and false or nil }
        end
    end
    return { need = hard.group or 1, level = hard.level, elite = #hard.elite > 0 or hard.riskElite,
             you = { level = PlayerLevel() }, members = members }
end

function QM:SayGroup(q)
    local hard = QM.Hardness(q, QM.HardLook())
    Say((L["Group check for %s:"]):format(E:ColorText("accent", Title(q))))
    if not hard.groupish then
        AetherGuide.Out("  " .. L["Nothing we know of says it needs a group."])
    end
    local r = QM.GroupReadiness(QM.GroupFacts(q, hard))
    for _, line in ipairs(r.lines) do AetherGuide.Out("  " .. line) end
    if not r.ready and hard.groupish then AetherGuide.Out("  " .. (L["/ag quest elite %d has other things to do instead."]):format(q)) end
end

---------------------------------------------------------------------------
-- 8032 Escort preparation
---------------------------------------------------------------------------
-- Length of a documented path in yards (between(map, x1, y1, map, x2, y2)), or nil. Pure.
function QM.PathYards(map, pts, between)
    local total = 0
    for i = 3, #pts - 1, 2 do
        local d = between(map, pts[i - 2], pts[i - 1], map, pts[i], pts[i + 1])
        if not d then return nil end
        total = total + d
    end
    return total
end

-- The lines for an escort (pure on look). look = { isEscort(q), facts(q),
-- path(q) -> { npc, map, {x, y, ...} }, foes(q) -> { npc ids }, npc(id),
-- giver(q) -> { name, map, x, y }, ender(q), between, level, questLevel(q),
-- ready(q) -> text, log = { ids }, timed = { ids }, missing = { names } }.
function QM.EscortLines(q, look)
    local lines = {}
    if not look.isEscort(q) then
        lines[1] = (L["%s isn't an escort quest that we know of."]):format(Title(q))
        return lines
    end
    local lvl = look.questLevel(q)
    if lvl then
        local gap = lvl - (look.level or 0)
        lines[#lines + 1] = (L["Quest level %d, you're %d."]):format(lvl, look.level or 0)
            .. (gap >= QM.HARD_GAP and (" " .. L["Escorts this far above you are hard alone: bring a friend or come back later."]) or "")
    end
    local g = look.giver and look.giver(q)
    if g then
        lines[#lines + 1] = g.map and (L["It starts with %s in %s (%.0f, %.0f)."]):format(g.name, QM.MapName(g.map), g.x, g.y)
            or (L["It starts with %s."]):format(g.name)
    end
    local p = look.path and look.path(q)
    if p and type(p[3]) == "table" and #p[3] >= 4 then
        local pts = p[3]
        local yards = look.between and QM.PathYards(p[2], pts, look.between)
        lines[#lines + 1] = (L["Documented path in %s: from (%.0f, %.0f) to (%.0f, %.0f)%s."]):format(QM.MapName(p[2]),
            pts[1], pts[2], pts[#pts - 1], pts[#pts], yards and (", " .. (L["about %d yards"]):format(math.floor(yards / 10 + 0.5) * 10)) or "")
    else
        lines[#lines + 1] = L["The data doesn't document the escort's path."]
        -- 9.0 (9046): a walk you recorded is evidence too, shown as yours, never
        -- as the data's; with neither, the path stays unknown (nothing drawn
        -- between the start and the end).
        local w = look.observed and look.observed(q)
        if w and type(w.pts) == "table" and #w.pts >= 4 then
            local pts = w.pts
            local yards = look.between and QM.PathYards(w.map, pts, look.between)
            lines[#lines + 1] = (L["Your recorded path in %s (seen by you %d times, not reference data): from (%.0f, %.0f) to (%.0f, %.0f)%s."]):format(
                QM.MapName(w.map), tonumber(w.seen) or 1, pts[1], pts[2], pts[#pts - 1], pts[#pts],
                yards and (", " .. (L["about %d yards"]):format(math.floor(yards / 10 + 0.5) * 10)) or "")
                .. (w.revalidate and (" " .. L["(recorded on another game build: check again)"]) or "")
        end
    end
    local f = look.facts(q) or {}
    if type(f.t) == "table" then
        lines[#lines + 1] = (L["It ends at: %s, %s (%.0f, %.0f)."]):format(f.t[1] ~= "" and f.t[1] or L["the place the quest names"],
            QM.MapName(f.t[2]), f.t[3] or 0, f.t[4] or 0)
    else
        local en = look.ender and look.ender(q)
        if en and en.map then
            lines[#lines + 1] = (L["Hand it in to %s in %s (%.0f, %.0f)."]):format(en.name, QM.MapName(en.map), en.x, en.y)
        end
    end
    local foes = look.foes and look.foes(q) or {}
    if #foes > 0 then
        local names = {}
        for _, id in ipairs(foes) do
            local n = look.npc(id)
            local bits = QM.NpcBits(n)
            names[#names + 1] = (n and n.name or (L["creature %d"]):format(id)) .. (bits ~= "" and (" (" .. bits .. ")") or "")
        end
        lines[#lines + 1] = (L["Creatures the data places near its start or path: %s."]):format(table.concat(names, ", "))
        -- 9.0 (9215): nothing is said about attacks the data doesn't document.
        lines[#lines + 1] = L["The data doesn't list ambushes, so none are named here."]
    end
    local ready = look.ready and look.ready(q)
    if ready then lines[#lines + 1] = ready end
    local other = {}
    for _, id in ipairs(look.log or {}) do if id ~= q and look.isEscort(id) then other[#other + 1] = Title(id) end end
    if #other > 0 then lines[#lines + 1] = (L["Another escort is in your log (%s): do one at a time."]):format(table.concat(other, ", ")) end
    local timed = {}
    for _, id in ipairs(look.timed or {}) do if id ~= q then timed[#timed + 1] = Title(id) end end
    if #timed > 0 then lines[#lines + 1] = (L["A timer is running on %s: escorts are slow, finish that first."]):format(table.concat(timed, ", ")) end
    if look.missing and #look.missing > 0 then
        lines[#lines + 1] = (L["In your group without the quest: %s. Everyone needs it before it starts."]):format(table.concat(look.missing, ", "))
    end
    return lines
end

function QM.EscortLook(q)
    local d = QM.Data() or {}
    local ES, QI, QX, P = E.Escorts, E.QuestIntel, E.QuestConflicts, E.Party
    local here = QI and QI.Here and QI.Here()
    local base = QM.Look()
    local look = {
        isEscort = function(q) return ES and ES.IsEscort and ES:IsEscort(q) or false end,
        facts = QM.Facts, npc = QM.Npc, level = PlayerLevel(), questLevel = function(q) return E:QuestLevel(q) end,
        path = function(q) return d.escortPaths and d.escortPaths[q] end,
        foes = function(q) return d.escortFoes and d.escortFoes[q] end,
        observed = function(q) return ES and ES.Walk and ES:Walk(q) or nil end,
        between = QI and QI.Between,
        ender = base.ender,
        giver = function(q)
            local r = E.Entity and E:Entity("quest", q)
            local id = r and tonumber(r.giver)
            local n = id and QM.Npc(id)
            if not n then return nil end
            local w = QM.Where(n, here)
            return { name = n.name, map = w and w.map, x = w and w.x, y = w and w.y }
        end,
        ready = function(q)
            if not (ES and ES.StartCheck) then return nil end
            local ok, text = pcall(ES.StartCheck, ES, q)
            return ok and text or nil
        end,
        timed = QX and QX.TimedIds and QX.TimedIds() or {},
    }
    local log = {}
    for _, e in ipairs(QM.LogIds()) do log[#log + 1] = e.id end
    look.log = log
    if P and P.Missing and IsInGroup and Plain(IsInGroup()) then
        local ok, list = pcall(P.Missing, P, q)
        look.missing = ok and list or nil
    end
    return look
end

-- The escort to talk about: the one named, the step's, or the first in your log.
local function EscortQuest()
    local ES = E.Escorts
    local QI = E.QuestIntel
    local q = QI and QI.StepQuest and QI.StepQuest()
    if q and ES and ES:IsEscort(q) then return q end
    for _, e in ipairs(QM.LogIds()) do if ES and ES:IsEscort(e.id) then return e.id end end
    return q
end
QM.EscortQuest = EscortQuest

-- 9.0 (9046): how much of the escorts is covered, and by what: { list =
-- { { q, kind = "documented" | "observed" | "unknown" } }, documented,
-- observed, unknown }. escorts = { [q] = true }, paths(q), walk(q). Pure.
function QM.EscortCoverage(escorts, paths, walk)
    local out = { list = {}, documented = 0, observed = 0, unknown = 0 }
    local ids = {}
    for q, on in pairs(escorts or {}) do if on then ids[#ids + 1] = tonumber(q) end end
    table.sort(ids)
    for _, q in ipairs(ids) do
        local p = paths(q)
        local kind = (type(p) == "table" and type(p[3]) == "table" and #p[3] >= 4) and "documented"
            or (walk(q) and "observed") or "unknown"
        out[kind] = out[kind] + 1
        out.list[#out.list + 1] = { q = q, kind = kind }
    end
    return out
end

function QM:SayEscortCoverage()
    local d = QM.Data() or {}
    local G = E.Guidance and E.Guidance.Data and E.Guidance:Data()
    local ES = E.Escorts
    local c = QM.EscortCoverage(G and G.escorts, function(q) return d.escortPaths and d.escortPaths[q] end,
        function(q) return ES and ES.Walk and ES:Walk(q) end)
    Say((L["Escort paths: %d documented by the data, %d recorded by you, %d unknown."]):format(c.documented, c.observed, c.unknown))
    local names = {}
    for _, e in ipairs(c.list) do if e.kind == "unknown" and #names < 8 then names[#names + 1] = Title(e.q) end end
    if #names > 0 then AetherGuide.Out("  " .. (L["No path known for: %s. Turn on Record escort paths to note yours."]):format(table.concat(names, ", "))) end
end

-- 9.0 (9215): escort briefings in variants. "full" is EscortLines; "short"
-- keeps the level, the start, the end and the known hazards; "hardcore"
-- adds the known hazards (elite or higher-level creatures the data places on
-- the way, your own deaths and close calls on it) and the options the route
-- and the data document. Nothing is said about encounters no source has.
-- look adds record(q) -> { deaths, close } and optional(q) -> true. Pure on look.
function QM.EscortHazards(q, look)
    local out = {}
    local lvl, me = look.questLevel and look.questLevel(q), look.level or 0
    if lvl and lvl - me >= QM.HARD_GAP then out[#out + 1] = (L["the quest is %d levels above you"]):format(lvl - me) end
    for _, id in ipairs(look.foes and look.foes(q) or {}) do
        local n = look.npc and look.npc(id)
        if type(n) == "table" then
            local top = tonumber(n.maxLevel) or tonumber(n.minLevel)
            if n.elite then out[#out + 1] = (L["%s is elite (quest data)"]):format(n.name or (L["creature %d"]):format(id))
            elseif top and top - me >= QM.HARD_GAP then
                out[#out + 1] = (L["%s, up to level %d (quest data)"]):format(n.name or (L["creature %d"]):format(id), top)
            end
        end
    end
    local rec = look.record and look.record(q)
    if type(rec) == "table" and ((rec.deaths or 0) + (rec.close or 0)) > 0 then
        out[#out + 1] = (L["your characters had %d deaths and %d close calls on it (your record)"]):format(rec.deaths or 0, rec.close or 0)
    end
    return out
end

function QM.EscortBriefing(q, look, variant)
    variant = variant or "full"
    if not look.isEscort(q) or variant == "full" then return QM.EscortLines(q, look) end
    local full = QM.EscortLines(q, look)
    local lines = {}
    if variant == "short" then
        for _, l in ipairs(full) do
            if l:find(L["Quest level %d, you're %d."]:match("^[^%%]+"), 1, true) or l:find(L["It starts with %s."]:match("^[^%%]+"), 1, true)
                or l:find(L["It ends at: %s, %s (%.0f, %.0f)."]:match("^[^%%]+"), 1, true) or l:find(L["Hand it in to %s in %s (%.0f, %.0f)."]:match("^[^%%]+"), 1, true) then
                lines[#lines + 1] = l
            end
        end
    else
        for _, l in ipairs(full) do lines[#lines + 1] = l end
    end
    local hz = QM.EscortHazards(q, look)
    if #hz > 0 then lines[#lines + 1] = (L["Known hazards: %s."]):format(table.concat(hz, "; "))
    else lines[#lines + 1] = L["No hazard is documented for it. That isn't proof it's safe."] end
    if variant == "hardcore" then
        local opts = {}
        if look.optional and look.optional(q) then opts[#opts + 1] = L["the route marks it optional, so you can leave it out"] end
        if #hz > 0 then
            opts[#opts + 1] = L["come back with a group or at a higher level"]
            opts[#opts + 1] = (L["/ag quest elite %d lists quests near your level to do instead"]):format(q)
        end
        if #opts > 0 then lines[#lines + 1] = (L["Options: %s."]):format(table.concat(opts, "; ")) end
    end
    return lines
end

function QM:SayEscort(q, variant)
    q = q or EscortQuest()
    if not q then return Say(L["Name an escort quest: /ag quest escort <quest name or id>."]) end
    local SW = E.SafeWay
    if not variant and SW and SW.IsHardcore and SW:IsHardcore() then variant = "hardcore" end
    local look = QM.EscortLook(q)
    local DE = E.DangerEvidence
    look.record = function(id)
        local agg = DE and DE.Stats and E:GetSetting("learnDanger") ~= false and DE:Stats()
        return agg and agg.quests and agg.quests[DE.Key(id)] or nil
    end
    look.optional = function(id)
        local step, _, guide = E:GetActiveStep()
        for _, st in ipairs(guide and guide.steps or {}) do
            if tonumber(st.questId) == id and st.action == "ACCEPT" then return st.optional == true end
        end
        return type(step) == "table" and tonumber(step.questId) == id and step.optional == true
    end
    Say((L["Escort: %s"]):format(E:ColorText("accent", Title(q))))
    for _, line in ipairs(QM.EscortBriefing(q, look, variant)) do AetherGuide.Out("  " .. line) end
end

---------------------------------------------------------------------------
-- 8036 Elite quest alternatives
---------------------------------------------------------------------------
-- Quests worth doing instead: from rows { quest, level, yards } (the radar),
-- the ones near your level that aren't hard. look = { hard(q) -> Hardness,
-- level }. Pure.
function QM.Alternatives(rows, look, skip)
    local out = {}
    for _, r in ipairs(rows or {}) do
        if r.quest ~= skip then
            local lvl = tonumber(r.level)
            local near = not lvl or math.abs(lvl - look.level) <= QM.ALT_RANGE
            if near and lvl and lvl <= look.level + 2 then
                local h = look.hard(r.quest)
                if not h.groupish then out[#out + 1] = r end
            end
        end
        if #out >= QM.ALT_SHOW then break end
    end
    return out
end

-- The level to come back at: a few above the quest when it has elites. Pure.
function QM.ComeBackAt(hard)
    if not hard.level then return nil end
    if hard.groupish then return hard.level + QM.HARD_GAP end
    if hard.gap and hard.gap > 0 then return hard.level end
    return nil
end

function QM:SayElite(q)
    local look = QM.HardLook()
    local hard = QM.Hardness(q, look)
    Say((L["%s: what else to do"]):format(E:ColorText("accent", Title(q))))
    if not hard.hard then
        AetherGuide.Out("  " .. L["Nothing we know of makes it hard for you: no elites, no group size, not above your level."])
        return
    end
    AetherGuide.Out("  " .. (L["Why it's hard: %s."]):format(table.concat(hard.why, "; ")))
    local back = QM.ComeBackAt(hard)
    if back and back > PlayerLevel() then
        AetherGuide.Out("  " .. (L["Come back around level %d (a rough guess, not a promise)."]):format(back))
    end
    if hard.groupish then AetherGuide.Out("  " .. (L["Or find a group: /ag quest group %d checks yours."]):format(q)) end
    local QI = E.QuestIntel
    if QI and QI.Ready and QI:Ready(true) then
        local map, x, y = QI.Here()
        local rows = map and QI.Radar(QI.index, map, QI.Context(), 0, function(m, gx, gy) return QI.Between(map, x, y, m, gx, gy) end) or {}
        local alts = QM.Alternatives(rows, { level = PlayerLevel(), hard = function(id) return QM.Hardness(id, look) end }, q)
        if #alts > 0 then
            AetherGuide.Out("  " .. L["Quests you can take on this map instead:"])
            for i, r in ipairs(alts) do AetherGuide.Out("    " .. ("%d. "):format(i) .. QI.RowText(r)) end
        else
            AetherGuide.Out("  " .. L["No easier quest to take on this map right now that we know of."])
        end
    else
        AetherGuide.Out("  " .. L["Reading the quest giver data. Ask again in a moment for quests to do instead."])
    end
    local opens = QI and QI.Opens and QI:Opens(q) or {}
    local closed = {}
    for _, o in ipairs(opens) do if not Done(o) then closed[#closed + 1] = Title(o) end end
    if #closed > 0 then
        AetherGuide.Out("  " .. (L["Skipping it also leaves out what it opens: %s."]):format(table.concat(closed, ", ")))
    end
end
