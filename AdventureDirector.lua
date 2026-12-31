-- AetherGuide/AdventureDirector.lua
-- 7.0 phase 01, the Adventure Director (7001) and opportunity
-- prioritization (7005).
--
-- Every 7.0 feature offers what's worth doing now through
-- E:RegisterOpportunitySource (Ascension.lua). The Director asks them all,
-- ranks the answers together and says why each one is where it is. It
-- shows in three places:
--   * /ag next              the best things to do now, with a short reason
--     /ag next 30           only what fits in 30 minutes
--     /ag next why 2        why the second one is ranked where it is
--     /ag next go 2         do it (runs its command, starts its guide...)
--     /ag next skip 2       not now: leave it out for this session
--     /ag next focus quick  rank by: balanced, quick, reward or safe
--     /ag next sources      every source and how many ideas it gave
--   * /ag now               the time-fit plan, then the best three things
--   * the dashboard's home  a "Do next" row (click: do it; right-click: not now)
--   * the side panel        the best thing now and a button to do it
-- With "Worth doing now under the step" on, one line under the step names
-- the best thing when it isn't your route's next step.
--
-- This file also registers sources for what already exists: your route's
-- next steps, finished quests to hand in, quests near you on your route,
-- quests your route leaves out, guides and dungeons for your level (the For
-- you picks), training that's due, your goals, your best farm, town
-- errands, grinding spots, profession cooldowns, world events and detours.
-- AdventurePlanning.lua adds blockers, guides you started, milestones; and
-- AdventureChoices.lua your own campaign.
--
-- Ranking (7005): Ascension's score (reward and fit against time and
-- difficulty) is weighed by your focus (Adventure settings: balanced,
-- quick, reward or safe), by the time you have (an idea longer than that
-- drops), and on a Hardcore character hard things rank lower. Nothing here
-- is saved; "not now" lasts for the session.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local Asc = E.Ascension
if not (Asc and E.Opportunities) then return end

local AD = {}
E.AdventureDirector = AD

AD.SHOW = 5          -- ideas /ag next lists
AD.ALL = 15          -- ideas /ag next all lists
AD.CHIPS = 5         -- chips on the dashboard's home
AD.CACHE = 5         -- seconds a ranked list is kept
AD.SLOW_CACHE = 60   -- seconds the slower sources (picks, events) are kept
AD.LAST_FOR = 300    -- seconds /ag next go <n> uses the list you saw

local function P(v) return E.Plain(v) end
local function clamp(x, lo, hi)
    x = tonumber(x) or lo
    if x < lo then return lo elseif x > hi then return hi end
    return x
end
local function Now() return (time and time()) or os.time() end
local function Clock() return (GetTime and GetTime()) or os.clock() end
local function Level() return tonumber(P(UnitLevel and UnitLevel("player"))) or 1 end

E:RegisterSetting({
    key = "adventureDirector", section = "quests", default = true,
    label = L["Adventure Director"],
    tooltip = L["Ranks everything worth doing now (your route, quests near you, dungeons, training, goals, farms, errands) and says why. /ag next lists it; the dashboard's home and the side panel show the best ones."],
    onChange = function() AD:Forget() end,
})
E:RegisterSetting({
    key = "directorFocus", section = "quests", default = "balanced",
    label = L["Adventure Director: rank by"],
    tooltip = L["What counts most when the Adventure Director ranks what to do: a balance, quick things first, the biggest rewards first, or the safest first."],
    choices = { { value = "balanced", label = L["Balanced"] }, { value = "quick", label = L["Quick things first"] },
                { value = "reward", label = L["Biggest rewards first"] }, { value = "safe", label = L["Safest first"] } },
    onChange = function() AD:Forget() end,
})
E:RegisterSetting({
    key = "directorNote", section = "display", default = false,
    label = L["Worth doing now under the step"],
    tooltip = L["A line under the step that names the best thing to do now when it isn't your route's next step."],
    onChange = function() if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end end,
})

local function On() return E:GetSetting("adventureDirector") ~= false end

---------------------------------------------------------------------------
-- Ranking (pure)
---------------------------------------------------------------------------
AD.FOCUS = { balanced = true, quick = true, reward = true, safe = true }

