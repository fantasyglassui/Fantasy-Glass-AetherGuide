-- AetherGuide/AdventureChoices.lua
-- 7.0 phase 01, choosing your way:
--   * Dynamic campaign builder (7002): /ag mycampaign [to 40] [<kind of
--     route>] [dungeons] puts together a campaign from the leveling guides
--     you have, from your level to your goal: the guide you're on and the
--     ones it leads to first, then the kind you asked for (speed, hardcore,
--     alt... any word of a guide's category), guides you've started, and
--     the ones covering the most levels. Gaps no guide covers are named,
--     with guides from packs you don't have and dungeons that fit them.
--     /ag mycampaign save keeps it (per character); when you finish one of
--     its guides the next one is offered (chat and the Adventure Director);
--     /ag mycampaign go starts the next one; /ag mycampaign clear.
--   * Alternative progression simulator (7006): /ag simulate [level] puts
--     ways to get there side by side: your route, campaigns of each kind of
--     leveling guide you have, your own XP an hour, and grinding where
--     you've measured it. Time from your pace (steps or XP an hour);
--     everything is an estimate and says so.
--   * Adventure decision assistant (7009): /ag decide 1 2 compares two of
--     the Adventure Director's ideas, /ag decide path the options where
--     your route branches, /ag decide <guide>, <guide> two guides: what's
--     better and worse about each, and which one comes out ahead.
--   * Intelligent adventure calendar (7010): /ag calendar, the week ahead:
--     your play sessions (how long you usually play a day: your adventure
--     log, or the setting) with where each should end, world events from
--     the game's calendar, good days to sell from your own price scans,
--     dungeon and raid resets and profession cooldowns coming ready. The
--     dashboard's home has a "Your week" row.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AC = {}
E.AdventureChoices = AC

AC.MAX_PARTS = 20
AC.STEPS_PER_LEVEL = 20   -- the dashboard's size guess for a guide that isn't loaded
AC.WEEK = 7

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function Hours(h) local Pc = E.Pace; return Pc and Pc.FormatTime and Pc.FormatTime(h * 3600) or (("%.1f h"):format(h)) end

E:RegisterSetting({
    key = "playMinutes", section = "other", default = 60,
    label = L["How long you usually play a day"],
    tooltip = L["Used to split your goals into play sessions and to plan your week (/ag goals sessions, /ag calendar). With the adventure log on, your real play time is used instead."],
    choices = { { value = 30, label = L["30 minutes"] }, { value = 60, label = L["1 hour"] }, { value = 90, label = L["1.5 hours"] },
                { value = 120, label = L["2 hours"] }, { value = 180, label = L["3 hours"] } },
})

local function Run(cmd)
    local AD = E.AdventureDirector
    if not (AD and AD.ParseCommand) then return false end
    local word, rest = AD.ParseCommand(cmd)
    return AD.RunSlash(word, rest)
end

---------------------------------------------------------------------------
-- 7002 Campaign builder
---------------------------------------------------------------------------
local function Lower(s) return tostring(s or ""):lower() end

-- Does an entry match a kind of route ("speed", "hardcore")? Pure.
function AC.Matches(e, prefer)
    if not prefer or prefer == "" then return false end
    return Lower(e.category):find(prefer, 1, true) ~= nil or Lower(e.title):find(prefer, 1, true) ~= nil
end

-- Build a campaign. entries: the dashboard's (id, title, kind, category,
-- minLevel, maxLevel, owned, nextGuideId). o = { level, target, prefer,
-- dungeons, active, finished(e), started(e) }. Returns { { entry, from, to,
-- dungeon } or { gap = true, from, to, missing = { entries not
-- installed }, dungeon } }. Pure.
function AC.Build(entries, o)
    o = o or {}
    local level, target = tonumber(o.level) or 1, math.min(60, tonumber(o.target) or 60)
    local finished = o.finished or function() return false end
    local started = o.started or function() return false end
    local cands, dungeons, missing = {}, {}, {}
    for _, e in ipairs(entries or {}) do
        if e.kind == "leveling" and e.minLevel and e.maxLevel then
            if e.owned == false then missing[#missing + 1] = e
            elseif not finished(e) then cands[#cands + 1] = e end
        elseif e.kind == "dungeons" and e.owned ~= false and e.minLevel and not finished(e) then
            dungeons[#dungeons + 1] = e
        end
    end
    local function Score(e, prev)
        local s = 0
        if e.id == o.active then s = s + 8 end
        if prev and prev.nextGuideId == e.id then s = s + 6 end
        if AC.Matches(e, o.prefer) then s = s + 4 end
        if started(e) then s = s + 1 end
        return s
    end
    local function DungeonFor(from, to, used)
        local best
        for _, d in ipairs(dungeons) do
            if not used[d.id] and d.minLevel >= from - 1 and d.minLevel <= to then
                if not best or d.minLevel < best.minLevel or (d.minLevel == best.minLevel and tostring(d.title) < tostring(best.title)) then best = d end
            end
        end
        if best then used[best.id] = true end
        return best
    end
    local parts, used, usedD, cursor, prev = {}, {}, {}, level, nil
    while cursor < target and #parts < AC.MAX_PARTS do
        local best, bs
        for _, e in ipairs(cands) do
            if not used[e.id] and e.minLevel <= cursor + 1 and e.maxLevel > cursor then
                local s = Score(e, prev)
                local better = not best or s > bs
                    or (s == bs and (e.maxLevel > best.maxLevel or (e.maxLevel == best.maxLevel
                        and (e.minLevel < best.minLevel or (e.minLevel == best.minLevel and tostring(e.title) < tostring(best.title))))))
                if better then best, bs = e, s end
            end
        end
        if best then
            used[best.id] = true
            local part = { entry = best, from = cursor, to = math.min(best.maxLevel, target) }
            if o.dungeons then part.dungeon = DungeonFor(part.from, part.to, usedD) end
            parts[#parts + 1] = part
            prev, cursor = best, best.maxLevel
        else
            local nextMin
            for _, e in ipairs(cands) do
                if not used[e.id] and e.minLevel > cursor + 1 and (not nextMin or e.minLevel < nextMin) then nextMin = e.minLevel end
            end
            local to = math.min(target, nextMin and (nextMin - 1) or target)
            local gap = { gap = true, from = cursor, to = to, missing = {} }
            for _, e in ipairs(missing) do
                if e.minLevel <= to and e.maxLevel > cursor and #gap.missing < 2 then gap.missing[#gap.missing + 1] = e end
            end
            gap.dungeon = DungeonFor(cursor, to, usedD)
            parts[#parts + 1] = gap
            prev, cursor = nil, math.max(to, cursor + 1)
        end
    end
    return parts
end

-- Entries, and how far you are in each.
local function Entries()
    local D = E.Dashboard
    return D and D.Entries and D:Entries() or {}
end

local function State(e)
    local D = E.Dashboard
    if not (D and D.StateOf) then return nil, 0, false end
    local ok, state, pct, finished = pcall(D.StateOf, e)
    if not ok then return nil, 0, false end
    return state, pct or 0, finished
end

function AC:EntryFor(id)
    for _, e in ipairs(Entries()) do if e.id == id then return e end end
end

function AC:Saved()
    local c = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.myCampaign
    return type(c) == "table" and type(c.ids) == "table" and c or nil
end

-- Parse "/ag mycampaign to 40 speed dungeons". Pure.
function AC.ParseOptions(rest)
    rest = Lower(rest)
    local o = { dungeons = rest:find("dungeon", 1, true) ~= nil }
    o.target = tonumber(rest:match("to%s+(%d+)")) or tonumber(rest:match("^%s*(%d+)"))
    local words = {}
    for w in rest:gmatch("%a+") do
        if w ~= "to" and w ~= "dungeons" and w ~= "dungeon" and w ~= "save" and w ~= "level" then words[#words + 1] = w end
    end
    o.prefer = words[1]
    return o
end

local function GoalTarget()
    local G = E.Goals
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if g.kind == "level" and tonumber(g.target) and g.target > Level() then return g.target end
    end
    return 60
end

function AC:BuildNow(opts)
    opts = opts or {}
    local active = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.activeGuideId or nil
    return AC.Build(Entries(), { level = Level(), target = opts.target or GoalTarget(), prefer = opts.prefer,
        dungeons = opts.dungeons, active = active,
        finished = function(e) return select(3, State(e)) == true end,
        started = function(e) return (select(2, State(e)) or 0) > 0 end })
end

function AC.PartLine(i, p)
    if p.gap then
        local line = (L["%d. Levels %d-%d: no guide you have covers these"]):format(i, p.from, p.to)
        local more = {}
        for _, e in ipairs(p.missing or {}) do
            local D = E.Dashboard
            more[#more + 1] = (L["%s (not installed: %s)"]):format(tostring(e.title), D and D.PackName and D.PackName(e.addon) or tostring(e.addon or "?"))
        end
        if p.dungeon then more[#more + 1] = (L["the dungeon %s"]):format(tostring(p.dungeon.title)) end
        more[#more + 1] = L["quests near you (/ag hidden) or a grinding spot (/ag grind)"]
        return line .. "; " .. (L["try %s"]):format(table.concat(more, ", ")) .. "."
    end
    local e = p.entry
    local state, pct = State(e)
    local line = (L["%d. %s (levels %d-%d)"]):format(i, tostring(e.title), e.minLevel or p.from, e.maxLevel or p.to)
    if pct and pct > 0 then line = line .. " - " .. tostring(state) end
    if p.dungeon then line = line .. "; " .. (L["with the dungeon %s"]):format(tostring(p.dungeon.title)) end
    return line
end

-- The next part of your saved campaign you haven't finished.
function AC:NextSaved()
    local c = self:Saved()
    if not c then return nil end
    for _, id in ipairs(c.ids) do
        local e = self:EntryFor(id)
        if e and not select(3, State(e)) then return e end
    end
end

AC.shown = nil
E:RegisterSlash("mycampaign", function(rest)
    rest = tostring(rest or "")
    local word = Lower(rest):match("^%s*(%a*)")
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.myCampaign = nil end
        return E:Print(L["Your campaign is forgotten."])
    end
    if word == "go" then
        local e = AC:NextSaved()
        if not e then return E:Print(L["No saved campaign with a guide left. /ag mycampaign builds one."]) end
        if E:SelectGuide(e.id) then return E:Print((L["Next in your campaign: %s."]):format(tostring(e.title))) end
        return E:Print(L["That guide can't be loaded right now."])
    end
    if word == "save" then
        local opts = AC.ParseOptions(rest:gsub("^%s*%a+", ""))
        local parts = (AC.shown and not opts.prefer and not opts.target) and AC.shown.parts or AC:BuildNow(opts)
        local ids = {}
        for _, p in ipairs(parts) do
            if p.entry then ids[#ids + 1] = p.entry.id end
            if p.dungeon then ids[#ids + 1] = p.dungeon.id end
        end
        if #ids == 0 then return E:Print(L["No guide you have fits; nothing to save."]) end
        if type(AetherGuideCharDB) == "table" then
            AetherGuideCharDB.myCampaign = { ids = ids, at = Now() }
        end
        return E:Print((L["Your campaign is saved: %d guides. When you finish one, the next is offered."]):format(#ids))
    end
    local saved = AC:Saved()
    if word == "" and saved then
        E:Print(L["Your saved campaign:"])
        for i, id in ipairs(saved.ids) do
            local e = AC:EntryFor(id)
            local state = e and State(e) or L["not installed"]
            AetherGuide.Out(("  %d. %s - %s"):format(i, e and tostring(e.title) or tostring(id), tostring(state)))
        end
        return E:Print(L["/ag mycampaign go starts the next one; /ag mycampaign new builds another."])
    end
    local opts = AC.ParseOptions(word == "new" and rest:gsub("^%s*%a+", "") or rest)
    local parts = AC:BuildNow(opts)
    AC.shown = { parts = parts, opts = opts }
    if #parts == 0 then return E:Print(L["You're at that level already."]) end
    E:Print((L["A campaign from level %d to %d from the guides you have:"]):format(Level(), opts.target or GoalTarget()))
    for i, p in ipairs(parts) do AetherGuide.Out("  " .. AC.PartLine(i, p)) end
    E:Print(L["/ag mycampaign save keeps it. Add a kind of route (speed, hardcore...), \"to 40\" or \"dungeons\" to change it."])
end, L["a campaign from the guides you have, from your level to your goal (to 40, speed, dungeons, save, go)"])

E:RegisterCallback("GUIDE_COMPLETED", function(guide)
    local c = AC:Saved()
    if not (c and guide) then return end
    local inIt = false
    for _, id in ipairs(c.ids) do if id == guide.id then inIt = true end end
    if not inIt then return end
    local e = AC:NextSaved()
    if e then E:Print((L["Next in your campaign: %s (/ag mycampaign go)."]):format(tostring(e.title))) end
end)

E:RegisterOpportunitySource("campaign", function()
    local e = AC:NextSaved()
    if not e then return {} end
    local active = E:GetActiveGuide()
    local c = AC:Saved()
    local inIt = false
    for _, id in ipairs(c.ids) do if active and id == active.id then inIt = true end end
    if active and active.id == e.id then return {} end
    local idx = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.stepIndex or 1
    local activeDone = not active or idx > #(active.steps or {})
    if inIt and not activeDone then return {} end
    local id = e.id
    return { {
        id = "campaign:" .. tostring(id), kind = "guide",
        title = (L["Your campaign: %s"]):format(tostring(e.title)),
        why = activeDone and L["The guide you were on is finished; this is next in your campaign."]
            or L["Next in the campaign you saved."],
        minutes = 60, reward = 0.7, relevance = activeDone and 0.95 or 0.5, difficulty = 1, verified = true,
        act = function() E:SelectGuide(id) end,
    } }
end)

---------------------------------------------------------------------------
-- 7006 Progression simulator
---------------------------------------------------------------------------
-- How many applicable steps a part takes. For a loaded guide, its steps,
-- shared by the levels the part uses; otherwise the dashboard's guess per
-- level. Returns steps, sure (from the guide's own steps). Pure on applies.
function AC.PartSteps(p, applies)
    if p.gap then return 0, true end
    local e = p.entry
    local span = math.max(1, (e.maxLevel or p.to) - (e.minLevel or p.from))
    local share = math.min(1, math.max(0, (p.to - p.from) / span))
    local g = e.guide
    if g and type(g.steps) == "table" then
        local n = 0
        for _, s in ipairs(g.steps) do if applies(s) then n = n + 1 end end
        return math.floor(n * share + 0.5), true
    end
    return math.floor(AC.STEPS_PER_LEVEL * (p.to - p.from) + 0.5), false
end

-- Steps in loaded guides that are for a group or a dungeon. Pure.
function AC.GroupSteps(p)
    local g = p.entry and p.entry.guide
    local n = 0
    for _, s in ipairs(g and g.steps or {}) do
        if s.dungeon or (tonumber(s.groupSize) or 1) > 1 then n = n + 1 end
    end
    return n
end

-- One campaign as a strategy: { name, hours, steps, guides, gaps, group,
-- sure }. perHour: steps an hour. Pure on applies.
function AC.Strategy(name, parts, perHour, applies)
    local st = { name = name, steps = 0, guides = 0, gaps = 0, group = 0, sure = true }
    for _, p in ipairs(parts) do
        if p.gap then st.gaps = st.gaps + 1
        else
            local n, sure = AC.PartSteps(p, applies)
            st.steps, st.guides, st.group = st.steps + n, st.guides + 1, st.group + AC.GroupSteps(p)
            st.sure = st.sure and sure
        end
    end
    st.hours = perHour and perHour > 0 and st.steps / perHour or nil
    return st
end

-- Strategies, quickest first; ones without a time go last. Pure.
function AC.Rank(list)
    table.sort(list, function(a, b)
        if (a.hours ~= nil) ~= (b.hours ~= nil) then return a.hours ~= nil end
        if a.hours and b.hours and a.hours ~= b.hours then return a.hours < b.hours end
        return tostring(a.name) < tostring(b.name)
    end)
    return list
end

local function Same(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if (a[i].entry and a[i].entry.id) ~= (b[i].entry and b[i].entry.id) then return false end
    end
    return true
end

function AC:Strategies(target)
    target = target or GoalTarget()
    local TG = E.Together
    local perHour = TG and TG.StepsPerHour and TG:StepsPerHour() or 30
    local applies = function(s) return E:IsStepApplicable(s) end
    local out, seenParts = {}, {}
    local base = self:BuildNow({ target = target })
    out[#out + 1] = AC.Strategy(L["Your route and what follows it"], base, perHour, applies)
    seenParts[1] = base
    local cats, seenCat = {}, {}
    for _, e in ipairs(Entries()) do
        local c = Lower(e.category)
        if e.kind == "leveling" and e.owned ~= false and c ~= "" and not seenCat[c] then seenCat[c] = true; cats[#cats + 1] = c end
    end
    table.sort(cats)
    for _, c in ipairs(cats) do
        if #out >= 5 then break end
        local parts = self:BuildNow({ target = target, prefer = c })
        local dup = false
        for _, s in ipairs(seenParts) do if Same(s, parts) then dup = true end end
        if not dup then
            seenParts[#seenParts + 1] = parts
            local st = AC.Strategy((L["Mostly %s guides"]):format(c), parts, perHour, applies)
            st.prefer = c
            out[#out + 1] = st
        end
    end
    local S = E.AdventureStats
    local ok, f = false, nil
    if S and S.Forecast then ok, f = pcall(S.Forecast, S, target) end
    if ok and type(f) == "table" and f.seconds and f.seconds > 0 then
        out[#out + 1] = { name = (L["At your XP an hour (%s)"]):format(tostring(f.basis or "")), hours = f.seconds / 3600, mine = true }
    end
    local GS, Pc = E.GrindSpots, E.Pace
    local okG, best = false, nil
    if GS and GS.Best then okG, best = pcall(GS.Best, GS, 1) end
    local r = okG and best and best[1]
    if r and r.rate and r.rate > 0 and Pc and Pc.XPToReach then
        local need = Pc.XPToReach(Level(), tonumber(P(UnitXP and UnitXP("player"))) or 0, tonumber(P(UnitXPMax and UnitXPMax("player"))) or 0, target)
        out[#out + 1] = { name = (L["Grinding %s"]):format(tostring(r.spot.mobs or L["monsters"])), hours = need / r.rate, mine = true, grind = true }
    end
    return AC.Rank(out), perHour
end

function AC.StrategyLine(i, s)
    local parts = {}
    if s.hours then parts[#parts + 1] = (L["about %s of play"]):format(Hours(s.hours)) else parts[#parts + 1] = L["time not known yet"] end
    if s.steps then parts[#parts + 1] = (L["%d steps in %d guides"]):format(s.steps, s.guides or 0) end
    if (s.gaps or 0) > 0 then parts[#parts + 1] = (L["%d gaps to fill"]):format(s.gaps) end
    if (s.group or 0) > 0 then parts[#parts + 1] = (L["%d group or dungeon steps"]):format(s.group) end
    if s.mine then parts[#parts + 1] = L["from your own play"] elseif s.sure == false then parts[#parts + 1] = L["some guides not loaded: sizes guessed"] end
    return ("%d. %s: %s"):format(i, tostring(s.name), table.concat(parts, ", "))
end

-- 8.0: more /ag simulate words (AdventureForecast.lua: /ag simulate if ...).
AC.SIMULATE_SUB = AC.SIMULATE_SUB or {}

E:RegisterSlash("simulate", function(rest)
    local word, arg = tostring(rest or ""):lower():match("^%s*(%a+)%s*(.-)%s*$")
    if word and AC.SIMULATE_SUB[word] then return AC.SIMULATE_SUB[word](arg) end
    local target = tonumber(tostring(rest or ""):match("(%d+)")) or GoalTarget()
    if target <= Level() then return E:Print((L["You're level %d already."]):format(target)) end
    local list, perHour = AC:Strategies(target)
    E:Print((L["Ways to level %d, quickest first (estimates, at %d steps an hour):"]):format(target, math.floor(perHour + 0.5)))
    for i, s in ipairs(list) do AetherGuide.Out("  " .. AC.StrategyLine(i, s)) end
    local first = list[1]
    if first and first.prefer then
        AetherGuide.Out("  " .. (L["To follow it: /ag mycampaign %s, then /ag mycampaign save."]):format(first.prefer))
    end
    AetherGuide.Out("  " .. E:ThemeText("|cff99aabb") .. L["Route times count steps at your pace; quests your route takes in other zones, flights and deaths change them."] .. "|r")
end, L["ways to reach a level side by side: your route, other kinds of guides, your XP an hour, grinding (/ag simulate 40)"])

---------------------------------------------------------------------------
-- 7009 Decision assistant
---------------------------------------------------------------------------
-- The criteria: key, which way is better, and the words for it.
AC.CRITERIA = {
    { key = "minutes", better = "low", pro = L["quicker"], con = L["takes longer"], gap = 0.15 },
    { key = "reward", better = "high", pro = L["a bigger reward"], con = L["a smaller reward"], gap = 0.1 },
    { key = "relevance", better = "high", pro = L["fits your plans better"], con = L["fits your plans less"], gap = 0.1 },
    { key = "difficulty", better = "low", pro = L["easier"], con = L["harder"], gap = 0.5 },
    { key = "steps", better = "low", pro = L["fewer steps"], con = L["more steps"], gap = 0.1 },
    { key = "quests", better = "high", pro = L["more quests"], con = L["fewer quests"], gap = 0.1 },
    { key = "zones", better = "low", pro = L["fewer zones to cross"], con = L["more zones to cross"], gap = 0.01 },
    { key = "group", better = "low", pro = L["fewer group steps"], con = L["more group steps"], gap = 0.01 },
    { key = "yards", better = "low", pro = L["less walking"], con = L["more walking"], gap = 0.15 },
}

-- What's better and worse about a against b: { aPros, aCons, bPros, bCons,
-- winner = "a", "b" or nil }. score(x) ranks them when given. Pure.
function AC.Compare(a, b, score)
    local out = { aPros = {}, aCons = {}, bPros = {}, bCons = {} }
    for _, c in ipairs(AC.CRITERIA) do
        local x, y = tonumber(a[c.key]), tonumber(b[c.key])
        if x and y and x ~= y then
            local big = math.max(math.abs(x), math.abs(y), 1e-9)
            local differs = c.key == "difficulty" and math.abs(x - y) >= c.gap or math.abs(x - y) / big >= c.gap
            if differs then
                local aBetter = (c.better == "low") == (x < y)
                if aBetter then
                    table.insert(out.aPros, c.pro); table.insert(out.bCons, c.con)
                else
                    table.insert(out.bPros, c.pro); table.insert(out.aCons, c.con)
                end
            end
        end
    end
    if a.verified ~= false and b.verified == false then table.insert(out.aPros, L["rests on checked data"]); table.insert(out.bCons, L["built from an estimate"])
    elseif b.verified ~= false and a.verified == false then table.insert(out.bPros, L["rests on checked data"]); table.insert(out.aCons, L["built from an estimate"]) end
    if score then
        local sa, sb = score(a), score(b)
        if sa and sb and sa ~= sb then out.winner = sa > sb and "a" or "b" end
    else
        local na, nb = #out.aPros - #out.aCons, #out.bPros - #out.bCons
        if na ~= nb then out.winner = na > nb and "a" or "b" end
    end
    return out
end

local function ShowCompare(a, b, nameA, nameB, score, note)
    local c = AC.Compare(a, b, score)
    local function Side(name, pros, cons)
        AetherGuide.Out("  " .. E:ThemeText("|cffffd966") .. tostring(name) .. "|r")
        AetherGuide.Out("    " .. (L["Better: %s."]):format(#pros > 0 and table.concat(pros, ", ") or L["nothing stands out"]))
        AetherGuide.Out("    " .. (L["Worse: %s."]):format(#cons > 0 and table.concat(cons, ", ") or L["nothing stands out"]))
    end
    E:Print(L["Side by side:"])
    Side(nameA, c.aPros, c.aCons)
    Side(nameB, c.bPros, c.bCons)
    if c.winner then
        AetherGuide.Out("  " .. (L["On balance: %s.%s"]):format(c.winner == "a" and tostring(nameA) or tostring(nameB), note and (" " .. note) or ""))
    else
        AetherGuide.Out("  " .. L["On balance: a close call; pick the one you'd enjoy more."])
    end
    return c
end

-- A route's options where it branches: { { group, text, options = { { id,
-- text, steps, quests, zones, group } }, pick } }. Pure on applies.
function AC.PathOptions(guide, pick)
    local out = {}
    for gi, group in ipairs(guide and guide.choices or {}) do
        local row = { group = group.group or gi, text = group.text or group.group, options = {}, pick = pick and pick(group) }
        for _, o in ipairs(group.options or {}) do
            local st = { id = o.id, text = o.text or o.id, steps = 0, quests = 0, zones = 0, group = 0 }
            local quests, zones = {}, {}
            for _, s in ipairs(guide.steps or {}) do
                local c = s.choice
                local mine = c == o.id
                if type(c) == "table" then for _, v in ipairs(c) do if v == o.id then mine = true end end end
                if mine then
                    st.steps = st.steps + 1
                    local q = tonumber(s.questId)
                    if q and not quests[q] then quests[q] = true; st.quests = st.quests + 1 end
                    local m = tonumber(s.zoneMapId)
                    if m and not zones[m] then zones[m] = true; st.zones = st.zones + 1 end
                    if s.dungeon or (tonumber(s.groupSize) or 1) > 1 then st.group = st.group + 1 end
                end
            end
            row.options[#row.options + 1] = st
        end
        if #row.options >= 2 then out[#out + 1] = row end
    end
    return out
end

local function DecidePath()
    local guide = E:GetActiveGuide()
    local B = E.Branches
    if not (guide and B and B.GuideHasChoices and B:GuideHasChoices(guide)) then
        return E:Print(L["Your route doesn't branch. /ag decide 1 2 compares two ideas from /ag next."])
    end
    local rows = AC.PathOptions(guide, function(group) return B:GetChoice(guide, group) end)
    for _, row in ipairs(rows) do
        E:Print(tostring(row.text))
        for _, o in ipairs(row.options) do
            AetherGuide.Out(("  %s%s: %s"):format(tostring(o.text), o.id == row.pick and (" " .. L["(your pick)"]) or "",
                (L["%d steps, %d quests, %d zones, %d group steps"]):format(o.steps, o.quests, o.zones, o.group)))
        end
        local a, b = row.options[1], row.options[2]
        ShowCompare(a, b, a.text, b.text, nil)
        AetherGuide.Out("  " .. (L["/ag path %s <option> picks one."]):format(tostring(row.group)))
    end
end

local function GuideFacts(g)
    local RC = E.RouteCompare
    local st = RC and RC.Stats and select(2, pcall(RC.Stats, g))
    local f = { verified = true }
    if type(st) == "table" then f.steps, f.quests, f.zones, f.yards = st.steps, st.quests, st.zones, st.yards end
    local n = 0
    for _, s in ipairs(g.steps or {}) do if s.dungeon or (tonumber(s.groupSize) or 1) > 1 then n = n + 1 end end
    f.group = n
    return f
end

E:RegisterSlash("decide", function(rest)
    rest = tostring(rest or "")
    local lower = Lower(rest)
    if lower:match("^%s*path") then return DecidePath() end
    local n1, n2 = lower:match("^%s*(%d+)%s+(%d+)%s*$")
    if n1 then
        local AD = E.AdventureDirector
        if not AD then return end
        local last = AD.last
        if not (last and last.list and last.list[tonumber(n1)]) then
            local list, ctx = AD:List(nil, true)
            AD.last = { at = GetTime and GetTime() or os.clock(), list = list, ctx = ctx }
            last = AD.last
        end
        local a, b = last.list[tonumber(n1)], last.list[tonumber(n2)]
        if not (a and b) then return E:Print(L["No idea with that number: /ag next lists them."]) end
        ShowCompare(a, b, a.title, b.title, function(x) return (AD.Weigh(x, last.ctx)) end,
            L["That's how the Adventure Director ranks them with your focus."])
        return
    end
    local first, second = rest:match("^(.-)%s*,%s*(.+)$")
    local RC = E.RouteCompare
    if first and RC and RC.Find then
        local a, b = RC:Find(first), RC:Find(second)
        if not (a and b) then return E:Print(L["Name two guides with a comma: /ag decide westfall, redridge"]) end
        local fa, fb = GuideFacts(a), GuideFacts(b)
        ShowCompare(fa, fb, a.title or a.id, b.title or b.id, nil)
        local D = E.Dashboard
        if D and D.Fits then
            for _, g in ipairs({ a, b }) do
                if not D.Fits(g, Level()) then AetherGuide.Out("  " .. (L["%s isn't for your level now."]):format(tostring(g.title or g.id))) end
            end
        end
        return
    end
    E:Print(L["Compare two choices: /ag decide 1 2 (ideas from /ag next), /ag decide path (where your route branches), /ag decide <guide>, <guide>."])
end, L["compare two choices: ideas from /ag next, your route's branches or two guides (/ag decide 1 2)"])

---------------------------------------------------------------------------
-- 7010 Adventure calendar
---------------------------------------------------------------------------
-- Seconds a day you play: the adventure log's, else the setting's. Returns
-- minutes, measured.
function AC:DayMinutes()
    local S = E.AdventureStats
    local ok, f = false, nil
    if S and S.Forecast then ok, f = pcall(S.Forecast, S) end
    if ok and type(f) == "table" and tonumber(f.perDay) and f.perDay >= 600 then return math.floor(f.perDay / 60 + 0.5), true end
    return tonumber(E:GetSetting("playMinutes")) or 60, false
end

-- The week, day by day. o = { today (day number), days (GP:Week rows or
-- nil), n, sessions = { lines, one a day }, resets = { { name, day } },
-- cooldowns = { { what, day } }, label(day, i) }. Returns { { label, items =
-- { text } } }. Pure.
function AC.Week(o)
    local out = {}
    local byDay = {}
    for _, r in ipairs(o.days or {}) do byDay[r.day] = r end
    for i = 0, (o.n or AC.WEEK) - 1 do
        local day = o.today + i
        local row = { day = day, label = o.label and o.label(day, i) or tostring(day), items = {} }
        local s = o.sessions and o.sessions[i + 1]
        if s then row.items[#row.items + 1] = s end
        local g = byDay[day]
        for _, ev in ipairs(g and g.events or {}) do
            local fmt = ev.kind == "starts" and L["%s starts"] or ev.kind == "ends" and L["%s ends"] or L["%s on"]
            row.items[#row.items + 1] = fmt:format(tostring(ev.title))
        end
        if g and g.price and g.price.tag == "sell" then row.items[#row.items + 1] = L["a good day to sell (your price scans)"] end
        if g and g.price and g.price.tag == "buy" then row.items[#row.items + 1] = L["a good day to buy (your price scans)"] end
        for _, r in ipairs(o.resets or {}) do
            if r.day == day then row.items[#row.items + 1] = (L["%s resets"]):format(tostring(r.name)) end
        end
        for _, c in ipairs(o.cooldowns or {}) do
            if c.day == day then row.items[#row.items + 1] = (L["%s ready"]):format(tostring(c.what)) end
        end
        out[#out + 1] = row
    end
    return out
end

local function DayOf(t) return math.floor((tonumber(t) or 0) / 86400) end

function AC:WeekRows(n)
    n = n or AC.WEEK
    local GP = E.GoldPlans
    local AP_ = E.AuctionPrices
    local today = AP_ and AP_.Today and AP_.Today() or DayOf(Now())
    local days
    if GP and GP.Week then
        local ok, rows = pcall(GP.Week, GP, n)
        days = ok and rows or nil
    end
    local minutes, measured = self:DayMinutes()
    local sessions = {}
    local AP = E.AdventurePlanning
    if AP and AP.Sessions then
        local ok, plan, facts = pcall(AP.Sessions, AP, minutes)
        if ok and plan then
            for _, s in ipairs(plan.sessions or {}) do
                sessions[#sessions + 1] = (L["play about %d min: %s"]):format(minutes, AP.SessionLine(s, facts))
            end
            if plan.count and plan.count > 0 and plan.count <= n and #sessions == plan.count then
                sessions[plan.count] = sessions[plan.count] .. " " .. (L["(reaches level %d)"]):format(facts.target or 0)
            end
        end
    end
    local resets = {}
    local PL = E.Planner
    if PL and PL.Lockouts then
        local ok, list = pcall(PL.Lockouts, PL)
        for _, l in ipairs(ok and list or {}) do resets[#resets + 1] = { name = l.name, day = DayOf(Now() + (tonumber(l.reset) or 0)) } end
    end
    local cds = {}
    local CD = E.ProfCooldowns
    if CD and CD.Rows and type(AetherGuideDB) == "table" and type(AetherGuideDB.profCooldowns) == "table" then
        local me = UnitName and P(UnitName("player"))
        local ok, rows = pcall(CD.Rows, AetherGuideDB.profCooldowns)
        for _, r in ipairs(ok and rows or {}) do
            if not me or r.who == me then cds[#cds + 1] = { what = r.what, day = math.max(today, DayOf(r.readyAt)) } end
        end
    end
    local label = GP and GP.DayLabel or function(day, i) return i == 0 and L["Today"] or i == 1 and L["Tomorrow"] or tostring(day) end
    return AC.Week({ today = today, days = days, n = n, sessions = sessions, resets = resets, cooldowns = cds, label = label }), minutes, measured
end

E:RegisterSlash("calendar", function(rest)
    local n = math.max(1, math.min(14, tonumber(tostring(rest or ""):match("(%d+)")) or AC.WEEK))
    local rows, minutes, measured = AC:WeekRows(n)
    E:Print((L["Your next %d days (about %d min of play a day, %s):"]):format(n, minutes,
        measured and L["from your adventure log"] or L["from the setting"]))
    for _, r in ipairs(rows) do
        AetherGuide.Out(("  %s: %s"):format(tostring(r.label), #r.items > 0 and table.concat(r.items, "; ") or L["nothing planned"]))
    end
end, L["your week ahead: play sessions toward your goal, world events, good days to sell, resets and cooldowns"])

-- The dashboard's home: "Your week".
AC.HOME_CACHE = 30
local home = { at = nil, items = nil }
function AC.HomeItems()
    local t = (GetTime and GetTime()) or os.clock()
    if home.at and t - home.at < AC.HOME_CACHE then return home.items end
    home.at, home.items = t, AC.BuildHomeItems()
    return home.items
end

function AC.BuildHomeItems()
    local ok, rows = pcall(AC.WeekRows, AC, AC.WEEK)
    if not ok or type(rows) ~= "table" then return {} end
    local out = {}
    local lines = {}
    for _, r in ipairs(rows) do
        lines[#lines + 1] = { text = ("%s: %s"):format(tostring(r.label), #r.items > 0 and table.concat(r.items, "; ") or L["nothing planned"]) }
    end
    for _, r in ipairs(rows) do
        if #out >= 3 then break end
        if #r.items > 0 then
            local first = r.items[1]
            out[#out + 1] = { text = ("%s: %s"):format(tostring(r.label), first),
                icon = "Interface\\Icons\\INV_Misc_Note_01",
                tip = function() return L["Your week"], lines end,
                click = function() Run("/ag calendar") end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "week", order = 71, head = L["Your week"], items = AC.HomeItems })
end
