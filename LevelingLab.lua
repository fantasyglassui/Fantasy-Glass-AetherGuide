-- AetherGuide/LevelingLab.lua
-- 8.0 phase 16, the leveling lab: plays a route forward before you play it.
--
--   * Campaign simulator (8160): /ag lab sim [route] plays a whole route
--     (the guide and every part after it) with a pretend character: the
--     level reached in each part, the steps it couldn't play (a hand-in for a
--     quest the route never gives, a pickup above the level the quests reach)
--     and the time by the same simple time model every route feature uses.
--     It runs a little each frame (E:AddJob), never all at once.
--   * Route benchmark (8154): /ag lab bench plays every loaded route you can
--     follow with the same assumptions and lists them side by side. The repo
--     tool tools/leveling_bench.lua does the same for route files.
--   * Strategy comparison (8151): /ag lab compare <from> <to> sets the loaded
--     routes against killing monsters only, quests with dungeons, and your
--     own pace, over a level range.
--
-- Where a quest's experience comes from, best first, and how sure it is:
--   1. the packs' reference data (RouteData questXP, a quest's level and
--      full XP), read through the shared entity layer: "verified";
--   2. your own hand-in of it (QuestRate.lua): "verified";
--   3. your hand-ins of quests of about the same level (QuestXP.lua):
--      "estimated";
--   4. nothing: the quest counts as unknown and adds no experience.
-- Monsters killed on the way and level-up stops are always estimates: a
-- same-level kill gives 5 x level + 45 XP, about one a minute (the route
-- planner's own time model), and the monsters on the way give as much again
-- as the quests unless your own experience breakdown (XPSources.lua) says
-- otherwise. Every result says how sure it is with the shared words.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local Lab = E.LevelingLab or {}
E.LevelingLab = Lab

Lab.MAX_LEVEL = 60
Lab.KILLS_A_MINUTE = 1     -- the time model's same-level kills a minute (an estimate)
Lab.DUNGEON_FACTOR = 1.5   -- a dungeon's monsters give this much more a minute (the time model)
Lab.GROUP_MINUTES = 10     -- finding a group, per dungeon run (the time model)
Lab.KILL_RATIO = 1         -- monsters on the way give this share of the quests' XP (the planner's assumption)
Lab.JOB_STEPS = 200        -- steps one job call plays
Lab.MAX_GUIDES = 40        -- parts followed through nextGuideId
Lab.CONF = { data = 0.9, learned = 0.9, estimate = 0.5, model = 0.4 }
Lab.subs = Lab.subs or {}  -- /ag lab <word>: other lab files add theirs here
Lab.subOrder = Lab.subOrder or {}

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function FormatXP(n)
    return E.Pace and E.Pace.FormatXP and E.Pace.FormatXP(n) or tostring(math.floor((n or 0) + 0.5))
end
local function FormatMinutes(m)
    m = math.max(0, m or 0)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(m * 60) end
    return ("%dh %dm"):format(math.floor(m / 60), math.floor(m % 60))
end
Lab.FormatXP, Lab.FormatMinutes = FormatXP, FormatMinutes

---------------------------------------------------------------------------
-- Experience arithmetic (pure)
---------------------------------------------------------------------------

-- The game's share of a quest's experience by how far under you it is.
function Lab.Factor(diff)
    local QXP = E.QuestXP
    if QXP and QXP.Factor then return QXP.Factor(diff) end
    diff = tonumber(diff) or 0
    if diff <= 5 then return 1 elseif diff == 6 then return 0.8 elseif diff == 7 then return 0.6
    elseif diff == 8 then return 0.4 elseif diff == 9 then return 0.2 end
    return 0.1
end

-- What a quest with full XP `base` (quest level ql) gives at `level`. Pure.
function Lab.AtLevel(base, ql, level)
    if not base or (level or 0) >= Lab.MAX_LEVEL then return 0 end
    local f = ql and Lab.Factor((level or ql) - ql) or 1
    return math.floor(base * f + 0.5)
end

-- A same-level monster's experience (an estimate the route planner uses too).
function Lab.KillXP(level) return 5 * (tonumber(level) or 1) + 45 end

local function XPFor(level)
    local P = E.Pace
    return P and P.XPForLevel and P.XPForLevel(level) or nil
end
Lab.XPFor = XPFor

-- Experience from (level, xp) up to `target`. Pure on xpFor.
function Lab.XPToReach(level, xp, target, xpFor)
    xpFor = xpFor or XPFor
    local need = 0
    for l = level, math.min(target, Lab.MAX_LEVEL) - 1 do need = need + (xpFor(l) or 0) end
    return math.max(0, need - (xp or 0))
end

-- Minutes killing monsters takes to go from (level, xp) to target. Pure.
function Lab.GrindMinutes(level, xp, target, xpFor, dungeon)
    xpFor = xpFor or XPFor
    local minutes, have = 0, xp or 0
    for l = level, math.min(target, Lab.MAX_LEVEL) - 1 do
        local need = math.max(0, (xpFor(l) or 0) - have)
        have = 0
        local rate = Lab.KillXP(l) * Lab.KILLS_A_MINUTE * (dungeon and Lab.DUNGEON_FACTOR or 1)
        minutes = minutes + need / rate
    end
    return minutes
end

---------------------------------------------------------------------------
-- Where each quest's experience comes from
---------------------------------------------------------------------------

-- The packs' quest XP, as an entity source, so the rest of 8.0 sees it too.
if E.RegisterEntitySource then
    E:RegisterEntitySource("routeXP", {
        kinds = { quest = true }, trust = Lab.CONF.data,
        get = function(kind, id)
            local RD = E.RouteData
            local v = RD and RD.questXP and RD.questXP[tonumber(id)]
            if v then return { xp = v[2], xpLevel = v[1] } end
            return nil
        end,
    })
end

