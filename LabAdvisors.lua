-- AetherGuide/LabAdvisors.lua
-- 8.0 phase 16, the leveling lab's advisors. Each plays your route ahead
-- with the lab's simulator (LevelingLab.lua) and says one thing about it:
--
--   * Zone advice (8155), /ag lab zone: the quests left in this zone on
--     your route and what they're still worth at the level you'll be, and
--     the next zone's quest levels against the level you'll arrive at:
--     stay, move on, or on track.
--   * Quest density (8156), /ag lab density: places on the route ahead
--     where several quests of your level have objectives together (the
--     places "quests to do together" and the heatmap know), busiest first.
--   * Gear checkpoints (8157), /ag lab gear: the hand-ins ahead whose
--     rewards are upgrades for you (the reward forecast), with the level
--     you'll be at each.
--   * Trainer visits (8158), /ag lab trainer: the class trainer stops on the
--     route, which ones are worth it (training you've seen at your trainer,
--     or at least two levels since the last), the walk each costs, and the
--     ones to skip.
--   * Experience overflow (8159), /ag lab overflow: quests on the route
--     you'll hand in so far above their level that they give less (80% down
--     to 10%), most experience lost first.
-- The simulator's results are also guide checks (shared DataLayer.lua):
-- steps the route can't play, pickups above the level the quests reach,
-- and hand-ins that give little by then. Everything here is worked out
-- from route data, the quest data the packs have and your own play; the
-- level you'll be is an estimate and says so.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Lab = E.LevelingLab
if not Lab then return end

local LA = {}
E.LabAdvisors = LA

LA.LEAVE_SHARE = 0.5     -- quests left worth under this share of their full XP: time to go
LA.STAY_LEVELS = 2       -- arriving this many levels under the next zone's quests: stay a while
LA.NEXT_PICKUPS = 10     -- the next zone's first pickups looked at
LA.DENSITY_QUESTS = 40
LA.GEAR_QUESTS = 60
LA.DETOUR_MINUTES = 3    -- a trainer stop costing more walking than this is a detour
LA.OVERFLOW_FACTOR = 1   -- hand-ins under this share are listed

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function ZoneName(m)
    local info = m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and Plain(info.name) or (L["map %s"]):format(tostring(m))
end
local F, T = Lab.FormatXP, Lab.FormatMinutes
local function Estimated() return E.ConfidenceLabel and E:ConfidenceLabel(Lab.CONF.estimate) or "" end

---------------------------------------------------------------------------
-- Zone advice (8155), pure on a run's trace and rows
---------------------------------------------------------------------------

