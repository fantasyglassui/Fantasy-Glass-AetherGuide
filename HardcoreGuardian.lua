-- AetherGuide/HardcoreGuardian.lua
-- 8.1 phase 06, the advanced Hardcore guardian, part 1: risk over whole
-- journeys. Builds on the step danger score (StepDanger.lua), the danger
-- evidence (DangerEvidence.lua), the 4.0 risk check (/ag risk,
-- HardcoreCompanion.lua) and the readiness check (HardcoreReadiness.lua).
--
-- Every risk here comes from what is documented or recorded, and says which:
--   route notes      the route's own warnings, dungeons, group sizes, elites
--   quest data       the quest reference's monster levels and elite flags
--                    (from QuestieDB; not checked in the game: unverified)
--   your own record  deaths and close calls of your characters on that quest
-- A fighting step with none of them has no risk data: it's counted as
-- unknown, never as safe.
--
--   * Cumulative expedition risk (8051): /ag risk journey [steps] adds up the
--     danger of every step left on your route (or the next n), names the
--     riskiest stretch and steps, where half the risk is behind you, and how
--     much of it rests on data.
--   * Route comparison (8054): /ag risk compare <route>[, <other route>] puts
--     the danger of two routes side by side and says which is safer when the
--     data covers both; /ag compare shows a danger line for each route too.
--   * Preparation warnings (8055): a line under the step when a risky step is
--     coming up within the next few and you're missing what it calls for
--     (potions, bandages, food, a Hearthstone, a class escape, repairs,
--     levels). /ag risk prep lists the next risky steps and what each needs.
--   * Dangerous quest chains (8056): /ag risk chains follows the quests your
--     route takes next through the quests they open (the quest graph) and
--     names chains that end in an elite, group or dungeon quest, or one that
--     has killed your characters. A line under the pickup says so.
--   * Safe picks only (8060): an opt-in mode that leaves out of the Adventure
--     Director (/ag next) and the For you picks anything whose risk isn't
--     documented or recorded, and anything documented as high danger.
--     /ag risk lock on|off; /ag risk lock says what it left out and why.
-- The dashboard's home gets a "Hardcore guardian" row (order 87).
-- Nothing here is saved. Advice only.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local HG = {}
E.HardcoreGuardian = HG

HG.JOURNEY_MAX = 800   -- steps read for the whole journey
HG.PER = 30            -- risk is compared per this many steps
HG.PREP_LOOK = 8       -- steps ahead the preparation line looks
HG.PREP_SHOW = 3       -- risky steps /ag risk prep lists
HG.CHAIN_LOOK = 60     -- steps ahead whose pickups start chains
HG.CHAIN_DEPTH = 4     -- quests followed on from a pickup
HG.CHAIN_NODES = 80    -- quests one search reads
HG.CHAIN_SHOW = 6
HG.CACHE = 30          -- seconds a journey is kept
HG.COVER_MIN = 0.5     -- share of fighting steps with risk data to call a route known
HG.LOCK_LOOK = 80      -- steps of a guide read for the safe picks
HG.SAFER = 0.8         -- a route under this share of the other's risk is safer
HG.LOW_GEAR = 0.3      -- durability under this calls for repairs
HG.LEVEL_GAP = 3       -- a quest this many levels over yours calls for levels
HG.CONF = { route = 0.9, record = 0.8, recordFew = 0.5, quest = 0.35 }
HG.FIGHT = { COMPLETE = true, GRIND = true, BOSS = true, GATHER = true, GATHER_LOOP = true }

E:RegisterSetting({ key = "guardianPrep", section = "safety", default = false, hardcoreOnly = true,
    label = L["Warn about supplies before risky steps ahead"],
    tooltip = L["When a risky step is coming up in the next few steps and you're missing what it calls for (potions, bandages, food, Hearthstone, a class escape, repairs), a line under the step says so, so you can stock up first. On by itself for Hardcore characters. /ag risk prep lists them."] })
E:RegisterSetting({ key = "guardianChains", section = "safety", default = false, hardcoreOnly = true,
    label = L["Warn when a quest leads to a dangerous one"],
    tooltip = L["Under a quest pickup, a line when the quests it opens lead to an elite, group or dungeon quest, or one that has killed your characters. On by itself for Hardcore characters. /ag risk chains lists them."] })
E:RegisterSetting({ key = "conservativeLock", section = "safety", default = false,
    label = L["Safe picks only"],
    tooltip = L["Leave out of /ag next and the For you picks anything whose danger isn't documented or recorded, and anything documented as high danger (dungeons too). Off by default. /ag risk lock says what it left out."],
    onChange = function() HG:Forget() end })

local function P(v) return E.Plain(v) end
local function Now() return P(GetTime and GetTime()) or 0 end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function Say(text) E:Print(text) end
local function Pct(x) return math.floor((tonumber(x) or 0) * 100 + 0.5) end

local function Hardcore()
    local SW = E.SafeWay
    if not (SW and SW.IsHardcore) then return false end
    local ok, hc = pcall(SW.IsHardcore, SW)
    return ok and hc and true or false
end
HG.Hardcore = Hardcore

HG.SOURCE_NAMES = { route = L["route notes"], quest = L["quest data"], record = L["your own record"] }
local RATING = { low = L["low"], medium = L["medium"], high = L["high"], unknown = L["unknown (not enough risk data)"] }
HG.RATING = RATING

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Is it a step where you fight? Pure.
function HG.IsFight(step)
    if type(step) ~= "table" then return false end
    if HG.FIGHT[step.action or ""] or step.dungeon or step.elite then return true end
    return (tonumber(step.groupSize) or 1) > 1
end

