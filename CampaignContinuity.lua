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
                    local ok = true
                    for _, p in ipairs(look.pre(s)) do if not look.done(p) then ok = false; break end end
                    if ok then return i, passed end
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
        if not r.xp then unknown = unknown + 1
        elseif r.how == "learned" then learned = learned + r.xp; known = known + r.xp; n = n + 1
        else est = est + r.xp; known = known + r.xp; n = n + 1 end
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
    if (opts.combatMinutes or 0) > 0 then
        combat = opts.combatMinutes * (opts.killsAMinute or 1) * (opts.killXP or (5 * (opts.level or 1) + 45))
        high = high + combat
        a[#a + 1] = (L["Optional fighting: none at the low end; at the high end %d minutes of same-level kills on the way."]):format(math.floor(opts.combatMinutes))
    else
        a[#a + 1] = L["Monsters killed on the way aren't counted."]
    end
    if (opts.rested or 0) > 0 and combat > 0 then
        local bonus = math.min(opts.rested, combat)
        high = high + bonus
        a[#a + 1] = (L["Rested XP doubles monster experience only: up to %d more at the high end."]):format(math.floor(bonus))
    elseif (opts.rested or 0) > 0 then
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
    local e = { path = path, quest = tonumber(quest), at = at, level = level }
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
    for i, s in ipairs(guide.steps or {}) do
        if s.action == "TURNIN" and tonumber(s.questId) == cp.quest and (cp.path == "main" or CC.PathOf(s) == cp.path) then
            return math.min(i + 1, #guide.steps + 1)
        end
    end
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
    for _, s in ipairs(guide.steps) do
        if s.action == "TURNIN" and tonumber(s.questId) == quest and E:IsStepApplicable(s) then
            CC.Record(Checkpoints(true), guide.id, s, quest, Now(), PlayerLevel())
            return
        end
    end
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
    local _, hi = range(guide)
    local lo = range(nextGuide)
    if hi and lo and lo > hi then return hi, lo end
    return nil
end

-- A short plan from level `from` to `to`. look = { reps = questRep table,
-- side, done(q), onRoute(q), grindMinutes(from, to) }. Returns { from, to,
-- quests = { { quest, level, map, x, y } }, grindMinutes }.
function CC.BridgePlan(from, to, look)
    local list = {}
    for q, r in pairs(look.reps or {}) do
        local lv, rl = tonumber(r.lv), tonumber(r.rl) or 1
        if lv and lv >= from and lv <= to + 1 and rl <= from and (not r.sd or not look.side or r.sd == look.side)
            and not r.p and type(r.g) == "table" and not look.done(q) and not look.onRoute(q) then
            list[#list + 1] = { quest = q, level = lv, map = r.g[1], x = r.g[2], y = r.g[3] }
        end
    end
    -- Keep the map with the most quests first, so the plan stays in one place.
    local count = {}
    for _, e in ipairs(list) do count[e.map] = (count[e.map] or 0) + 1 end
    table.sort(list, function(a, b)
        if a.map ~= b.map then
            if count[a.map] ~= count[b.map] then return count[a.map] > count[b.map] end
            return (a.map or 0) < (b.map or 0)
        end
        if a.level ~= b.level then return a.level < b.level end
        return a.quest < b.quest
    end)
    local quests = {}
    for i = 1, math.min(CC.BRIDGE_QUESTS, #list) do quests[i] = list[i] end
    return { from = from, to = to, quests = quests, grindMinutes = look.grindMinutes and look.grindMinutes(from, to) or nil }
end

function CC:Bridge()
    local guide = E:GetActiveGuide()
    local SA = E.StartAnywhere
    if not (guide and SA) then return nil, L["No guide is running."] end
    local nextG = guide.nextGuideId and E:GetGuide(guide.nextGuideId)
    if not nextG then return nil, L["This route doesn't lead on to another part."] end
    local from, to = CC.Gap(guide, nextG, function(g) return SA:LevelRange(g) end)
    if not from then return nil, (L["%s ends where %s begins: no gap to bridge."]):format(guide.title or guide.id, nextG.title or nextG.id) end
    local d = E.QuestMastery and E.QuestMastery.Data and E.QuestMastery.Data(true)
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    local used = {}
    for _, g in pairs(E:GetAllGuides() or {}) do
        for _, s in ipairs(g.steps or {}) do if s.questId then used[tonumber(s.questId) or 0] = true end end
    end
    local Lab = E.LevelingLab
    local plan = CC.BridgePlan(from, to, {
        reps = d and d.questRep or {}, side = side == "Alliance" and "A" or side == "Horde" and "H" or nil,
        done = Done, onRoute = function(q) return used[q] end,
        grindMinutes = Lab and Lab.GrindMinutes and function(a, b) return Lab.GrindMinutes(a, 0, b) end or nil,
    })
    plan.guide, plan.nextGuide = guide, nextG
    return plan
end

function CC:SayBridge()
    local plan, why = self:Bridge()
    if not plan then return Say(why) end
    local QM = E.QuestMastery or {}
    Say((L["%s ends at level %d and %s starts at %d. A plan to bridge the gap, for you to review:"]):format(
        plan.guide.title or plan.guide.id, plan.from, plan.nextGuide.title or plan.nextGuide.id, plan.to))
    if #plan.quests == 0 then AetherGuide.Out("  " .. L["The reference has no quests of those levels off your routes."]) end
    for i, e in ipairs(plan.quests) do
        local where = QM.MapName and QM.MapName(e.map) or tostring(e.map)
        AetherGuide.Out(("  %d. %s (%s) %s (%.0f, %.0f)"):format(i, Title(e.quest), (L["level %d"]):format(e.level), where, e.x or 0, e.y or 0))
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
        if s.action == "ACCEPT" and s.questId and look.applies(s, i) and not look.done(tonumber(s.questId)) then
            for _, p in ipairs(look.pre(s)) do
                if not look.done(p) and not look.onQuest(p) and not seenPre[p] then
                    seenPre[p] = true
                    pre[#pre + 1] = { quest = p, need = tonumber(s.questId), step = route[p] }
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
        out.lines[#out.lines + 1] = (L["%s needs %s first%s."]):format(Title(p.need), Title(p.quest),
            p.step and (" (" .. (L["step %d"]):format(p.step) .. ")") or "")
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
        local lvl, xp, sec = tonumber(s.fromLevel), tonumber(s.xp) or 0, tonumber(s.seconds) or 0
        local need = lvl and xpFor(lvl)
        if lvl and need and need > 0 and sec >= 300 and xp > 0 then
            local band = math.floor(lvl / CC.BAND) * CC.BAND
            local b = bands[band]
            if not b then b = { band = band, shares = {}, obj = 0, catTotal = 0 }; bands[band] = b end
            b.shares[#b.shares + 1] = xp / need / (sec / 3600)
            for k, v in pairs(type(s.cats) == "table" and s.cats or {}) do
                v = tonumber(v) or 0
                if k ~= "away" then b.catTotal = b.catTotal + v end
                if k == "objective" then b.obj = b.obj + v end
            end
        end
    end
    local out = {}
    for _, b in pairs(bands) do
        table.sort(b.shares)
        local n = #b.shares
        local med = n % 2 == 1 and b.shares[(n + 1) / 2] or (b.shares[n / 2] + b.shares[n / 2 + 1]) / 2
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

function CC.OptionalLook(guide)
    local follow = RouteFollowersFn(guide)
    local QI, QS, QF = E.QuestIntel, E.QuestState, E.QuestForecast
    return {
        opens = function(q)
            local f = follow(q)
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
    if optCache[key] == nil then optCache[key] = CC.OptionalLine(CC.OptionalValue(guide, idx, CC.OptionalLook(guide))) end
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

-- /ag campaign checkpoints, bridge
CC.CampaignWords = {
    checkpoints = function(rest) CC:SayCheckpoints(rest) end,
    checkpoint = function(rest) CC:SayCheckpoints(rest) end,
    bridge = function() CC:SayBridge() end,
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
