-- AetherGuide/AdventureIntelligence.lua
-- 8.0 phase 01, adaptive adventure intelligence, on top of the 7.0
-- Adventure Director (AdventureDirector.lua). There is still one Director:
-- this file only feeds it and reads its list.
--
--   * One place for every "what next" (8001): features that kept their own
--     list of what to do now also offer it to the Director: your talents
--     (the ability center), what to craft next for a profession goal, your
--     crafting project, a rare near you, a treasure trip. The same idea from two places (two trainer visits, a quest
--     near you that is also a side quest) is shown once, saying where else
--     it came from. /ag next sources names every place.
--   * Objectives that follow what's going on (8002): full bags, a full quest
--     log, little time left in your session, a level just gained, a new
--     zone and rested XP move ideas up or down. What's going on is read
--     after things settle (a few seconds after the last bag or quest log
--     change), never every frame. /ag next changes says what moved and why;
--     "Say when the plan changes" (off by default) says it in chat.
--   * Bundles (8005): ideas in the same place (here, in town) put together
--     into one trip, and the trips that fit your session. /ag next bundles
--     [minutes].
--   * Little to gain (8006): ideas that give little for the time they take,
--     with why. /ag next low.
--   * Something else instead (8008): an idea you can't do now (a dungeon
--     with no group, a quest you've done, an event that isn't on) says so
--     and names the closest idea you can do; /ag next instead <n> lists
--     them, and skipping an idea names one too.
-- Nothing here is saved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AD = E.AdventureDirector
if not (AD and AD.ADJUST and E.Ascension) then return end
local Asc = E.Ascension

local AI = {}
E.AdventureIntelligence = AI

AI.DEBOUNCE = 3        -- seconds after the last change before it's read again
AI.CLOCK = 60          -- seconds between checks of the time left
AI.LEVELED_FOR = 600   -- seconds a level-up counts as just now
AI.NEW_ZONE_FOR = 300  -- seconds a zone counts as new
AI.LOW_TIME = 15       -- minutes left that count as little time
AI.BAGS_LOW = 1        -- free bag slots that count as full
AI.SLOW = 60           -- seconds the slower new sources are kept
AI.MAX_BUNDLE = 6      -- ideas one bundle holds
AI.MAX_INSTEAD = 3     -- ideas /ag next instead lists

local function P(v) return E.Plain(v) end
local function clamp(x, lo, hi)
    x = tonumber(x) or lo
    if x < lo then return lo elseif x > hi then return hi end
    return x
end
local function Clock() return (GetTime and GetTime()) or os.clock() end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end

E:RegisterSetting({
    key = "directorReorderNote", section = "quests", default = false,
    label = L["Say when the plan changes"],
    tooltip = L["A line in chat when full bags, a full quest log, little time left or a new level changes what the Adventure Director puts first."],
})

---------------------------------------------------------------------------
-- 8001 Sources from features that kept their own list
---------------------------------------------------------------------------
local names = {
    abilities = L["Talents and training"], nextcraft = L["Your profession goals"], project = L["Your crafting project"],
    rares = L["Rares near you"], expedition = L["Treasure trips"],
    unlocks = L["What opens the most"], reputation = L["Reputation"], gear = L["Gear upgrades"],
    collections = L["Collections"], dungeonLoot = L["Dungeon loot"], dungeonPlan = L["Dungeon plan"],
    feats = L["Feats"], questFailed = L["Failed quests"], questLogRoom = L["Quest log room"],
    questRadar = L["Quests near you"], questRewardChains = L["Quest reward chains"],
    worldDiscovery = L["Places to discover"], worldEvents = L["World events"], worldFeats = L["World feats"],
    zoneCompletion = L["Zone completion"], zoneStories = L["Zone stories"],
    ["market.crafts"] = L["Crafts to sell"], ["market.farms"] = L["Farms"], ["market.sell"] = L["Things to sell"],
    ["market.trade"] = L["Trades"],
}
for id, name in pairs(names) do AD.SOURCE_NAMES[id] = AD.SOURCE_NAMES[id] or name end

