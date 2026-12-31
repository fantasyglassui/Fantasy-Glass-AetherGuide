-- AetherGuide/CampaignContinuity.lua
-- 9.0 work order 18, leveling pacing and campaign continuity (9151-9160).
-- Built on Start anywhere (StartAnywhere.lua), the pace and its logs
-- (Pace.lua, PaceLog.lua), the quest experience forecast (QuestXP.lua), the
-- leveling lab's public sums (LevelingLab.lua), the quest reference
-- (QuestIntel.lua), interruption recovery (Resume.lua), the campaign's
-- nextGuideId links and the path at 60 (EndgamePlan.lua).
--   * 9151 Entry point: joining a route at an unusual level, Start anywhere
--     starts at a step you can actually do (a pickup whose quests needed
--     first are done, or a quest in your log), never in the middle of a chain.
--   * 9152 Outleveled review: before steps under your level are passed by,
--     each quest is checked for what it still opens (/ag start review).
--   * 9153 XP ranges: /ag pace range gives the next hand-ins' experience as
--     a low to high range, with every assumption written out.
--   * 9154 Branch checkpoints: with the setting on, the last hand-in on each
--     path of a route is kept by quest, not by step number, so it still
--     finds its place after the route changes (/ag campaign checkpoints).
--   * 9155 Catch-up plans: /ag campaign bridge, where a route's levels end
--     below where the next part starts, lists quests of those levels from
--     the reference and the time killing monsters would take. You review it;
--     nothing is added to a route.
--   * 9156 Downtime: /ag pace downtime splits the time logged on routes into
--     travel, getting ready, objectives, other steps and time away.
--   * 9157 Resumption briefing: /ag resume brief (and the card after a long
--     break) says what's unfinished and the nearest step you can continue at.
--   * 9158 Pace by band: /ag pace compare sets your sessions side by side by
--     level band, as a share of a level an hour, with how their time went.
--   * 9159 Optional steps: a line under an optional step says why it's in
--     the route (it opens a quest, it's on the way, reputation, a reward).
--   * 9160 Max level: /ag at60 list is a checklist from the last leveling
--     steps to the documented endgame path; tick items by hand.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CC = {}
E.CampaignContinuity = CC

CC.MAX_ABOVE = 3          -- an entry step may expect at most this many levels above you
CC.GREY = 6               -- a quest this many levels under you counts as outleveled (QuestLogTidy's grey)
CC.CHECKPOINTS = 12       -- checkpoints kept per route (one per path)
CC.MAX_ROUTES = 40        -- routes with checkpoints
CC.BRIDGE_QUESTS = 8      -- quests a catch-up plan lists
CC.EST_SPREAD = 0.25      -- an estimated quest's experience may be this much either way
CC.NEAR = 6               -- map percent: an optional step this close to its neighbours is on the way
CC.BRIEF_AHEAD = 40       -- steps the briefing looks ahead
CC.BAND = 10              -- levels in a pace band

E:RegisterSetting({
    key = "branchCheckpoints", section = "other", default = false,
    label = L["Route checkpoints"],
    tooltip = L["Keep the last hand-in on each path of a route by quest, so you can go back to it after the route changes. /ag campaign checkpoints lists them."],
})
E:RegisterSetting({
    key = "optionalValueLabels", section = "quests", default = true,
    label = L["Why optional steps are there"],
    tooltip = L["A line under an optional step that says what it's for: a quest it opens, being on the way, reputation or a reward."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q)
    return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false
end
local function PlayerLevel()
    return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
end
local function Nonnegative(v)
    v = tonumber(v)
    if v and v == v and v >= 0 and v < math.huge then return v end
end
local function Now() return (time and time()) or os.time() end
local function RefPre(q)
    local QI = E.QuestIntel
    local r = QI and QI.Ref and QI.Ref(q)
    return r and r.pre or {}
end

-- The quests a pickup needs first: its own pre and the reference's.
local function PreOf(s)
    local out, seen = {}, {}
    for _, p in ipairs(type(s.pre) == "table" and s.pre or {}) do
        p = tonumber(p)
        if p and not seen[p] then seen[p] = true; out[#out + 1] = p end
    end
    for _, p in ipairs(RefPre(s.questId)) do
        if not seen[p] then seen[p] = true; out[#out + 1] = p end
    end
    return out
end
CC.PreOf = PreOf

---------------------------------------------------------------------------
-- 9151 Level-band route entry selector (pure)
---------------------------------------------------------------------------
-- From step `from`, the first step you can actually do: a pickup you can take
-- (not done, not in your log, every quest it needs first done) or a step for
-- a quest in your log. look = { applies(s, i), done(q), onQuest(q), pre(s),
-- expected(i), level }. Returns idx, passed (mid-chain steps passed by), or
-- nil, why when nothing in reach of your level can be done.
-- Explicit alternative prerequisite groups must not be treated as AND groups.
-- A reference-only prerequisite remains conservative when no authored group exists.
function CC.EntryPrerequisites(s, look)
    if type(s.excl) == "table" then
        for _, q in ipairs(s.excl) do
            if look.done(q) or look.onQuest(q) then return false end
        end
    end
    if look.level and tonumber(s.minLevel) and look.level < tonumber(s.minLevel) then return false end
    if look.available and not look.available(s) then return false end
    local explicit = type(s.pre) == "table" and #s.pre > 0
    local pre = explicit and s.pre or look.pre(s)
    local need = explicit and (tonumber(s.preNeed) or #pre) or #pre
    if need < 0 or need > #pre or need % 1 ~= 0 then return false end
    local have, seen = 0, {}
    for _, p in ipairs(pre) do
        p = tonumber(p)
        if p and not seen[p] then
            seen[p] = true
            if look.done(p) then have = have + 1 end
        end
    end
    return have >= need
end

function CC.EntryPoint(guide, from, look)
    local steps = guide.steps
    local passed = 0
    for i = math.max(1, from), #steps do
        local s = steps[i]
        if look.expected and look.level and look.expected(i) > look.level + CC.MAX_ABOVE then
            return nil, "above"
        end
        local q = tonumber(s.questId)
        if q and look.applies(s, i) then
            if s.action == "ACCEPT" then
                if not look.done(q) and not look.onQuest(q) then
                    if CC.EntryPrerequisites(s, look) then return i, passed end
                    passed = passed + 1
                elseif look.onQuest(q) then
                    return i, passed
                end
            elseif look.onQuest(q) then
                return i, passed
            elseif not look.done(q) then
                passed = passed + 1
            end
        end
    end
    return nil, "end"
end

function CC.EntryLook(guide)
    local SA = E.StartAnywhere
    local exp = SA and SA.ExpectedLevels and SA:ExpectedLevels(guide) or {}
    return {
        applies = function(s, i) return E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) end,
        done = Done, onQuest = OnQuest, pre = PreOf, level = PlayerLevel(),
        available = function(s) return not E.QuestAvailability or E:QuestAvailability(s, guide) == "ok" end,
        expected = function(i) return exp[i] or 0 end,
    }
end

---------------------------------------------------------------------------
-- 9152 Outleveled objective review (pure)
---------------------------------------------------------------------------
-- For each pickup in [from, to) whose quest is CC.GREY or more levels under
-- you: what it still opens. look = { level, questLevel(q), done(q), opens(q)
-- -> reference followers, facts(q), rep(q), routeFollowers(q) -> { q } picked
-- up later on the route }. Returns rows { quest, keep, why = { text } }.
function CC.OutleveledReview(guide, from, to, look)
    local out = {}
    for i = math.max(1, from), math.min(#guide.steps, (to or #guide.steps + 1) - 1) do
        local s = guide.steps[i]
        local q = tonumber(s.questId)
        local ql = q and s.action == "ACCEPT" and look.questLevel(q)
        if ql and ql <= look.level - CC.GREY and not look.done(q) then
            local why = {}
            local follow = look.routeFollowers(q)
            if #follow > 0 then why[#why + 1] = (L["opens %s later on your route"]):format(Title(follow[1])) end
            local open = 0
            for _, x in ipairs(look.opens(q)) do if not look.done(x) then open = open + 1 end end
            if open > 0 and #follow == 0 then why[#why + 1] = (L["opens %d quests in the reference"]):format(open) end
            local f = look.facts and look.facts(q)
            if f and f.nx and not look.done(f.nx) and #follow == 0 then why[#why + 1] = (L["leads on to %s"]):format(Title(f.nx)) end
            local rep = look.rep and look.rep(q)
            if rep and type(rep.r) == "table" and (tonumber(rep.r[2]) or 0) > 0 then why[#why + 1] = L["gives reputation"] end
            out[#out + 1] = { quest = q, idx = i, level = ql, keep = #why > 0, why = why }
        end
    end
    return out
end

function CC.ReviewLine(r)
    if r.keep then return (L["%s (level %d): keep it, it %s."]):format(Title(r.quest), r.level, table.concat(r.why, ", ")) end
    return (L["%s (level %d): safe to skip, it opens nothing we know of."]):format(Title(r.quest), r.level)
end

-- Quests picked up later in this guide or the next parts that need q first.
local function RouteFollowersFn(guide)
    local by = {}
    local g, hops = guide, 0
    while g and hops < 6 do
        for _, s in ipairs(g.steps or {}) do
            if s.action == "ACCEPT" and s.questId then
                for _, p in ipairs(PreOf(s)) do
                    by[p] = by[p] or {}
                    table.insert(by[p], tonumber(s.questId))
                end
            end
        end
        hops = hops + 1
        g = g.nextGuideId and E:GetGuide(g.nextGuideId)
    end
    return function(q) return by[q] or {} end
end

function CC.ReviewLook(guide)
    local QI, QS = E.QuestIntel, E.QuestState
    local QM = E.QuestMastery or {}
    return {
        level = PlayerLevel(), done = Done,
        questLevel = function(q) return E:QuestLevel(q) end,
        opens = function(q) return QI and QI.Opens and QI:Opens(q) or {} end,
        facts = QM.Facts, rep = QS and QS.Rep, routeFollowers = RouteFollowersFn(guide),
    }
end

---------------------------------------------------------------------------
-- 9153 XP uncertainty intervals (pure)
---------------------------------------------------------------------------
-- rows = QuestXP.Forecast rows ({ xp, how }); opts = { level, combatMinutes,
-- killXP, killsAMinute, rested }. Returns { low, high, mid, assumptions }.
function CC.XPInterval(rows, opts)
    opts = opts or {}
    local learned, est, unknown, known, n = 0, 0, 0, 0, 0
    for _, r in ipairs(rows or {}) do
        local xp = type(r) == "table" and Nonnegative(r.xp)
        if not xp then unknown = unknown + 1
        elseif r.how == "learned" then learned = learned + xp; known = known + xp; n = n + 1
        else est = est + xp; known = known + xp; n = n + 1 end
    end
    local low = learned + est * (1 - CC.EST_SPREAD)
    local high = learned + est * (1 + CC.EST_SPREAD)
    local mid = learned + est
    local a = {}
    a[#a + 1] = (L["Quests you've handed in before give what they gave you (%s XP)."]):format(math.floor(learned))
    if est > 0 then
        a[#a + 1] = (L["Estimated quests may give %d%% less or more than quests of their level gave you."]):format(math.floor(CC.EST_SPREAD * 100 + 0.5))
    end
    if unknown > 0 then
        local avg = n > 0 and known / n or 0
        high = high + unknown * avg
        a[#a + 1] = (L["%d quests have no experience we know of: none at the low end, your average quest each at the high end."]):format(unknown)
    end
    local combat = 0
    local minutes, rested = Nonnegative(opts.combatMinutes) or 0, Nonnegative(opts.rested) or 0
    if minutes > 0 then
        combat = minutes * (Nonnegative(opts.killsAMinute) or 1) * (Nonnegative(opts.killXP) or (5 * (Nonnegative(opts.level) or 1) + 45))
        high = high + combat
        a[#a + 1] = (L["Optional fighting: none at the low end; at the high end %d minutes of same-level kills on the way."]):format(math.floor(minutes))
    else
        a[#a + 1] = L["Monsters killed on the way aren't counted."]
    end
    if rested > 0 and combat > 0 then
        local bonus = math.min(rested, combat)
        high = high + bonus
        a[#a + 1] = (L["Rested XP doubles monster experience only: up to %d more at the high end."]):format(math.floor(bonus))
    elseif rested > 0 then
        a[#a + 1] = L["Rested XP doesn't add to quest experience, so it isn't counted."]
    end
    return { low = math.floor(low), high = math.floor(high), mid = math.floor(mid), assumptions = a }
end

---------------------------------------------------------------------------
-- 9154 Campaign branch checkpoints
---------------------------------------------------------------------------
-- AetherGuideCharDB.campaignCheckpoints[guideId] = { list = { { path, quest,
-- at, level } } }, at most one per path (the route choice option the step
-- belongs to, or "main"), CC.CHECKPOINTS per route, CC.MAX_ROUTES routes.

-- The path a step is on: its route choice, else "main". Pure.
function CC.PathOf(step)
    local c = type(step) == "table" and step.choice
    if type(c) == "table" then return table.concat(c, "/") end
    return c and tostring(c) or "main"
end

-- Record a checkpoint into store (pure on its inputs). Returns the entry.
function CC.Record(store, guideId, step, quest, at, level)
    if not (store and guideId and quest) then return nil end
    local g = store[guideId]
    if type(g) ~= "table" or type(g.list) ~= "table" then g = { list = {} }; store[guideId] = g end
    local path = CC.PathOf(step)
    for i = #g.list, 1, -1 do if g.list[i].path == path then table.remove(g.list, i) end end
    local e = { path = path, quest = tonumber(quest), at = at, level = level,
        stepId = type(step) == "table" and type(step.stepId) == "string" and step.stepId or nil }
    g.list[#g.list + 1] = e
    while #g.list > CC.CHECKPOINTS do table.remove(g.list, 1) end
    g.at = at
    -- Routes over the cap: the one touched longest ago goes.
    local n, oldest, oldestAt = 0, nil, nil
    for id, v in pairs(store) do
        n = n + 1
        local t = type(v) == "table" and tonumber(v.at) or 0
        if not oldestAt or t < oldestAt then oldest, oldestAt = id, t end
    end
    if n > CC.MAX_ROUTES and oldest then store[oldest] = nil end
    return e
end

-- The step a checkpoint stands for now: the step after its hand-in, found by
-- quest (not by number). nil when the route no longer hands that quest in. Pure.
function CC.Resolve(guide, cp)
    if type(guide) ~= "table" or type(cp) ~= "table" then return nil end
    local quest = tonumber(cp.quest)
    if not quest or type(guide.steps) ~= "table" then return nil end
    local path = type(cp.path) == "string" and cp.path or "main"
    local candidate, count, stable, stableCount = nil, 0, nil, 0
    for i, s in ipairs(guide.steps) do
        if s.action == "TURNIN" and tonumber(s.questId) == quest and CC.PathOf(s) == path then
            candidate, count = i, count + 1
            if cp.stepId and s.stepId == cp.stepId then stable, stableCount = i, stableCount + 1 end
        end
    end
    -- Never resume on another branch or choose an ambiguous duplicate.
    if stableCount == 1 then return stable + 1 end
    if count == 1 then return candidate + 1 end
    return nil
end

local function Checkpoints(create)
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return nil end
    if type(cdb.campaignCheckpoints) ~= "table" then
        if not create then return nil end
        cdb.campaignCheckpoints = {}
    end
    return cdb.campaignCheckpoints
end
CC.Checkpoints = Checkpoints

function CC:OnTurnedIn(quest)
    if E:GetSetting("branchCheckpoints") ~= true then return end
    quest = tonumber(quest)
    local guide = E:GetActiveGuide()
    if not (guide and quest) then return end
    local _, idx = E:GetActiveStep()
    local active = idx and guide.steps[idx]
    local function matches(s)
        return s and s.action == "TURNIN" and tonumber(s.questId) == quest and E:IsStepApplicable(s)
    end
    local candidate = matches(active) and active or nil
    if not candidate then
        for _, s in ipairs(guide.steps) do
            if matches(s) then
                if candidate then return end -- ambiguous event: retain existing checkpoint
                candidate = s
            end
        end
    end
    if candidate then CC.Record(Checkpoints(true), guide.id, candidate, quest, Now(), PlayerLevel()) end
end
E:OnGameEvent("QUEST_TURNED_IN", "CampaignContinuity", function(_, quest) CC:OnTurnedIn(Plain(quest)) end)

function CC:SayCheckpoints(rest)
    local guide = E:GetActiveGuide()
    local store = Checkpoints(false)
    local n = tonumber(tostring(rest or ""):match("(%d+)"))
    if tostring(rest or ""):match("^%s*clear") then
        if AetherGuideCharDB then AetherGuideCharDB.campaignCheckpoints = nil end
        return Say(L["Route checkpoints cleared."])
    end
    if not guide then return Say(L["No guide is running."]) end
    local list = store and store[guide.id] and store[guide.id].list or {}
    if #list == 0 then
        return Say(E:GetSetting("branchCheckpoints") == true and L["No checkpoints on this route yet: they're kept as you hand quests in."]
            or L["Route checkpoints are off. Turn them on in the settings, under Other."])
    end
    if n then
        local cp = list[n]
        local idx = cp and CC.Resolve(guide, cp)
        if not idx then return Say(L["That checkpoint's hand-in isn't on the route any more."]) end
        E:SelectGuide(guide.id, idx)
        return Say((L["Back at step %d, after %s."]):format(idx, Title(cp.quest)))
    end
    Say(L["Checkpoints on this route, by path:"])
    for i, cp in ipairs(list) do
        local idx = CC.Resolve(guide, cp)
        AetherGuide.Out(("  %d. %s: %s, %s"):format(i, cp.path == "main" and L["main path"] or cp.path, Title(cp.quest),
            idx and (L["step %d"]):format(idx) or L["no longer on the route"]))
    end
    Say(L["/ag campaign checkpoints 1 goes back to the first."])
end

---------------------------------------------------------------------------
-- 9155 Catch-up route mini-packs (pure)
---------------------------------------------------------------------------
-- The documented level gap between a route part and the next: from, to (to >
-- from), or nil. range(guide) -> lo, hi. Pure.
function CC.Gap(guide, nextGuide, range)
    if type(guide) ~= "table" or type(nextGuide) ~= "table" then return nil end
    local currentLo, hi = range(guide)
    local lo, nextHi = range(nextGuide)
    if currentLo ~= nil then
        currentLo = Nonnegative(currentLo)
        if not currentLo or currentLo < 1 or currentLo % 1 ~= 0 or currentLo > (Nonnegative(hi) or 0) then return nil end
    end
    if nextHi ~= nil then
        nextHi = Nonnegative(nextHi)
        if not nextHi or nextHi % 1 ~= 0 or nextHi < (Nonnegative(lo) or math.huge) then return nil end
    end
    hi, lo = Nonnegative(hi), Nonnegative(lo)
    if hi and lo and hi >= 1 and hi % 1 == 0 and lo % 1 == 0 and lo > hi then return hi, lo end
    return nil
end

-- Improve a contiguous equal-map/equal-level group using only complete
-- directed evidence. Fixed endpoints preserve external legs. At most eight
-- quests (six movable points), so enumeration is bounded to 720 permutations.
function CC.OptimizeDirectedBridge(quests, directedCost)
    local report = {groups=0, improved=0, before=0, after=0, unknown=0}
    if type(directedCost) ~= "function" or #quests > CC.BRIDGE_QUESTS then return report end
    local first = 1
    while first <= #quests do
        local last = first
        while last < #quests and quests[last+1].map == quests[first].map and quests[last+1].level == quests[first].level do last=last+1 end
        if last-first >= 3 then
            report.groups=report.groups+1
            local costs = {}
            local function leg(i,j)
                costs[i]=costs[i] or {}
                if costs[i][j]==nil then
                    local a,b=quests[i],quests[j]
                    local v=Nonnegative(directedCost(a.map,a.x/100,a.y/100,b.x/100,b.y/100))
                    costs[i][j]=v or false
                end
                return costs[i][j] or nil
            end
            local baseline=0
            for i=first,last-1 do
                local v=leg(i,i+1)
                if v==nil then baseline=nil;break end
                baseline=baseline+v
            end
            if baseline==nil then report.unknown=report.unknown+1 else
                local best,bestOrder=baseline,nil
                local order,used={first},{[first]=true}
                local function visit(prev,total)
                    if total>=best then return end
                    if #order==last-first then
                        local v=leg(prev,last)
                        if v~=nil and total+v+1e-8<best then
                            best=total+v;bestOrder={}
                            for i,j in ipairs(order) do bestOrder[i]=j end
                            bestOrder[#bestOrder+1]=last
                        end
                        return
                    end
                    for j=first+1,last-1 do
                        if not used[j] then
                            local v=leg(prev,j)
                            if v~=nil then
                                used[j]=true;order[#order+1]=j;visit(j,total+v);order[#order]=nil;used[j]=nil
                            end
                        end
                    end
                end
                visit(first,0)
                report.before=report.before+baseline;report.after=report.after+best
                if bestOrder then
                    local reordered={}
                    for i,j in ipairs(bestOrder) do reordered[i]=quests[j] end
                    for i,q in ipairs(reordered) do quests[first+i-1]=q end
                    report.improved=report.improved+1
                end
            end
        end
        first=last+1
    end
    return report
end

-- A short plan from level `from` to `to`. look = { reps = questRep table,
-- side, done(q), onRoute(q), grindMinutes(from, to) }. Returns { from, to,
-- quests = { { quest, level, map, x, y } }, grindMinutes }.
function CC.BridgePlan(from, to, look)
    local list, seen = {}, {}
    from, to = Nonnegative(from), Nonnegative(to)
    if not from or not to or from < 1 or from % 1 ~= 0 or to % 1 ~= 0 or to <= from then return { from = from, to = to, quests = {} } end
    for key, r in pairs(look.reps or {}) do
        local q = Nonnegative(key)
        if type(r) == "table" and q and q > 0 and q % 1 == 0 then
            local lv, rl = Nonnegative(r.lv), r.rl == nil and 1 or Nonnegative(r.rl)
            local g = type(r.g) == "table" and r.g or {}
            local map, x, y = Nonnegative(g[1]), Nonnegative(g[2]), Nonnegative(g[3])
            if lv and rl and lv % 1 == 0 and rl % 1 == 0 and rl >= 1 and lv >= (look.minQuestLevel or from) and lv <= to + 1 and rl <= from
                and (not r.sd or r.sd == look.side) and not r.p
                and map and map > 0 and map % 1 == 0 and x and x <= 100 and y and y <= 100
                and not seen[q] and not look.done(q) and not look.onRoute(q)
                and not (look.onQuest and look.onQuest(q)) then
                seen[q] = true
                list[#list + 1] = { quest = q, level = lv, map = map, x = x, y = y }
            end
        end
    end
    -- Prefer the player's map when known; otherwise group the map with the most quests first.
    -- This is a locality preference, not a verified walking route.
    local count = {}
    for _, e in ipairs(list) do count[e.map] = (count[e.map] or 0) + 1 end
    local preferred = Nonnegative(look.preferredMap)
    if preferred and (preferred <= 0 or preferred % 1 ~= 0) then preferred = nil end
    local px, py = Nonnegative(look.playerX), Nonnegative(look.playerY)
    local origin = preferred and px and py and px <= 100 and py <= 100
    table.sort(list, function(a, b)
        if a.map ~= b.map then
            if preferred and (a.map == preferred or b.map == preferred) then return a.map == preferred end
            if count[a.map] ~= count[b.map] then return count[a.map] > count[b.map] end
            return (a.map or 0) < (b.map or 0)
        end
        if a.level ~= b.level then return a.level < b.level end
        if origin and a.map == preferred then
            local da, db = (a.x-px)^2 + (a.y-py)^2, (b.x-px)^2 + (b.y-py)^2
            if da ~= db then return da < db end
        end
        return a.quest < b.quest
    end)
    local quests = {}
    for i = 1, math.min(CC.BRIDGE_QUESTS, #list) do quests[i] = list[i] end
    -- Improve the already selected same-map, same-level group, without changing
    -- which quests were selected. Compare modeled geometric lengths, not terrain paths.
    if origin then
        local ax, ay = px, py
        local first = 1
        local function distance(a, b) return math.sqrt((a.x-b.x)^2 + (a.y-b.y)^2) end
        while first <= #quests and quests[first].map == preferred do
            local last = first
            while last < #quests and quests[last+1].map == preferred and quests[last+1].level == quests[first].level do last = last + 1 end
            local start = { x = ax, y = ay }
            local nextPoint = quests[last+1] and quests[last+1].map == preferred and quests[last+1] or nil
            local function cost(group)
                local total, prev = 0, start
                for _, q in ipairs(group) do total = total + distance(prev, q); prev = q end
                if nextPoint then total = total + distance(prev, nextPoint) end
                return total
            end
            local original, pool, candidate = {}, {}, {}
            for i = first, last do original[#original+1] = quests[i]; pool[#pool+1] = quests[i] end
            local prev = start
            while #pool > 0 do
                local best = 1
                for j = 2, #pool do
                    local a, b = distance(prev, pool[j]), distance(prev, pool[best])
                    if a < b or (a == b and pool[j].quest < pool[best].quest) then best = j end
                end
                prev = table.remove(pool, best); candidate[#candidate+1] = prev
            end
            if cost(candidate) + 1e-8 < cost(original) then
                for j, q in ipairs(candidate) do quests[first+j-1] = q end
            end
            ax, ay = quests[last].x, quests[last].y
            first = last + 1
        end
    end
    local terrain = CC.OptimizeDirectedBridge(quests, look.directedCost)
    return { from = from, to = to, quests = quests, terrain = terrain, grindMinutes = look.grindMinutes and look.grindMinutes(from, to) or nil }
end

-- A blocked pickup can occur before the next chapter gate.
function CC:PickupLevelGap(step)
    if type(step) ~= "table" or step.action ~= "ACCEPT" then return end
    local target = Nonnegative(step.minLevel)
    if not target or target % 1 ~= 0 or target > 60 then return end
    return E:CampaignEntryTarget({ minLevel = target })
end

function CC:Bridge()
    local guide = E:GetActiveGuide()
    local SA = E.StartAnywhere
    if not (guide and SA) then return nil, L["No guide is running."] end
    local handoff = E.CampaignHandoff and E:CampaignHandoff(guide)
    local pickupTarget, pickupLevel
    if not handoff and E.GetActiveStep and E.CampaignEntryTarget then
        pickupTarget, pickupLevel = self:PickupLevelGap((E:GetActiveStep()))
    end
    local id = handoff and handoff.id or guide.nextGuideId
    local nextG = id and (E.CampaignDestination and E:CampaignDestination(id) or E:GetGuide(id))
    if handoff and handoff.terminal then
        nextG = { title = handoff.title, minLevel = handoff.target, maxLevel = handoff.target, steps = {} }
    end
    if nextG and not nextG.steps then
        if not tonumber(nextG.minLevel) or not tonumber(nextG.maxLevel) then return nil, L["Forecast unavailable"] end
        nextG = {id=id,title=nextG.title,minLevel=nextG.minLevel,maxLevel=nextG.maxLevel,steps={}}
    end
    if pickupTarget and not nextG then
        nextG = { title = L["Current quest pickup"], minLevel = pickupTarget, maxLevel = pickupTarget, steps = {} }
    end
    if not nextG then return nil, L["This route doesn't lead on to another part."] end
    local from, to = CC.Gap(guide, nextG, function(g) return SA:LevelRange(g) end)
    local xp = E.QuestXP
    local chapter = xp and xp.Chapter and xp:Chapter()
    local deficit
    if chapter and chapter.status=="modeled_gap" and chapter.guideId==id and chapter.forecast
        and chapter.forecast.level < chapter.target and chapter.remaining > 0 then
        from, to, deficit = chapter.forecast.level, chapter.target, chapter.remaining
    end
    if handoff and handoff.target and not deficit then
        from, to = handoff.level, handoff.target
    end
    if pickupTarget then
        from, to, deficit = pickupLevel, pickupTarget, nil
    end
    if not from then return nil, (L["%s ends where %s begins: no gap to bridge."]):format(guide.title or guide.id, nextG.title or nextG.id) end
    local d = E.QuestMastery and E.QuestMastery.Data and E.QuestMastery.Data(true)
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    -- A quest appearing in another variant is still available for this route.
    local used = {}
    for _, g in ipairs({guide, nextG}) do
        for _, step in ipairs(g.steps or {}) do
            if step.questId then used[tonumber(step.questId) or 0] = true end
        end
    end
    local Lab = E.LevelingLab
    local preferredMap
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then preferredMap = Plain(map) end
    end
    local px, py
    if preferredMap and C_Map and C_Map.GetPlayerMapPosition then
        local ok, pos = pcall(C_Map.GetPlayerMapPosition, preferredMap, "player")
        if ok and pos then
            local valid, x, y = pcall(function() return pos:GetXY() end)
            if valid and Nonnegative(x) and Nonnegative(y) and x <= 1 and y <= 1 then px, py = x*100, y*100 end
        end
    end
    local plan = CC.BridgePlan(from, to, {
        reps = d and d.questRep or {}, side = side == "Alliance" and "A" or side == "Horde" and "H" or nil,
        done = Done, onQuest = OnQuest, onRoute = function(q) return used[q] end,
        preferredMap = preferredMap, playerX = px, playerY = py,
        minQuestLevel = (pickupTarget or handoff and handoff.target) and math.max(1, from - 3) or nil,
        directedCost = E.TerrainNavigation and E.TerrainNavigation.DirectedCampaignCost and function(...) return E.TerrainNavigation:DirectedCampaignCost(...) end or nil,
        grindMinutes = not handoff and Lab and Lab.GrindMinutes and function(a, b) return Lab.GrindMinutes(a, 0, b) end or nil,
    })
    plan.guide, plan.nextGuide, plan.deficit = guide, nextG, deficit
    plan.awaitingLevel = pickupTarget ~= nil or handoff and handoff.target ~= nil
    local startXP
    if deficit then
        startXP = chapter.forecast
    elseif plan.awaitingLevel and xp and xp.ChapterBalance then
        local current = Nonnegative(Plain(UnitXP and UnitXP("player")))
        if current then
            startXP = { level = from, xp = current, max = Nonnegative(Plain(UnitXPMax and UnitXPMax("player"))) }
        end
    end
    if startXP then
        plan.grindMinutes = nil
        local ids = {}
        for _, item in ipairs(plan.quests) do ids[#ids+1] = item.quest end
        local balance = xp.ChapterBalance(ids, startXP, to, xp:RenderEstimator(), function(level)
            return E.Pace and E.Pace.XPForLevel and E.Pace.XPForLevel(level)
        end)
        if balance then
            plan.requiredXP = balance.required
            plan.remaining = balance.remaining
        end
        if plan.awaitingLevel and Lab and Lab.GrindMinutes and plan.requiredXP and plan.requiredXP > 0 then
            plan.grindMinutes = Lab.GrindMinutes(from, startXP.xp, to, function(level)
                if level == from and startXP.max and startXP.max > 0 then return startXP.max end
                return E.Pace and E.Pace.XPForLevel and E.Pace.XPForLevel(level)
            end)
        end
    end
    return plan
end

function CC:SayBridge()
    local plan, why = self:Bridge()
    if not plan then return Say(why) end
    local QM = E.QuestMastery or {}
    if plan.deficit then
        Say(L["Hand-ins alone leave a modeled gap of %d XP to level %d. Combat XP excluded."]:format(math.ceil(plan.deficit),plan.to))
        Say(plan.remaining and L["Estimated gap after suggested quests: %d XP."]:format(math.ceil(plan.remaining)) or L["Suggested quest rewards are incomplete."])
    elseif plan.awaitingLevel then
        Say(L["You are level %d. Target level: %d."]:format(plan.from, plan.to))
        if plan.requiredXP then
            Say(L["XP needed to reach the target: %d."]:format(math.ceil(plan.requiredXP)))
            Say(plan.remaining and L["Estimated gap after suggested quests: %d XP."]:format(math.ceil(plan.remaining))
                or L["Suggested quest rewards are incomplete."])
        end
    else
        Say((L["%s ends at level %d and %s starts at %d. A plan to bridge the gap, for you to review:"]):format(
            plan.guide.title or plan.guide.id, plan.from, plan.nextGuide.title or plan.nextGuide.id, plan.to))
    end
    if #plan.quests == 0 then AetherGuide.Out("  " .. L["The reference has no quests of those levels off your routes."]) end
    for i, e in ipairs(plan.quests) do
        local where = QM.MapName and QM.MapName(e.map) or tostring(e.map)
        AetherGuide.Out(("  %d. %s (%s) %s (%.0f, %.0f)"):format(i, Title(e.quest), (L["level %d"]):format(e.level), where, e.x or 0, e.y or 0))
    end
    if plan.terrain and plan.terrain.improved > 0 then
        Say((L["Directed terrain catch-up: %d groups improved; modeled internal distance %.1f to %.1f yd."]):format(plan.terrain.improved,plan.terrain.before,plan.terrain.after))
    end
    if plan.grindMinutes then
        AetherGuide.Out("  " .. (L["Or kill monsters of your level: about %d minutes (an estimate)."]):format(math.floor(plan.grindMinutes + 0.5)))
    end
    Say(L["Nothing was added to your route."])
end

---------------------------------------------------------------------------
-- 9156 Leveling downtime analysis (pure)
---------------------------------------------------------------------------
-- From the route pace log (AetherGuideDB.paceLog[guide][zone], with the cat
-- seconds PaceLog.lua keeps). Older entries without cat are counted as
-- unknown. Returns { travel, prep, objective, other, away, unknown, total }.
function CC.Downtime(log, guideId)
    local t = { travel = 0, prep = 0, objective = 0, other = 0, away = 0, unknown = 0, total = 0 }
    for gid, zones in pairs(type(log) == "table" and log or {}) do
        if not guideId or gid == guideId then
            for _, e in pairs(type(zones) == "table" and zones or {}) do
                if type(e) == "table" then
                    local counted = 0
                    for k, v in pairs(type(e.cat) == "table" and e.cat or {}) do
                        if t[k] and k ~= "unknown" and k ~= "total" then t[k] = t[k] + (tonumber(v) or 0); counted = counted + (k ~= "away" and (tonumber(v) or 0) or 0) end
                    end
                    local rest = (tonumber(e.seconds) or 0) - counted
                    if rest > 0 then t.unknown = t.unknown + rest end
                end
            end
        end
    end
    t.total = t.travel + t.prep + t.objective + t.other + t.away + t.unknown
    return t
end

CC.DOWNTIME_WORD = {
    travel = L["travel"], prep = L["getting ready (buying, training, gear)"], objective = L["objectives"],
    other = L["other steps"], away = L["away (a step open past 15 minutes)"], unknown = L["not recorded by kind (older log)"],
}

function CC.DowntimeLines(t, format)
    if t.total <= 0 then return { L["No route time logged yet."] } end
    local out = {}
    for _, k in ipairs({ "objective", "travel", "prep", "other", "away", "unknown" }) do
        if t[k] > 0 then
            out[#out + 1] = ("%s: %s (%d%%)"):format(CC.DOWNTIME_WORD[k], format(t[k]), math.floor(t[k] * 100 / t.total + 0.5))
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9157 Campaign resumption briefing (pure)
---------------------------------------------------------------------------
-- look = EntryLook's fields plus logIds. Returns { lines, entry }.
function CC.Briefing(guide, idx, look)
    local out = { lines = {} }
    local steps = guide.steps
    local unfinished, pre, seenPre = {}, {}, {}
    local route = {}
    for i, s in ipairs(steps) do if s.questId then route[tonumber(s.questId)] = route[tonumber(s.questId)] or i end end
    for _, q in ipairs(look.logIds or {}) do if route[q] then unfinished[#unfinished + 1] = q end end
    for i = idx, math.min(#steps, idx + CC.BRIEF_AHEAD) do
        local s = steps[i]
        if s.action == "ACCEPT" and s.questId and look.applies(s, i) and not look.done(tonumber(s.questId)) and not look.onQuest(tonumber(s.questId)) then
            local explicit = type(s.pre) == "table" and #s.pre > 0
            local group = explicit and s.pre or look.pre(s)
            local need = explicit and (tonumber(s.preNeed) or #group) or #group
            local have, missing, seen = 0, {}, {}
            for _, p in ipairs(group) do
                p = tonumber(p)
                if p and not seen[p] then
                    seen[p] = true
                    if look.done(p) then have = have + 1 else missing[#missing + 1] = p end
                end
            end
            if need >= 1 and need % 1 == 0 and have < need and need <= have + #missing then
                if need - have < #missing then
                    local names = {}
                    for _, p in ipairs(missing) do names[#names + 1] = Title(p) end
                    pre[#pre + 1] = { alternative = (L["%s needs %d of these quests completed: %s."]):format(Title(s.questId), need - have, table.concat(names, ", ")) }
                else
                    for _, p in ipairs(missing) do
                        if not look.onQuest(p) and not seenPre[p] then
                            seenPre[p] = true
                            pre[#pre + 1] = { quest = p, need = tonumber(s.questId), step = route[p] }
                        end
                    end
                end
            end
        end
    end
    if #unfinished > 0 then
        local names = {}
        for i, q in ipairs(unfinished) do if i <= 6 then names[#names + 1] = Title(q) end end
        out.lines[#out.lines + 1] = (L["In your log for this route: %s."]):format(table.concat(names, ", "))
    end
    for i, p in ipairs(pre) do
        if i > 5 then break end
        if p.alternative then
            out.lines[#out.lines + 1] = p.alternative
        else
            out.lines[#out.lines + 1] = (L["%s needs %s first%s."]):format(Title(p.need), Title(p.quest),
                p.step and (" (" .. (L["step %d"]):format(p.step) .. ")") or "")
        end
    end
    local entry = CC.EntryPoint(guide, idx, look)
    out.entry = entry
    if entry and entry ~= idx then
        out.lines[#out.lines + 1] = (L["Nearest step you can continue at: %d (you're on %d)."]):format(entry, idx)
    elseif entry then
        out.lines[#out.lines + 1] = (L["You can carry on from step %d."]):format(entry)
    else
        out.lines[#out.lines + 1] = L["Nothing ahead on this route fits your level: /ag start finds a better place."]
    end
    return out
end

function CC:BriefNow()
    local _, idx, guide = E:GetActiveStep()
    if not guide then return nil end
    local look = CC.EntryLook(guide)
    local logIds = {}
    local QM = E.QuestMastery
    for _, e in ipairs(QM and QM.LogIds and QM.LogIds() or {}) do logIds[#logIds + 1] = e.id end
    look.logIds = logIds
    return CC.Briefing(guide, idx or 1, look)
end

function CC:SayBrief()
    local b = self:BriefNow()
    if not b then return Say(L["No guide is running."]) end
    Say(L["Where your route stands:"])
    for _, l in ipairs(b.lines) do AetherGuide.Out("  " .. l) end
end

---------------------------------------------------------------------------
-- 9158 Guide pace normalization (pure)
---------------------------------------------------------------------------
-- sessions = the pace session log ({ xp, seconds, fromLevel, cats }). Each
-- session's pace as a share of its starting level an hour, grouped by level
-- band, with the share of time on objectives. Returns { { band, sessions,
-- share (median), objective (share of categorised time or nil) } }.
function CC.Normalize(sessions, xpFor)
    local bands = {}
    for _, s in ipairs(sessions or {}) do
        local row = type(s) == "table" and s or {}
        local lvl, xp, sec = Nonnegative(row.fromLevel), Nonnegative(row.xp) or 0, Nonnegative(row.seconds) or 0
        local need = lvl and lvl >= 1 and lvl % 1 == 0 and type(xpFor) == "function" and Nonnegative(xpFor(lvl))
        local share = need and need > 0 and sec >= 300 and xp > 0 and Nonnegative(xp / need / (sec / 3600))
        if share then
            local band = math.floor(lvl / CC.BAND) * CC.BAND
            local b = bands[band]
            if not b then b = { band = band, shares = {}, obj = 0, catTotal = 0 }; bands[band] = b end
            b.shares[#b.shares + 1] = share
            for k, v in pairs(type(row.cats) == "table" and row.cats or {}) do
                v = Nonnegative(v) or 0
                if k ~= "away" then b.catTotal = b.catTotal + v end
                if k == "objective" then b.obj = b.obj + v end
            end
        end
    end
    local out = {}
    for _, b in pairs(bands) do
        table.sort(b.shares)
        local n = #b.shares
        local med = n % 2 == 1 and b.shares[(n + 1) / 2] or b.shares[n / 2] / 2 + b.shares[n / 2 + 1] / 2
        out[#out + 1] = { band = b.band, sessions = n, share = med, objective = b.catTotal > 0 and b.obj / b.catTotal or nil }
    end
    table.sort(out, function(a, b) return a.band < b.band end)
    return out
end

---------------------------------------------------------------------------
-- 9159 Optional objective value labels (pure)
---------------------------------------------------------------------------
-- Why an optional step is in the route. look = { opens(q) -> later route or
-- reference quests, rep(q), upgrade(q) -> slot or nil }. Returns labels.
function CC.OptionalValue(guide, idx, look)
    local s = guide.steps[idx]
    local out = {}
    if type(s) ~= "table" then return out end
    local q = tonumber(s.questId)
    if q then
        local opens = look.opens(q)
        if #opens > 0 then out[#out + 1] = (L["it opens %s"]):format(Title(opens[1])) end
        local rep = look.rep and look.rep(q)
        if rep and type(rep.r) == "table" and (tonumber(rep.r[2]) or 0) > 0 then out[#out + 1] = L["it gives reputation"] end
        local slot = look.upgrade and look.upgrade(q)
        if slot then out[#out + 1] = (L["its reward may be an upgrade for your %s"]):format(slot) end
    end
    if s.reward or s.rewardByClass then out[#out + 1] = L["the route picks a reward from it"] end
    -- On the way: the steps either side are on the same map and close.
    local function near(o)
        return type(o) == "table" and o.zoneMapId and o.zoneMapId == s.zoneMapId and o.x and s.x
            and math.sqrt((o.x - s.x) ^ 2 + (o.y - s.y) ^ 2) <= CC.NEAR
    end
    if near(guide.steps[idx - 1]) and near(guide.steps[idx + 1]) then out[#out + 1] = L["it's on the way"] end
    return out
end

function CC.OptionalLine(labels)
    if #labels == 0 then return L["Optional: the route doesn't say why, and nothing it opens or gives is documented."] end
    return (L["Optional, kept because %s."]):format(table.concat(labels, ", "))
end

-- The tracker displays only the first route follower. Walk in the same
-- order as RouteFollowersFn and stop on the first match. No cross-step
-- cache means route edits and newly loaded chapters are visible immediately.
local function FirstFollower(guide, q)
    local qi = E.QuestIntel
    local token = q > 0 and q <= 1000000000 and q % 1 == 0 and tostring(q) or nil
    for _ = 1, 6 do
        if not guide then break end
        for _, s in ipairs(guide.steps or {}) do
            if s.action == "ACCEPT" and s.questId then
                local id = tonumber(s.questId)
                if id then
                    if type(s.pre) == "table" then
                        for _, p in ipairs(s.pre) do if tonumber(p) == q then return { id } end end
                    end
                    if qi and qi.Requires then
                        if qi.Requires(s.questId, q, token) then return { id } end
                    elseif qi and qi.Ref then
                        for _, p in ipairs(RefPre(s.questId)) do if p == q then return { id } end end
                    end
                end
            end
        end
        guide = guide.nextGuideId and E:GetGuide(guide.nextGuideId)
    end
    return {}
end

function CC.OptionalLook(guide, firstOnly)
    local follow = not firstOnly and RouteFollowersFn(guide)
    local QI, QS, QF = E.QuestIntel, E.QuestState, E.QuestForecast
    return {
        opens = function(q)
            local f = firstOnly and FirstFollower(guide, q) or follow(q)
            if #f > 0 then return f end
            local out = {}
            for _, x in ipairs(QI and QI.Opens and QI:Opens(q) or {}) do if not Done(x) then out[#out + 1] = x end end
            return out
        end,
        rep = QS and QS.Rep,
        upgrade = QF and QF.UpgradeSlot and function(q) return QF:UpgradeSlot(q) end or nil,
    }
end

local optCache = {}
E:RegisterCallback("STEP_CHANGED", function() optCache = {} end)
E:RegisterNoteLine("optionalWhy", function(step, guide)
    if not E:GetSetting("optionalValueLabels") or type(step) ~= "table" or not step.optional then return nil end
    guide = guide or E:GetActiveGuide()
    if not guide then return nil end
    local idx
    for i, s in ipairs(guide.steps) do if s == step then idx = i; break end end
    if not idx then return nil end
    local key = guide.id .. ":" .. idx
    if optCache[key] == nil then optCache[key] = CC.OptionalLine(CC.OptionalValue(guide, idx, CC.OptionalLook(guide, true))) end
    return E:ColorText("muted", optCache[key])
end, 80)

---------------------------------------------------------------------------
-- 9160 Maximum-level transition plan
---------------------------------------------------------------------------
-- The checklist: leveling wrap-up first (what the game shows), then the
-- documented path at 60 (EndgamePlan.lua). ticks = { [key] = true } you set
-- by hand. look = { level, maxLevel, greyInLog, routeLeft, path = EndgamePlan
-- path rows }. Pure.
function CC.TransitionPlan(look, ticks)
    ticks = ticks or {}
    local out = {}
    local function add(key, text, auto)
        out[#out + 1] = { key = key, text = text, done = auto == true or ticks[key] == true, auto = auto ~= nil, manual = ticks[key] == true }
    end
    add("level", (L["Reach level %d (you're %d)"]):format(look.maxLevel, look.level), look.level >= look.maxLevel)
    add("route", look.routeLeft and (L["Finish or leave the leveling route (%d steps left)"]):format(look.routeLeft)
        or L["Finish or leave the leveling route"], look.routeLeft == 0)
    add("log", (L["Hand in or drop leveling quests far under you (%d in your log)"]):format(look.greyInLog or 0), (look.greyInLog or 0) == 0)
    add("train", L["Train your last ranks at your class trainer"], nil)
    for i, p in ipairs(look.path or {}) do
        add("path" .. i, p.text, p.done and true or nil)
    end
    return out
end

local function Ticks(create)
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return {} end
    if type(cdb.maxLevelChecklist) ~= "table" then
        if not create then return {} end
        cdb.maxLevelChecklist = {}
    end
    return cdb.maxLevelChecklist
end

function CC:TransitionNow()
    local EP = E.EndgamePlan
    local path = EP and EP.Path and select(1, EP:Path()) or {}
    local _, idx, guide = E:GetActiveStep()
    local grey = 0
    local Tidy = E.QuestLogTidy
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        if Tidy.IsGrey and Tidy:IsGrey(e.level) then grey = grey + 1 end
    end
    local left = guide and idx and math.max(0, #guide.steps - idx + 1) or nil
    local QXP = E.QuestXP
    return CC.TransitionPlan({ level = PlayerLevel(), maxLevel = QXP and QXP.MAX_LEVEL or 60, greyInLog = grey,
        routeLeft = left, path = path }, Ticks(false))
end

function CC:SayTransition(rest)
    local word, n = tostring(rest or ""):lower():match("^%s*(%a*)%s*(%d*)")
    local plan = self:TransitionNow()
    if word == "tick" or word == "untick" then
        local item = plan[tonumber(n) or 0]
        if not item then return Say(L["No checklist item with that number."]) end
        if item.auto and word == "tick" then return Say(L["That one ticks itself when the game shows it's done."]) end
        Ticks(true)[item.key] = word == "tick" or nil
        plan = self:TransitionNow()
    elseif word == "clear" then
        if AetherGuideCharDB then AetherGuideCharDB.maxLevelChecklist = nil end
        plan = self:TransitionNow()
    end
    Say(L["From leveling to the endgame:"])
    for i, p in ipairs(plan) do
        AetherGuide.Out(("  %d. [%s] %s"):format(i, p.done and "x" or " ", p.text))
    end
    Say(L["/ag at60 tick 4 ticks an item by hand; untick or clear undo it."])
end

---------------------------------------------------------------------------
-- /ag pace range, downtime, compare
---------------------------------------------------------------------------
CC.PaceWords = {
    range = function(rest)
        local QXP = E.QuestXP
        if not (QXP and QXP.Route) then return Say(L["The experience forecast isn't loaded."]) end
        local steps = tonumber(tostring(rest or ""):match("(%d+)"))
        local f = QXP:Route(steps)
        local level = PlayerLevel()
        local Lab = E.LevelingLab
        local rested = tonumber(Plain(GetXPExhaustion and GetXPExhaustion())) or 0
        local r = CC.XPInterval(f.rows, { level = level, rested = rested,
            combatMinutes = (#f.rows > 0) and (#f.rows * 2) or 0,
            killXP = Lab and Lab.KillXP and Lab.KillXP(level) or nil, killsAMinute = Lab and Lab.KILLS_A_MINUTE or 1 })
        local P = E.Pace
        local fmt = P and P.FormatXP or tostring
        Say((L["Next %d hand-ins: %s to %s XP (most likely about %s)."]):format(#f.rows, fmt(r.low), fmt(r.high), fmt(r.mid)))
        for _, a in ipairs(r.assumptions) do AetherGuide.Out("  " .. a) end
    end,
    downtime = function(rest)
        local guide = E:GetActiveGuide()
        local all = tostring(rest or ""):match("all")
        local t = CC.Downtime(AetherGuideDB and AetherGuideDB.paceLog, (not all and guide) and guide.id or nil)
        local P = E.Pace
        Say(all and L["Where your route time went, every route:"] or L["Where your route time went on this route:"])
        for _, l in ipairs(CC.DowntimeLines(t, P and P.FormatTime or tostring)) do AetherGuide.Out("  " .. l) end
    end,
    compare = function()
        local P = E.Pace
        local rows = CC.Normalize(P and P.Log and P.Log() or {}, function(l) return P and P.XPForLevel and P.XPForLevel(l) end)
        if #rows == 0 then return Say(L["No sessions long enough to compare yet."]) end
        Say(L["Your sessions by level band, as a share of a level an hour:"])
        for _, r in ipairs(rows) do
            AetherGuide.Out(("  " .. L["levels %d-%d: %d%% of a level an hour over %d sessions%s"]):format(r.band, r.band + CC.BAND - 1,
                math.floor(r.share * 100 + 0.5), r.sessions,
                r.objective and (", " .. (L["%d%% of the time on objectives"]):format(math.floor(r.objective * 100 + 0.5))) or ""))
        end
    end,
}

local function IsCampaignGuide(guide)
    local purpose = guide and E:GuidePurpose(guide)
    return purpose == "starter" or purpose == "campaign"
end

-- Preview uses the same active chapter and saved anchors as the normal handoff.
-- Ranking is used when the player is on a side guide or has no campaign.
function CC:ResumePreview()
    local step, index, guide = E:GetActiveStep()
    if IsCampaignGuide(guide) then
        if step then
            return { mode = "current", id = guide.id, title = guide.title, index = index,
                step = step, why = { L["Current campaign objective"] } }
        end
        local handoff = E:CampaignHandoff(guide)
        if handoff and not handoff.terminal then
            local nextGuide = E:GetGuide(handoff.id)
            local db = AetherGuideCharDB
            local saved = db and db.guideProgress and tonumber(db.guideProgress[handoff.id])
            local start
            if nextGuide then start = E:FindApplicableStep(nextGuide, math.max(1, math.floor(saved or 1)), 1) end
            return { mode = "handoff", id = handoff.id, title = handoff.title, index = start,
                step = start and nextGuide.steps[start], target = handoff.target,
                why = { saved and L["Saved chapter progress"] or L["Linked campaign chapter"] } }
        elseif handoff then
            return { mode = "goal", id = guide.id, title = handoff.title, target = handoff.target,
                why = { L["Final campaign level goal"] } }
        end
    end
    local sa = E.StartAnywhere
    for _, candidate in ipairs(sa and sa:Rank() or {}) do
        local g = candidate.guide
        if IsCampaignGuide(g) and not E:CampaignEntryTarget(g) and g.steps[candidate.idx] then
            local db = AetherGuideCharDB
            local saved = db and db.guideProgress and tonumber(db.guideProgress[g.id])
            local start = candidate.idx
            if saved then start = E:FindApplicableStep(g, math.max(1, math.floor(saved)), 1) end
            if start and g.steps[start] then
                return { mode = "ranked", id = g.id, title = g.title, index = start, step = g.steps[start],
                    why = saved and { L["Saved chapter progress"] } or candidate.why }
            end
        end
    end
end

function CC:ApplyResumePreview(preview)
    local fresh = self:ResumePreview()
    if not preview or not fresh or preview.mode ~= fresh.mode or preview.id ~= fresh.id
        or preview.index ~= fresh.index or preview.step ~= fresh.step or fresh.target then return false end
    if fresh.mode == "current" then return true end
    if fresh.mode == "handoff" then return E:ResumeCampaign() end
    if fresh.mode == "ranked" then return E:SelectGuide(fresh.id, fresh.index) end
    return false
end

-- /ag campaign checkpoints, bridge
CC.CampaignWords = {
    checkpoints = function(rest) CC:SayCheckpoints(rest) end,
    checkpoint = function(rest) CC:SayCheckpoints(rest) end,
    bridge = function() CC:SayBridge() end,
    preview = function()
        local c = E.ConceptA
        if c and c.OpenEmbedded and c.Show then
            c:OpenEmbedded("@campaignresume", L["Resume campaign"])
            if not c:IsShown() then c:Show() end
        end
    end,
}

-- /ag start review
function CC:SayReview()
    local SA = E.StartAnywhere
    local guide = E:GetActiveGuide()
    if not (SA and guide) then return Say(L["No guide is running."]) end
    local from = SA:ResumeIndex(guide)
    local to = SA:CatchUpIndex(guide, from) or (#guide.steps + 1)
    local rows = CC.OutleveledReview(guide, from, to + CC.BRIEF_AHEAD, CC.ReviewLook(guide))
    if #rows == 0 then return Say(L["No quest on your route ahead is far under your level."]) end
    Say(L["Quests ahead far under your level, before you skip them:"])
    for i, r in ipairs(rows) do
        if i > 10 then break end
        AetherGuide.Out("  " .. CC.ReviewLine(r))
    end
end

-- Advisory authored-point checks for the campaign's review/briefing tools.
-- These are separate from dependency failures and never alter progression.
function CC.TerrainReview(guide, first, last, review)
    local out={}
    if type(guide)~="table" or type(guide.steps)~="table" then return out end
    if type(review)~="function" then
        local n=E.TerrainNavigation
        if not n or not n.KalimdorPointReview then return out end
        review=function(step) return n:KalimdorPointReview(step) end
    end
    local function bound(v,default)
        v=tonumber(v);if not v or v~=v or math.abs(v)==math.huge then return default end
        return math.floor(v)
    end
    first=math.max(1,bound(first,1));last=math.min(#guide.steps,bound(last,#guide.steps))
    for i=first,last do
        local step=guide.steps[i]
        if type(step)=="table" then
            local why=review(step)
            if why then
                local n=E.TerrainNavigation
                local ev=n and n.BasePointEvidence and n:BasePointEvidence(step)
                out[#out+1]={index=i,quest=step.questId,map=step.zoneMapId,reason=why,advisory=true,alternateDryFloor=ev and ev.alternateDryFloor or false}
            end
        end
    end
    return out
end

-- Count authored quest entries by reference coverage, not unique quests.
function CC.TerrainCoverageSummary(guide)
    local out={aligned=0,mismatch=0,unknown=0,uncovered=0}
    local n=E.TerrainNavigation
    if type(guide)~="table" or type(guide.steps)~="table" or not n then return out end
    for _,step in ipairs(guide.steps) do
        if type(step)=="table" and (step.action=="ACCEPT" or step.action=="COMPLETE" or step.action=="TURNIN") then
            local c=n:KalimdorCoverage(tonumber(step.zoneMapId))
            local key=c and c.frame or "uncovered"
            out[key]=out[key]+1
        end
    end
    return out
end

-- Use the existing /ag campaign command; this report is advisory, not a
-- prerequisite error list and not an automated correction to the route.
CC.CampaignWords.terrain=function()
    local guide=E:GetActiveGuide()
    if not guide then return Say(L["No guide is running."]) end
    local rows=CC.TerrainReview(guide)
    local coverage=CC.TerrainCoverageSummary(guide)
    Say((L["Quest entries by map frame: %d aligned, %d conflicting, %d unknown, %d uncovered."]):format(coverage.aligned,coverage.mismatch,coverage.unknown,coverage.uncovered))
    Say((L["%d authored quest locations flagged for terrain review in this guide."]):format(#rows))
    for i=1,math.min(20,#rows) do
        local r=rows[i]
        local why=r.reason=="base_water" and L["Base cell: water"] or r.reason=="base_blocked" and L["Base cell: blocked"] or L["No base grid"]
        if r.alternateDryFloor then why=why.." · "..L["Alternate dry floor recorded"] end
        AetherGuide.Out("  "..(L["Step %d, quest %s, map %s: %s"]):format(r.index,tostring(r.quest or "?"),tostring(r.map or "?"),why))
    end
    if #rows>20 then AetherGuide.Out((L["...and %d more."]):format(#rows-20)) end
    Say(L["Reference evidence only; no automatic travel or waypoint changes."])
end

-- Keep the current destination warning visible in Hardcore minimal/focus mode.
-- Never infer a floor from a different live waypoint or change quest eligibility.
function CC.EndpointWarning(step,guide)
    if not (E.IsHardcoreProfile and E:IsHardcoreProfile(guide)) then return end
    if type(step)~="table" or (step.action~="ACCEPT" and step.action~="TURNIN") then return end
    local n=E.TerrainNavigation
    if not n or not n.BasePointEvidence or not E.GetStepPoint then return end
    local m,x,y=E:GetStepPoint(step)
    if not m then return end
    local ev=n:BasePointEvidence(step,m,x,y)
    if not ev or ev.base=="ground" then return end
    if ev.alternateDryFloor then
        return L["Hardcore: check the floor or entrance before approaching this marker."]
    end
    if ev.base=="water" then
        return L["Hardcore: this marker is over water. Check the approach and a way back."]
    end
    if ev.base=="blocked" then
        return L["Hardcore: no ground approach confirmed here. Check the entrance before proceeding."]
    end
end
if E.CRITICAL_NOTE_LINES then E.CRITICAL_NOTE_LINES.campaignEndpoint=true end
E:RegisterNoteLine("campaignEndpoint",CC.EndpointWarning,7)

-- Cross-zone guidance is tied to the active objective and the player's
-- current location, including after a relog or a manual route jump.
function CC.RequiredTravel(step, guide)
    if type(step) ~= "table" or type(guide) ~= "table" or not E.GuidePurpose then return end
    local purpose = E:GuidePurpose(guide)
    if purpose ~= "starter" and purpose ~= "campaign" then return end
    if step.action == "FLY" or step.action == "HEARTH" or step.action == "TRAVEL" then return end
    if not E.GetActiveStep or E:GetActiveStep() ~= step or not E.GetStepWhere then return end
    local where = E:GetStepWhere(step)
    if not where or where.sameZone or type(where.zone) ~= "string" or where.zone == "" then return end
    local hint = E.GetTravelHint and E:GetTravelHint(step)
    if hint and type(hint.text) == "string" and hint.text ~= "" then
        return hint.text
    end
    if E.IsHardcoreProfile and E:IsHardcoreProfile(guide) then
        return L["Hardcore: no reviewed route to %s. Check your travel options."]:format(where.zone)
    end
    return L["Destination: %s. Check travel options before leaving this zone."]:format(where.zone)
end

E:RegisterNoteLine("campaignRequiredTravel", CC.RequiredTravel, 9)

-- Report the alternatives for a pickup without changing the selected route.
function CC.AlternativePrerequisites(step, guide, done, held, applies, skipped, includeMandatory, countOnly)
    local group = type(step) == "table" and step.pre
    local required = type(group) == "table" and (tonumber(step.preNeed) or (includeMandatory and #group))
    if not required or step.action ~= "ACCEPT" or required < 1
        or required % 1 ~= 0 or required > #group or (not includeMandatory and required == #group) then return end

    local missing, seen, options, available = required, {}, not countOnly and {} or nil, 0
    for _, raw in ipairs(group) do
        local id = tonumber(raw)
        if id and id > 0 and id % 1 == 0 and not seen[id] then
            seen[id] = true
            if done(id) then
                missing = missing - 1
            else
                available = available + 1
                if options then options[available] = { id = id, held = held(id) } end
            end
        end
    end
    if missing <= 0 or missing > available then return end
    -- A tracker line only quotes the gap. Find route positions and held
    -- alternatives when the player actually asks for the recovery details.
    if countOnly then return missing end

    local byID = {}
    for _, option in ipairs(options) do byID[option.id] = option end
    local remaining = #options * 2
    for index, candidate in ipairs(guide.steps or {}) do
        local action = candidate.action
        local option = (action == "ACCEPT" or action == "TURNIN") and byID[tonumber(candidate.questId)]
        if option
            and applies(candidate) and not skipped(index) then
            local key = action == "ACCEPT" and "pickup" or "turnIn"
            if not option[key] then
                option[key] = index
                remaining = remaining - 1
                if remaining == 0 then break end
            end
        end
    end
    table.sort(options, function(a, b)
        if not not a.held ~= not not b.held then return a.held and true or false end
        local firstA, firstB = a.pickup or a.turnIn or math.huge, b.pickup or b.turnIn or math.huge
        if firstA ~= firstB then return firstA < firstB end
        return a.id < b.id
    end)
    return missing, options
end

function CC:StepRecovery(step, guide, countOnly)
    if not step or not guide then return end
    if step.action == "ACCEPT" then
        if step.questId and (OnQuest(step.questId) or Done(step.questId)) then return end
        local target = self:PickupLevelGap(step)
        if target then return { text = L["Reach level %d before accepting this quest."]:format(target), action = "bridge" } end
        local needed, options = self.AlternativePrerequisites(step, guide, Done, OnQuest,
            function(s) return E:IsStepApplicable(s) end,
            function(i) return E:IsStepSkipped(guide.id, i) end, true, countOnly)
        if needed then return { text = L["Complete %d more quest prerequisites."]:format(needed), options = options } end
        if E:QuestAvailability(step, guide) == "closed" then
            return { text = L["This pickup is unavailable on the current quest branch."] }
        end
    end
    local travel = E.Travel
    local handoff = travel and travel.HandoffLine and travel:HandoffLine(step)
    if handoff and step.manualEntrance then return { text = handoff, action = "travel" } end
end

E:RegisterNoteLine("campaignRecovery", function(step, guide)
    local recovery = CC:StepRecovery(step, guide, true)
    return recovery and recovery.text
end, 8)

function CC:SayAlternatives()
    local step, _, guide = E:GetActiveStep()
    if not step or not guide then return Say(L["No active alternative prerequisite group."]) end
    local needed, options = self.AlternativePrerequisites(step, guide, Done, OnQuest,
        function(s) return E:IsStepApplicable(s) end,
        function(i) return E:IsStepSkipped(guide.id, i) end)
    if not needed then return Say(L["No active alternative prerequisite group."]) end
    Say(L["Complete %d more prerequisites for %s."]:format(needed, Title(step.questId)))
    for _, option in ipairs(options) do
        local name = Title(option.id)
        if option.held then Say(L["%s is already in your quest log."]:format(name)) end
        if option.pickup then Say(L["%s pickup is listed at step %d."]:format(name, option.pickup)) end
        if option.turnIn then Say(L["%s turn-in is listed at step %d."]:format(name, option.turnIn)) end
        if not option.held and not option.pickup and not option.turnIn then
            Say(L["%s has no applicable step in this chapter."]:format(name))
        end
    end
end
CC.CampaignWords.alternatives = function() CC:SayAlternatives() end

-- Match the authored dungeon label exactly. A similar name can refer to a
-- different wing or an entrance on a different map.
function CC.DungeonApproach(step, guide, walkthroughs, inside, map, floors)
    if type(step) ~= "table" then return end
    local action = step.action
    local dungeon = guide and guide.kind == "walkthrough" and guide or nil
    if not dungeon then
        if action == "ACCEPT" or action == "TURNIN" or type(step.dungeon) ~= "string" then return end
        local function normalize(name)
            return type(name) == "string" and name:lower():gsub("^the ", "") or nil
        end
        local wanted = normalize(step.dungeon)
        for _, candidate in pairs(walkthroughs or {}) do
            if normalize(candidate.dungeon or candidate.title) == wanted then
                if dungeon then return end
                dungeon = candidate
            end
        end
    end
    if not dungeon then return end
    if inside(dungeon) then
        local target = tonumber(step.zoneMapId)
        for _, floor in ipairs(floors(dungeon) or {}) do
            if floor.map == target and floor.map ~= map and floor.map < 1000000 then
                return { dungeon = dungeon, floor = floor }
            end
        end
        return
    end
    local entrance = dungeon.entrance
    if type(entrance) == "table" then return { dungeon = dungeon, entrance = entrance } end
end

function CC.DungeonTravelLine(step, guide)
    local data, atlas, walkthrough = E.DungeonData, E.DungeonAtlas, E.Walkthrough
    if not (data and atlas and walkthrough) then return end
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    local approach = CC.DungeonApproach(step, guide, data:Walkthroughs(),
        function(g) return walkthrough:IsInside(g) end, map,
        function(g) return atlas.FloorCoverage(g, atlas.Floors(g.instanceId)) end)
    if not approach then return end
    if approach.entrance then
        local id, x, y = E:GetStepPoint(approach.entrance)
        if not id then return end
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
        local name = info and Plain(info.name) or tostring(id)
        return L["Dungeon entrance in %s at %.1f, %.1f."]:format(name, x * 100, y * 100)
    end
    local floor = approach.floor
    local name = floor.name or tostring(floor.map)
    if floor.state == "checked" then return L["Objective floor: %s. See the dungeon atlas for its route."]:format(name) end
    return L["Objective floor: %s. Check the stairs or portal in game."]:format(name)
end

E:RegisterNoteLine("campaignDungeonTravel", function(step, guide)
    if not step or not (step.dungeon or (guide and guide.kind == "walkthrough")) then return end
    return CC.DungeonTravelLine(step, guide)
end, 10)

-- Keep the original indices so a filtered branch cannot inherit the terrain
-- evidence of a different authored leg.
function CC.RequiredLegs(guide, first, applies, skipped, point, evidence, directDistance)
    local rows, previous = {}, nil
    for index = first, #guide.steps do
        local step = guide.steps[index]
        if not step.optional and applies(step) and not skipped(index) then
            local map, x, y = point(step)
            if previous then
                local reason, detail
                if not map or not previous.map then
                    reason = "missing"
                elseif previous.step.action == "FLY" or previous.step.action == "HEARTH" then
                    reason = "transport"
                elseif previous.map ~= map then
                    reason = "crossZone"
                elseif previous.index + 1 ~= index then
                    -- This is an independently modeled point-to-point leg.
                    -- It does not inherit adjacency or authorize a shortcut.
                    if not step.gameWaypoint and not previous.step.gameWaypoint and directDistance
                        and directDistance(map, previous.x, previous.y, x, y) ~= nil then
                        reason = "filteredModeled"
                    else
                        reason = "filtered"
                    end
                elseif previous.x ~= x or previous.y ~= y then
                    reason, detail = evidence(previous, {step=step,index=index,map=map,x=x,y=y})
                end
                if reason then
                    rows[#rows+1] = {from=previous.index,to=index,reason=reason,map=map,detail=detail}
                end
            end
            previous = {step=step,index=index,map=map,x=x,y=y}
        end
    end
    return rows
end

local requiredTravelLabels = {
    nearbyFloor = L["Nearby approach on an alternate floor. Confirm floor and entrance in game."],
    nearbyApproach = L["Nearby dry approach candidate. Check the final approach in game."],
    alternateFloor = L["A modeled connection depends on the endpoint floor. Check the entrance in game."],
    filteredModeled = L["Steps omitted. Independent terrain distance available."],
    missing = L["Missing waypoint"], transport = L["Flight or hearth handoff"],
    crossZone = L["Cross-map handoff"], filtered = L["Branch or optional steps omitted"],
    disconnected = L["No connection in the offline dry graph."],
    limit = L["Offline search limit reached. Connection unknown."],
    floor = L["Check the floor or entrance at one of these points."],
    unresolved = L["No terrain distance available."],
}

CC.CampaignWords.requiredtravel = function()
    local _, index, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is running."]) end
    local nav = E.TerrainNavigation
    local rows = CC.RequiredLegs(guide, index or 1,
        function(s) return E:IsStepApplicable(s) end,
        function(i) return E:IsStepSkipped(guide.id, i) end,
        function(s) return E:GetStepPoint(s) end,
        function(a, b)
            if not nav then return "unresolved" end
            local proof = nav:BasePreviewEvidence({mapID=b.map,points={a,b}})
            local leg = proof.details[1]
            if leg and (leg.layeredYards or leg.modeledYards) then return end
            if not a.step.gameWaypoint and not b.step.gameWaypoint and nav.ConditionalFloorCost
                and nav:ConditionalFloorCost(b.map,a.x,a.y,b.x,b.y) then
                return "alternateFloor"
            end
            if not a.step.gameWaypoint and not b.step.gameWaypoint and nav.NearbyCampaignApproach then
                local candidate = nav:NearbyCampaignApproach(b.map,a.x,a.y,b.x,b.y)
                if candidate then
                    return candidate[6] and "nearbyFloor" or "nearbyApproach", L["Check %.1f, %.1f to %.1f, %.1f. Modeled distance %.1f yd."]:format(
                        candidate[1]*100,candidate[2]*100,candidate[3]*100,candidate[4]*100,candidate[5])
                end
            end
            return leg and (leg.searchFailure or (leg.endpointStatus=="floor" and "floor")) or "unresolved"
        end,
        nav and function(...) return nav:DirectedCampaignCost(...) end)
    Say(L["Required travel review: %d legs flagged for review."]:format(#rows))
    for i=1, math.min(#rows,20) do
        local leg = rows[i]
        Say(L["Steps %d to %d: %s"]:format(leg.from,leg.to,requiredTravelLabels[leg.reason]))
        if leg.detail then Say(leg.detail) end
    end
    if #rows>20 then Say(L["...and %d more."]:format(#rows-20)) end
end