local function QuestLevel(q) return (E.QuestLevel and E:QuestLevel(q)) or nil end

-- A quest's full XP: base, quest level, how ("data", "learned",
-- "estimate") and confidence, or nil.
Lab.cache = {}
function Lab:Source(q)
    q = tonumber(q)
    if not q then return nil end
    local hit = self.cache[q]
    if hit ~= nil then
        if not hit then return nil end
        return hit[1], hit[2], hit[3], hit[4]
    end
    local base, ql, how
    local rec = E.Entity and E:Entity("quest", q)
    if rec and tonumber(rec.xp) then
        base, ql, how = tonumber(rec.xp), tonumber(rec.xpLevel) or QuestLevel(q), "data"
    else
        local RD = E.RouteData
        local v = RD and RD.questXP and RD.questXP[q]
        if v then base, ql, how = v[2], v[1], "data" end
    end
    if not base then
        ql = QuestLevel(q)
        local QXP, QR = E.QuestXP, E.QuestRate
        local data = QR and QR.Data and QR.Data() or {}
        if QXP and QXP.Base and data[q] then base, how = QXP.Base(data[q], ql), "learned" end
        if not base and QXP and QXP.Usual then base, how = QXP.Usual(data, ql, QuestLevel), "estimate" end
    end
    if not base then self.cache[q] = false; return nil end
    local conf = Lab.CONF[how] or Lab.CONF.estimate
    self.cache[q] = { base, ql, how, conf }
    return base, ql, how, conf
end

function Lab:Forget()
    self.cache = {}
    if E.ForgetEntities then E:ForgetEntities() end
end
E:RegisterCallback("ROUTE_DATA_REGISTERED", function() Lab:Forget() end)
E:OnGameEvent("QUEST_TURNED_IN", "LevelingLab", function() Lab.cache = {}; Lab.aheadCache = nil end)
E:OnGameEvent("PLAYER_LEVEL_UP", "LevelingLab", function() Lab.aheadCache = nil end)

-- The monsters' share next to quest XP: your own (XPSources.lua) once there
-- is enough of it, otherwise the planner's assumption. ratio, how.
function Lab:KillRatio()
    local XS = E.XPSources
    local mine = XS and XS.KillRatio and XS:KillRatio()
    if mine then return mine, "learned" end
    return Lab.KILL_RATIO, "model"
end

---------------------------------------------------------------------------
-- The simulator (pure on ctx)
--
-- ctx = {
--   level, xp                       where the pretend character starts
--   applicable(step, guide, idx)    does the step apply (default: all)
--   source(q) -> base, ql, how, conf   the quest's full XP
--   xpFor(level)                    XP a level takes
--   minutes(run, step)              the time model for one step (default 0)
--   killRatio                       monsters on the way, share of quest XP
--   onQuest(q)                      quests the character already has
--   rows                            keep a row per hand-in (for the advisors)
--   trace                           keep { guide, idx, step, level, minutes } per step played
-- }
---------------------------------------------------------------------------
function Lab.NewRun(ctx)
    ctx = ctx or {}
    ctx.xpFor = ctx.xpFor or XPFor
    local level = math.max(1, math.min(Lab.MAX_LEVEL, tonumber(ctx.level) or 1))
    return {
        ctx = ctx, level = level, xp = tonumber(ctx.xp) or 0, startLevel = level,
        questXP = 0, killXP = 0, grindXP = 0, grindMinutes = 0, minutes = 0, steps = 0,
        data = 0, learned = 0, estimated = 0, unknown = 0, conf = nil,
        stuck = {}, gaps = {}, rows = {}, trace = {}, open = {}, done = {}, parts = {}, part = nil,
        reached = { [level] = 0 }, top = level,
    }
end

-- 9.0 (9030): the minute each level is first reached, for comparing routes
-- over the same levels and against your own times.
local function Reached(run)
    while run.top < run.level do
        run.top = run.top + 1
        run.reached[run.top] = run.minutes + run.grindMinutes
    end
end
Lab.Reached = Reached

local function AddXP(run, amount)
    if run.level >= Lab.MAX_LEVEL or not amount or amount <= 0 then return end
    run.xp = run.xp + amount
    local xpFor = run.ctx.xpFor
    while run.level < Lab.MAX_LEVEL do
        local max = xpFor(run.level)
        if not max or max <= 0 or run.xp < max then break end
        run.xp, run.level = run.xp - max, run.level + 1
    end
    if run.level >= Lab.MAX_LEVEL then run.xp = 0 end
end
Lab.AddXP = AddXP

-- Kill monsters up to `target` (a level-up stop or a gap).
function Lab.GrindTo(run, target, dungeon)
    target = math.min(tonumber(target) or 0, Lab.MAX_LEVEL)
    if target <= run.level then return 0 end
    local need = Lab.XPToReach(run.level, run.xp, target, run.ctx.xpFor)
    local m = Lab.GrindMinutes(run.level, run.xp, target, run.ctx.xpFor, dungeon)
    run.grindXP, run.grindMinutes = run.grindXP + need, run.grindMinutes + m
    run.level, run.xp = target, 0
    if run.reached then Reached(run) end
    return need
end