local slow = {}
local function Slow(id, fn)
    local c = slow[id]
    if c and Clock() - c.at < AI.SLOW then return c.list end
    local ok, list = pcall(fn)
    list = ok and type(list) == "table" and list or {}
    slow[id] = { at = Clock(), list = list }
    return list
end
function AI.ForgetSlow() slow = {} end

-- What to make next for each profession goal you set.
E:RegisterOpportunitySource("nextcraft", function(ctx)
    local PP = E.ProfessionPlan
    if not (PP and PP.Skill and PP.NextLine) then return {} end
    local out = {}
    for _, g in ipairs(ctx.goals or {}) do
        if type(g) == "table" and g.kind == "skill" and g.what and #out < 2 then
            local okS, skill = pcall(PP.Skill, PP, g.what)
            skill = okS and tonumber(skill) or nil
            if skill and skill < (tonumber(g.target) or 0) then
                local ok, text, o = pcall(PP.NextLine, PP, g.what, skill)
                if ok and text and type(o) == "table" then
                    out[#out + 1] = {
                        id = "nextcraft:" .. tostring(g.what), kind = "craft",
                        title = (L["Craft for %s: %s"]):format(L[g.what] or g.what, tostring(o.r and o.r.name or "?")),
                        why = text, minutes = (o.can or 0) > 0 and 5 or 20, difficulty = 1,
                        reward = 0.5, relevance = 0.85, verified = o.learned ~= nil,
                        goal = E.Goals and E.Goals.Name and E.Goals.Name(g) or nil,
                        command = "/ag nextcraft " .. tostring(g.what):lower(),
                    }
                end
            end
        end
    end
    return out
end)

-- Your crafting project's next step.
E:RegisterOpportunitySource("project", function()
    local CPJ = E.CraftProjects
    if not (CPJ and CPJ.Current and CPJ.PlanOf and CPJ.NextText) then return {} end
    local okC, p = pcall(CPJ.Current, CPJ)
    if not (okC and type(p) == "table") or p.done then return {} end
    local ok, prog, roots, sum = pcall(CPJ.PlanOf, CPJ, p)
    if not (ok and type(prog) == "table") or prog.done then return {} end
    local okT, text = pcall(CPJ.NextText, prog, sum or { buy = {}, crafts = {} }, roots or {})
    if not (okT and text) then return {} end
    return { {
        id = "project:" .. tostring(p.name), kind = "craft",
        title = (L["Project: %s"]):format(tostring(p.name)), why = text,
        minutes = 15, difficulty = 1, reward = 0.5, relevance = 0.7, verified = true, command = "/ag project",
    } }
end)

-- A rare near you or your next step (the reference NPC data).
E:RegisterOpportunitySource("rares", function()
    local R = E.Rares
    if not (R and R.Current and E:GetSetting("rareAlerts") ~= false) then return {} end
    if R.DataReady and not R:DataReady() then return {} end -- loading in the background (10.1.2)
    return Slow("rares", function()
        local list = R:Current()
        local r = list and list[1]
        if not r then return {} end
        return { {
            id = "rare:" .. tostring(r.id), kind = "rare", map = r.mapId,
            title = (L["Rare: %s"]):format(tostring(r.name)),
            why = (L["About %d yards from you or your next step."]):format(math.floor((r.yards or 0) / 10 + 0.5) * 10),
            minutes = 5 + (r.yards or 0) / 200, difficulty = 2, reward = 0.4, relevance = 0.4, verified = false,
            command = "/ag rares 1",
        } }
    end)
end)