-- Where the route leaves the zone it starts in: the first step in another
-- zone after which the next `stay` steps are all elsewhere. Returns the
-- trace index of that step (or nil while the route stays).
function LA.LeavePoint(trace, stay)
    stay = stay or 8
    local first = trace[1]
    local home = first and tonumber(first.step.zoneMapId)
    if not home then return nil end
    for i = 2, #trace do
        local m = tonumber(trace[i].step.zoneMapId)
        if m and m ~= home then
            local away = true
            for j = i + 1, math.min(#trace, i + stay - 1) do
                if tonumber(trace[j].step.zoneMapId) == home then away = false; break end
            end
            if away then return i end
        end
    end
    return nil
end

-- { map, left = hand-ins left here, xp, full, share, next = { map, level, lo, hi },
--   verdict = "leave" | "stay" | "ontrack" | "end" }. Pure on its inputs.
function LA.ZoneAdvice(run, levelOf)
    local trace = run.trace
    if #trace == 0 then return nil end
    local home = tonumber(trace[1].step.zoneMapId)
    local leave = LA.LeavePoint(trace)
    local out = { map = home, left = 0, xp = 0, full = 0, unknown = 0 }
    local stopAt = leave and trace[leave] or nil
    local inZone = {}
    for i = 1, (leave and leave - 1 or #trace) do
        local t = trace[i]
        if tonumber(t.step.zoneMapId) == home then inZone[tostring(t.guide.id) .. "#" .. t.idx] = true end
    end
    for _, r in ipairs(run.rows) do
        if inZone[tostring(r.guide) .. "#" .. r.idx] then
            out.left = out.left + 1
            if r.xp and r.base then
                out.xp = out.xp + r.xp
                out.full = out.full + Lab.AtLevel(r.base, r.ql, r.ql or r.level)
            else
                out.unknown = out.unknown + 1
            end
        end
    end
    out.share = out.full > 0 and out.xp / out.full or nil
    if not stopAt then out.verdict = "end"; return out end
    local nextMap = tonumber(stopAt.step.zoneMapId)
    local lo, hi, need, n = nil, nil, nil, 0
    for i = leave, #trace do
        local t = trace[i]
        if tonumber(t.step.zoneMapId) ~= nextMap then break end
        if t.step.action == "ACCEPT" and t.step.questId then
            n = n + 1
            local ql, req = levelOf(t.step.questId)
            req = tonumber(t.step.minLevel) or req
            if ql then lo, hi = math.min(lo or ql, ql), math.max(hi or ql, ql) end
            if req then need = math.max(need or req, req) end
            if n >= LA.NEXT_PICKUPS then break end
        end
    end
    out.next = { map = nextMap, level = stopAt.level, lo = lo, hi = hi, need = need }
    if out.left > 0 and out.share and out.share < LA.LEAVE_SHARE then
        out.verdict = "leave"
    elseif lo and stopAt.level <= lo - LA.STAY_LEVELS then
        out.verdict = "stay"
    else
        out.verdict = "ontrack"
    end
    return out
end

function LA:Zone()
    local run = Lab:Ahead()
    if not run then return nil end
    return LA.ZoneAdvice(run, function(q) return E:QuestLevel(q) end)
end

function LA.ZoneLines(a)
    local lines = {}
    if not a then return lines end
    local here = ZoneName(a.map)
    if a.left > 0 then
        local worth = a.share and (" " .. (L["(%d%% of what they give at their level)"]):format(math.floor(a.share * 100 + 0.5))) or ""
        lines[#lines + 1] = (L["%s: %d hand-ins left on your route, about %s XP%s."]):format(here, a.left, F(a.xp), worth)
    else
        lines[#lines + 1] = (L["%s: no hand-ins left on your route here."]):format(here)
    end
    local nx = a.next
    if a.verdict == "end" then
        lines[#lines + 1] = L["The route stays here as far as it looks ahead."]
    elseif nx then
        local range = nx.lo and ((nx.lo == nx.hi) and tostring(nx.lo) or (nx.lo .. "-" .. nx.hi)) or "?"
        lines[#lines + 1] = (L["Next: %s at about level %d; its first quests are level %s."]):format(ZoneName(nx.map), nx.level, range)
        if a.verdict == "leave" then
            lines[#lines + 1] = L["Move on: the quests left here give little at your level. Skip the low ones and go."]
        elseif a.verdict == "stay" then
            lines[#lines + 1] = L["Stay a little: you'd arrive under the next zone's quests. Finish what's here or kill monsters first."]
        else
            lines[#lines + 1] = L["On track: finish what's here, then move on as the route says."]
        end
    end
    lines[#lines + 1] = (L["Levels on the way are %s."]):format(Estimated():lower())
    return lines
end

---------------------------------------------------------------------------
-- Quest density (8156)
---------------------------------------------------------------------------

-- Route quests ahead whose level suits the level you'll be when you do
-- them: { { id, level } }. Pure on the run and levelOf.
function LA.Compatible(run, levelOf, max)
    local out, seen = {}, {}
    for _, t in ipairs(run.trace) do
        local q = tonumber(t.step.questId)
        if q and not seen[q] and t.step.action ~= "ACCEPT" and t.step.action ~= "TURNIN" then
            seen[q] = true
            local ql = levelOf(q)
            if not ql or (ql >= t.level - 5 and ql <= t.level + 3) then
                out[#out + 1] = { id = q, level = t.level, guide = t.guide }
                if #out >= (max or LA.DENSITY_QUESTS) then break end
            end
        end
    end
    return out
end

function LA:Density()
    local run = Lab:Ahead()
    local QC = E.QuestCombos
    if not run or not (QC and QC.Group and QC.Places) then return nil end
    local list = {}
    for _, c in ipairs(LA.Compatible(run, function(q) return E:QuestLevel(q) end)) do
        local places = QC:Places(c.id, c.guide)
        if #places > 0 then list[#list + 1] = { id = c.id, places = places } end
    end
    return QC.Group(list, QC.Near), #list
end

---------------------------------------------------------------------------
-- Gear checkpoints (8157)
---------------------------------------------------------------------------
-- { { level, quest, text, exact } } for the hand-ins ahead with an upgrade.
function LA:Gear()
    local run = Lab:Ahead()
    local QF = E.QuestForecast
    if not run or not (QF and QF.Forecast and QF.Best) then return nil end
    local out, n = {}, 0
    for _, r in ipairs(run.rows) do
        n = n + 1
        if n > LA.GEAR_QUESTS then break end
        local f = QF:Forecast(r.quest)
        if f then
            local all = {}
            for _, j in ipairs(f.choices or {}) do all[#all + 1] = j end
            for _, j in ipairs(f.items or {}) do all[#all + 1] = j end
            local best = QF.Best(all)
            if not best then
                for _, j in ipairs(all) do
                    if j.verdict == "later" and (tonumber(j.req) or 99) <= r.level then best = j; break end
                end
            end
            if best then out[#out + 1] = { level = r.level, quest = r.quest, text = QF.Text(best), exact = f.exact } end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Trainer visits (8158)
---------------------------------------------------------------------------

-- Which class trainer stops to make. visits = { { idx, level, detour } } in
-- route order; costs = levels with training you've seen (or nil); last =
-- the level you last trained at. Returns the visits, each with .keep and
-- .why. Pure.
function LA.PlanTraining(visits, costs, last)
    local known = type(costs) == "table" and next(costs) ~= nil
    local trained = tonumber(last) or 0
    for i, v in ipairs(visits) do
        local due
        if known then
            due = false
            for l in pairs(costs) do
                l = tonumber(l)
                if l and l > trained and l <= v.level then due = true; break end
            end
        else
            due = v.level >= trained + 2
        end
        -- A later stop that's due anyway at no more walking: wait for it.
        local later = visits[i + 1]
        if due and later and later.level == v.level and (later.detour or 0) <= (v.detour or 0) then
            v.keep, v.why = false, "later"
        elseif due then
            v.keep, v.why = true, "due"
            trained = v.level
        else
            v.keep, v.why = false, known and "nothing" or "soon"
        end
    end
    return visits
end

local function TrainApplies(step)
    local TV = E.TrainerVisits
    if not (TV and TV.IsTrainerVisit(step)) then return false end
    local hidden = TV.Hidden
    TV.Hidden = function() return false end
    local ok, applies = pcall(E.IsStepApplicable, E, step)
    TV.Hidden = hidden
    return ok and applies
end
LA.TrainApplies = TrainApplies

local function World(step)
    local ok, c, x, y = pcall(E.GetStepWorldPos, E, step)
    return ok and x and { cont = c, x = x, y = y } or nil
end

function LA:Trainer()
    local run = Lab:Ahead(nil, { applicable = function(step, guide, idx)
        if TrainApplies(step) then return true end
        if not E:IsStepApplicable(step) then return false end
        return not (E.IsStepSkipped and E:IsStepSkipped(guide.id, idx))
    end })
    if not run then return nil end
    local CT = E.ClassTime
    local visits = {}
    local tr = run.trace
    for i, t in ipairs(tr) do
        if TrainApplies(t.step) then
            local detour = 0
            local a, b, here = tr[i - 1] and World(tr[i - 1].step), tr[i + 1] and World(tr[i + 1].step), World(t.step)
            if CT and CT.TravelMinutes and a and b and here then
                detour = CT.TravelMinutes(a, here, t.level) + CT.TravelMinutes(here, b, t.level) - CT.TravelMinutes(a, b, t.level)
            end
            visits[#visits + 1] = { idx = t.idx, guide = t.guide, level = t.level, detour = math.max(0, detour), step = t.step }
        end
    end
    local TC = E.TrainingCost
    local costs = TC and TC.Costs and TC:Costs() or nil
    local last = AetherGuideCharDB and tonumber(AetherGuideCharDB.townTrainedLevel) or nil
    return LA.PlanTraining(visits, costs, last), costs and next(costs) ~= nil
end

---------------------------------------------------------------------------
-- Experience overflow (8159)
---------------------------------------------------------------------------
-- Hand-ins that give less than their full XP by the time you get to them:
-- { { quest, level, ql, xp, full, lost, share } }, most lost first. Pure.
function LA.Overflow(rows, under)
    local out = {}
    for _, r in ipairs(rows) do
        if r.base and r.ql then
            local f = Lab.Factor((r.level or 0) - r.ql)
            if f < (under or LA.OVERFLOW_FACTOR) and (r.level or 0) < Lab.MAX_LEVEL then
                local full = Lab.AtLevel(r.base, r.ql, r.ql)
                out[#out + 1] = { quest = r.quest, guide = r.guide, idx = r.idx, level = r.level, ql = r.ql,
                    xp = r.xp or 0, full = full, lost = full - (r.xp or 0), share = f }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.lost ~= b.lost then return a.lost > b.lost end
        return (a.idx or 0) < (b.idx or 0)
    end)
    return out
end

---------------------------------------------------------------------------
-- Guide checks (shared DataLayer.lua): what the simulator finds in a guide
---------------------------------------------------------------------------

-- Quests the parts before this one give (they may be handed in here).
function LA.Before(guide, all)
    local given, seen = {}, {}
    local prev = {}
    for _, g in pairs(all or {}) do if g.nextGuideId then prev[g.nextGuideId] = g end end
    local g = prev[guide.id]
    while g and not seen[g.id] do
        seen[g.id] = true
        for _, s in ipairs(g.steps or {}) do
            if s.action == "ACCEPT" and tonumber(s.questId) then given[tonumber(s.questId)] = true end
        end
        g = prev[g.id]
    end
    return given
end

LA.CHECK_SHARE = 0.6 -- quest XP known for at least this share of hand-ins before levels are judged

function LA.CheckRun(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or guide.kind == "walkthrough" then return nil end
    local before = LA.Before(guide, E:GetAllGuides())
    local ctx = Lab:Context({ level = tonumber(guide.minLevel) or 1, xp = 0, rows = true, killRatio = Lab.KILL_RATIO })
    ctx.minutes = nil
    ctx.onQuest = function(q) return before[q] == true end
    local run = Lab.NewRun(ctx)
    return run, Lab.PlayAll(run, { guide })
end

if E.RegisterGuideCheck then
    E:RegisterGuideCheck("labStuck", function(guide)
        local run, s = LA.CheckRun(guide)
        local out = {}
        if not run then return out end
        for _, st in ipairs(s.stuck) do
            out[#out + 1] = { idx = st.idx, severity = 2, text = (L["Hands in %s, which the route never gives."]):format(Title(st.quest)),
                evidence = L["leveling lab simulation"] }
        end
        if s.knownShare >= LA.CHECK_SHARE then
            for _, g in ipairs(s.gaps) do
                out[#out + 1] = { idx = g.idx, severity = 1,
                    text = (L["Needs level %d; the quests before it reach about level %d (%s)."]):format(g.need, g.have, Estimated():lower()),
                    evidence = L["leveling lab simulation"] }
            end
        end
        return out
    end, { label = L["Steps the simulation can't play"], weight = 1 })

    E:RegisterGuideCheck("labOverflow", function(guide)
        local run, s = LA.CheckRun(guide)
        local out = {}
        if not run or s.knownShare < LA.CHECK_SHARE then return out end
        for _, o in ipairs(LA.Overflow(run.rows, 0.7)) do
            out[#out + 1] = { idx = o.idx, severity = 1,
                text = (L["%s is handed in at about level %d: %d%% of its experience."]):format(Title(o.quest), o.level, math.floor(o.share * 100 + 0.5)),
                evidence = L["leveling lab simulation"] }
        end
        return out
    end, { label = L["Quests handed in too late"], weight = 0.5 })
end

---------------------------------------------------------------------------
-- Opportunities and the home page
---------------------------------------------------------------------------
if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("levelingZone", function()
        local ok, a = pcall(LA.Zone, LA)
        if not ok or not a or a.verdict ~= "leave" or not a.next then return {} end
        return { { id = "levelingZone:" .. tostring(a.next.map), kind = "zone",
            title = (L["Move on to %s"]):format(ZoneName(a.next.map)),
            why = L["The quests left here give little at your level."],
            reward = 0.6, relevance = 0.7, verified = false, command = "/ag lab zone" } }
    end)
end

function LA.HomeItems()
    local out = {}
    local ok, a = pcall(LA.Zone, LA)
    if ok and a and a.next and a.verdict ~= "ontrack" then
        local lines = LA.ZoneLines(a)
        out[#out + 1] = { text = lines[#lines - 1] or lines[1], tip = function() return L["Zone advice"], lines end,
            click = function() LA.Command("zone") end }
    end
    local XS = E.XPSources
    if XS and XS.Lines and E:GetSetting("xpBreakdown") ~= false then
        local level = Lab.PlayerLevel()
        local lines = XS.Lines(XS:Total(level))
        if lines then
            out[#out + 1] = { text = (L["Level %d: %s"]):format(level, lines[1]), tip = function() return L["Where your experience comes from"], lines end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "levelingLab", order = 85, head = L["Leveling lab"], items = function() return LA.HomeItems() end })
end

---------------------------------------------------------------------------
-- /ag lab zone | density | gear | trainer | overflow
---------------------------------------------------------------------------
local function NoRoute() Say(L["Pick a route first: the advice follows your route."]) end

local function ZoneCommand()
    local a = LA:Zone()
    if not a then return NoRoute() end
    local lines = LA.ZoneLines(a)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

local function DensityCommand()
    local groups, n = LA:Density()
    if not groups then return NoRoute() end
    if #groups == 0 then return Say((L["No places ahead where %d quests of your level meet."]):format(2)) end
    Say((L["Busiest places ahead for quests of your level (%d quests looked at):"]):format(n))
    for i, g in ipairs(groups) do
        if i > 5 then break end
        local names = {}
        for j, q in ipairs(g.quests) do if j <= 3 then names[#names + 1] = Title(q) end end
        if #g.quests > 3 then names[#names + 1] = (L["%d more"]):format(#g.quests - 3) end
        AetherGuide.Out(("  %d. %s %.0f, %.0f: %d %s (%s)"):format(i, ZoneName(g.map), g.x, g.y, #g.quests, L["quests"], table.concat(names, ", ")))
    end
    AetherGuide.Out("  " .. L["Take these quests together and do their objectives in one trip."])
end

local function GearCommand()
    local list = LA:Gear()
    if not list then return NoRoute() end
    if #list == 0 then return Say(L["No quest rewards ahead on your route are upgrades for what you wear (that we know of)."]) end
    Say(L["Gear checkpoints ahead on your route:"])
    for i, c in ipairs(list) do
        if i > 8 then break end
        AetherGuide.Out(("  %s %d: %s, %s%s"):format(L["Level"], c.level, Title(c.quest), c.text,
            c.exact and "" or (" " .. L["(from our data, may differ)"])))
    end
    AetherGuide.Out("  " .. (L["Levels are %s; rewards are weighed by the gear advisor."]):format(Estimated():lower()))
end

local function TrainerCommand()
    local visits, known = LA:Trainer()
    if not visits then return NoRoute() end
    if #visits == 0 then return Say(L["No class trainer stops on your route ahead."]) end
    local keep, skip, saved = 0, 0, 0
    for _, v in ipairs(visits) do
        if v.keep then keep = keep + 1 else skip = skip + 1; saved = saved + (v.detour or 0) end
    end
    if skip > 0 then
        Say((L["%d trainer stops ahead: make %d, skip %d (about %s of walking saved)."]):format(#visits, keep, skip, T(saved)))
    else
        Say((L["%d trainer stops ahead, each worth making."]):format(#visits))
    end
    for i, v in ipairs(visits) do
        if i > 10 then break end
        local what = v.keep and L["train here"] or (v.why == "later" and L["skip: the next stop is just as good"])
            or (v.why == "nothing" and L["skip: nothing new to learn yet"]) or L["skip: under two levels since the last"]
        local detour = (v.detour or 0) >= LA.DETOUR_MINUTES and (" " .. (L["(a %s detour)"]):format(T(v.detour))) or ""
        AetherGuide.Out(("  %s %d, %s: %s%s"):format(L["Level"], v.level, ZoneName(tonumber(v.step.zoneMapId)), what, detour))
    end
    if not known then AetherGuide.Out("  " .. L["Open your class trainer once and the add-on learns which levels bring new spells."]) end
    if not (E.TrainerVisits and E.TrainerVisits.Enabled()) then
        AetherGuide.Out("  " .. L["Trainer visits are off: the route goes past these stops. Turn them on in the Quests settings to follow them."])
    end
end

local function OverflowCommand()
    local run = Lab:Ahead()
    if not run then return NoRoute() end
    local list = LA.Overflow(run.rows)
    if #list == 0 then return Say(L["Every hand-in ahead still gives its full experience at the level you'll be."]) end
    Say(L["Hand-ins ahead that will give less by the time you get there:"])
    for i, o in ipairs(list) do
        if i > 8 then break end
        AetherGuide.Out(("  %s (%s %d): %s %d, %d%% (%s XP %s)"):format(Title(o.quest), L["level"], o.ql, L["at"], o.level,
            math.floor(o.share * 100 + 0.5), F(o.lost), L["lost"]))
    end
    AetherGuide.Out("  " .. L["Do them sooner, or skip them and kill monsters instead."])
    AetherGuide.Out("  " .. (L["Levels are %s."]):format(Estimated():lower()))
end

local CMDS = { zone = ZoneCommand, density = DensityCommand, gear = GearCommand, trainer = TrainerCommand, overflow = OverflowCommand }
function LA.Command(word) local fn = CMDS[word]; if fn then fn() end end

Lab:AddSub("zone", ZoneCommand, L["when to leave this zone and how the next one suits you"])
Lab:AddSub("density", DensityCommand, L["places ahead where quests of your level meet"])
Lab:AddSub("gear", GearCommand, L["quest rewards ahead that are upgrades, by level"])
Lab:AddSub("trainer", TrainerCommand, L["which class trainer stops to make or skip"])
if E.RestedPlan and E.RestedPlan.PrintPlan then
    Lab:AddSub("rested", E.RestedPlan.PrintPlan, L["your rested XP: how long it lasts and an inn ahead to stop at"])
end
Lab:AddSub("overflow", OverflowCommand, L["quests you'll hand in too late for their full experience"])