-- 8.0 plug-in points (AdventureIntelligence.lua and friends fill them):
--   AD.ADJUST  { { id, fn(o, ctx) -> factor, reason } }: what's going on now
--              (bags full, little time left...) moves an idea up or down.
--              Each factor is held to 0.25..4; reasons are kept in o.adjusts.
--   AD.CONTEXT { fn(ctx) }: adds what those need to the context.
--   AD.AFTER   { fn(list, ctx) -> list }: runs on the ranked list (merging
--              the same idea from two sources, ideas you can't do now).
--   AD.SUB     { word = fn(arg, rest) }: more /ag next words.
--   AD.EXPLAIN { fn(o, ctx) -> { lines } }: more lines for /ag next why.
--   AD.OnSkipped(o, last): after /ag next skip (an idea to do instead).
AD.ADJUST = AD.ADJUST or {}
AD.EXPLAIN = AD.EXPLAIN or {}
AD.CONTEXT = AD.CONTEXT or {}
AD.AFTER = AD.AFTER or {}
AD.SUB = AD.SUB or {}

local function Adjust(o, ctx, s)
    local adjusts
    for _, a in ipairs(AD.ADJUST) do
        local ok, m, why = pcall(a.fn, o, ctx)
        m = ok and tonumber(m) or nil
        if m and m ~= 1 then
            m = clamp(m, 0.25, 4)
            s = s * m
            adjusts = adjusts or {}
            adjusts[#adjusts + 1] = { id = a.id, factor = m, why = why }
        end
    end
    o.adjusts = adjusts
    return s
end

-- The Director's score for one opportunity: Ascension's score, weighed by
-- focus, the time you have and Hardcore. ctx = { focus, minutes, hardcore }.
-- Returns the score and whether it fits the time you have. Pure.
function AD.Weigh(o, ctx)
    ctx = ctx or {}
    local s = Asc.Score(o)
    local minutes = clamp(o.minutes or 15, 1, 600)
    local hard = clamp(o.difficulty or 1, 1, 3)
    local reward = clamp(o.reward or 0.5, 0, 1)
    local focus = AD.FOCUS[ctx.focus or ""] and ctx.focus or "balanced"
    if focus == "quick" then s = s / (1 + minutes / 30)
    elseif focus == "reward" then s = s * (0.4 + reward * 1.2)
    elseif focus == "safe" then s = s / hard / (1 + clamp(o.risk or 0, 0, 1)) end
    if ctx.hardcore and focus ~= "safe" then s = s / (0.5 + hard / 2) end
    if #AD.ADJUST > 0 then s = Adjust(o, ctx, s) end
    local fits = true
    local have = tonumber(ctx.minutes)
    if have and o.minutes and tonumber(o.minutes) and o.minutes > have * 1.1 then
        fits = false
        s = s * 0.4
    end
    return s, fits
end

-- Rank a list in place, best first; each gets .rank (the Director's
-- score) and .fits. Pure on the list.
function AD.Rank(list, ctx)
    for _, o in ipairs(list) do o.rank, o.fits = AD.Weigh(o, ctx) end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return tostring(a.id) < tostring(b.id)
    end)
    return list
end

-- Words for the parts of a score. Pure.
local function Effort(d) d = clamp(d or 1, 1, 3); return d >= 2.5 and L["hard"] or d >= 1.5 and L["some effort"] or L["easy"] end
local function RewardWord(r) r = clamp(r or 0.5, 0, 1); return r >= 0.75 and L["a big reward"] or r >= 0.45 and L["a fair reward"] or L["a small reward"] end
local function FitWord(r) r = clamp(r or 0.5, 0, 1); return r >= 0.75 and L["fits your plans well"] or r >= 0.45 and L["fits your plans"] or L["off your plans"] end
AD.Effort, AD.RewardWord, AD.FitWord = Effort, RewardWord, FitWord

-- How long, in words: "about 20 min", "5 min", "about 2 h". Pure.
function AD.MinutesText(m, sure)
    m = tonumber(m)
    if not m then return nil end
    local t = m >= 90 and (L["%.1f h"]):format(m / 60) or (L["%d min"]):format(math.max(1, math.floor(m + 0.5)))
    if sure then return t end
    return (L["about %s"]):format(t)
end

-- The reasons it ranks where it does, best first: { strengths }, { drawbacks }. Pure.
function AD.Factors(o, ctx)
    local good, bad = {}, {}
    local m = tonumber(o.minutes)
    if m and m <= 10 then good[#good + 1] = L["quick"] elseif m and m >= 60 then bad[#bad + 1] = L["long"] end
    local r = clamp(o.reward or 0.5, 0, 1)
    if r >= 0.75 then good[#good + 1] = L["a big reward"] elseif r < 0.35 then bad[#bad + 1] = L["a small reward"] end
    local f = clamp(o.relevance or 0.5, 0, 1)
    if f >= 0.75 then good[#good + 1] = L["fits your plans well"] elseif f < 0.35 then bad[#bad + 1] = L["off your plans"] end
    local d = clamp(o.difficulty or 1, 1, 3)
    if d >= 2.5 then bad[#bad + 1] = L["hard"] elseif d < 1.5 then good[#good + 1] = L["easy"] end
    if o.fits == false then bad[#bad + 1] = L["longer than the time you have"] end
    if o.verified == false then bad[#bad + 1] = L["built from an estimate"] end
    if ctx and ctx.hardcore and d >= 2.5 then bad[#bad + 1] = L["risky on a Hardcore character"] end
    return good, bad
end

AD.SOURCE_NAMES = {
    route = L["Your route"], handin = L["Finished quests"], radar = L["Quests near you"],
    hidden = L["Quests your route leaves out"], picks = L["Picks for this session"], training = L["Training"],
    goals = L["Your goals"], farm = L["Your farms"], town = L["Town visit"], grind = L["Grinding spots"],
    cooldowns = L["Profession cooldowns"], events = L["World events"], detour = L["Detours"],
    blockers = L["What holds you back"], continuity = L["Guides you started"], campaign = L["Your campaign"],
    milestones = L["Milestones"],
}

-- Every line that explains one opportunity: what, why, time, effort,
-- reward, fit, where it comes from and why it ranks where it does. Pure.
function AD.Explain(o, ctx, n, total)
    local lines = {}
    if o.why and o.why ~= "" then lines[#lines + 1] = tostring(o.why) end
    local t = AD.MinutesText(o.minutes, o.timeSure)
    if t then lines[#lines + 1] = (L["Time: %s."]):format(t) end
    lines[#lines + 1] = (L["%s, %s, %s."]):format(Effort(o.difficulty), RewardWord(o.reward), FitWord(o.relevance)):gsub("^%l", string.upper)
    if o.goal then lines[#lines + 1] = (L["Helps your goal: %s."]):format(tostring(o.goal)) end
    if o.verified == false then lines[#lines + 1] = L["Built from an estimate, not checked data."] end
    lines[#lines + 1] = (L["From: %s."]):format(AD.SOURCE_NAMES[o.source or ""] or tostring(o.source or "?"))
    for _, f in ipairs(AD.EXPLAIN or {}) do
        local ok, more = pcall(f, o, ctx)
        if ok and type(more) == "table" then for _, l in ipairs(more) do lines[#lines + 1] = tostring(l) end end
    end
    local good, bad = AD.Factors(o, ctx)
    if n and total then
        local why = {}
        for _, g in ipairs(good) do why[#why + 1] = g end
        if #bad > 0 then why[#why + 1] = (L["but %s"]):format(table.concat(bad, ", ")) end
        lines[#lines + 1] = #why > 0 and (L["Ranked %d of %d: %s."]):format(n, total, table.concat(why, ", "))
            or (L["Ranked %d of %d."]):format(n, total)
    end
    return lines
end

-- "/ag word rest" -> word, rest. Pure.
function AD.ParseCommand(cmd)
    if type(cmd) ~= "string" then return nil end
    local word, rest = cmd:match("^%s*/ag%s+(%S+)%s*(.-)%s*$")
    if not word then return nil end
    return word:lower(), rest
end

---------------------------------------------------------------------------
-- The list now
---------------------------------------------------------------------------
local function Hardcore()
    local SW = E.SafeWay
    if not (SW and SW.IsHardcore) then return false end
    local ok, hc = pcall(SW.IsHardcore, SW)
    return ok and hc and true or false
end
AD.Hardcore = Hardcore

-- How long you have: what you gave, else the dashboard's session length.
function AD.SessionMinutes()
    local D = E.Dashboard
    local id = D and D.Session and D.Session()
    return id == "30m" and 30 or id == "2h" and 120 or 60
end

function AD:Context(minutes)
    local ctx = { level = Level(), limit = nil, focus = E:GetSetting("directorFocus") or "balanced", hardcore = Hardcore() }
    ctx.minutes = tonumber(minutes)
    ctx.session = ctx.minutes or AD.SessionMinutes()
    local QI = E.QuestIntel
    if QI and QI.Here then
        local ok, map, x, y = pcall(QI.Here)
        if ok then ctx.map, ctx.x, ctx.y = map, x, y end
    end
    local G = E.Goals
    ctx.goals = G and G.List and G.List() or nil
    for _, f in ipairs(AD.CONTEXT) do pcall(f, ctx) end
    return ctx
end

-- The ranked lists (9044): one per context (minutes, focus, hardcore), at
-- most AD.CACHE_MAX of them, each good for AD.CACHE seconds, and all dropped
-- when what they're made from moves on: the guides, the route (step, zone,
-- level, settings), the reference data or the merged entity records.
AD.CACHE_MAX = 16
-- A map, named profile or temporary destination can change before
-- the next route event. Discard results computed for the old context.
local function location()
    local c=AetherGuideCharDB or {}
    local t=c.connectedTrip
    local plan=c.levelingPlan
    local ok,map=pcall(C_Map and C_Map.GetBestMapForUnit or function()end,"player")
    return tostring(ok and E.Plain(map)).."/"..tostring(type(plan)=="table" and plan.active)
        .."/"..tostring(t).."/"..tostring(type(t)=="table" and t.pin).."/"..tostring(c.tripRunNote)
end
function AD.Revision()
    local Leg = E.DataLayer
    return location() .. "/" .. tostring(E.routeRevision or 0) .. "/" .. tostring(E.dataRevision or 0) .. "/" .. tostring(Leg and Leg.generation or 0)
end
local cache
local function Cache()
    if not cache or cache.released then
        cache = E.Cache and E:Cache("recommendations", AD.CACHE_MAX, { ttl = AD.CACHE, revision = AD.Revision, owner="adventureDirector" })
        if not cache then -- without Performance.lua: a plain table, emptied at the cap
            local data, n = {}, 0
            cache = { Peek = function(_, k) local e = data[k]; return e and Clock() - e.at < AD.CACHE and e.v or nil end,
                      Put = function(_, k, v) if n >= AD.CACHE_MAX then data, n = {}, 0 end; n = n + 1; data[k] = { v = v, at = Clock() } end,
                      Clear = function() data, n = {}, 0 end, Size = function() return n end }
        end
    end
    return cache
end
AD.RecommendationCache = Cache
local generation = 0
local pendingKey, ready, panel
local panelNumber = 0
local function usable()
    return not E.saveBlocked and not (E.FoundationRecovery and E.FoundationRecovery.closed)
        and not (E.disabledFeatures and E.disabledFeatures.adventureDirector)
end
local function Current(ctx)
    if not usable() or not ctx or ctx.offerGeneration~=generation or not ctx.offerAt
        or ctx.offerRevision~=AD.Revision() then return false end
    local age=Clock()-ctx.offerAt
    return age>=0 and age<AD.LAST_FOR
end
local function offerKey(minutes,focus,hardcore)
    return tostring(tonumber(minutes)).."|"..tostring(focus).."|"..tostring(hardcore)
end
function AD:Forget()
    generation = generation+1
    panel = nil
    self.lastReady, self.last, pendingKey, ready = nil, nil, nil, nil
    if E.CancelJob then E:CancelJob("directorList") end
    if cache and not cache.released then cache:Clear() end
end

-- The ranked list: ideas, ctx. Kept a few seconds per (minutes, focus).
function AD:List(minutes, fresh, stepwise)
    if not usable() then return {},{} end
    local started,route,place = generation,E.routeRevision,location()
    local ctx = self:Context(minutes)
    ctx.stepwise = stepwise
    local key = offerKey(ctx.minutes,ctx.focus,ctx.hardcore)
    local c = not fresh and Cache():Peek(key)
    if c and Current(c.ctx) then return c.list, c.ctx end
    local list = E:Opportunities(ctx)
    AD.Rank(list, ctx)
    for _, f in ipairs(AD.AFTER) do
        local ok, l = pcall(f, list, ctx)
        if ok and type(l) == "table" then list = l end
    end
    if generation~=started or route~=E.routeRevision or place~=location() or not usable() then return {},ctx end
    -- Loading the underlying reference tables can itself increment dataRevision.
    -- Stamp the resulting list only after those reads, never after an invalidation.
    ctx.offerGeneration,ctx.offerRevision,ctx.offerAt = started,AD.Revision(),Clock()
    Cache():Put(key, { list = list, ctx = ctx })
    return list, ctx
end

-- 10.1.2: the ranked list if it's ready now, without asking every source
-- on the spot. Hide the old offer while a new list is being assembled.
function AD:ListIfReady(minutes)
    if not usable() then return end
    -- Do not build goals, world context or source inputs on a tracker cache hit.
    local focus,hc=E:GetSetting("directorFocus") or "balanced",Hardcore()
    if E.LevelingProfiles and E.LevelingProfiles.OfferPolicy then
        focus,hc=E.LevelingProfiles:OfferPolicy(focus,hc)
    end
    local key=offerKey(minutes,focus,hc)
    if pendingKey and pendingKey~=key then self:Forget() end
    if ready and ready.key==key and Current(ready.ctx) and Clock()-ready.ctx.offerAt<AD.CACHE then
        self.lastReady=ready.list
        return ready.list
    end
    local c=Cache():Peek(key)
    if c and Current(c.ctx) then self.lastReady=c.list;return c.list end
    if not (E.AddJob and coroutine and coroutine.create) then return (self:List(minutes)) end
    self.lastReady,ready=nil,nil
    if pendingKey==key and E.HasJob and E:HasJob("directorList") then return end
    local started,rev,route,place=generation,AD.Revision(),E.routeRevision,location()
    local co
    pendingKey=key
    local added=E:AddJob("directorList",function()
        if generation~=started or pendingKey~=key or not usable() then return true end
        -- Data can load inside a single provider. A revision change between
        -- two resumptions, however, invalidates the unfinished list.
        if place~=location() or route~=E.routeRevision or (co and rev~=AD.Revision()) then return true end
        local RW=E.ReferenceWorld
        if not co and RW and RW.DataReady and not RW:DataReady("npcs") then
            rev=AD.Revision()
            return false
        end
        co=co or coroutine.create(function() return self:List(minutes,true,true) end)
        local ok,list,ctx=coroutine.resume(co)
        if not ok then error(list,0) end
        rev=AD.Revision()
        if coroutine.status(co)~="dead" then return false end
        if generation==started and pendingKey==key and Current(ctx)
            and key==offerKey(ctx.minutes,ctx.focus,ctx.hardcore) then
            self.lastReady=list
            ready={key=key,ctx=ctx,list=list}
        end
        return true
    end,{owner="adventureDirector",oncePerFrame=true,noCombat=true,done=function()
        if started~=generation or key~=pendingKey then return end
        pendingKey=nil
        if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
        if E.RedrawTracker then E.RedrawTracker() end
    end})
    if not added then pendingKey=nil end
    return self.lastReady
end

function AD:Top(minutes)
    if not On() then return nil end
    local list, ctx = self:List(minutes)
    return list[1], ctx
end

-- Not now: left out for the rest of the session (Ascension's dismissed set).
function AD:Dismiss(o)
    if not (o and o.id) then return false end
    Asc.dismissed = Asc.dismissed or {}
    Asc.dismissed[o.id] = true
    self:Forget()
    return true
end

local function RunSlash(word, rest)
    local c = word and E.slashCommands and E.slashCommands[word]
    if c and c.fn then c.fn(rest or ""); return true end
    return false
end
AD.RunSlash = RunSlash

-- Do it: its own action, else its command. True when something ran.
function AD:Act(o)
    if type(o) ~= "table" then return false end
    -- A suggestion from another add-on that was turned off since it was
    -- shown does nothing, its command included (9.0, 9038).
    local X = E.Extensions
    if type(o.addon) == "string" and X and X.IsOn and not X:IsOn(o.addon) then self:Forget(); return false end
    if type(o.act) == "function" then
        self:Forget()
        local ok, err = pcall(o.act)
        if not ok then E:ReportError("adventure director", err) end
        return ok
    end
    local word, rest = AD.ParseCommand(o.command)
    if word == "next" then return false end
    self:Forget()
    return RunSlash(word, rest)
end

local function Line(n, o)
    local t = AD.MinutesText(o.minutes, o.timeSure)
    local text = ("%d. %s"):format(n, tostring(o.title))
    if t then text = text .. " (" .. t .. ")" end
    if o.why then text = text .. E:ThemeText("|cff99aabb") .. " - " .. tostring(o.why) .. "|r" end
    return text
end
AD.Line = Line

---------------------------------------------------------------------------
-- /ag next and /ag now
---------------------------------------------------------------------------
AD.last = nil -- { at, list, ctx }

-- Keep the exact actions whose numbers appeared. A filtered summary can
-- show a sparse subset of the ranking. Simulations never populate this map.
function AD.Remember(list,ctx,max)
    local seen={}
    local shown=setmetatable({}, {__newindex=function(t,n,o)
        seen[n]={o.id,o.title,o.command,o.act,o.addon}
        rawset(t,n,o)
    end})
    AD.last={seen=seen,at=Clock(),list=list,ctx=ctx,shown=shown}
    for i=1,math.min(max or 0,#list) do shown[i]=list[i] end
    return shown
end
local function Show(list, ctx, max)
    AD.Remember(list,ctx,max)
    if #list == 0 then
        E:Print(L["Nothing to suggest right now. Pick a guide on the dashboard, or set a goal with /ag goals."])
        return
    end
    local head = ctx.minutes and (L["Best things to do in %d minutes:"]):format(ctx.minutes) or L["Best things to do now:"]
    E:Print(head)
    for i = 1, math.min(max, #list) do AetherGuide.Out("  " .. Line(i, list[i])) end
    if #list > max then AetherGuide.Out("  " .. (L["... and %d more (/ag next all)."]):format(#list - max)) end
    AetherGuide.Out("  " .. E:ThemeText("|cff99aabb") .. L["/ag next why 1 says why, /ag next go 1 does it, /ag next skip 1 leaves it out for now."] .. "|r")
end

-- The list /ag next go <n> means: the one you saw, if it's recent.
local function Picked(n)
    local last = AD.last
    if not last or not Current(last.ctx) then return end
    local o=last.shown and last.shown[n]
    local p=last.seen and last.seen[n]
    if not o or not p or p[1]~=o.id or p[2]~=o.title or p[3]~=o.command or p[4]~=o.act or p[5]~=o.addon then return end
    return o,last
end
AD.Picked=Picked

local FOCUS_NAMES = { balanced = L["Balanced"], quick = L["Quick things first"], reward = L["Biggest rewards first"], safe = L["Safest first"] }

E:RegisterSlash("next", function(rest)
    rest = tostring(rest or ""):lower()
    if not On() then return E:Print(L["The Adventure Director is off. Turn it on in the dashboard's settings, under Quests."]) end
    local word, arg = rest:match("^%s*(%a+)%s*(.-)%s*$")
    if word and AD.SUB[word] then return AD.SUB[word](arg, rest) end
    if word == "focus" then
        if not AD.FOCUS[arg] then
            return E:Print((L["Rank by: balanced, quick, reward or safe. Now: %s."]):format(FOCUS_NAMES[E:GetSetting("directorFocus")] or "?"))
        end
        E:SetSetting("directorFocus", arg)
        AD:Forget()
        return E:Print((L["The Adventure Director ranks by: %s."]):format(FOCUS_NAMES[arg]))
    end
    if word == "sources" then
        local ctx = AD:Context()
        local ids = {}
        for id in pairs(Asc.sources) do ids[#ids + 1] = id end
        table.sort(ids)
        E:Print(L["Where the ideas come from:"])
        for _, id in ipairs(ids) do
            local ok, list = pcall(Asc.sources[id], ctx)
            local n = ok and type(list) == "table" and #list or 0
            AetherGuide.Out(("  %s: %s"):format(AD.SOURCE_NAMES[id] or id, ok and tostring(n) or L["failed"]))
        end
        return
    end
    if word == "clear" then
        Asc.dismissed = nil
        AD:Forget()
        return E:Print(L["Everything you left out for now is back."])
    end
    if word == "why" or word == "go" or word == "skip" or word == "top" then
        local n = word=="top" and 1 or (arg=="" and 1 or tonumber(arg:match("^%d+$") or ""))
        local o, last
        if word == "top" then
            if panel and tonumber(arg)==panel.number and Current(panel.ctx) then o=panel.item end
            word = "go"
        else
            o, last = Picked(n)
        end
        if not o then return E:Print(L["No idea with that number: /ag next lists them."]) end
        if word == "why" then
            E:Print(tostring(o.title))
            for _, l in ipairs(AD.Explain(o, last.ctx, n, #last.list)) do AetherGuide.Out("  " .. l) end
            if o.command or o.act then AetherGuide.Out("  " .. (L["/ag next go %d does it."]):format(n)) end
        elseif word == "skip" then
            AD:Dismiss(o)
            E:Print((L["Left out for now: %s. /ag next clear brings it back."]):format(tostring(o.title)))
            if AD.OnSkipped then pcall(AD.OnSkipped, o, last) end
        else
            AD:Forget()
            if not AD:Act(o) then
                E:Print((L["%s: nothing to run for this one. %s"]):format(tostring(o.title), tostring(o.why or "")))
            end
        end
        return
    end
    local minutes = tonumber(rest:match("(%d+)"))
    local list, ctx = AD:List(minutes, true)
    Show(list, ctx, word == "all" and AD.ALL or AD.SHOW)
end, L["the best things to do now, ranked, with why (/ag next 30, why 2, go 2, skip 2, focus quick)"])

-- /ag now (Together.lua) ends with these lines.
function AD:NowLines(minutes, max)
    if not On() then return {} end
    local all, ctx = self:List(minutes)
    -- /ag now already covers the route.
    local list = {}
    for _, o in ipairs(all) do if o.source ~= "route" then list[#list + 1] = o end end
    local out = {}
    for i = 1, math.min(max or 3, #list) do out[#out + 1] = Line(i, list[i]) end
    if #out > 0 then AD.Remember(list,ctx,#out) end
    return out
end

---------------------------------------------------------------------------
-- Under the step, the dashboard's home and the side panel
---------------------------------------------------------------------------
E:RegisterNoteLine("adventureDirector", function()
    if not (On() and E:GetSetting("directorNote") == true) then return nil end
    if E.CampaignIntelligence and not E.CampaignIntelligence:SuggestionsAllowed() then return end
    local list = AD:ListIfReady()
    local top = list and list[1]
    if not top or top.source == "route" then return nil end
    return E:ColorText("muted", (L["Worth doing now: %s (/ag next)"]):format(tostring(top.title)))
end, 78)

AD.ICONS = {
    route = "Interface\\Icons\\INV_Misc_Map_01", quest = "Interface\\GossipFrame\\AvailableQuestIcon",
    handin = "Interface\\GossipFrame\\ActiveQuestIcon", dungeon = "Interface\\Icons\\INV_Misc_Key_03",
    guide = "Interface\\Icons\\INV_Misc_Book_09", training = "Interface\\Icons\\INV_Misc_Book_11",
    goal = "Interface\\Icons\\INV_Misc_Note_02", farm = "Interface\\Icons\\INV_Misc_Coin_02",
    town = "Interface\\Icons\\INV_Misc_Bag_10", grind = "Interface\\Icons\\Ability_Warrior_Revenge",
    cooldown = "Interface\\Icons\\Trade_Alchemy", event = "Interface\\Icons\\INV_Misc_Ticket_Tarot_Madness",
    detour = "Interface\\Icons\\INV_Misc_Spyglass_02", blocker = "Interface\\Icons\\Ability_Warrior_Revenge",
    milestone = "Interface\\Icons\\INV_Misc_Note_01",
}
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Map_01"

function AD.Items()
    if not On() then return {} end
    local list, ctx = AD:List()
    local out = {}
    for i = 1, math.min(AD.CHIPS, #list) do
        local o, n = list[i], i
        out[#out + 1] = {
            text = tostring(o.title), icon = AD.ICONS[o.kind or ""] or DEFAULT_ICON,
            tip = function()
                local lines = {}
                for _, l in ipairs(AD.Explain(o, ctx, n, #list)) do lines[#lines + 1] = { text = l } end
                lines[#lines + 1] = { text = L["Click: do it. Right-click: not now."], color = "muted" }
                return tostring(o.title), lines
            end,
            click = function()
                if not Current(ctx) then return end
                AD:Forget()
                if not AD:Act(o) then E:Print((L["%s: %s"]):format(tostring(o.title), tostring(o.why or ""))) end
            end,
            rightClick = function()
                if not Current(ctx) then return end
                AD:Dismiss(o)
                local D = E.Dashboard
                if D and D.RefreshMain and D.IsShown and D:IsShown() then D:RefreshMain() end
            end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "director", order = 21, head = L["Do next"], items = AD.Items })
end

-- The side panel: the best thing now, when you're questing or traveling.
function AD.PanelRows(context, top, ctx)
    panel = nil
    if not top or (context ~= "questing" and context ~= "traveling") then return nil end
    local rows = { { text = (L["Next: %s"]):format(tostring(top.title)) } }
    if Current(ctx) and (top.act or AD.ParseCommand(top.command)) then
        panelNumber=panelNumber+1
        panel={item=top,ctx=ctx,number=panelNumber}
        rows[#rows + 1] = { word = "next", rest = "top "..panelNumber, label = L["Do it"] }
    end
    rows[#rows + 1] = { word = "next", label = L["More to do"] }
    return rows
end

local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        if not On() then return nil end
        return AD.PanelRows(context, AD:Top())
    end)
end

local function Forget() AD:Forget() end
E:RegisterCallback("STEP_CHANGED", Forget)
E:OnGameEvent("PLAYER_LEVEL_UP", "AdventureDirector", Forget)
E:OnGameEvent("QUEST_TURNED_IN", "AdventureDirector", Forget)
E:OnGameEvent("BAG_UPDATE_DELAYED", "AdventureDirector", Forget)
E:RegisterCallback("CRAFT_ORDERS_CHANGED", Forget)
E:RegisterCallback("CRAFT_PROJECTS_CHANGED", Forget)
E:RegisterCallback("PAUSE_CHANGED", Forget)
E:RegisterCallback("PLANS_CHANGED", Forget)
E:RegisterCallback("TRIP_PARTNER_CHANGED", Forget)
E:OnGameEvent("PLAYER_MONEY", "AdventureDirector", Forget)
E:OnGameEvent("GROUP_ROSTER_UPDATE", "AdventureDirector", Forget)
E:RegisterCallback("ROUTE_CHOICE_CHANGED", Forget)
E:RegisterCallback("SETTING_CHANGED", Forget)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "AdventureDirector", Forget)

---------------------------------------------------------------------------
-- Sources for what already exists
---------------------------------------------------------------------------
local function Short(text, n)
    local H = E.DashboardText
    if H and H.Short then return H.Short(text, n) end
    text = tostring(text or "")
    return #text > n and (text:sub(1, n - 3) .. "...") or text
end

local function StepText(step)
    local ok, t = pcall(E.DescribeStep, E, step)
    return ok and type(t) == "string" and t or tostring(step and step.note or "")
end

local function LevelGoal(goals)
    for _, g in ipairs(goals or {}) do
        if type(g) == "table" and g.kind == "level" and tonumber(g.target) and g.target > Level() then return g end
    end
end

local DANGER = { low = 1, medium = 2, high = 3 }
local function StepDifficulty(step)
    local SD = E.StepDanger
    if not (SD and SD.Rate) then return 1 end
    local ok, rating = pcall(SD.Rate, SD, step)
    return ok and DANGER[rating] or 1
end

-- A slower source's answer, kept AD.SLOW_CACHE seconds.
local slow = {}
local function Slow(id, fn)
    local c = slow[id]
    if c and Clock() - c.at < AD.SLOW_CACHE then return c.list end
    local ok, list = pcall(fn)
    list = ok and type(list) == "table" and list or {}
    slow[id] = { at = Clock(), list = list }
    return list
end
E:OnGameEvent("PLAYER_LEVEL_UP", "AdventureDirectorSlow", function() slow = {} end)
E:RegisterCallback("GUIDE_COMPLETED", function() slow = {}; AD:Forget() end)

-- Your route: the steps that fit in the time you have.
E:RegisterOpportunitySource("route", function(ctx)
    local step, idx, guide = E:GetActiveStep()
    if not (step and guide and idx and idx <= #(guide.steps or {})) then return {} end
    local TG = E.Together
    local perHour = TG and TG.StepsPerHour and TG:StepsPerHour() or 30
    local measured = TG and TG.steps and (TG.steps.count or 0) >= 5
    local minutes = ctx.minutes or ctx.session or 60
    local reach, n = idx, 0
    if TG and TG.Reach then reach, n = TG.Reach(guide, idx, perHour, minutes) end
    -- The idea is the next stretch (ten steps), so it ranks against quick things fairly.
    local stretch = math.min(minutes, 600 / math.max(1, perHour))
    local done, total = E:GetApplicableProgress(guide, idx)
    local goal = LevelGoal(ctx.goals)
    local G = E.Goals
    local o = {
        id = "route:" .. tostring(guide.id), kind = "route",
        title = (L["Carry on: %s"]):format(Short(StepText(step), 60)),
        why = (L["Step %d of %d of %s; about %d more steps fit in %d minutes at your pace."]):format(
            (done or 0) + 1, total or #guide.steps, tostring(guide.title or guide.id), n, minutes),
        minutes = stretch, difficulty = StepDifficulty(step), reward = 0.7,
        relevance = goal and 0.9 or 0.75, verified = true, measured = measured,
        goal = goal and G and G.Name(goal) or nil, command = "/ag now " .. minutes, reach = reach,
    }
    return { o }
end)

-- Finished quests: quick experience.
E:RegisterOpportunitySource("handin", function()
    local F = E.FieldNotes
    if not (F and F.FinishedQuests and F.ReadyXP) then return {} end
    local xp, n = F.ReadyXP(F:FinishedQuests())
    if not n or n == 0 then return {} end
    local fmt = E.Pace and E.Pace.FormatXP or tostring
    return { {
        id = "handin", kind = "handin",
        title = n == 1 and L["Hand in your finished quest"] or (L["Hand in %d finished quests"]):format(n),
        why = (tonumber(xp) or 0) > 0 and (L["They give %s XP; the quest log says so."]):format(fmt(xp)) or L["Finished quests waiting in your quest log."],
        minutes = 3 + 2 * n, reward = 0.9, relevance = 0.75, difficulty = 1, verified = true,
    } }
end)

-- Quests near you that your route takes later: take them now.
local acceptAt = setmetatable({}, { __mode = "k" })
local function AcceptIndex(guide)
    local c = acceptAt[guide]
    if c and c.n == #guide.steps then return c.map end
    local map = {}
    for i, s in ipairs(guide.steps) do
        local q = tonumber(s.questId)
        if q and s.action == "ACCEPT" and not map[q] then map[q] = i end
    end
    acceptAt[guide] = { n = #guide.steps, map = map }
    return map
end
AD.AcceptIndex = AcceptIndex

E:RegisterOpportunitySource("radar", function()
    local QI = E.QuestIntel
    if not (QI and QI.Nearby and E:GetSetting("questRadar")) then return {} end
    local rows = QI:Nearby(true)
    local _, idx, guide = E:GetActiveStep()
    if not (rows and guide and idx) then return {} end
    local at = AcceptIndex(guide)
    local out = {}
    for i, r in ipairs(rows) do
        local where = at[r.quest]
        if where and where > idx + 3 and #out < 3 then
            out[#out + 1] = {
                id = "radar:" .. r.quest, kind = "quest",
                title = (L["Take %s now"]):format(QI.Title(r.quest)),
                why = (L["Your route takes it at step %d; its quest giver is %d yards away."]):format(where, math.floor((r.yards or 0) + 0.5)),
                minutes = 2 + (r.yards or 0) / 300, reward = 0.5, relevance = 0.7, difficulty = 1, verified = true,
                command = "/ag radar " .. i,
            }
        end
    end
    return out
end)

-- Quests near you the route leaves out, with why they may be worth it.
E:RegisterOpportunitySource("hidden", function()
    local QI = E.QuestIntel
    if not (QI and QI.HiddenNow and E:GetSetting("questRadar")) then return {} end
    local rows = QI:HiddenNow(true)
    local out = {}
    for i, r in ipairs(rows or {}) do
        if i > 3 then break end
        if (r.score or 0) > 0 then
            out[#out + 1] = {
                id = "hidden:" .. r.quest, kind = "quest",
                title = (L["Side quest: %s"]):format(QI.Title(r.quest)),
                why = (L["Not on your route, but %s."]):format(table.concat(r.why or {}, ", ")),
                minutes = 15, reward = clamp(0.3 + (r.score or 0) * 0.1, 0, 0.9), relevance = r.strong and 0.6 or 0.4,
                difficulty = 1, verified = false, command = "/ag hidden " .. i,
            }
        end
    end
    return out
end)

-- The For you picks: the next guide, your class guide, dungeons.
local function PickMinutesKey(m) m = tonumber(m) or 60; return m <= 30 and "30m" or m <= 60 and "1h" or "2h" end

local function RunMinutes(title)
    local RH = E.RunHistory
    local list = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.dungeonRuns
    if not (RH and RH.Stats and type(list) == "table" and type(title) == "string") then return nil end
    local name = title:gsub("^[Tt]he ", ""):match("^([^:%(]+)")
    if not name then return nil end
    local ok, _, avg = pcall(RH.Stats, list, (name:gsub("%s+$", "")))
    return ok and avg and avg / 60 or nil
end

E:RegisterOpportunitySource("picks", function(ctx)
    local D = E.Dashboard
    if not (D and D.Picks and D.Entries) then return {} end
    local key = "picks:" .. PickMinutesKey(ctx.session)
    return Slow(key, function()
        local picks = D.Picks(D:Entries(), ctx.level, { session = PickMinutesKey(ctx.session), hidden = D.HiddenToday and D.HiddenToday() or nil })
        local active = E:GetActiveGuide()
        local routeDone = not active or (type(AetherGuideCharDB) == "table" and (AetherGuideCharDB.stepIndex or 1) > #(active.steps or {}))
        local out = {}
        for _, p in ipairs(picks) do
            local e = p.entry
            local dungeon = e.kind == "dungeons"
            local runMin = dungeon and RunMinutes(e.title) or nil
            local o = {
                id = "pick:" .. tostring(e.id), kind = dungeon and "dungeon" or "guide",
                title = dungeon and (L["Dungeon: %s"]):format(tostring(e.title)) or (L["Guide: %s"]):format(tostring(e.title)),
                why = p.why, minutes = runMin or (dungeon and 60 or ctx.session or 60), verified = runMin ~= nil,
                difficulty = dungeon and 3 or 1, reward = dungeon and 0.8 or 0.6,
                relevance = (routeDone and 0.85) or (dungeon and 0.55) or 0.35,
                act = function() E:SelectGuide(e.id) end,
            }
            if runMin then o.why = (L["%s. Your runs take about %d min."]):format(tostring(p.why), math.floor(runMin + 0.5)) end
            out[#out + 1] = o
        end
        return out
    end)
end)

-- Training that's due (prices from trainers you've opened).
E:RegisterOpportunitySource("training", function(ctx)
    local TV, TC = E.TownVisit, E.TrainingCost
    if not (TV and TV.TrainDue and TC and TC.Costs) then return {} end
    local level = ctx.level or Level()
    local cdb = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or {}
    local last = tonumber(cdb.townTrainedLevel) or 0
    local ok, costs = pcall(TC.Costs, TC)
    costs = ok and type(costs) == "table" and costs or {}
    local o = { id = "training", kind = "training", title = L["Visit your class trainer"], minutes = 10,
        reward = 0.8, relevance = 0.7, difficulty = 1, command = "/ag town" }
    if TV.TrainDue(level, costs, last) then
        local sum, from = 0, nil
        for l, c in pairs(costs) do
            l = tonumber(l)
            if l and l <= level and l > last then sum = sum + (tonumber(c) or 0); from = math.min(from or l, l) end
        end
        local W = E.Wealth
        local money = W and W.Money and W.Money(sum) or tostring(sum)
        o.why = (L["New spells from level %d, about %s at the prices you've seen."]):format(from or level, money)
        o.verified = true
        return { o }
    end
    local PL = E.Planner
    if next(costs) == nil and level < 60 and PL and PL.TrainingDue and PL.TrainingDue(level) and last < level then
        o.why = (L["You're level %d: new spells are likely ready."]):format(level)
        o.verified = false
        return { o }
    end
    return {}
end)

-- Your goals (level goals come through milestones).
E:RegisterOpportunitySource("goals", function(ctx)
    local G = E.Goals
    if not (G and G.Plan) then return {} end
    local out = {}
    for _, r in ipairs(G:Plan()) do
        local g = r.goal
        if r.next and g.kind ~= "level" and #out < 3 then
            local pct = math.floor((r.share or 0) * 100 + 0.5)
            local point = g.kind == "text" and type(g.point) == "table"
            out[#out + 1] = {
                id = "goal:" .. tostring(g.kind) .. ":" .. tostring(g.what or g.text or g.target), kind = "goal",
                title = g.kind == "text" and (L["Goal: %s"]):format(tostring(G.Name(g)))
                    or (L["Goal: %s (%d%%)"]):format(tostring(G.Name(g)), pct),
                why = tostring(r.next), minutes = 30, verified = false,
                reward = 0.6, relevance = clamp(1 - (r.share or 0) * 0.3, 0.7, 1), difficulty = 1,
                goal = G.Name(g), command = point and ("/ag goals go " .. tostring(g.n)) or "/ag goals",
            }
        end
    end
    return out
end)

-- Your best farm, worth more with a gold goal.
E:RegisterOpportunitySource("farm", function(ctx)
    local GP = E.GoldPlans
    if not (GP and GP.Rows) then return {} end
    local ok, rows = pcall(GP.Rows, GP)
    local r = ok and rows and rows[1]
    if not r then return {} end
    local goldGoal
    for _, g in ipairs(ctx.goals or {}) do if type(g) == "table" and g.kind == "gold" then goldGoal = g end end
    local G = E.Goals
    local W = E.Wealth
    local sure = GP.Sureness and GP.Sureness(r) or "rough"
    return { {
        id = "farm:" .. tostring(r.id), kind = "farm",
        title = (L["Farm: %s"]):format(tostring(GP.RowName(r))),
        why = (L["Your best farm: about %s an hour, from your own runs."]):format(W and W.Money and W.Money(r.perHour) or tostring(r.perHour)),
        minutes = 60, reward = 0.6, relevance = goldGoal and 0.8 or 0.3, difficulty = 1, verified = sure == "good",
        goal = goldGoal and G and G.Name(goldGoal) or nil, command = "/ag farmroutes",
    } }
end)

-- Town errands, when you're in a town.
E:RegisterOpportunitySource("town", function()
    local TV = E.TownVisit
    if not (TV and TV.Current) then return {} end
    local ok, plan = pcall(TV.Current, TV)
    if not (ok and plan and plan.stops and #plan.stops > 0) then return {} end
    local tasks = {}
    for _, s in ipairs(plan.stops) do
        for _, t in ipairs(s.tasks or {}) do if #tasks < 3 then tasks[#tasks + 1] = t end end
    end
    return { {
        id = "town", kind = "town",
        title = #plan.stops == 1 and L["Town errands: 1 stop"] or (L["Town errands: %d stops"]):format(#plan.stops),
        why = (L["While you're here: %s."]):format(table.concat(tasks, ", ")),
        minutes = 2 + 2 * #plan.stops, reward = 0.5, relevance = 0.7, difficulty = 1, verified = true, command = "/ag town",
    } }
end)

-- A grinding spot, when the route has run out or asks you to grind.
E:RegisterOpportunitySource("grind", function(ctx)
    local GS = E.GrindSpots
    if not (GS and GS.Best) then return {} end
    local step, idx, guide = E:GetActiveStep()
    local routeOut = not guide or not idx or idx > #(guide.steps or {})
    if not routeOut and not (step and step.action == "GRIND") then return {} end
    local ok, best = pcall(GS.Best, GS, 1)
    local r = ok and best and best[1]
    if not r then return {} end
    return { {
        id = "grind", kind = "grind",
        title = (L["Grind: %s"]):format(tostring(r.spot.mobs or L["monsters"])),
        why = GS.Describe(r), minutes = ctx.session or 30, reward = 0.5, relevance = routeOut and 0.7 or 0.6,
        difficulty = 1, verified = r.rate ~= nil, command = "/ag grind go",
    } }
end)

-- Profession cooldowns ready on this character.
E:RegisterOpportunitySource("cooldowns", function()
    local CD = E.ProfCooldowns
    if not (CD and CD.Rows and type(AetherGuideDB) == "table" and type(AetherGuideDB.profCooldowns) == "table") then return {} end
    local me = UnitName and P(UnitName("player"))
    local out = {}
    local ok, rows = pcall(CD.Rows, AetherGuideDB.profCooldowns)
    for _, r in ipairs(ok and rows or {}) do
        if (tonumber(r.readyAt) or math.huge) <= Now() and (not me or r.who == me) and #out < 2 then
            out[#out + 1] = { id = "cooldown:" .. tostring(r.what), kind = "cooldown",
                title = (L["Ready: %s"]):format(tostring(r.what)), why = L["Your profession cooldown is ready."],
                minutes = 3, reward = 0.6, relevance = 0.5, difficulty = 1, verified = true, command = "/ag cooldowns" }
        end
    end
    return out
end)

-- World events on now (from the game's calendar).
E:RegisterOpportunitySource("events", function()
    local EC = E.EventCountdown
    if not (EC and EC.Read and EC.Upcoming) then return {} end
    return Slow("events", function()
        local out = {}
        for _, e in ipairs(EC.Upcoming(EC.Read(), Now())) do
            if e.on and #out < 2 then
                out[#out + 1] = { id = "event:" .. tostring(e.title), kind = "event",
                    title = (L["Event: %s"]):format(tostring(e.title)),
                    why = (L["On now, %s left."]):format(EC.Duration(e.secs)),
                    minutes = 30, reward = 0.5, relevance = 0.4, difficulty = 1, verified = false, command = "/ag events" }
            end
        end
        return out
    end)
end)

-- A detour near the way to your step.
E:RegisterOpportunitySource("detour", function()
    local SD = E.SmartDetours
    if not (SD and SD.Find and SD.line and E:GetSetting("smartDetours") ~= false) then return {} end
    local ok, list = pcall(SD.Find, SD, false)
    local c = ok and list and list[1]
    if not c then return {} end
    local MP = E.MyPins
    return { {
        id = "detour:" .. tostring(c.name), kind = "detour",
        title = (L["Detour: %s"]):format(tostring(c.name)),
        why = (L["Near the way to your step; adds about %s."]):format(SD.FormatTime and SD.FormatTime(c.added or 0) or tostring(c.added)),
        minutes = 1 + (c.added or 0) / 60, reward = 0.4, relevance = 0.5, difficulty = 1, verified = false,
        act = MP and MP.PointAt and c.map and function() MP:PointAt(c.map, c.x, c.y, c.name) end or nil,
        command = "/ag nearby",
    } }
end)