-- The best treasure trip (Treasure pack), only when it's close.
E:RegisterOpportunitySource("expedition", function()
    local EX = E.Expeditions
    if not (EX and EX.Best and EX.FindsText) then return {} end
    return Slow("expedition", function()
        local rows = EX:Best(1)
        local r = rows and rows[1]
        if not (r and (r.value or 0) > 0) then return {} end
        local text = EX.FindsText(r.finds or {})
        if text == "" then return {} end
        local G = E.Goals
        local okZ, zone = false, nil
        if G and G.Zone then okZ, zone = pcall(G.Zone, r.map) end
        zone = okZ and zone or nil
        return { {
            id = "expedition:" .. tostring(r.map), kind = "treasure", map = r.map,
            title = (L["Treasure trip: %s"]):format(type(zone) == "string" and zone or tostring(r.map)),
            why = text, minutes = 30, difficulty = 1, reward = 0.4, relevance = 0.3, verified = false,
            command = "/ag expedition",
        } }
    end)
end)

---------------------------------------------------------------------------
-- 8001 The same idea from two places, once (pure)
---------------------------------------------------------------------------
-- Kinds there's only ever one of worth showing.
AI.SINGLE = { training = true, handin = true, town = true }

-- The key two ideas share when they are the same thing, or nil. Pure.
function AI.SameKey(o)
    if o.same then return tostring(o.same) end
    if AI.SINGLE[o.kind or ""] then return "kind:" .. o.kind end
    local q = tonumber(o.questId) or (o.kind == "quest" and tonumber(tostring(o.id or ""):match(":(%d+)$")))
    if q then return "quest:" .. q end
    return nil
end