-- Where a step's risk comes from: { { id, conf } }, best first, and the best
-- confidence (nil: no risk data). risk = the quest reference's record or
-- nil; tries = your characters' deaths and close calls behind it. Pure.
function HG.Sources(step, risk, tries)
    local out = {}
    if type(step) == "table" and (step.dungeon or step.elite or (tonumber(step.groupSize) or 1) > 1
        or (type(step.warn) == "string" and step.warn:match("%S"))) then
        out[#out + 1] = { id = "route", conf = HG.CONF.route }
    end
    tries = tonumber(tries) or 0
    if tries > 0 then out[#out + 1] = { id = "record", conf = tries >= 3 and HG.CONF.record or HG.CONF.recordFew } end
    if risk then out[#out + 1] = { id = "quest", conf = HG.CONF.quest } end
    table.sort(out, function(a, b) return a.conf > b.conf end)
    return out, out[1] and out[1].conf or nil
end

-- "route notes, quest data (unverified)". Pure apart from L.
function HG.SourceText(sources)
    local parts = {}
    for _, s in ipairs(sources or {}) do
        local word = E.ConfidenceLabel and E:ConfidenceLabel(s.conf) or ""
        parts[#parts + 1] = (L["%s (%s)"]):format(HG.SOURCE_NAMES[s.id] or s.id, tostring(word):lower())
    end
    return table.concat(parts, ", ")
end

local function Rate30(per30)
    if per30 >= 15 then return "high" end
    if per30 >= 6 then return "medium" end
    return "low"
end
HG.Rate30 = Rate30

-- Sum up rows (one per step, in route order):
-- { idx, map, fight, points, rating, why, sources, conf, elite, group, deaths }.
-- Returns { n, fights, known, unknown, total, per30, rating, high, medium,
--   riskiest (rows, worst first), stretch = { map, from, to, points },
--   half (the step by which half the risk is behind you), coverage,
--   conf (the least sure of the data used), by = { source = steps },
--   elites, groups, deaths }. Pure.
function HG.Tally(rows)
    local s = { n = 0, fights = 0, known = 0, unknown = 0, total = 0, high = 0, medium = 0, riskiest = {},
        by = { route = 0, quest = 0, record = 0 }, elites = 0, groups = 0, deaths = 0 }
    local confs, legs, leg = {}, {}, nil
    for _, r in ipairs(rows or {}) do
        s.n = s.n + 1
        local p = tonumber(r.points) or 0
        s.total = s.total + p
        if r.fight then
            s.fights = s.fights + 1
            if r.sources and #r.sources > 0 then
                s.known = s.known + 1
                confs[#confs + 1] = r.conf
            else
                s.unknown = s.unknown + 1
            end
        end
        for _, src in ipairs(r.sources or {}) do s.by[src.id] = (s.by[src.id] or 0) + 1 end
        if r.rating == "high" then s.high = s.high + 1 elseif r.rating == "medium" then s.medium = s.medium + 1 end
        if r.rating == "high" or r.rating == "medium" then s.riskiest[#s.riskiest + 1] = r end
        if r.elite then s.elites = s.elites + 1 end
        if r.group then s.groups = s.groups + 1 end
        s.deaths = s.deaths + (tonumber(r.deaths) or 0)
        if not leg or leg.map ~= r.map then
            leg = { map = r.map, from = r.idx, to = r.idx, points = 0 }
            legs[#legs + 1] = leg
        end
        leg.to, leg.points = r.idx, leg.points + p
    end
    s.per30 = s.n > 0 and s.total * HG.PER / s.n or 0
    s.rating = Rate30(s.per30)
    s.coverage = s.fights > 0 and s.known / s.fights or 1
    -- 9.0 (9049): too little risk data never reads as low risk. What the data
    -- does document (medium or high) still shows.
    if s.rating == "low" and s.fights > 0 and s.coverage < HG.COVER_MIN then s.rating = "unknown" end
    s.conf = (#confs > 0 and E.CombineConfidence) and E:CombineConfidence(unpack(confs)) or nil
    table.sort(s.riskiest, function(a, b)
        if (a.points or 0) ~= (b.points or 0) then return (a.points or 0) > (b.points or 0) end
        return (a.idx or 0) < (b.idx or 0)
    end)
    for _, g in ipairs(legs) do
        if g.points > 0 and (not s.stretch or g.points > s.stretch.points) then s.stretch = g end
    end
    if s.total > 0 then
        local run = 0
        for _, r in ipairs(rows) do
            run = run + (tonumber(r.points) or 0)
            if run >= s.total / 2 then s.half = r.idx; break end
        end
    end
    return s
end

-- Which of two tallies is safer: "a", "b", "same", or nil when the data
-- doesn't cover both well enough to say. Pure.
function HG.Safer(a, b)
    if not (a and b) or a.coverage < HG.COVER_MIN or b.coverage < HG.COVER_MIN then return nil end
    if a.per30 <= b.per30 * HG.SAFER and a.high <= b.high then return "a" end
    if b.per30 <= a.per30 * HG.SAFER and b.high <= a.high then return "b" end
    return "same"
end

-- What a risky step calls for. Pure.
HG.NEEDS = {
    medium = { "heal", "food", "repair", "level" },
    high = { "potion", "bandage", "food", "hearth", "escape", "repair", "level" },
}

-- What's missing from kit for a rating. kit = { potions, bandages, food (counts),
-- hearth, escape (true/false), durability (0-1), questLevel, level }; a nil
-- part is unknown and never counted as missing. Returns missing
-- { { id, text } } and unknown { ids }. Pure apart from L.
-- rules: the preparation rules to use (HG.Rules); the ones you picked when nil.
function HG.Deficits(kit, rating, rules)
    kit = kit or {}
    rules = rules or HG.ActiveRules()
    local lowGear, levelGap = rules.lowGear or HG.LOW_GEAR, rules.levelGap or HG.LEVEL_GAP
    local missing, unknown = {}, {}
    local function Miss(id, text) missing[#missing + 1] = { id = id, text = text } end
    for _, need in ipairs(rules[rating or ""] or {}) do
        if need == "heal" then
            if kit.potions == nil and kit.bandages == nil then unknown[#unknown + 1] = need
            elseif (kit.potions or 0) + (kit.bandages or 0) == 0 then Miss(need, L["potions or bandages"]) end
        elseif need == "potion" or need == "bandage" or need == "food" then
            local have = kit[need == "potion" and "potions" or need == "bandage" and "bandages" or "food"]
            if have == nil then unknown[#unknown + 1] = need
            elseif have == 0 then
                Miss(need, need == "potion" and L["potions"] or need == "bandage" and L["bandages"] or L["food to rest with"])
            end
        elseif need == "hearth" or need == "escape" then
            local v = kit[need]
            if v == nil then unknown[#unknown + 1] = need
            elseif v == false then Miss(need, need == "hearth" and L["a Hearthstone ready"] or L["a class escape ready"]) end
        elseif need == "repair" then
            if kit.durability == nil then unknown[#unknown + 1] = need
            elseif kit.durability < lowGear then Miss(need, (L["repairs (gear at %d%%)"]):format(Pct(kit.durability))) end
        elseif need == "level" then
            if kit.questLevel and kit.level and kit.questLevel - kit.level >= levelGap then
                Miss(need, (L["levels (a level %d quest; you're %d)"]):format(kit.questLevel, kit.level))
            end
        end
    end
    return missing, unknown
end

-- Chains from starts through opens(q) -> { ids } that reach a quest where
-- hazard(q) gives reasons. Each target once, by the shortest way from the
-- first start that reaches it: { { start, target, path = { ids }, why } }.
-- done(q) -> true skips a quest already done. Pure.
function HG.Chains(starts, opens, hazard, depth, maxNodes, done)
    depth, maxNodes = depth or HG.CHAIN_DEPTH, maxNodes or HG.CHAIN_NODES
    local out, targets = {}, {}
    for _, s in ipairs(starts or {}) do
        s = tonumber(s)
        if s then
            local parent, seen, n = {}, { [s] = true }, 1
            local frontier = { s }
            for _ = 1, depth do
                local nextList = {}
                for _, q in ipairs(frontier) do
                    for _, o in ipairs(opens(q) or {}) do
                        o = tonumber(o)
                        if o and not seen[o] and n < maxNodes and not (done and done(o)) then
                            seen[o], parent[o], n = true, q, n + 1
                            nextList[#nextList + 1] = o
                            local why = not targets[o] and hazard(o) or nil
                            if type(why) == "table" and #why > 0 then
                                targets[o] = true
                                local path, at = { o }, q
                                while at do table.insert(path, 1, at); at = parent[at] end
                                out[#out + 1] = { start = s, target = o, path = path, why = why }
                            end
                        end
                    end
                end
                frontier = nextList
                if #frontier == 0 then break end
            end
        end
    end
    return out
end

-- Split a list into what the lock keeps and what it leaves out.
-- judge(o) -> keep, why. Pure.
function HG.Filter(list, judge)
    local kept, left = {}, {}
    for _, o in ipairs(list or {}) do
        local ok, keep, why = pcall(judge, o)
        -- 9.0 (9049): an idea that can't be judged is left out, not kept as safe.
        if not ok or keep == false then
            o.lockWhy = ok and why or L["no risk data"]
            left[#left + 1] = o
        else
            kept[#kept + 1] = o
        end
    end
    return kept, left
end

---------------------------------------------------------------------------
-- Reading a route
---------------------------------------------------------------------------
local function Map(m)
    m = tonumber(m)
    local info = m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and P(info.name) or (m and ("#" .. m)) or L["somewhere unknown"]
end
HG.MapName = Map

local function QuestTitle(q) return q and E.QuestTitle and E:QuestTitle(q) or ("#" .. tostring(q)) end

-- One step's row for HG.Tally.
function HG:Row(i, step)
    local row = { idx = i, map = tonumber(step.zoneMapId), fight = HG.IsFight(step), points = 0, rating = "low", why = {} }
    local SD, DE = E.StepDanger, E.DangerEvidence
    local risk
    if SD and SD.Rate then
        local ok, rating, points, why = pcall(SD.Rate, SD, step)
        if ok then row.rating, row.points, row.why = rating or "low", tonumber(points) or 0, why or {} end
        risk = SD.Risk and SD:Risk(step) or nil
    end
    local rec = DE and DE.StepRecord and E:GetSetting("learnDanger") ~= false and DE:StepRecord(step) or nil
    local tries = rec and DE.Tries(rec) or 0
    row.sources, row.conf = HG.Sources(step, risk, tries)
    -- 9.0 (9049): a fight nothing documents is unknown, not low.
    if row.fight and #row.sources == 0 and row.rating == "low" then row.rating = "unknown" end
    row.elite = step.elite == true or (risk and risk.elite) and true or false
    row.group = step.dungeon ~= nil or (tonumber(step.groupSize) or 1) > 1
    row.deaths = rec and ((rec.deaths or 0) + (rec.close or 0)) or 0
    return row
end

-- Rows for the steps of a route that apply to you, from `from`, at most max.
function HG:Rows(guide, from, max)
    local rows = {}
    if not (guide and guide.steps) then return rows end
    max = max or HG.JOURNEY_MAX
    for i = math.max(1, from or 1), #guide.steps do
        local s = guide.steps[i]
        if type(s) == "table" and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) then
            rows[#rows + 1] = self:Row(i, s)
            if #rows >= max then break end
        end
    end
    return rows
end

HG.cache = {}
function HG:Forget() self.cache = {}; self.lines = {} end

-- The tally for a route from a step (kept a little while).
function HG:Journey(guide, from, max)
    if not guide then return nil end
    local key = tostring(guide.id) .. ":" .. tostring(from or 1) .. ":" .. tostring(max or HG.JOURNEY_MAX)
    local c = self.cache[key]
    if c and Now() - c.at < HG.CACHE then return c.sum end
    local sum = HG.Tally(self:Rows(guide, from, max))
    self.cache[key] = { at = Now(), sum = sum }
    return sum
end

local function StepName(guide, i)
    local s = guide.steps[i]
    if not s then return "?" end
    local text = E.GetStepNote and E:GetStepNote(s, guide, i) or s.note
    if (not text or text == "") and s.questId then text = QuestTitle(s.questId) end
    text = tostring(text or s.action or "?"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if #text > 60 then text = text:sub(1, 57) .. "..." end
    return text
end

-- The lines for a whole journey (8051).
function HG.JourneyLines(sum, guide, steps)
    local lines = {}
    lines[#lines + 1] = (steps and L["Risk over the next %d steps: %s, %d points (%d per 30 steps)."]
        or L["Risk over the whole way ahead (%d steps): %s, %d points (%d per 30 steps)."]):format(
        sum.n, RATING[sum.rating] or sum.rating, math.floor(sum.total + 0.5), math.floor(sum.per30 + 0.5))
    lines[#lines + 1] = (L["%d high-danger steps and %d medium."]):format(sum.high, sum.medium)
    if sum.stretch then
        lines[#lines + 1] = (L["Riskiest stretch: %s, steps %d to %d (%d points)."]):format(Map(sum.stretch.map),
            sum.stretch.from, sum.stretch.to, math.floor(sum.stretch.points + 0.5))
    end
    if sum.half then lines[#lines + 1] = (L["Half the risk is behind you by step %d."]):format(sum.half) end
    for i = 1, math.min(3, #sum.riskiest) do
        local r = sum.riskiest[i]
        local why = #r.why > 0 and (" (" .. table.concat(r.why, ", ") .. ")") or ""
        lines[#lines + 1] = "  " .. (L["Step %d, %s: %s%s. From: %s."]):format(r.idx, guide and StepName(guide, r.idx) or "",
            RATING[r.rating] or r.rating, why, #r.sources > 0 and HG.SourceText(r.sources) or L["no risk data"])
    end
    lines[#lines + 1] = (L["Based on route notes on %d steps, quest data on %d and your own record on %d. How sure: %s."]):format(
        sum.by.route or 0, sum.by.quest or 0, sum.by.record or 0,
        sum.conf and E.ConfidenceLabel and tostring(E:ConfidenceLabel(sum.conf)):lower() or L["unknown"])
    if sum.unknown > 0 then
        lines[#lines + 1] = (L["%d of %d fighting steps have no risk data: no data doesn't mean safe."]):format(sum.unknown, sum.fights)
    end
    return lines
end

function HG:ShowJourney(rest)
    local _, idx, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is active."]) end
    local n = tonumber((rest or ""):match("(%d+)"))
    local sum = self:Journey(guide, idx, n)
    if not sum or sum.n == 0 then return Say(L["Nothing left on this route."]) end
    local lines = HG.JourneyLines(sum, guide, n)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

---------------------------------------------------------------------------
-- Route comparison (8054)
---------------------------------------------------------------------------
local function StartOf(guide)
    local active = E.GetActiveGuide and E:GetActiveGuide()
    if active and guide and active.id == guide.id then
        local _, idx = E:GetActiveStep()
        return idx or 1
    end
    return 1
end

function HG.CompareLine(name, s)
    return (L["%s: risk %s (%d per 30 steps), %d high and %d medium; elites on %d steps, %d group or dungeon steps; %d deaths and close calls of yours on its quests; risk data on %d%% of its fights."]):format(
        name, RATING[s.rating] or s.rating, math.floor(s.per30 + 0.5), s.high, s.medium, s.elites, s.groups, s.deaths, Pct(s.coverage))
end

function HG:Compare(a, b)
    local sa = self:Journey(a, StartOf(a))
    local sb = self:Journey(b, StartOf(b))
    local na, nb = tostring(a.title or a.id), tostring(b.title or b.id)
    local lines = { HG.CompareLine(na, sa), HG.CompareLine(nb, sb) }
    local safer = HG.Safer(sa, sb)
    if safer == "a" or safer == "b" then
        lines[#lines + 1] = (L["Safer by the documented and recorded data: %s."]):format(safer == "a" and na or nb)
    elseif safer == "same" then
        lines[#lines + 1] = L["About as risky as each other by the data there is."]
    else
        lines[#lines + 1] = L["Too little risk data on one of them to call either safer."]
    end
    return lines, sa, sb, safer
end

function HG:CompareCommand(rest)
    local RC = E.RouteCompare
    rest = tostring(rest or "")
    if not (RC and RC.Find) then return Say(L["Route comparison isn't loaded."]) end
    local first, second = rest:match("^(.-)%s*,%s*(.+)$")
    local a, b
    if first then a, b = RC:Find(first), RC:Find(second)
    else a, b = E:GetActiveGuide(), RC:Find(rest) end
    if not a or not b then return Say(L["Name a route to compare with yours, or two with a comma: /ag risk compare westfall, barrens"]) end
    local lines = self:Compare(a, b)
    Say(L["Danger on each route, from what's documented or recorded:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

-- A danger line in /ag compare's columns.
local RCmp = E.RouteCompare
if RCmp and RCmp.Lines and not RCmp.guardianHooked then
    RCmp.guardianHooked = true
    local base = RCmp.Lines
    function RCmp.Lines(guide, speed)
        local lines, st = base(guide, speed)
        local ok, s = pcall(HG.Journey, HG, guide, 1)
        if ok and s and type(lines) == "table" then
            table.insert(lines, math.min(#lines + 1, 6), (L["Danger: %s, %d high-danger steps; risk data on %d%% of its fights"]):format(
                RATING[s.rating] or s.rating, s.high, Pct(s.coverage)))
        end
        return lines, st
    end
end

---------------------------------------------------------------------------
-- Preparation (8055)
---------------------------------------------------------------------------
function HG:Kit(step)
    local HR, HS = E.HardcoreReadiness, E.HardcoreStyle
    local kit = { level = Level() }
    if HR and HR.BagKit then
        local ok, bag = pcall(HR.BagKit, HR)
        if ok and bag then kit.potions, kit.bandages, kit.food = bag.potions, bag.bandages, bag.food end
    end
    if HR and HR.Hearth then
        local ok, hs = pcall(HR.Hearth, HR)
        if ok then kit.hearth = hs == 0 end
    end
    local EH = E.EscapeHints
    if HR and HR.EscapeItems and EH and EH.List and EH:List() then
        local ok, items = pcall(HR.EscapeItems, HR, step)
        for _, it in ipairs(ok and items or {}) do if it.id == "escapes" then kit.escape = it.ok end end
    end
    if HS and HS.Durability then kit.durability = HS.Durability() end
    if type(step) == "table" and step.questId and E.QuestLevel then kit.questLevel = E:QuestLevel(step.questId) end
    return kit
end

-- The risky fighting steps ahead (after the one you're on): { { idx, step, rating, why } }.
function HG:RiskyAhead(guide, idx, look, max)
    local out = {}
    if not (guide and guide.steps) then return out end
    local seen = 0
    for i = (idx or 1) + 1, #guide.steps do
        local s = guide.steps[i]
        if type(s) == "table" and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) then
            seen = seen + 1
            if HG.IsFight(s) then
                local r = self:Row(i, s)
                if r.rating == "high" or r.rating == "medium" then
                    out[#out + 1] = { idx = i, step = s, rating = r.rating, why = r.why, ahead = seen }
                    if #out >= (max or 1) then break end
                end
            end
            if seen >= (look or HG.PREP_LOOK) then break end
        end
    end
    return out
end

function HG:ShowPrep()
    local _, idx, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is active."]) end
    local list = self:RiskyAhead(guide, (idx or 1) - 1, HG.PREP_LOOK * 3, HG.PREP_SHOW)
    if #list == 0 then return Say(L["No risky steps documented in the next stretch (the data isn't complete)."]) end
    Say(L["What the risky steps ahead call for:"])
    for _, r in ipairs(list) do
        local missing = HG.Deficits(self:Kit(r.step), r.rating)
        local why = #r.why > 0 and (" (" .. table.concat(r.why, ", ") .. ")") or ""
        AetherGuide.Out("  " .. (L["Step %d, %s: %s%s."]):format(r.idx, StepName(guide, r.idx), RATING[r.rating], why))
        if #missing == 0 then
            AetherGuide.Out("    " .. L["You have what it calls for."])
        else
            local names = {}
            for _, m in ipairs(missing) do names[#names + 1] = m.text end
            AetherGuide.Out("    " .. (L["Missing: %s."]):format(table.concat(names, ", ")))
        end
    end
    AetherGuide.Out("  " .. L["/ag escapeprep checks your escape kit; /ag shop lists what to buy."])
end

HG.lines = {}
local function Cached(key, fn)
    local c = HG.lines[key]
    if c and Now() - c.at < 10 then return c.text or nil end
    local ok, text = pcall(fn)
    text = ok and text or nil
    HG.lines[key] = { at = Now(), text = text or false }
    return text
end

if E.RegisterNoteLine then
    E:RegisterNoteLine("guardianPrep", function(step, guide, idx)
        if not E:HardcoreOnly("guardianPrep") or type(step) ~= "table" or step.virtual then return nil end
        return Cached("prep:" .. tostring(step), function()
            local cur, i, g = E:GetActiveStep()
            if cur ~= step or not g then return nil end
            local r = HG:RiskyAhead(g, i, HG.PREP_LOOK, 1)[1]
            if not r then return nil end
            local missing = HG.Deficits(HG:Kit(r.step), r.rating)
            if #missing == 0 then return nil end
            local names = {}
            for _, m in ipairs(missing) do names[#names + 1] = m.text end
            return E:ThemeText("|cffffcc66") .. (L["Risky step %d steps ahead (%s): you have no %s. /ag risk prep"]):format(
                r.ahead, RATING[r.rating], table.concat(names, ", ")) .. "|r"
        end)
    end, 21)
end

-- It warns of danger: it gets through focus mode on a Hardcore character.
if type(E.CRITICAL_NOTE_LINES) == "table" then E.CRITICAL_NOTE_LINES.guardianPrep = true end

---------------------------------------------------------------------------
-- Dangerous quest chains (8056)
---------------------------------------------------------------------------
local stepsOf = setmetatable({}, { __mode = "k" })
local function StepsOf(guide)
    if not guide then return {} end
    local c = stepsOf[guide]
    if c and c.n == #guide.steps then return c.map end
    local map = {}
    for i, s in ipairs(guide.steps) do
        local q = tonumber(s.questId)
        if q then map[q] = map[q] or {}; table.insert(map[q], i) end
    end
    stepsOf[guide] = { n = #guide.steps, map = map }
    return map
end

-- Why a quest is a hard fight, from the route, the quest data and your record: { reasons }.
function HG:QuestHazard(q, guide)
    q = tonumber(q)
    if not q then return nil end
    local why = {}
    local function Add(text) for _, w in ipairs(why) do if w == text then return end end why[#why + 1] = text end
    for _, i in ipairs(StepsOf(guide)[q] or {}) do
        local s = guide.steps[i]
        local group = tonumber(s.groupSize) or 1
        if group > 1 then Add((L["meant for %d players"]):format(group)) end
        if s.dungeon then Add((L["in %s"]):format(tostring(s.dungeon))) end
        if s.elite then Add(L["elite monsters (route notes)"]) end
    end
    local R, G = E.ReferenceWorld, E.Guidance
    if R and R.Risk and not (G and G.InCombat and G.InCombat() and not R.risks) then
        local ok, r = pcall(R.Risk, R, q)
        if ok and r and r.elite then Add(L["possible elite monsters (quest data, unverified)"]) end
    end
    local DE = E.DangerEvidence
    if DE and DE.Stats and E:GetSetting("learnDanger") ~= false then
        local rec = DE:Stats().quests[DE.Key(q)]
        if rec and (rec.deaths or 0) > 0 then Add((L["%d deaths of your characters recorded"]):format(rec.deaths)) end
    end
    return why
end

function HG:ChainsAhead(guide, idx, starts)
    local QG = E.QuestGraph
    if not (QG and QG.Look and guide) then return {} end
    if not starts then
        starts = {}
        local seen = 0
        for i = idx or 1, #guide.steps do
            local s = guide.steps[i]
            if type(s) == "table" and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) then
                seen = seen + 1
                if s.action == "ACCEPT" and tonumber(s.questId) then starts[#starts + 1] = tonumber(s.questId) end
                if seen >= HG.CHAIN_LOOK then break end
            end
        end
    end
    local ok, look = pcall(QG.Look, QG, guide)
    if not ok or not look then return {} end
    local done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
    return HG.Chains(starts, look.opens, function(q) return self:QuestHazard(q, guide) end, HG.CHAIN_DEPTH, HG.CHAIN_NODES, done)
end

function HG.ChainText(c, guide)
    local names = {}
    for _, q in ipairs(c.path) do names[#names + 1] = QuestTitle(q) end
    local on = StepsOf(guide)[c.target]
    local where = on and (L["your route takes it at step %d"]):format(on[1]) or L["your route stops before it"]
    return (L["%s: ends in %s (%s); %s."]):format(table.concat(names, " > "), QuestTitle(c.target), table.concat(c.why, ", "), where)
end

function HG:ShowChains()
    local _, idx, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is active."]) end
    local list = self:ChainsAhead(guide, idx)
    if #list == 0 then return Say(L["No quest ahead leads to a documented hard fight (the data isn't complete)."]) end
    Say(L["Quests ahead that lead to hard fights:"])
    for i = 1, math.min(HG.CHAIN_SHOW, #list) do AetherGuide.Out(("  %d. %s"):format(i, HG.ChainText(list[i], guide))) end
    AetherGuide.Out("  " .. L["Taking the first quest doesn't commit you: you can stop before the hard one."])
end

if E.RegisterNoteLine then
    E:RegisterNoteLine("guardianChains", function(step)
        if not E:HardcoreOnly("guardianChains") or type(step) ~= "table" or step.action ~= "ACCEPT" or not tonumber(step.questId) then return nil end
        return Cached("chain:" .. tostring(step), function()
            local guide = E:GetActiveGuide()
            if not guide then return nil end
            local c = HG:ChainsAhead(guide, nil, { tonumber(step.questId) })[1]
            if not c then return nil end
            return E:ThemeText("|cffffcc66") .. (L["This quest leads to %s in %d more (%s). /ag risk chains"]):format(
                QuestTitle(c.target), #c.path - 1, table.concat(c.why, ", ")) .. "|r"
        end)
    end, 22)
end

---------------------------------------------------------------------------
-- Safe picks only (8060)
---------------------------------------------------------------------------
-- Things that aren't fights: no risk data needed.
HG.NO_FIGHT = { handin = true, training = true, town = true, cooldown = true, craft = true, trade = true, sell = true,
    auction = true, vendor = true, talent = true, ability = true, skill = true, rank = true, gear = true, item = true,
    milestone = true, level = true, goal = true, blocker = true, accept = true, swing = true, lean = true, unlock = true,
    mount = true, pet = true, feat = true }
HG.GROUP = { dungeon = true, raid = true, boss = true, preraid = true }

function HG.LockOn() return E:GetSetting("conservativeLock") == true end

-- keep (bool), why (when left out) for one step. Pure apart from HG:Row.
function HG:JudgeStep(step)
    if not HG.IsFight(step) then return true end
    local r = self:Row(step.idx or 0, step)
    if #r.sources == 0 then return false, L["no risk data"] end
    if r.rating == "high" then return false, L["documented as high danger"] end
    return true
end

-- keep, why for a guide: enough of its fights must have risk data, and few high ones.
function HG:JudgeGuide(guide)
    if not (guide and guide.steps) then return false, L["no risk data"] end
    local s = self:Journey(guide, 1, HG.LOCK_LOOK)
    if s.fights == 0 then return true end
    if s.coverage < HG.COVER_MIN then return false, (L["risk data on only %d%% of its fights"]):format(Pct(s.coverage)) end
    if s.rating == "high" then return false, L["documented as high danger"] end
    return true
end

-- keep, why for one of the Director's ideas.
function HG:JudgeIdea(o)
    if type(o) ~= "table" then return true end
    if type(o.riskEvidence) == "table" then
        if not o.riskEvidence.known then return false, L["no risk data"] end
        if o.riskEvidence.rating == "high" then return false, L["documented as high danger"] end
        return true
    end
    local kind = tostring(o.kind or "")
    if HG.NO_FIGHT[kind] then return true end
    if HG.GROUP[kind] then return false, L["group content"] end
    if kind == "route" then
        local step = E:GetActiveStep()
        if type(step) ~= "table" then return false, L["no risk data"] end
        return self:JudgeStep(step)
    end
    if kind == "guide" then
        local id = tostring(o.id or ""):match("^pick:(.+)$")
        return self:JudgeGuide(id and E.GetGuide and E:GetGuide(id) or nil)
    end
    local q = tonumber(o.questId) or (kind == "quest" and tonumber(tostring(o.id or ""):match(":(%d+)$")))
    if q then
        local active = E.GetActiveGuide and E:GetActiveGuide()
        local step = { questId = q, action = "COMPLETE" }
        for _, i in ipairs(active and StepsOf(active)[q] or {}) do
            if HG.IsFight(active.steps[i]) then step = active.steps[i]; break end
        end
        return self:JudgeStep(step)
    end
    return false, L["no risk data"]
end

HG.leftOut = {}
local AD = E.AdventureDirector
if AD and AD.AFTER then
    AD.AFTER[#AD.AFTER + 1] = function(list)
        if not HG.LockOn() then HG.leftOut = {}; return list end
        local kept, left = HG.Filter(list, function(o) return HG:JudgeIdea(o) end)
        HG.leftOut = left
        return kept
    end
end
if AD and AD.EXPLAIN then
    AD.EXPLAIN[#AD.EXPLAIN + 1] = function()
        if HG.LockOn() then return { L["Safe picks only is on: ideas without documented risk are left out (/ag risk lock)."] } end
    end
end

-- The For you picks: the same rule, for this character only (not alts' picks).
local D = E.Dashboard
if D and D.Picks and not D.guardianHooked then
    D.guardianHooked = true
    local base = D.Picks
    function D.Picks(entries, level, opts)
        opts = opts or {}
        if not HG.LockOn() or opts.state ~= nil then return base(entries, level, opts) end
        local max = opts.max or 4
        local wide = {}
        for k, v in pairs(opts) do wide[k] = v end
        wide.max = max * 3
        local picks = base(entries, level, wide)
        local out = {}
        for _, p in ipairs(picks or {}) do
            local e = p.entry or {}
            local keep
            if e.kind == "dungeons" then keep = false
            else
                local ok, k = pcall(HG.JudgeGuide, HG, E.GetGuide and E:GetGuide(e.id) or nil)
                keep = ok and k
            end
            if keep and #out < max then out[#out + 1] = p end
        end
        return out
    end
end

function HG:LockCommand(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("conservativeLock", word == "on")
        if AD and AD.Forget then AD:Forget() end
        return Say(word == "on" and L["Safe picks only: on. Ideas and picks without documented risk are left out."]
            or L["Safe picks only: off."])
    end
    if not HG.LockOn() then return Say(L["Safe picks only is off. /ag risk lock on turns it on."]) end
    if AD and AD.List then pcall(AD.List, AD, nil, true) end
    local left = HG.leftOut or {}
    Say((L["Safe picks only is on: %d ideas left out now."]):format(#left))
    for i = 1, math.min(8, #left) do
        AetherGuide.Out(("  %d. %s: %s."):format(i, tostring(left[i].title or left[i].id), tostring(left[i].lockWhy or L["no risk data"])))
    end
end

---------------------------------------------------------------------------
-- 9.0 work order 24: conservative planning
---------------------------------------------------------------------------
-- 9211 Which stops conservative planning leaves out for want of evidence.
-- rows: HG:Row rows. { fights, insufficient = { rows }, high = { rows } }:
-- a fighting step with no route notes, quest data or record of yours is
-- left out as unknown; one documented as high danger is left out for that.
-- Pure.
function HG.Exclusions(rows)
    local out = { fights = 0, insufficient = {}, high = {} }
    for _, r in ipairs(rows or {}) do
        if r.fight then
            out.fights = out.fights + 1
            if not r.sources or #r.sources == 0 then out.insufficient[#out.insufficient + 1] = r
            elseif r.rating == "high" then out.high[#out.high + 1] = r end
        end
    end
    return out
end

HG.EXCLUDE_SHOW = 8

-- The report's lines. name(idx) -> the step's words; left = the safe
-- picks' left-out ideas (HG.leftOut). Pure apart from L.
function HG.ExclusionLines(x, name, left)
    local lines = {}
    local n = #x.insufficient
    if n == 0 then
        lines[1] = (L["All %d fighting steps ahead have some risk data, so none is left out for want of it. Some data isn't proof of safety."]):format(x.fights)
    else
        lines[1] = (L["Conservative planning leaves out %d of %d fighting steps ahead: there isn't enough evidence to judge them."]):format(n, x.fights)
        for i = 1, math.min(n, HG.EXCLUDE_SHOW) do
            local r = x.insufficient[i]
            lines[#lines + 1] = "  " .. (L["Step %d, %s: no route warning, no quest monster data and no record of yours."]):format(
                r.idx or 0, name and name(r.idx) or "?")
        end
        if n > HG.EXCLUDE_SHOW then lines[#lines + 1] = "  " .. (L["%d more."]):format(n - HG.EXCLUDE_SHOW) end
        lines[#lines + 1] = L["Unknown is treated as risky: a route note, quest data or your own record of the fight would let it be judged."]
    end
    if #x.high > 0 then
        lines[#lines + 1] = (L["%d more are left out because they're documented as high danger, not for want of data."]):format(#x.high)
    end
    local unknown = {}
    for _, o in ipairs(left or {}) do
        if o.lockWhy == L["no risk data"] then unknown[#unknown + 1] = tostring(o.title or o.id) end
    end
    if #unknown > 0 then
        lines[#lines + 1] = (L["Safe picks only left out %d ideas for the same reason: %s."]):format(#unknown,
            table.concat(unknown, ", ", 1, math.min(#unknown, 5)))
    end
    return lines
end

function HG:ShowExclusions()
    local _, idx, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is active."]) end
    local x = HG.Exclusions(self:Rows(guide, idx, HG.LOCK_LOOK))
    local lines = HG.ExclusionLines(x, function(i) return StepName(guide, i) end, HG.LockOn() and HG.leftOut or nil)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

-- 9213 What made up a step's risk, factor by factor. factors: from
-- SD.Score's third return { { points, reason, source } }; rec: the danger
-- evidence record or nil; factor: the personal calibration (1 when off).
-- { rows = { { points, text, source } }, shipped, total, rating, evidence =
-- { weight, points } or nil, factor }. Pure.
function HG.Breakdown(factors, rec, factor)
    local out = { rows = {}, shipped = 0, factor = tonumber(factor) or 1 }
    for _, f in ipairs(factors or {}) do
        out.rows[#out.rows + 1] = { points = f.points, text = f.reason, source = f.source }
        out.shipped = out.shipped + (tonumber(f.points) or 0)
    end
    local total = out.shipped
    local DE = E.DangerEvidence
    if rec and DE and DE.Tries(rec) > 0 then
        local blended, w = DE.Blend(total, rec)
        out.evidence = { weight = w, points = DE.EvidencePoints(rec), deaths = rec.deaths or 0, close = rec.close or 0, tries = DE.Tries(rec) }
        total = blended
    end
    total = total * out.factor
    out.total = total
    local SD = E.StepDanger
    out.rating = SD and SD.Rating and SD.Rating(total) or Rate30(total)
    return out
end

HG.FACTOR_SOURCE = { route = L["route notes"], quest = L["quest data"], record = L["your own record"], check = L["another check"] }

function HG.BreakdownLines(b, idx)
    local lines = {}
    lines[1] = (L["Step %d: %s, %.1f points, from what's documented:"]):format(idx or 0, RATING[b.rating] or b.rating, b.total)
    if #b.rows == 0 and not b.evidence then
        lines[#lines + 1] = "  " .. L["No documented factor: the risk isn't known."]
    end
    for _, r in ipairs(b.rows) do
        lines[#lines + 1] = "  " .. (L["+%d %s (%s)"]):format(r.points or 0, tostring(r.text or "?"), HG.FACTOR_SOURCE[r.source] or HG.FACTOR_SOURCE.check)
    end
    if b.evidence then
        lines[#lines + 1] = "  " .. (L["Your own record: %d deaths and %d close calls in %d tries, weighing %d%% of the score."]):format(
            b.evidence.deaths, b.evidence.close, b.evidence.tries, Pct(b.evidence.weight))
    end
    if b.factor ~= 1 then
        lines[#lines + 1] = "  " .. (L["Times %.2f from your personal danger (/ag mydanger)."]):format(b.factor)
    end
    lines[#lines + 1] = L["Only documented factors count. Anything not listed isn't known, so a low score doesn't mean safe."]
    return lines
end

function HG:StepBreakdown(step)
    local SD, DE, DC = E.StepDanger, E.DangerEvidence, E.DangerCalibration
    if not (SD and SD.Score) then return nil end
    local _, _, factors = SD.Score(step, Level(), SD.Risk and SD:Risk(step) or nil)
    local rec = DE and DE.StepRecord and E:GetSetting("learnDanger") ~= false and DE:StepRecord(step) or nil
    local f = DC and DC.On and DC.On() and DC.factor or 1
    return HG.Breakdown(factors, rec, f)
end

function HG:ShowBreakdown(rest)
    local step, idx, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is active."]) end
    local n = tonumber(tostring(rest or ""):match("(%d+)"))
    if n then step, idx = guide.steps[n], n end
    if type(step) ~= "table" then return Say(L["There's no step with that number."]) end
    local b = self:StepBreakdown(step)
    if not b then return Say(L["The danger score isn't loaded."]) end
    local lines = HG.BreakdownLines(b, idx)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

-- 9217 Preparation rules: what a risky step calls for, from a preset you
-- pick and your own changes. The critical ones (a way out and the level
-- check before a high-danger step) stay whatever the preset, your changes,
-- a settings profile or an imported setting say.
HG.NEED_ORDER = { "heal", "potion", "bandage", "food", "hearth", "escape", "repair", "level" }
HG.NEED_NAMES = { heal = L["potions or bandages"], potion = L["potions"], bandage = L["bandages"], food = L["food to rest with"],
    hearth = L["a Hearthstone ready"], escape = L["a class escape ready"], repair = L["repairs"], level = L["levels"] }
HG.RULE_PRESETS = {
    standard = { medium = { "heal", "food", "repair", "level" },
        high = { "potion", "bandage", "food", "hearth", "escape", "repair", "level" }, lowGear = 0.3, levelGap = 3 },
    conservative = { medium = { "heal", "food", "hearth", "repair", "level" },
        high = { "potion", "bandage", "food", "hearth", "escape", "repair", "level" }, lowGear = 0.5, levelGap = 2 },
}
HG.CRITICAL_NEEDS = { high = { hearth = true, escape = true, level = true } }
HG.MAX_EDITS = 16

E:RegisterSetting({ key = "guardianRulePreset", section = "safety", default = "standard",
    choices = { { value = "standard", label = L["Standard"] }, { value = "conservative", label = L["Conservative"] } },
    label = L["Preparation rules"],
    tooltip = L["What a risky step calls for before you go. Conservative asks for more and warns about worn gear and level gaps sooner. /ag risk rules changes single rules; the critical ones always stay."] })

-- Rules from a preset and your edits ({ { op = "+"|"-", rating, need } }):
-- { medium = { needs }, high = { needs }, lowGear, levelGap, preset, kept =
-- { "rating:need" the edits couldn't take away } }. Pure.
function HG.Rules(preset, edits)
    local base = HG.RULE_PRESETS[preset or ""] or HG.RULE_PRESETS.standard
    local out = { preset = HG.RULE_PRESETS[preset or ""] and preset or "standard", lowGear = base.lowGear, levelGap = base.levelGap, kept = {} }
    for _, rating in ipairs({ "medium", "high" }) do
        local set = {}
        for _, n in ipairs(base[rating]) do set[n] = true end
        for _, e in ipairs(edits or {}) do
            if type(e) == "table" and e.rating == rating and HG.NEED_NAMES[e.need] then
                if e.op == "+" then set[e.need] = true
                elseif e.op == "-" then
                    if HG.CRITICAL_NEEDS[rating] and HG.CRITICAL_NEEDS[rating][e.need] then out.kept[#out.kept + 1] = rating .. ":" .. e.need
                    else set[e.need] = nil end
                end
            end
        end
        for n in pairs(HG.CRITICAL_NEEDS[rating] or {}) do set[n] = true end
        local list = {}
        for _, n in ipairs(HG.NEED_ORDER) do if set[n] then list[#list + 1] = n end end
        out[rating] = list
    end
    return out
end

local function RuleStore()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.hcPrepRules) ~= "table" then AetherGuideDB.hcPrepRules = {} end
    return AetherGuideDB.hcPrepRules
end
HG.RuleStore = RuleStore

function HG.ActiveRules()
    local edits = type(AetherGuideDB) == "table" and type(AetherGuideDB.hcPrepRules) == "table" and AetherGuideDB.hcPrepRules or nil
    return HG.Rules(E.GetSetting and E:GetSetting("guardianRulePreset") or "standard", edits)
end

-- Add an edit (the same rating and need replaces the older one). Returns
-- true, or nil and why ("need", "rating", "critical", "full"). Pure on list.
function HG.EditRule(list, op, rating, need)
    if rating ~= "medium" and rating ~= "high" then return nil, "rating" end
    if not HG.NEED_NAMES[need or ""] then return nil, "need" end
    if op == "-" and HG.CRITICAL_NEEDS[rating] and HG.CRITICAL_NEEDS[rating][need] then return nil, "critical" end
    for i = #list, 1, -1 do
        if type(list[i]) == "table" and list[i].rating == rating and list[i].need == need then table.remove(list, i) end
    end
    if #list >= HG.MAX_EDITS then return nil, "full" end
    list[#list + 1] = { op = op, rating = rating, need = need }
    return true
end

function HG.RulesLines(r)
    local function Names(list)
        local t = {}
        for _, n in ipairs(list) do t[#t + 1] = HG.NEED_NAMES[n] .. ((HG.CRITICAL_NEEDS.high[n] and list == r.high) and (" " .. L["(critical)"]) or "") end
        return table.concat(t, ", ")
    end
    return {
        (L["Preparation rules: %s."]):format(r.preset == "conservative" and L["Conservative"] or L["Standard"]),
        (L["Medium danger calls for: %s."]):format(Names(r.medium)),
        (L["High danger calls for: %s."]):format(Names(r.high)),
        (L["Repairs when gear is under %d%%; levels when a quest is %d or more over yours."]):format(Pct(r.lowGear), r.levelGap),
        L["The critical rules stay with every preset, profile and imported setting."],
    }
end

local RULE_WORDS = { potions = "potion", bandages = "bandage", hearthstone = "hearth", repairs = "repair", levels = "level", heals = "heal" }

function HG:RulesCommand(rest)
    local word, rating, need = tostring(rest or ""):lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)")
    if word == "standard" or word == "conservative" then
        E:SetSetting("guardianRulePreset", word)
        self.lines = {}
        Say((L["Preparation rules: %s."]):format(word == "conservative" and L["Conservative"] or L["Standard"]))
    elseif word == "add" or word == "remove" then
        need = RULE_WORDS[need] or need
        local ok, why = HG.EditRule(RuleStore(), word == "add" and "+" or "-", rating, need)
        if not ok then
            if why == "critical" then return Say((L["%s stays for high danger: it's a critical rule."]):format(HG.NEED_NAMES[need])) end
            if why == "full" then return Say((L["That's %d changes already: /ag risk rules reset starts again."]):format(HG.MAX_EDITS)) end
            return Say(L["Use /ag risk rules add|remove medium|high <potion, bandage, heal, food, hearth, escape, repair or level>."])
        end
        self.lines = {}
    elseif word == "reset" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.hcPrepRules = nil end
        self.lines = {}
        Say(L["Your changes to the preparation rules are gone; the preset stays."])
    end
    local lines = HG.RulesLines(HG.ActiveRules())
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

-- 9220 Safety evidence a route revision drops. The evidence of a guide:
-- { [stable step id] = "wedgv" letters }: w a route warning, e elite, d a
-- dungeon, g a group size, v the authors checked the step in the game
-- (only kept with one of the others). Pure apart from the step ids.
HG.SAFETY_GUIDES = 40      -- guides whose safety evidence is kept
HG.SAFETY_LOST_SHOW = 20   -- lost entries kept for /ag risk downgrade
HG.SAFETY_KIND = { w = L["a route warning"], e = L["an elite flag"], d = L["a dungeon"], g = L["a group size"],
    v = L["a check in the game"] }

function HG.SafetyEvidence(guide, stepId)
    local out = {}
    local GR = E.GuideReliability
    stepId = stepId or (GR and GR.StepId and function(g, i) return GR.StepId(g, i) end) or function(_, i) return "#" .. i end
    for i, s in ipairs(type(guide) == "table" and guide.steps or {}) do
        if type(s) == "table" then
            local t = ""
            if type(s.warn) == "string" and s.warn:match("%S") then t = t .. "w" end
            if s.elite then t = t .. "e" end
            if s.dungeon then t = t .. "d" end
            if (tonumber(s.groupSize) or 1) > 1 then t = t .. "g" end
            if t ~= "" and s.verified == true then t = t .. "v" end
            local id = t ~= "" and stepId(guide, i)
            if id then out[id] = t end
        end
    end
    return out
end

-- What the new evidence lacks: { { id, lost = { letters }, gone = true when
-- the step itself is gone } }, sorted by id. Pure.
function HG.Downgrade(old, new)
    local out = {}
    for id, t in pairs(old or {}) do
        local now = new and new[id] or nil
        local lost = {}
        for c in tostring(t):gmatch(".") do
            if not (now and now:find(c, 1, true)) then lost[#lost + 1] = c end
        end
        if #lost > 0 then out[#out + 1] = { id = id, lost = lost, gone = now == nil or nil } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function GuideVersion(guide)
    local GR = E.GuideReliability
    local p = GR and GR.PackOf and GR.PackOf(guide)
    return tostring((p and p.version) or guide.version or "?")
end

function HG:SafetyStore()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.hcGuideSafety) ~= "table" then AetherGuideDB.hcGuideSafety = {} end
    return AetherGuideDB.hcGuideSafety
end

-- Compare a guide with what was kept from it; keep the new evidence.
-- Returns the lost entries when the version changed and something was lost.
function HG:CheckDowngrade(guide, version, now)
    if type(guide) ~= "table" or not guide.id then return nil end
    local store = self:SafetyStore()
    version = version or GuideVersion(guide)
    local new = HG.SafetyEvidence(guide)
    local old = store[guide.id]
    local lost
    if type(old) == "table" and old.v ~= version and type(old.s) == "table" then
        lost = HG.Downgrade(old.s, new)
        if #lost == 0 then lost = nil end
    end
    local keepLost = lost or (type(old) == "table" and old.v == version and old.lost) or nil
    if keepLost and #keepLost > HG.SAFETY_LOST_SHOW then
        local cut = {}
        for i = 1, HG.SAFETY_LOST_SHOW do cut[i] = keepLost[i] end
        keepLost = cut
    end
    store[guide.id] = { v = version, s = new, at = now or (time and time()) or 0, lost = keepLost,
        from = lost and type(old) == "table" and old.v or (type(old) == "table" and old.from) or nil }
    local n, oldest, oldestAt = 0, nil, math.huge
    for id, r in pairs(store) do
        n = n + 1
        local at = type(r) == "table" and tonumber(r.at) or 0
        if at < oldestAt and id ~= guide.id then oldest, oldestAt = id, at end
    end
    if n > HG.SAFETY_GUIDES and oldest then store[oldest] = nil end
    return lost
end

function HG.DowngradeLines(guide, lost, from, to)
    local lines = { (L["%s changed (%s to %s) and lost safety evidence it had on %d steps:"]):format(
        tostring(guide.title or guide.id), tostring(from or "?"), tostring(to or "?"), #lost) }
    local GR = E.GuideReliability
    for i, l in ipairs(lost) do
        if i > 6 then lines[#lines + 1] = (L["%d more."]):format(#lost - 6); break end
        local kinds = {}
        for _, c in ipairs(l.lost) do kinds[#kinds + 1] = HG.SAFETY_KIND[c] or c end
        local at = GR and GR.FindStep and GR.FindStep(guide, l.id)
        local where = at and (L["step %d"]):format(at) or tostring(l.id)
        lines[#lines + 1] = (l.gone and L["%s is gone, with %s"] or L["%s no longer has %s"]):format(where, table.concat(kinds, ", "))
    end
    lines[#lines + 1] = L["Treat those steps as unknown until checked again."]
    return lines
end

HG.checked = {}
function HG:OnGuide(guide)
    if type(guide) ~= "table" or not guide.id or HG.checked[guide.id] then return end
    if not (Hardcore() or HG.LockOn()) then return end
    HG.checked[guide.id] = true
    local store = self:SafetyStore()
    local from = type(store[guide.id]) == "table" and store[guide.id].v or nil
    local lost = self:CheckDowngrade(guide)
    if lost then
        local lines = HG.DowngradeLines(guide, lost, from, GuideVersion(guide))
        if E.PrintCritical then E:PrintCritical(lines[1]) else Say(lines[1]) end
        AetherGuide.Out("  " .. L["/ag risk downgrade lists them."])
    end
end

function HG:ShowDowngrade(rest)
    if tostring(rest or ""):lower():match("^%s*clear") then
        if type(AetherGuideDB) == "table" then AetherGuideDB.hcGuideSafety = nil end
        HG.checked = {}
        return Say(L["Kept safety evidence of guides cleared."])
    end
    local guide = E.GetActiveGuide and E:GetActiveGuide()
    if not guide then return Say(L["No guide is active."]) end
    local r = self:SafetyStore()[guide.id]
    if type(r) ~= "table" or type(r.lost) ~= "table" or #r.lost == 0 then
        return Say(L["This guide hasn't lost safety evidence since you last had it. That isn't proof it's safe."])
    end
    local lines = HG.DowngradeLines(guide, r.lost, r.from, r.v)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

E:RegisterCallback("STEP_CHANGED", function(guide) pcall(HG.OnGuide, HG, guide) end)

---------------------------------------------------------------------------
-- /ag risk sub-commands, and the dashboard's row
---------------------------------------------------------------------------
local HC = E.HardcoreCompanion
if HC then
    HC.SUB = HC.SUB or {}
    HC.SUB.journey = function(rest) HG:ShowJourney(rest) end
    HC.SUB.compare = function(rest) HG:CompareCommand(rest) end
    HC.SUB.prep = function() HG:ShowPrep() end
    HC.SUB.chains = function() HG:ShowChains() end
    HC.SUB.lock = function(rest) HG:LockCommand(rest) end
    HC.SUB.excluded = function() HG:ShowExclusions() end
    HC.SUB.unknown = HC.SUB.excluded
    HC.SUB.why = function(rest) HG:ShowBreakdown(rest) end
    HC.SUB.rules = function(rest) HG:RulesCommand(rest) end
    HC.SUB.downgrade = function(rest) HG:ShowDowngrade(rest) end
end

local function Run(word, rest)
    return function() local c = E.slashCommands and E.slashCommands[word]; if c and c.fn then c.fn(rest or "") end end
end
HG.Run = Run

-- The home row's chips (Hardcore characters, or with safe picks on).
HG.ITEMS = {}   -- other parts add chips: fn() -> chip or nil
function HG.Items()
    local out = {}
    if not (Hardcore() or HG.LockOn()) then return out end
    local _, idx, guide = E:GetActiveStep()
    if guide then
        local ok, s = pcall(HG.Journey, HG, guide, idx)
        if ok and s and s.n > 0 then
            out[#out + 1] = { text = (L["Journey risk: %s"]):format(RATING[s.rating] or s.rating), click = Run("risk", "journey"),
                tip = function() return L["Risk over the whole way ahead"], HG.JourneyLines(s, guide) end }
        end
        local ok2, r = pcall(HG.RiskyAhead, HG, guide, idx, HG.PREP_LOOK, 1)
        local next = ok2 and r and r[1]
        if next then
            local missing = HG.Deficits(HG:Kit(next.step), next.rating)
            if #missing > 0 then
                out[#out + 1] = { text = (L["Prepare: %d missing"]):format(#missing), click = Run("risk", "prep"),
                    tip = function()
                        local lines = {}
                        for _, m in ipairs(missing) do lines[#lines + 1] = m.text end
                        return L["Before the next risky step"], lines
                    end }
            end
        end
    end
    for _, f in ipairs(HG.ITEMS) do
        local ok, chip = pcall(f)
        if ok and type(chip) == "table" then out[#out + 1] = chip end
    end
    if HG.LockOn() then
        out[#out + 1] = { text = L["Safe picks only"], click = Run("risk", "lock"),
            tip = function() return L["Safe picks only"], { L["Ideas and picks without documented risk are left out. /ag risk lock off turns it off."] } end }
    end
    return out
end

if D and D.AddHomeSection then
    D:AddHomeSection({ id = "hardcoreGuardian", order = 87, head = L["Hardcore guardian"], items = HG.Items })
end

E:RegisterCallback("STEP_CHANGED", function() HG.lines = {} end)
E:RegisterCallback("GUIDES_CHANGED", function() HG:Forget() end)
E:OnGameEvent("BAG_UPDATE_DELAYED", "HardcoreGuardian", function() HG.lines = {} end)
E:OnGameEvent("PLAYER_LEVEL_UP", "HardcoreGuardian", function() HG:Forget() end)