local function Part(run, guide)
    local id = guide and guide.id or "?"
    if run.part and run.part.id == id then return run.part end
    local p = { id = id, title = guide and guide.title or id, startLevel = run.level, minutes = 0,
        questXP = 0, grindMinutes = 0, stuck = 0, gaps = 0, steps = 0 }
    run.parts[#run.parts + 1] = p
    run.part = p
    return p
end

local function Stuck(run, part, guide, idx, step, why)
    local list = run.stuck
    part.stuck = part.stuck + 1
    if #list < 200 then
        list[#list + 1] = { guide = guide and guide.id, idx = idx, quest = tonumber(step.questId), action = step.action, why = why }
    end
end

-- Plays one step.
function Lab.Play(run, guide, idx, step)
    local ctx = run.ctx
    if type(step) ~= "table" then return end
    if ctx.applicable and not ctx.applicable(step, guide, idx) then return end
    local part = Part(run, guide)
    run.steps, part.steps = run.steps + 1, part.steps + 1
    local m = ctx.minutes and ctx.minutes(run, step) or 0
    run.minutes, part.minutes = run.minutes + m, part.minutes + m
    if ctx.trace then
        run.trace[#run.trace + 1] = { guide = guide, idx = idx, step = step, level = run.level, minutes = run.minutes + run.grindMinutes }
    end
    local a, q = step.action, tonumber(step.questId)
    local has = q and (run.open[q] or (ctx.onQuest and ctx.onQuest(q)))
    if a == "ACCEPT" and q then
        local need = tonumber(step.minLevel)
        if need and need > run.level then
            run.gaps[#run.gaps + 1] = { guide = guide and guide.id, idx = idx, quest = q, need = need, have = run.level }
            part.gaps = part.gaps + 1
            local before = run.grindMinutes
            Lab.GrindTo(run, need)
            part.grindMinutes = part.grindMinutes + (run.grindMinutes - before)
        end
        if not run.done[q] then run.open[q] = true end
    elseif a == "COMPLETE" and q then
        if not has and not run.done[q] and not step.optional then Stuck(run, part, guide, idx, step, "never given") end
    elseif a == "TURNIN" and q and not run.done[q] then
        if not has then
            if not step.optional then Stuck(run, part, guide, idx, step, "never given") end
            return
        end
        run.open[q], run.done[q] = nil, true
        local base, ql, how, conf = (ctx.source or function() end)(q)
        local gain = base and Lab.AtLevel(base, ql, run.level) or nil
        if gain then
            if how == "data" then run.data = run.data + 1
            elseif how == "learned" then run.learned = run.learned + 1
            else run.estimated = run.estimated + 1 end
            run.conf = E.CombineConfidence and E:CombineConfidence(run.conf, conf) or conf
            local kills = math.floor(gain * (ctx.killRatio or 0) + 0.5)
            if run.level >= Lab.MAX_LEVEL then kills = 0 end
            run.questXP, part.questXP = run.questXP + gain, part.questXP + gain
            run.killXP = run.killXP + kills
            AddXP(run, gain + kills)
        else
            run.unknown = run.unknown + 1
        end
        if ctx.rows then
            run.rows[#run.rows + 1] = { guide = guide and guide.id, idx = idx, quest = q, level = run.level,
                xp = gain, how = how, ql = ql, base = base }
        end
    elseif a == "GRIND" then
        local before = run.grindMinutes
        Lab.GrindTo(run, tonumber(step.level), step.dungeon)
        part.grindMinutes = part.grindMinutes + (run.grindMinutes - before)
    end
    if run.reached then Reached(run) end
    part.endLevel = run.level
end

-- The parts of a route from `first`, following nextGuideId.
function Lab.Chain(first, getGuide, max)
    local out, seen = {}, {}
    local g = first
    getGuide = getGuide or function(id) return E:GetGuide(id) end
    while type(g) == "table" and g.id and not seen[g.id] and #out < (max or Lab.MAX_GUIDES) do
        seen[g.id] = true
        out[#out + 1] = g
        g = g.nextGuideId and getGuide(g.nextGuideId)
    end
    return out
end

-- Plays guides[] from (guide gi, step si); at most `budget` steps. Returns
-- the next (gi, si), or nil when the route is done.
function Lab.PlaySome(run, guides, gi, si, budget)
    gi, si = gi or 1, si or 1
    local n = 0
    while guides[gi] do
        local g = guides[gi]
        local steps = type(g.steps) == "table" and g.steps or {}
        while si <= #steps do
            Lab.Play(run, g, si, steps[si])
            si, n = si + 1, n + 1
            if budget and n >= budget then return gi, si end
        end
        gi, si = gi + 1, 1
    end
    return nil
end

-- Plays the guides all at once (tests, the repo tool, one-guide checks).
function Lab.PlayAll(run, guides)
    Lab.PlaySome(run, guides, 1, 1, nil)
    return Lab.Summary(run)
end

-- What a finished run says: totals, hours and how sure it is.
function Lab.Summary(run)
    local turnins = run.data + run.learned + run.estimated + run.unknown
    local known = run.data + run.learned
    local s = {
        startLevel = run.startLevel, endLevel = run.level, xp = run.xp,
        questXP = run.questXP, killXP = run.killXP, grindXP = run.grindXP,
        minutes = run.minutes + run.grindMinutes, routeMinutes = run.minutes, grindMinutes = run.grindMinutes,
        turnins = turnins, known = known, estimated = run.estimated, unknown = run.unknown,
        stuck = run.stuck, gaps = run.gaps, parts = run.parts, steps = run.steps, reached = run.reached,
    }
    -- Mostly unknown quests, or monsters doing most of the work: an estimate at best.
    local share = turnins > 0 and known / turnins or 0
    local conf = run.conf or Lab.CONF.model
    if share < 0.5 then conf = math.min(conf, Lab.CONF.model) end
    if turnins > 0 and known + run.estimated == 0 then conf = 0.2 end
    if run.grindXP > run.questXP then conf = math.min(conf, Lab.CONF.estimate) end
    if run.killXP > 0 then conf = math.min(conf, 0.79) end
    s.knownShare, s.confidence = share, conf
    s.label = E.ConfidenceLabel and E:ConfidenceLabel(conf) or ""
    return s
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function PlayerLevel()
    return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
end
Lab.PlayerLevel = PlayerLevel

-- The time model for one step: ClassTime's step minutes and walking.
function Lab.ModelMinutes(run, step)
    local CT = E.ClassTime
    if not (CT and CT.ActionMinutes) then return 0 end
    local m = CT.ActionMinutes(step)
    if step.action == "GRIND" then return 0 end
    local ok, c, x, y = pcall(E.GetStepWorldPos, E, step)
    local w = ok and x and { cont = c, x = x, y = y } or nil
    if CT.TravelMinutes then m = m + CT.TravelMinutes(run.pos, w, run.level, run.jumped) end
    run.jumped = (step.action == "FLY" and not step.learn) or (step.action == "HEARTH" and step.hearth ~= "SET")
    if w then run.pos = w end
    return m
end

-- The same time model from the route's map positions alone, with no game
-- maps (the repo tool, and routes on maps the game can't place): walking
-- inside a map by its size (GuideMapDimensions), a change of map counts as
-- a zone change; a map with no size counts only its zone changes.
function Lab.MapMinutes(run, step)
    local CT = E.ClassTime
    if not (CT and CT.ActionMinutes) or step.action == "GRIND" then return 0 end
    local m = CT.ActionMinutes(step)
    local map, x, y = tonumber(step.zoneMapId), tonumber(step.x), tonumber(step.y)
    local w
    if map and x and y then
        local dims = E.GuideMapDimensions and E.GuideMapDimensions[map]
        w = { cont = map, x = x / 100 * (dims and dims[1] or 0), y = y / 100 * (dims and dims[2] or 0) }
    end
    if CT.TravelMinutes then m = m + CT.TravelMinutes(run.mapPos, w, run.level, run.jumped) end
    run.jumped = (step.action == "FLY" and not step.learn) or (step.action == "HEARTH" and step.hearth ~= "SET")
    if w then run.mapPos = w end
    return m
end

-- A context for the player: opts = { level, xp, fromHere, killRatio, rows }.
function Lab:Context(opts)
    opts = opts or {}
    local ratio = opts.killRatio
    if ratio == nil then ratio = self:KillRatio() end
    local ctx = {
        level = opts.level or PlayerLevel(), xp = opts.xp or 0,
        applicable = function(step, guide, idx)
            if not E:IsStepApplicable(step) then return false end
            if opts.fromHere and guide and E.IsStepSkipped and E:IsStepSkipped(guide.id, idx) then return false end
            -- From your step on, quests you've already handed in are behind you.
            if opts.fromHere and step.questId and E.IsQuestDone and E:IsQuestDone(step.questId) then return false end
            return true
        end,
        source = function(q) return Lab:Source(q) end,
        xpFor = XPFor, minutes = Lab.ModelMinutes, killRatio = ratio, rows = opts.rows, trace = opts.trace,
    }
    if opts.applicable then ctx.applicable = opts.applicable end
    if opts.fromHere then
        ctx.onQuest = function(q)
            return (C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) == true) or false
        end
    end
    return ctx
end

-- Plays the route ahead from your step (synchronously, bounded): the run
-- and its summary. Used by the advisors (zones, overflow, gear, trainers).
Lab.AHEAD = 600
Lab.AHEAD_SECONDS = 15
function Lab:Ahead(steps, opts)
    local _, idx, guide = E:GetActiveStep()
    if not guide or not idx then return nil end
    opts = opts or {}
    local now = GetTime and GetTime() or 0
    local key = tostring(guide.id) .. ":" .. idx .. ":" .. tostring(steps)
    local c = Lab.aheadCache
    if not opts.applicable and opts.killRatio == nil and c and c.key == key and now - c.at < Lab.AHEAD_SECONDS then
        return c.run, c.s, guide, idx
    end
    local start = { fromHere = true, rows = true, trace = true, killRatio = opts.killRatio, applicable = opts.applicable }
    start.level = PlayerLevel()
    start.xp = tonumber(Plain(UnitXP and UnitXP("player"))) or 0
    local run = Lab.NewRun(self:Context(start))
    local guides = Lab.Chain(guide)
    local budget = steps or Lab.AHEAD
    local gi, si = 1, idx
    while guides[gi] and budget > 0 do
        local g = guides[gi]
        local last = math.min(#g.steps, si + budget - 1)
        for i = si, last do Lab.Play(run, g, i, g.steps[i]) end
        budget = budget - (last - si + 1)
        gi, si = gi + 1, 1
    end
    local s = Lab.Summary(run)
    if not opts.applicable and opts.killRatio == nil then Lab.aheadCache = { key = key, at = now, run = run, s = s } end
    return run, s, guide, idx
end

-- Plays a whole route a little each frame; done(summary, run) at the end.
-- Returns false when a run is already going.
function Lab:Simulate(first, opts, done)
    local guides = Lab.Chain(first)
    if #guides == 0 then return false end
    opts = opts or {}
    local run = Lab.NewRun(self:Context({ level = opts.level or tonumber(first.minLevel) or 1, xp = 0,
        killRatio = opts.killRatio, rows = opts.rows }))
    local gi, si = 1, 1
    local name = opts.job or "levelingLab"
    local step = function()
        gi, si = Lab.PlaySome(run, guides, gi, si, Lab.JOB_STEPS)
        if not gi then
            if done then done(Lab.Summary(run), run) end
            return true
        end
        return false
    end
    if not E.AddJob then while not step() do end; return true end
    return E:AddJob(name, step, { owner = "LevelingLab" })
end

-- The first part of every route the character can follow (no other part
-- leads to it), sorted by title.
function Lab:RouteStarts(all)
    local guides = E:GetAllGuides() or {}
    local pointed = {}
    for _, g in pairs(guides) do if g.nextGuideId then pointed[g.nextGuideId] = true end end
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    local out = {}
    for id, g in pairs(guides) do
        local fits = all or not g.faction or g.faction == "Both" or g.faction == side
        if not pointed[id] and fits and type(g.steps) == "table" and #g.steps > 0
            and g.kind ~= "walkthrough" and not g.repeatable and tonumber(g.maxLevel) then
            out[#out + 1] = g
        end
    end
    table.sort(out, function(a, b) return tostring(a.title or a.id) < tostring(b.title or b.id) end)
    return out
end

-- Find a route by id or a part of its title.
function Lab:Find(text)
    text = tostring(text or ""):lower()
    if text == "" then return nil end
    local guides = E:GetAllGuides() or {}
    if guides[text] then return guides[text] end
    for id, g in pairs(guides) do
        if tostring(id):lower() == text then return g end
    end
    for _, g in pairs(guides) do
        if tostring(g.title or ""):lower():find(text, 1, true) then return g end
    end
    return nil
end

---------------------------------------------------------------------------
-- What a run says, in words
---------------------------------------------------------------------------
function Lab.SourceLine(s)
    return (L["Quest experience: %d from the route data or your own hand-ins, %d estimated, %d unknown."])
        :format(s.known, s.estimated, s.unknown)
end

local WHY = { ["never given"] = "hands in a quest the route never gives" }
function Lab.StuckText(st)
    local title = st.quest and (E:QuestTitle(st.quest) or ("#" .. st.quest)) or ""
    return (L["%s step %d: %s (%s)."]):format(tostring(st.guide), st.idx or 0, L[WHY[st.why] or st.why], title)
end

function Lab:PrintSim(first, s)
    Say((L["Simulated %s: level %d to %d, about %s (%s)."]):format(first.title or first.id, s.startLevel, s.endLevel,
        FormatMinutes(s.minutes), s.label))
    AetherGuide.Out("  " .. Lab.SourceLine(s))
    AetherGuide.Out("  " .. (L["Quests %s XP, monsters on the way %s XP, level-up stops %s XP (%s)."]):format(
        FormatXP(s.questXP), FormatXP(s.killXP), FormatXP(s.grindXP), FormatMinutes(s.grindMinutes)))
    for i, p in ipairs(s.parts) do
        if i <= 12 then
            AetherGuide.Out(("    %s: %d > %d, %s%s"):format(p.title, p.startLevel, p.endLevel or p.startLevel, FormatMinutes(p.minutes + p.grindMinutes),
                p.stuck > 0 and (" " .. (L["(%d stuck)"]):format(p.stuck)) or ""))
        end
    end
    if #s.parts > 12 then AetherGuide.Out("    " .. (L["... and %d more parts."]):format(#s.parts - 12)) end
    if #s.stuck == 0 then
        AetherGuide.Out("  " .. L["No stuck steps."])
    else
        AetherGuide.Out("  " .. (L["%d stuck steps, first ones:"]):format(#s.stuck))
        for i = 1, math.min(5, #s.stuck) do AetherGuide.Out("    " .. Lab.StuckText(s.stuck[i])) end
    end
    if #s.gaps > 0 then
        local g = s.gaps[1]
        AetherGuide.Out("  " .. (L["%d pickups come before the quests get you to their level (first: step %d needs %d, you'd be %d); the time counts killing monsters for it."])
            :format(#s.gaps, g.idx or 0, g.need, g.have))
    end
    AetherGuide.Out("  " .. L["Times use the route planner's time model: good for comparing, not a promise."])
end

local function SimCommand(rest)
    local g = (rest and rest ~= "") and Lab:Find(rest) or E:GetActiveGuide()
    if not g then return Say(L["Name a route to simulate (its title or a part of it), or pick one first."]) end
    local first = g
    Say((L["Simulating %s and the parts after it..."]):format(first.title or first.id))
    local ok = Lab:Simulate(first, { job = "levelingLabSim" }, function(s) Lab:PrintSim(first, s) end)
    if not ok then Say(L["A simulation is already running; give it a moment."]) end
end

---------------------------------------------------------------------------
-- Route benchmark (8154): every route, the same assumptions
---------------------------------------------------------------------------
-- 9.0 (9030): the levels every route covers, so they're compared over the
-- same stretch: from the highest start to the lowest end. Pure. from, to or nil.
function Lab.CommonRange(results)
    local from, to
    for _, r in ipairs(results) do
        local s = r.s
        if s and s.reached then
            from = math.max(from or 0, s.startLevel)
            to = math.min(to or Lab.MAX_LEVEL, s.endLevel)
        end
    end
    if from and to and to > from then return from, to end
    return nil
end

-- Rows sorted quickest first. Routes start at different levels, and a level
-- at 40 takes far longer than one at 15, so routes are timed over the levels
-- they all cover (row.span minutes, row.range = { from, to }) whenever they
-- share some; otherwise by levels an hour, as before. Pure.
function Lab.BenchRows(results)
    local rows = {}
    for _, r in ipairs(results) do rows[#rows + 1] = r end
    local from, to = Lab.CommonRange(rows)
    if from then
        for _, r in ipairs(rows) do
            local reached = r.s.reached or {}
            local a, b = reached[from], reached[to]
            r.range = { from, to }
            r.span = (a and b) and (b - a) or nil
        end
        table.sort(rows, function(a, b)
            if (a.span ~= nil) ~= (b.span ~= nil) then return a.span ~= nil end
            if a.span and b.span and a.span ~= b.span then return a.span < b.span end
            return tostring(a.title) < tostring(b.title)
        end)
        return rows, from, to
    end
    for _, r in ipairs(rows) do r.range, r.span = nil, nil end
    table.sort(rows, function(a, b)
        local ar = a.s.minutes > 0 and (a.s.endLevel - a.s.startLevel) / a.s.minutes or 0
        local br = b.s.minutes > 0 and (b.s.endLevel - b.s.startLevel) / b.s.minutes or 0
        if ar ~= br then return ar > br end
        return tostring(a.title) < tostring(b.title)
    end)
    return rows
end

function Lab:Bench(done, all)
    local starts = self:RouteStarts(all)
    if #starts == 0 then return false end
    local results, i = {}, 0
    local function nextOne()
        i = i + 1
        local g = starts[i]
        if not g then return done(Lab.BenchRows(results)) end
        local ok = Lab:Simulate(g, { job = "levelingLabBench" .. i, killRatio = Lab.KILL_RATIO }, function(s)
            results[#results + 1] = { id = g.id, title = g.title or g.id, s = s }
            nextOne()
        end)
        if not ok then nextOne() end
    end
    nextOne()
    return true
end

function Lab.PrintBench(rows)
    Say((L["%d routes with the same assumptions (the route planner's time model, monsters on the way worth as much as the quests):"]):format(#rows))
    local range = rows[1] and rows[1].range
    if range then
        AetherGuide.Out("  " .. (L["Ranked by the time from level %d to %d, the levels every route covers, with the same character, rules and quest data."]):format(range[1], range[2]))
    end
    for n, r in ipairs(rows) do
        if n > 15 then AetherGuide.Out("    " .. (L["... and %d more."]):format(#rows - 15)); break end
        local s = r.s
        local span = r.range and (r.span and (L["%s for %d-%d"]):format(FormatMinutes(r.span), r.range[1], r.range[2]) or L["doesn't reach it"]) or nil
        AetherGuide.Out(("  %d. %s: %d > %d, %s%s, %s"):format(n, r.title, s.startLevel, s.endLevel, FormatMinutes(s.minutes),
            span and (" (" .. span .. ")") or "",
            (L["%d stuck, %d%% quest XP known, %s"]):format(#s.stuck, math.floor(s.knownShare * 100 + 0.5), s.label)))
    end
end

local function BenchCommand(rest)
    local all = rest == "all"
    Say(L["Playing every loaded route with the same assumptions..."])
    if not Lab:Bench(function(rows) Lab.PrintBench(rows) end, all) then
        Say(L["No routes loaded to compare. Open the guide menu to load a route pack first."])
    end
end

---------------------------------------------------------------------------
-- Strategy comparison (8151)
---------------------------------------------------------------------------
-- The ways to level from `from` to `to`: { { key, name, minutes, conf, note } },
-- quickest first. routes = bench rows (or nil); rates = { pace = XP an hour
-- from your play, grind = XP an hour from your grinding spots }. Pure on its inputs.
function Lab.Strategies(from, to, routes, rates, xpFor, dungeonMinutes)
    xpFor = xpFor or XPFor
    local need = Lab.XPToReach(from, 0, to, xpFor)
    local out = {}
    if need <= 0 then return out end
    out[#out + 1] = { key = "grind", name = L["Killing monsters only"],
        minutes = Lab.GrindMinutes(from, 0, to, xpFor), conf = Lab.CONF.model,
        note = L["same-level monsters, about one a minute"] }
    if rates and tonumber(rates.grind) and rates.grind > 0 then
        out[#out + 1] = { key = "grindmine", name = L["Your grinding spots"], minutes = need / rates.grind * 60,
            conf = Lab.CONF.estimate, note = L["from your own time at grinding spots"] }
    end
    local dm = Lab.GrindMinutes(from, 0, to, xpFor, true)
    local runs = math.ceil(dm / 30)
    out[#out + 1] = { key = "dungeon", name = L["Dungeons only"], minutes = dm + runs * Lab.GROUP_MINUTES,
        conf = Lab.CONF.model, note = L["half-hour runs, 10 minutes to find each group"] }
    if dungeonMinutes and dungeonMinutes > 0 then
        out[#out + 1] = { key = "questdungeon", name = L["Quests and dungeons"], minutes = dungeonMinutes,
            conf = Lab.CONF.model, note = L["the routes' quests, with the level-up stops done in dungeons"] }
    end
    if rates and tonumber(rates.pace) and rates.pace > 0 then
        out[#out + 1] = { key = "pace", name = L["At your own pace"], minutes = need / rates.pace * 60,
            conf = Lab.CONF.estimate, note = L["your recent experience an hour"] }
    end
    for _, r in ipairs(routes or {}) do
        out[#out + 1] = { key = "route:" .. tostring(r.id), name = r.title, minutes = r.minutes, conf = r.conf,
            note = r.note }
    end
    table.sort(out, function(a, b)
        if a.minutes ~= b.minutes then return a.minutes < b.minutes end
        return a.key < b.key
    end)
    return out
end

-- A route's time for a level range: its parts that overlap it, with the
-- level-up stops counted as monsters, or as dungeons. Pure on the run.
function Lab.RangeMinutes(run, from, to)
    local m, dm, any = 0, 0, false
    for _, p in ipairs(run.parts) do
        local lo, hi = p.startLevel, p.endLevel or p.startLevel
        if hi > from and lo < to then
            any = true
            local span = math.max(1, hi - lo)
            local share = math.max(0, math.min(hi, to) - math.max(lo, from)) / span
            if hi == lo then share = 1 end
            m = m + (p.minutes + p.grindMinutes) * share
            dm = dm + (p.minutes + p.grindMinutes / Lab.DUNGEON_FACTOR + (p.grindMinutes > 0 and Lab.GROUP_MINUTES or 0)) * share
        end
    end
    return any and m or nil, any and dm or nil
end

function Lab:Compare(from, to, done)
    local starts = self:RouteStarts()
    local routes, i, bestDungeon = {}, 0, nil
    local P = E.Pace
    local rates = { pace = P and P.EstimateRate and (P:EstimateRate()) or nil }
    local GS = E.GrindSpots
    if GS and GS.Rates then
        -- Every spot your class has ground at, together (XP an hour then).
        local xp, sec = 0, 0
        for _, r in pairs(GS:Rates() or {}) do
            if type(r) == "table" then xp, sec = xp + (tonumber(r.xp) or 0), sec + (tonumber(r.sec) or 0) end
        end
        if sec >= (GS.MIN_LEARNED or 600) and xp > 0 then rates.grind = xp * 3600 / sec end
    end
    local function finish()
        done(Lab.Strategies(from, to, routes, rates, XPFor, bestDungeon), from, to)
    end
    local function nextOne()
        i = i + 1
        local g = starts[i]
        if not g then return finish() end
        if (tonumber(g.minLevel) or 1) >= to then return nextOne() end
        local ok = Lab:Simulate(g, { job = "levelingLabCompare" .. i, level = math.max(from, tonumber(g.minLevel) or 1) }, function(s, run)
            local m, dm = Lab.RangeMinutes(run, from, to)
            if m and run.level >= to then
                routes[#routes + 1] = { id = g.id, title = g.title or g.id, minutes = m, conf = s.confidence,
                    note = (L["%d%% quest XP known"]):format(math.floor(s.knownShare * 100 + 0.5)) }
                if dm and (not bestDungeon or dm < bestDungeon) then bestDungeon = dm end
            end
            nextOne()
        end)
        if not ok then nextOne() end
    end
    nextOne()
end

function Lab.PrintStrategies(list, from, to)
    if #list == 0 then return Say(L["Nothing to compare for that level range."]) end
    Say((L["Ways to go from level %d to %d, quickest first:"]):format(from, to))
    for n, s in ipairs(list) do
        if n > 10 then break end
        local word = E.ConfidenceLabel and E:ConfidenceLabel(s.conf) or ""
        AetherGuide.Out(("  %d. %s: %s (%s%s)"):format(n, s.name, FormatMinutes(s.minutes), word, s.note and (", " .. s.note) or ""))
    end
    AetherGuide.Out("  " .. L["Estimates by the route planner's time model and your own play; the words say how sure each is."])
end

local function CompareCommand(rest)
    local a, b = tostring(rest or ""):match("^(%d+)%s*%-?%s*(%d*)")
    local level = PlayerLevel()
    local from = tonumber(a) or level
    local to = tonumber(b) or math.min(Lab.MAX_LEVEL, from + 10)
    if from > to then from, to = to, from end
    from, to = math.max(1, from), math.min(Lab.MAX_LEVEL, to)
    if from >= to then return Say(L["Give a level range, like /ag lab compare 20 30."]) end
    Say((L["Comparing ways to level from %d to %d..."]):format(from, to))
    Lab:Compare(from, to, Lab.PrintStrategies)
end

---------------------------------------------------------------------------
-- 9.0 (9029): modeled against observed quest experience. The model is the
-- route data's full XP at the level you handed the quest in; observed is what
-- the game gave you (QuestRate.lua keeps it). Your own hand-ins are never the
-- model here, or it would be compared with itself.
---------------------------------------------------------------------------
function Lab.DataXP(q)
    q = tonumber(q)
    if not q then return nil end
    local rec = E.Entity and E:Entity("quest", q)
    if rec and tonumber(rec.xp) then return tonumber(rec.xp), tonumber(rec.xpLevel) or QuestLevel(q) end
    local RD = E.RouteData
    local v = RD and RD.questXP and RD.questXP[q]
    if v then return v[2], v[1] end
    return nil
end

-- rows = { { quest, level, observed } } -> the same rows with modeled, from
-- dataXP(q) -> base, questLevel. Quests with no data or no level are left out. Pure.
function Lab.QuestErrorRows(observed, dataXP)
    local out = {}
    for _, r in ipairs(observed) do
        local base, ql = dataXP(r.quest)
        if base and r.level and r.observed and r.observed > 0 and r.level < Lab.MAX_LEVEL then
            out[#out + 1] = { quest = r.quest, level = r.level, observed = r.observed, modeled = Lab.AtLevel(base, ql, r.level), ql = ql }
        end
    end
    table.sort(out, function(a, b) return a.quest < b.quest end)
    return out
end

-- { n, mae (XP), mape (share), bias (share, + = the model gives too much),
--   within10 (share of rows within 10%), worst = row } or nil. Pure.
function Lab.PredictionError(rows)
    local n, abs, pct, signed, within, worst = 0, 0, 0, 0, 0, nil
    for _, r in ipairs(rows) do
        if r.observed and r.observed > 0 and r.modeled then
            local e = r.modeled - r.observed
            local share = e / r.observed
            n = n + 1
            abs, pct, signed = abs + math.abs(e), pct + math.abs(share), signed + share
            if math.abs(share) <= 0.10 then within = within + 1 end
            r.share = share
            if not worst or math.abs(share) > math.abs(worst.share) then worst = r end
        end
    end
    if n == 0 then return nil end
    return { n = n, mae = abs / n, mape = pct / n, bias = signed / n, within10 = within / n, worst = worst }
end

function Lab:ObservedQuests()
    local QR = E.QuestRate
    local data = QR and QR.Data and QR.Data() or {}
    local list = {}
    for q, rec in pairs(data) do
        if type(rec) == "table" and tonumber(q) then
            list[#list + 1] = { quest = tonumber(q), level = tonumber(rec.level), observed = tonumber(rec.xp) }
        end
    end
    return Lab.QuestErrorRows(list, Lab.DataXP)
end

function Lab.ErrorLines(e, killModel, killMine)
    local out = {}
    if not e then
        out[1] = L["No hand-ins to compare yet: quests you hand in with AetherGuide running, that the route data knows, are compared here."]
    else
        out[#out + 1] = (L["%d quests: the model is off by %s XP on average (%d%%), %s; %d%% are within 10%%."]):format(
            e.n, FormatXP(e.mae), math.floor(e.mape * 100 + 0.5),
            math.abs(e.bias) < 0.01 and L["with no lean either way"] or (e.bias > 0 and (L["about %d%% too high"]):format(math.floor(e.bias * 100 + 0.5))
                or (L["about %d%% too low"]):format(math.floor(-e.bias * 100 + 0.5))),
            math.floor(e.within10 * 100 + 0.5))
        local w = e.worst
        local title = E.QuestTitle and E:QuestTitle(w.quest) or ("#" .. w.quest)
        out[#out + 1] = (L["Furthest off: %s at level %d, modeled %s XP, the game gave %s."]):format(title, w.level, FormatXP(w.modeled), FormatXP(w.observed))
    end
    out[#out + 1] = (L["Monsters on the way: the model counts %d%% of the quests' XP; yours is %s."]):format(
        math.floor((killModel or Lab.KILL_RATIO) * 100 + 0.5), killMine and ("%d%%"):format(math.floor(killMine * 100 + 0.5)) or L["not learned yet"])
    out[#out + 1] = L["Assumptions: full XP up to five levels under the quest, less after; the level is the one you handed the quest in at; no XP at the top level."]
    return out
end

local function ErrorCommand()
    Say(L["Modeled against observed experience:"])
    local XS = E.XPSources
    local mine = XS and XS.KillRatio and XS:KillRatio() or nil
    for _, l in ipairs(Lab.ErrorLines(Lab.PredictionError(Lab:ObservedQuests()), Lab.KILL_RATIO, mine)) do AetherGuide.Out("  " .. l) end
end

---------------------------------------------------------------------------
-- 9.0 (9030): a route's modeled time per level against your own split times
-- (Splits.lua, this character; levels it started part-way are left out).
---------------------------------------------------------------------------
-- reached = { [level] = minute first reached } -> { [level] = minutes spent }. Pure.
function Lab.LevelMinutes(reached)
    local out = {}
    for l, m in pairs(reached or {}) do
        local nextM = reached[l + 1]
        if nextM then out[l] = nextM - m end
    end
    return out
end

-- model = { [level] = minutes }, seconds = { [level] = seconds played },
-- partial = { [level] = true } -> rows { level, modeled, observed } (minutes)
-- and { n, mae, bias (share, + = the model is slower than you) } or nil. Pure.
function Lab.ModelVsObserved(model, seconds, partial)
    local rows, n, abs, signed = {}, 0, 0, 0
    for l, m in pairs(model or {}) do
        local s = seconds and tonumber(seconds[l])
        if s and s > 0 and not (partial and partial[l]) then
            local o = s / 60
            rows[#rows + 1] = { level = l, modeled = m, observed = o }
            n, abs, signed = n + 1, abs + math.abs(m - o), signed + (m - o) / o
        end
    end
    table.sort(rows, function(a, b) return a.level < b.level end)
    if n == 0 then return rows, nil end
    return rows, { n = n, mae = abs / n, bias = signed / n }
end

local function ObservedCommand(rest)
    local g = (rest and rest ~= "") and Lab:Find(rest) or E:GetActiveGuide()
    if not g then return Say(L["Name a route to simulate (its title or a part of it), or pick one first."]) end
    local SP = E.Splits
    local d = SP and SP.Data and SP.Data()
    if not (d and next(d.levels or {})) then return Say(L["No split times on this character yet: /ag splits counts them while you play."]) end
    local ok = Lab:Simulate(g, { job = "levelingLabObserved" }, function(s)
        local rows, e = Lab.ModelVsObserved(Lab.LevelMinutes(s.reached), d.levels, d.partial)
        Say((L["%s: modeled time per level against your own:"]):format(g.title or g.id))
        for i, r in ipairs(rows) do
            if i > 20 then break end
            AetherGuide.Out(("  " .. L["level %d: modeled %s, yours %s"]):format(r.level, FormatMinutes(r.modeled), FormatMinutes(r.observed)))
        end
        if e then
            AetherGuide.Out("  " .. (L["%d levels: off by %s a level on average; the model is %d%% %s."]):format(e.n, FormatMinutes(e.mae),
                math.floor(math.abs(e.bias) * 100 + 0.5), e.bias >= 0 and L["slower than you"] or L["quicker than you"]))
        else
            AetherGuide.Out("  " .. L["None of your timed levels are on this route yet."])
        end
    end)
    if not ok then Say(L["A simulation is already running; give it a moment."]) end
end

---------------------------------------------------------------------------
-- /ag lab
---------------------------------------------------------------------------
function Lab:AddSub(word, fn, help)
    if not self.subs[word] then self.subOrder[#self.subOrder + 1] = word end
    self.subs[word] = { fn = fn, help = help }
end

Lab:AddSub("sim", SimCommand, L["play a whole route forward: levels, stuck steps, time"])
Lab:AddSub("bench", BenchCommand, L["every loaded route side by side, same assumptions"])
Lab:AddSub("compare", CompareCommand, L["ways to level over a range: /ag lab compare 20 30"])

-- 9.0 (9026): the trip's stop order against every order tried one by one.
local function OptimizeCommand()
    local RO = E.RouteOptimizer
    if not (RO and RO.Benchmark) then return Say(L["The trip planner isn't loaded."]) end
    Say(L["Stop order: the trip planner against every order, on the same made-up trips:"])
    for _, line in ipairs(RO.BenchLines(RO.BenchSummary(RO.Benchmark()))) do AetherGuide.Out("  " .. line) end
end
Lab:AddSub("optimize", OptimizeCommand, L["how close the trip's stop order gets to the best one, and how long it takes"])
Lab:AddSub("error", ErrorCommand, L["how far the quest XP model is from what the game gave you"])
Lab:AddSub("observed", ObservedCommand, L["a route's modeled time per level against your own split times"])

function Lab.Help()
    Say(L["Leveling lab:"])
    for _, w in ipairs(Lab.subOrder) do AetherGuide.Out(("  /ag lab %s: %s"):format(w, Lab.subs[w].help or "")) end
end

E:RegisterSlash("lab", function(rest)
    local word, args = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local sub = Lab.subs[word]
    if not sub then return Lab.Help() end
    sub.fn(args)
end, L["leveling lab: simulate routes, compare ways to level, zone and gear advice"])