-- Keep the best of each, the others named in .alsoFrom. List in rank order. Pure.
function AI.Merge(list)
    local out, keep = {}, {}
    for _, o in ipairs(list) do
        local k = AI.SameKey(o)
        local first = k and keep[k]
        if first then
            first.alsoFrom = first.alsoFrom or {}
            if o.source and o.source ~= first.source then first.alsoFrom[#first.alsoFrom + 1] = o.source end
        else
            if k then keep[k] = o end
            o.alsoFrom = nil
            out[#out + 1] = o
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8002 What's going on now (pure rules, read after things settle)
---------------------------------------------------------------------------
AI.REASONS = {
    bagsFull = L["your bags are full"], logFull = L["your quest log is full"],
    lowTime = L["little time left in your session"], leveled = L["you just levelled up"],
    newZone = L["you just arrived in this zone"], rested = L["you have rested XP"],
}

-- The circumstances from plain facts: f = { bagFree, logUsed, logMax,
-- minutesLeft, sinceLevel, sinceZone, rested }. Returns { name = true }. Pure.
function AI.Circumstances(f)
    f = f or {}
    local c = {}
    if tonumber(f.bagFree) and f.bagFree <= AI.BAGS_LOW then c.bagsFull = true end
    if tonumber(f.logUsed) and tonumber(f.logMax) and f.logMax > 0 and f.logUsed >= f.logMax then c.logFull = true end
    if tonumber(f.minutesLeft) and f.minutesLeft <= AI.LOW_TIME then c.lowTime = true end
    if tonumber(f.sinceLevel) and f.sinceLevel <= AI.LEVELED_FOR then c.leveled = true end
    if tonumber(f.sinceZone) and f.sinceZone <= AI.NEW_ZONE_FOR then c.newZone = true end
    if (tonumber(f.rested) or 0) > 0 then c.rested = true end
    return c
end

-- One text for a set of circumstances, in a fixed order, to see if it changed. Pure.
AI.ORDER = { "bagsFull", "logFull", "lowTime", "leveled", "newZone", "rested" }
function AI.Signature(c)
    local t = {}
    for _, k in ipairs(AI.ORDER) do if c and c[k] then t[#t + 1] = k end end
    return table.concat(t, ",")
end

local LOOT = { farm = true, grind = true, dungeon = true, treasure = true, rare = true }
local TOWN = { town = true, vendor = true, errand = true }
local TAKE = { quest = true }
local TRAIN = { training = true, talent = true }

-- How what's going on moves one idea: factor, reason. ctx.circ is the set
-- of circumstances, ctx.left the minutes left, ctx.map where you are. Pure.
function AI.Adjust(o, ctx)
    local c = ctx and ctx.circ
    if not c then return 1 end
    local m, why = 1, nil
    local function By(f, reason) m = m * f; if not why or f > 1 then why = reason end end
    local kind = o.kind or ""
    if c.bagsFull then
        if TOWN[kind] then By(1.6, AI.REASONS.bagsFull) elseif LOOT[kind] then By(0.6, AI.REASONS.bagsFull) end
    end
    if c.logFull then
        if kind == "handin" then By(1.4, AI.REASONS.logFull) elseif TAKE[kind] then By(0.5, AI.REASONS.logFull) end
    end
    if c.lowTime and not ctx.minutes then
        local left, mins = tonumber(ctx.left), tonumber(o.minutes)
        if left and mins then
            if mins > left then By(0.5, AI.REASONS.lowTime) elseif mins <= left / 2 then By(1.2, AI.REASONS.lowTime) end
        end
    end
    if c.leveled and TRAIN[kind] then By(1.4, AI.REASONS.leveled) end
    if c.newZone and ctx.map and o.map and tonumber(o.map) == tonumber(ctx.map) then By(1.2, AI.REASONS.newZone) end
    if c.rested then
        if kind == "grind" then By(1.2, AI.REASONS.rested) elseif kind == "route" then By(1.1, AI.REASONS.rested) end
    end
    return m, why
end

AD.ADJUST[#AD.ADJUST + 1] = { id = "circumstances", fn = AI.Adjust }

-- The facts, from the game. Cheap, but only read after things settle.
AI.session = { start = Clock() }
function AI:Facts()
    local f = {}
    local D = E.Dashboard
    local ok, v = pcall(function() return D and D.ReadRightNow and D.ReadRightNow() end)
    if ok and type(v) == "table" then f.bagFree, f.rested = v.free, v.rested end
    local Tidy = E.QuestLogTidy
    if Tidy and Tidy.LogQuests and Tidy.MaxQuests then
        local okL, list = pcall(Tidy.LogQuests, Tidy)
        if okL and type(list) == "table" then f.logUsed, f.logMax = #list, Tidy:MaxQuests() end
    end
    local now = Clock()
    local played = (now - (self.session.start or now)) / 60
    f.minutesLeft = math.max(0, AD.SessionMinutes() - played)
    if self.session.leveledAt then f.sinceLevel = now - self.session.leveledAt end
    if self.session.zoneAt then f.sinceZone = now - self.session.zoneAt end
    return f
end

AI.circ, AI.sig, AI.left, AI.dirty = {}, "", nil, true

-- Read what's going on; true when it changed (the Director's list is then redone).
function AI:Refresh()
    self.dirty = false
    local f = self:Facts()
    local c = AI.Circumstances(f)
    local sig = AI.Signature(c)
    self.left = f.minutesLeft
    if sig == self.sig then self.circ = c; return false end
    local before = E:GetSetting("directorReorderNote") == true and AD:Top() or nil
    local old = self.circ
    self.circ, self.sig = c, sig
    AD:Forget()
    if before then
        local after = AD:Top()
        if after and after.id ~= before.id then
            local news = {}
            for _, k in ipairs(AI.ORDER) do if c[k] and not (old and old[k]) then news[#news + 1] = AI.REASONS[k] end end
            if #news > 0 then
                E:Print((L["Your plan changed (%s): first now is %s."]):format(table.concat(news, ", "), tostring(after.title)))
            end
        end
    end
    return true
end

AD.CONTEXT[#AD.CONTEXT + 1] = function(ctx)
    ctx.circ = AI.circ
    ctx.left = AI.left
end

local function Dirty() AI.dirty = true end
local function Leveled() AI.session.leveledAt = Clock(); Dirty() end
local function Zoned() AI.session.zoneAt = Clock(); AI.ForgetSlow(); Dirty() end
E:OnGameEvent("BAG_UPDATE", "AdventureIntelligence", Dirty)
E:OnGameEvent("QUEST_LOG_UPDATE", "AdventureIntelligence", Dirty)
E:OnGameEvent("UPDATE_EXHAUSTION", "AdventureIntelligence", Dirty)
E:OnGameEvent("PLAYER_LEVEL_UP", "AdventureIntelligence", Leveled)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "AdventureIntelligence", Zoned)
E:OnGameEvent("PLAYER_LOGIN", "AdventureIntelligence", function() AI.session.start = Clock(); Dirty() end)

-- Debounced: a burst of bag updates is read once, AI.DEBOUNCE seconds on.
local function On() return E:GetSetting("adventureDirector") ~= false end
E:RegisterNavigationTask("adventureCircumstances", AI.DEBOUNCE, function() return AI.dirty and On() end, function()
    local ok, err = pcall(AI.Refresh, AI)
    if not ok then AI.dirty = false; E:ReportError("adventure intelligence", err) end
end)
-- The time left moves on its own: look again once a minute.
E:RegisterNavigationTask("adventureClock", AI.CLOCK, On, Dirty)

---------------------------------------------------------------------------
-- 8008 Ideas you can't do now, and what to do instead (pure)
---------------------------------------------------------------------------
AI.FAMILY = {
    route = "xp", quest = "xp", handin = "xp", dungeon = "xp", grind = "xp", guide = "xp", blocker = "xp", milestone = "xp",
    farm = "gold", market = "gold", treasure = "gold", craft = "craft", cooldown = "craft",
    reputation = "rep", event = "fun", rare = "fun", detour = "fun", collection = "fun",
    training = "power", talent = "power", gear = "power", practice = "power",
}

-- Why an idea can't be done now, or nil. f = { solo, done(q), level }. Pure.
function AI.Unavailable(o, f)
    f = f or {}
    if o.available == false then return o.unavailableWhy or L["not possible right now"] end
    if o.kind == "dungeon" and f.solo and not o.solo then return L["needs a group"] end
    local q = tonumber(o.questId)
    if q and f.done and f.done(q) then return L["you've done that quest"] end
    if o.kind == "event" and o.on == false then return L["the event isn't on"] end
    if tonumber(o.minLevel) and f.level and f.level < o.minLevel then return (L["needs level %d"]):format(o.minLevel) end
    return nil
end

-- The closest ideas to o you can do now, best first (at most n). Pure.
function AI.Substitutes(o, list, n)
    local fam = AI.FAMILY[o.kind or ""]
    local mins = tonumber(o.minutes)
    local rows = {}
    for i, x in ipairs(list or {}) do
        if x ~= o and x.id ~= o.id and not x.unavailable then
            local s = 0
            if x.kind == o.kind then s = s + 2 end
            if fam and AI.FAMILY[x.kind or ""] == fam then s = s + 2 end
            if o.goal and x.goal == o.goal then s = s + 2 end
            if x.source == o.source then s = s + 1 end
            local xm = tonumber(x.minutes)
            if mins and xm and xm <= mins * 2 and xm >= mins / 3 then s = s + 1 end
            if s >= 2 then rows[#rows + 1] = { o = x, s = s, i = i } end
        end
    end
    table.sort(rows, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.i < b.i end)
    local out = {}
    for i = 1, math.min(n or AI.MAX_INSTEAD, #rows) do out[i] = rows[i].o end
    return out
end

-- Marks what can't be done (moved down, with the best idea instead). Pure but for f.
AI.UNAVAILABLE_FACTOR = 0.5
function AI.MarkUnavailable(list, f)
    local any = false
    for _, o in ipairs(list) do
        o.unavailable = AI.Unavailable(o, f)
        if o.unavailable then any = true; o.rank = (o.rank or 0) * AI.UNAVAILABLE_FACTOR end
    end
    if not any then return list end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return (a.rank or 0) > (b.rank or 0) end
        return tostring(a.id) < tostring(b.id)
    end)
    for _, o in ipairs(list) do
        if o.unavailable then o.instead = AI.Substitutes(o, list, 1)[1] end
    end
    return list
end

local function Solo()
    if IsInGroup then return not P(IsInGroup()) end
    if GetNumPartyMembers then return (tonumber(P(GetNumPartyMembers())) or 0) == 0 end
    return false
end
function AI.LiveFacts()
    return { solo = Solo(), level = Level(), done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end }
end

AD.AFTER[#AD.AFTER + 1] = function(list) return AI.Merge(list) end
AD.AFTER[#AD.AFTER + 1] = function(list) return AI.MarkUnavailable(list, AI.LiveFacts()) end

---------------------------------------------------------------------------
-- 8006 Little to gain (pure)
---------------------------------------------------------------------------
-- What an idea gives for an hour of your time (reward and fit). Pure.
function AI.ValuePerHour(o)
    local reward = clamp(o.reward or 0.5, 0, 1)
    local fit = clamp(o.relevance or 0.5, 0, 1)
    local minutes = clamp(o.minutes or 15, 1, 600)
    return (0.55 * reward + 0.45 * fit) * 60 / minutes
end

AI.LOW_SHARE = 0.35    -- under this share of the middle idea's value an hour counts as little
-- The ideas with little to gain, each with why: { { o, why = { reasons } } }. Pure.
function AI.LowValue(list)
    local vals = {}
    for _, o in ipairs(list or {}) do o.lowValue = nil; vals[#vals + 1] = AI.ValuePerHour(o) end
    if #vals < 3 then return {} end
    table.sort(vals)
    local mid = vals[math.floor((#vals + 1) / 2)]
    local out = {}
    for _, o in ipairs(list) do
        local v = AI.ValuePerHour(o)
        local reward, fit = clamp(o.reward or 0.5, 0, 1), clamp(o.relevance or 0.5, 0, 1)
        local small, off = reward < 0.35, fit < 0.35
        local slow = v < mid * AI.LOW_SHARE
        local long = (tonumber(o.minutes) or 0) >= 60
        -- A long or slow idea is fine when it gives a lot: only a small
        -- reward or one off your plans counts against it.
        if (small and off) or ((small or off) and (slow or long)) then
            local why = {}
            if small then why[#why + 1] = L["a small reward"] end
            if off then why[#why + 1] = L["off your plans"] end
            if slow then why[#why + 1] = L["much less for your time than your other ideas"] end
            if long and small then why[#why + 1] = L["long for what it gives"] end
            o.lowValue = true
            out[#out + 1] = { o = o, why = why }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8005 Bundles (pure)
---------------------------------------------------------------------------
AI.HERE = { route = true, handin = true, quest = true, detour = true, rare = true, blocker = true }
AI.IN_TOWN = { town = true, training = true, talent = true, cooldown = true, vendor = true, errand = true, craft = true }

-- Where an idea happens, for putting ideas together: a key and a name, or nil. Pure.
function AI.Place(o, ctx)
    if tonumber(o.map) then
        if ctx and tonumber(ctx.map) == tonumber(o.map) then return "here", L["Around here"] end
        return "map:" .. tonumber(o.map), nil
    end
    if AI.HERE[o.kind or ""] then return "here", L["Around here"] end
    if AI.IN_TOWN[o.kind or ""] then return "town", L["In town"] end
    return nil
end

-- Ideas grouped by where they happen: { { key, name, list, minutes, rank } },
-- only groups of two or more, best value first. Pure.
function AI.Bundles(list, ctx)
    local by, order = {}, {}
    for _, o in ipairs(list or {}) do
        if not o.unavailable then
            local key, name = AI.Place(o, ctx)
            if key then
                local b = by[key]
                if not b then
                    b = { key = key, name = name, list = {}, minutes = 0, rank = 0, sure = true }
                    by[key], order[#order + 1] = b, b
                end
                if #b.list < AI.MAX_BUNDLE then
                    b.list[#b.list + 1] = o
                    b.minutes = b.minutes + clamp(o.minutes or 15, 1, 600)
                    b.rank = b.rank + (o.rank or 0)
                    if o.verified == false or not o.timeSure then b.sure = false end
                end
            end
        end
    end
    local out = {}
    for _, b in ipairs(order) do if #b.list >= 2 then out[#out + 1] = b end end
    table.sort(out, function(a, b)
        local va, vb = a.rank / (1 + a.minutes / 60), b.rank / (1 + b.minutes / 60)
        if va ~= vb then return va > vb end
        return a.key < b.key
    end)
    return out
end

-- A session from bundles, then single ideas, until the minutes run out:
-- { { bundle or idea }, used minutes }. Pure.
function AI.Session(list, ctx, minutes)
    minutes = tonumber(minutes) or 60
    local plan, used, taken = {}, 0, {}
    for _, b in ipairs(AI.Bundles(list, ctx)) do
        local fit, m = {}, 0
        for _, o in ipairs(b.list) do
            local om = clamp(o.minutes or 15, 1, 600)
            if used + m + om <= minutes then fit[#fit + 1] = o; m = m + om end
        end
        if #fit >= 2 then
            plan[#plan + 1] = { bundle = true, name = b.name, key = b.key, list = fit, minutes = m, sure = b.sure }
            used = used + m
            for _, o in ipairs(fit) do taken[o] = true end
        end
    end
    for _, o in ipairs(list or {}) do
        local om = clamp(o.minutes or 15, 1, 600)
        if not taken[o] and not o.unavailable and not o.lowValue and used + om <= minutes then
            plan[#plan + 1] = { list = { o }, minutes = om, name = nil }
            used = used + om
            taken[o] = true
        end
    end
    return plan, used
end

---------------------------------------------------------------------------
-- Explaining (lines under /ag next why)
---------------------------------------------------------------------------
AD.EXPLAIN[#AD.EXPLAIN + 1] = function(o)
    local lines = {}
    for _, a in ipairs(o.adjusts or {}) do
        if a.why then
            lines[#lines + 1] = (a.factor > 1 and L["Moved up: %s."] or L["Moved down: %s."]):format(tostring(a.why))
        end
    end
    if o.alsoFrom and #o.alsoFrom > 0 then
        local t = {}
        for _, s in ipairs(o.alsoFrom) do t[#t + 1] = AD.SOURCE_NAMES[s] or s end
        lines[#lines + 1] = (L["Also suggested by: %s."]):format(table.concat(t, ", "))
    end
    if o.unavailable then
        lines[#lines + 1] = (L["Not possible right now: %s."]):format(tostring(o.unavailable))
        if o.instead then lines[#lines + 1] = (L["Instead: %s."]):format(tostring(o.instead.title)) end
    end
    if o.lowValue then lines[#lines + 1] = L["Little to gain for the time it takes (/ag next low)."] end
    return lines
end

---------------------------------------------------------------------------
-- /ag next changes, bundles, low, instead
---------------------------------------------------------------------------
local function Muted(text) return E:ThemeText("|cff99aabb") .. text .. "|r" end
local function Remember(list, ctx) AD.last = { at = Clock(), list = list, ctx = ctx } end

AD.SUB.changes = function()
    if AI.dirty then AI:Refresh() end
    local list, ctx = AD:List(nil, true)
    Remember(list, ctx)
    local now = {}
    for _, k in ipairs(AI.ORDER) do if AI.circ[k] then now[#now + 1] = AI.REASONS[k] end end
    if #now == 0 then return E:Print(L["Nothing special going on: ideas are ranked as usual."]) end
    E:Print((L["Going on now: %s."]):format(table.concat(now, ", ")))
    local n = 0
    for i, o in ipairs(list) do
        for _, a in ipairs(o.adjusts or {}) do
            if a.why and n < AD.SHOW then
                n = n + 1
                AetherGuide.Out("  " .. (a.factor > 1 and L["%d. %s: moved up (%s)"] or L["%d. %s: moved down (%s)"]):format(i, tostring(o.title), tostring(a.why)))
                break
            end
        end
    end
    if n == 0 then AetherGuide.Out("  " .. L["None of your ideas moved because of it."]) end
end

AD.SUB.bundles = function(arg)
    local minutes = tonumber(tostring(arg or ""):match("(%d+)"))
    local list, ctx = AD:List(nil, true)
    Remember(list, ctx)
    AI.LowValue(list)
    minutes = minutes or ctx.session or 60
    local plan, used = AI.Session(list, ctx, minutes)
    if #plan == 0 then return E:Print(L["Nothing to put together right now."]) end
    E:Print((L["A plan for %d minutes, things in the same place together:"]):format(minutes))
    for i, p in ipairs(plan) do
        local t = AD.MinutesText(p.minutes, false)
        if p.bundle then
            local titles = {}
            for _, o in ipairs(p.list) do titles[#titles + 1] = tostring(o.title) end
            AetherGuide.Out(("  %d. %s (%s): %s"):format(i, tostring(p.name or L["One trip"]), t, table.concat(titles, "; ")))
        else
            AetherGuide.Out(("  %d. %s (%s)"):format(i, tostring(p.list[1].title), t))
        end
    end
    AetherGuide.Out("  " .. Muted((L["About %d of %d minutes. Times are estimates; ideas with little to gain are left out."]):format(math.floor(used + 0.5), minutes)))
end

AD.SUB.low = function()
    local list, ctx = AD:List(nil, true)
    Remember(list, ctx)
    local low = AI.LowValue(list)
    if #low == 0 then return E:Print(L["Every idea now is worth its time."]) end
    E:Print(L["Little to gain for the time they take:"])
    for _, r in ipairs(low) do
        local n
        for i, o in ipairs(list) do if o == r.o then n = i end end
        AetherGuide.Out(("  %d. %s - %s"):format(n or 0, tostring(r.o.title), table.concat(r.why, ", ")))
    end
    AetherGuide.Out("  " .. Muted(L["/ag next skip <n> leaves one out for now."]))
end

AD.SUB.instead = function(arg)
    local n = tonumber(tostring(arg or ""):match("(%d+)")) or 1
    local last = AD.last
    if not (last and last.list and Clock() - last.at < AD.LAST_FOR) then
        local list, ctx = AD:List(nil, true)
        Remember(list, ctx)
        last = AD.last
    end
    local o = last.list[n]
    if not o then return E:Print(L["No idea with that number: /ag next lists them."]) end
    local subs = AI.Substitutes(o, last.list, AI.MAX_INSTEAD)
    if o.unavailable then E:Print((L["%s: not possible right now (%s)."]):format(tostring(o.title), tostring(o.unavailable))) end
    if #subs == 0 then return E:Print((L["Nothing close to %s right now."]):format(tostring(o.title))) end
    E:Print((L["Instead of %s:"]):format(tostring(o.title)))
    for i, x in ipairs(subs) do AetherGuide.Out("  " .. AD.Line(i, x)) end
end

AD.OnSkipped = function(o, last)
    local alt = AI.Substitutes(o, last and last.list or {}, 1)[1]
    if alt then AetherGuide.Out("  " .. (L["Instead: %s."]):format(tostring(alt.title))) end
end
