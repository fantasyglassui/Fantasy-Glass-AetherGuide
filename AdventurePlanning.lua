-- AetherGuide/AdventurePlanning.lua
-- 7.0 phase 01, planning your adventure:
--   * Progression bottleneck detector (7004): what stops you going on right
--     now, each with its fix: a step waiting for profession skill, quests
--     ahead you're too low for or that need a quest you haven't done, a full
--     quest log or bags, gear about to break, training you can't afford, a
--     route that has run out or that starts above your level. /ag blockers;
--     each blocker is also the Adventure Director's first idea.
--   * Cross-guide continuity (7007): your place in every guide is kept
--     already (per guide); this connects them. /ag continue lists the guides
--     you've started and not finished (step, how much is done, whether they
--     fit your level), /ag continue <n> goes back to one where you left it,
--     /ag continue shared lists quests in your log that another guide uses
--     and yours doesn't. After a dungeon, class or profession guide, the
--     Director offers the way back to your leveling route. With "Remember
--     guide switches" on (off by default) the switches are kept, capped at
--     AP.TRAIL, so it can say when and for what you left a guide;
--     /ag continue clear forgets them.
--   * Dynamic milestone generation (7008): steps on the way to each goal,
--     from what the add-on knows: where the guides of your route end,
--     dungeon guides that open up, levels with training prices you've seen,
--     profession ranks, a share of a gold goal. /ag goals milestones; a line
--     in chat when you reach one (setting); the next one is a Director idea.
--   * Multi-session adventure planning (7003): /ag goals sessions [minutes]
--     splits your level goal into play sessions at your pace (XP an hour,
--     steps an hour), each with where on your route it ends and about what
--     level; a gold goal by your best farm. Estimates say "about".
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AP = {}
E.AdventurePlanning = AP

AP.TRAIL = 20          -- guide switches kept
AP.LOG_LOW = 0         -- free quest log slots that count as full
AP.BAGS_LOW = 1        -- free bag slots that count as full
AP.BROKEN = 15         -- durability % that counts as about to break
AP.LOOK_AHEAD = 12     -- steps ahead the blocker check reads
AP.MAX_MILESTONES = 6
AP.MAX_SESSIONS = 8
AP.STEP_CAP = 800      -- route steps the session plan walks
AP.SKILL_RANKS = { 75, 150, 225, 300 }

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function Money(c) local W = E.Wealth; return W and W.Money and W.Money(c) or tostring(math.floor(c or 0)) end
local function Hours(s) local Pc = E.Pace; return Pc and Pc.FormatTime and Pc.FormatTime(s) or (math.floor((s or 0) / 60) .. "m") end

E:RegisterSetting({
    key = "guideTrail", section = "quests", default = false,
    label = L["Remember guide switches"],
    tooltip = L["Keep a short list of when you leave one guide for another, so /ag continue can say where and why you left each one. Only on this computer; /ag continue clear forgets it."],
})
E:RegisterSetting({
    key = "goalMilestones", section = "quests", default = true,
    label = L["Goal milestones in chat"],
    tooltip = L["When you level up past a step on the way to one of your goals (the end of a guide, a dungeon that opens, training), say so and name the next one."],
})

local function Run(cmd)
    local AD = E.AdventureDirector
    if AD and AD.RunSlash then
        local word, rest = AD.ParseCommand(cmd)
        return AD.RunSlash(word, rest)
    end
end

---------------------------------------------------------------------------
-- 7004 Bottlenecks
---------------------------------------------------------------------------
-- What stops you, from plain facts. f = { noGuide, routeDone, nextGuide,
-- skill = { name, have, need }, logUsed, logMax, bagFree, durability,
-- trainingShort = { level, cost, money }, highQuests = { { title, need } },
-- prereqs = { { title, needs } }, guideMin, level }. Returns
-- { { id, title, why, fix, stops } }, what stops you first. Pure.
function AP.Blockers(f)
    f = f or {}
    local out = {}
    local function Add(id, stops, title, why, fix) out[#out + 1] = { id = id, stops = stops, title = title, why = why, fix = fix } end
    if f.noGuide then
        Add("noGuide", true, L["No guide picked"], L["Pick a guide for your level on the dashboard."], "/ag dashboard")
    end
    if f.routeDone then
        Add("routeDone", true, L["Your route has run out"], f.nextGuide and (L["It's finished. Next: %s."]):format(f.nextGuide)
            or L["It's finished and nothing follows it. Build a campaign from the guides you have."], f.nextGuide and "/ag next" or "/ag mycampaign")
    end
    if f.skill then
        Add("skill", true, (L["%s %d needed"]):format(L[f.skill.name] or f.skill.name, f.skill.need),
            (L["The step needs %s %d; you have %d."]):format(L[f.skill.name] or f.skill.name, f.skill.need, f.skill.have), "/ag gatherroute")
    end
    if f.guideMin and f.level and f.guideMin > f.level + 1 then
        Add("guideLevel", true, (L["Your guide starts at level %d"]):format(f.guideMin),
            (L["You're level %d. Quests near you, a grinding spot or a dungeon close the gap."]):format(f.level), "/ag grind")
    end
    if f.highQuests and #f.highQuests > 0 then
        local q = f.highQuests[1]
        Add("questLevel", true, (L["%s needs level %d"]):format(q.title, q.need),
            #f.highQuests == 1 and (L["The quest just ahead needs level %d; you're %d."]):format(q.need, f.level or 0)
            or (L["%d quests just ahead need a higher level; the first needs %d, you're %d."]):format(#f.highQuests, q.need, f.level or 0),
            "/ag hidden")
    end
    if f.prereqs and #f.prereqs > 0 then
        local q = f.prereqs[1]
        Add("prereq", true, (L["%s needs another quest first"]):format(q.title),
            (L["Do %s first; your route doesn't take it before then."]):format(q.needs), "/ag links " .. tostring(q.id or ""))
    end
    if f.logUsed and f.logMax and f.logMax - f.logUsed <= AP.LOG_LOW then
        Add("log", true, L["Your quest log is full"], (L["%d of %d quests: new ones can't be taken."]):format(f.logUsed, f.logMax), "/ag tidy")
    end
    if f.bagFree and f.bagFree <= AP.BAGS_LOW then
        Add("bags", false, L["Your bags are full"], f.bagFree == 0 and L["Quest items and loot can't be picked up."]
            or L["One free slot left: quest items may not fit."], "/ag trash")
    end
    if f.durability and f.durability < AP.BROKEN then
        Add("repair", false, L["Your gear is about to break"], (L["Your most worn piece is at %d%%."]):format(f.durability), "/ag town")
    end
    if f.trainingShort then
        local t = f.trainingShort
        Add("trainingGold", false, (L["Short of gold for level %d training"]):format(t.level),
            (L["Training costs about %s at the prices you've seen; you have %s."]):format(Money(t.cost), Money(t.money)), "/ag farmroutes")
    end
    table.sort(out, function(a, b)
        if a.stops ~= b.stops then return a.stops end
        return false
    end)
    return out
end

-- Quests just ahead you can't take yet: too high, or a quest needed first
-- that the route doesn't take before. Returns high, prereqs. Pure on its
-- inputs: steps (the next applicable steps, with their index), level,
-- questLevel(q) -> lvl, min; ref(q) -> { pre }; done(q); routeTurnIn(q) ->
-- index or nil; title(q).
function AP.AheadQuests(steps, level, questLevel, ref, done, routeTurnIn, title)
    local high, pre, seen = {}, {}, {}
    for _, s in ipairs(steps) do
        local q = tonumber(s.step.questId)
        if q and s.step.action == "ACCEPT" and not seen[q] and not done(q) then
            seen[q] = true
            local _, min = questLevel(q)
            if min and min > level then high[#high + 1] = { id = q, title = title(q), need = min } end
            local r = ref(q)
            for _, p in ipairs(r and r.pre or {}) do
                local at = routeTurnIn(p)
                if not done(p) and not (at and at < s.idx) then
                    pre[#pre + 1] = { id = q, title = title(q), needs = title(p) }
                    break
                end
            end
        end
    end
    table.sort(high, function(a, b) return a.need < b.need end)
    return high, pre
end

local turnInAt = setmetatable({}, { __mode = "k" })
local function TurnInIndex(guide)
    local c = turnInAt[guide]
    if c and c.n == #guide.steps then return c.map end
    local map = {}
    for i, s in ipairs(guide.steps) do
        local q = tonumber(s.questId)
        if q and s.action == "TURNIN" and not map[q] then map[q] = i end
    end
    turnInAt[guide] = { n = #guide.steps, map = map }
    return map
end

-- The facts from the game.
function AP:Facts()
    local f = { level = Level() }
    local step, idx, guide = E:GetActiveStep()
    if not guide then
        f.noGuide = true
    elseif not idx or idx > #(guide.steps or {}) then
        f.routeDone = true
        local nxt = guide.nextGuideId and E:GetGuide(guide.nextGuideId)
        f.nextGuide = nxt and nxt.title or nil
    else
        local B = E.Branches
        if B and B.SkillShortfall and step then
            local name, have, need = B:SkillShortfall(step)
            if name then f.skill = { name = name, have = have, need = need } end
        end
        f.guideMin = tonumber(guide.minLevel)
        local ahead = {}
        for i = idx, math.min(#guide.steps, idx + AP.LOOK_AHEAD * 2) do
            if #ahead >= AP.LOOK_AHEAD then break end
            local s = guide.steps[i]
            if E:IsStepApplicable(s) then ahead[#ahead + 1] = { step = s, idx = i } end
        end
        local QI = E.QuestIntel
        local tin = TurnInIndex(guide)
        f.highQuests, f.prereqs = AP.AheadQuests(ahead, f.level,
            function(q) return E:QuestLevel(q) end,
            function(q) return QI and QI.Ref and QI.Ref(q) or nil end,
            function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end,
            function(q) return tin[q] end,
            function(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end)
    end
    local Tidy = E.QuestLogTidy
    if Tidy and Tidy.LogQuests and Tidy.MaxQuests then
        local ok, list = pcall(Tidy.LogQuests, Tidy)
        if ok and type(list) == "table" then f.logUsed, f.logMax = #list, Tidy:MaxQuests() end
    end
    local D = E.Dashboard
    local ok, v = pcall(function() return D and D.ReadRightNow and D.ReadRightNow() end)
    if ok and type(v) == "table" then f.bagFree, f.durability = v.free, v.durability end
    local TC = E.TrainingCost
    if TC and TC.Next then
        local okT, at, cost = pcall(TC.Next, TC, f.level)
        local money = tonumber(P(GetMoney and GetMoney())) or 0
        if okT and at and at - f.level <= 1 and (tonumber(cost) or 0) > money then
            f.trainingShort = { level = at, cost = cost, money = money }
        end
    end
    return f
end

function AP:BlockersNow() return AP.Blockers(self:Facts()) end

E:RegisterSlash("blockers", function()
    local list = AP:BlockersNow()
    if #list == 0 then return E:Print(L["Nothing holds you back right now."]) end
    E:Print(L["What holds you back, and the fix:"])
    for i, b in ipairs(list) do
        AetherGuide.Out(("  %d. %s: %s%s"):format(i, b.title, b.why, b.fix and (" (" .. b.fix .. ")") or ""))
    end
end, L["what stops you going on right now, and how to fix it"])

E:RegisterOpportunitySource("blockers", function()
    local out = {}
    for _, b in ipairs(AP:BlockersNow()) do
        out[#out + 1] = { id = "blocker:" .. b.id, kind = "blocker", title = (L["Fix: %s"]):format(b.title), why = b.why,
            minutes = b.stops and 5 or 8, reward = 0.8, relevance = b.stops and 1 or 0.85, difficulty = 1, verified = true,
            command = b.fix }
    end
    return out
end)

---------------------------------------------------------------------------
-- 7007 Cross-guide continuity
---------------------------------------------------------------------------
local function Trail()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.guideTrail) ~= "table" then AetherGuideCharDB.guideTrail = {} end
    return AetherGuideCharDB.guideTrail
end
AP.Trail = Trail

-- Note one switch, newest first, capped. Pure on the list.
function AP.NoteSwitch(list, from, idx, to, at)
    if not (from and to) or from == to then return false end
    table.insert(list, 1, { from = from, idx = tonumber(idx), to = to, at = at })
    while #list > AP.TRAIL do table.remove(list) end
    return true
end

-- The switch that took you away from a guide most recently, or nil. Pure.
function AP.LeftFor(list, guideId)
    for _, t in ipairs(list or {}) do
        if t.from == guideId then return t end
    end
end

local last = nil
E:RegisterCallback("STEP_CHANGED", function(guide, _, idx)
    if not (guide and guide.id) then return end
    if last and last.id ~= guide.id and E:GetSetting("guideTrail") == true then
        AP.NoteSwitch(Trail(), last.id, last.idx, guide.id, Now())
    end
    last = { id = guide.id, idx = idx }
end)

-- Guides you started and haven't finished, the one you're on left out:
-- { { entry, state, pct, step, total, fits, recent } }, the ones that fit
-- your level and you used last first. entries like the dashboard's;
-- stateOf(e) like D.StateOf; fits(e); recent = { id = rank }. Pure.
function AP.Started(entries, stateOf, fits, recent, activeId)
    local out = {}
    local progress = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.guideProgress or {}
    for _, e in ipairs(entries or {}) do
        if e.owned ~= false and e.id ~= activeId and progress[e.id] and (tonumber(progress[e.id]) or 1) > 1 then
            local state, pct, finished, step, total = stateOf(e)
            if not finished then
                out[#out + 1] = { entry = e, state = state, pct = pct or 0, step = step, total = total,
                    fits = fits(e) and true or false, recent = recent and recent[e.id] or nil }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.fits ~= b.fits then return a.fits end
        local ra, rb = a.recent or 99, b.recent or 99
        if ra ~= rb then return ra < rb end
        if a.pct ~= b.pct then return a.pct > b.pct end
        return tostring(a.entry.title) < tostring(b.entry.title)
    end)
    return out
end

local function Recent()
    local out = {}
    local list = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.recentGuides
    for i, id in ipairs(type(list) == "table" and list or {}) do out[id] = i end
    return out
end

function AP:StartedNow()
    local D = E.Dashboard
    if not (D and D.Entries and D.StateOf and D.Fits) then return {} end
    local active = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.activeGuideId or nil
    local level = Level()
    return AP.Started(D:Entries(), D.StateOf, function(e) return D.Fits(e, level) end, Recent(), active)
end

-- Quests in your log that another guide uses and the one you're on
-- doesn't: { { quest, guides = { titles } } }. log: set; guides: list;
-- used(guide) -> quest set. Pure.
function AP.Shared(log, guides, active, used)
    local out = {}
    local mine = active and used(active) or {}
    local byQuest = {}
    for _, g in ipairs(guides) do
        if g ~= active then
            local set = used(g)
            for q in pairs(log) do
                if set[q] and not mine[q] then
                    byQuest[q] = byQuest[q] or {}
                    table.insert(byQuest[q], tostring(g.title or g.id))
                end
            end
        end
    end
    for q, titles in pairs(byQuest) do
        table.sort(titles)
        out[#out + 1] = { quest = q, guides = titles }
    end
    table.sort(out, function(a, b) return a.quest < b.quest end)
    return out
end

function AP:SharedNow()
    local D, QI = E.Dashboard, E.QuestIntel
    if not (D and D.QuestLogIds and QI and QI.RouteQuests) then return {} end
    local guides = {}
    local ok, all = pcall(E.GetAllGuides, E)
    for _, g in pairs(ok and type(all) == "table" and all or {}) do
        if type(g) == "table" and type(g.steps) == "table" then guides[#guides + 1] = g end
    end
    table.sort(guides, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return AP.Shared(D.QuestLogIds(), guides, E:GetActiveGuide(), QI.RouteQuests)
end

-- Steps of a guide already done by quests you finished elsewhere. Pure on
-- done(q); from: the step you'd start at.
function AP.CarriedOver(guide, from, done)
    local n, seen = 0, {}
    for i = math.max(1, from or 1), #(guide and guide.steps or {}) do
        local q = tonumber(guide.steps[i].questId)
        if q and not seen[q] then
            seen[q] = true
            if done(q) then n = n + 1 end
        end
    end
    return n
end

local function Ago(at)
    local s = Now() - (tonumber(at) or Now())
    if s < 3600 then return (L["%d min ago"]):format(math.max(1, math.floor(s / 60))) end
    if s < 86400 then return (L["%d h ago"]):format(math.floor(s / 3600)) end
    return (L["%d days ago"]):format(math.floor(s / 86400))
end

local function TitleOf(id)
    local g = id and E:GetGuide(id)
    return g and g.title or tostring(id)
end

AP.lastStarted = {}
E:RegisterSlash("continue", function(rest)
    rest = tostring(rest or ""):lower()
    if rest:match("^%s*clear") then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.guideTrail = nil end
        return E:Print(L["The guide switches you kept are forgotten."])
    end
    if rest:match("^%s*shared") then
        local list = AP:SharedNow()
        if #list == 0 then return E:Print(L["No quest in your log belongs to another guide but not to yours."]) end
        E:Print(L["Quests in your log that another guide uses (yours doesn't); they count wherever you do them:"])
        for _, r in ipairs(list) do
            AetherGuide.Out(("  %s: %s"):format(E:QuestTitle(r.quest) or ("#" .. r.quest), table.concat(r.guides, ", ")))
        end
        return
    end
    local n = tonumber(rest:match("(%d+)"))
    if n then
        local r = AP.lastStarted[n]
        if not r then return E:Print(L["No guide with that number: /ag continue lists them."]) end
        if E:SelectGuide(r.entry.id) then
            E:Print((L["Back to %s where you left it."]):format(tostring(r.entry.title)))
        else
            E:Print(L["That guide can't be loaded right now."])
        end
        return
    end
    local list = AP:StartedNow()
    AP.lastStarted = list
    if #list == 0 then return E:Print(L["No other guide started and not finished."]) end
    E:Print(L["Guides you started and haven't finished:"])
    local trail = E:GetSetting("guideTrail") == true and Trail() or nil
    for i, r in ipairs(list) do
        if i > 10 then break end
        local line = ("  %d. %s: %s"):format(i, tostring(r.entry.title), tostring(r.state))
        if not r.fits then line = line .. " " .. L["(not your level now)"] end
        local t = trail and AP.LeftFor(trail, r.entry.id)
        if t then line = line .. " - " .. (L["left %s for %s"]):format(Ago(t.at), TitleOf(t.to)) end
        AetherGuide.Out(line)
        local g = r.entry.guide
        if g and r.step then
            local carried = AP.CarriedOver(g, (type(AetherGuideCharDB) == "table" and AetherGuideCharDB.guideProgress[g.id]) or 1,
                function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end)
            if carried > 0 then AetherGuide.Out("     " .. (L["%d of its quests ahead are done already; those steps pass by themselves."]):format(carried)) end
        end
    end
    E:Print(L["/ag continue 1 goes back to the first where you left it. /ag continue shared: quests other guides use."])
end, L["guides you started and haven't finished, and the way back to each (/ag continue 1, shared)"])

local LEVELING = { leveling = true }
E:RegisterOpportunitySource("continuity", function()
    local D = E.Dashboard
    local out = {}
    local active = E:GetActiveGuide()
    local activeKind = active and D and D.KindOf and D.KindOf(active) or nil
    local idx = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.stepIndex or 1
    local activeDone = not active or idx > #(active.steps or {})
    local away = activeDone or (activeKind and not LEVELING[activeKind])
    local list = AP:StartedNow()
    local trail = E:GetSetting("guideTrail") == true and Trail() or nil
    for _, r in ipairs(list) do
        if #out >= 2 then break end
        if r.fits then
            local leveling = LEVELING[r.entry.kind] == true
            local back = away and leveling
            local t = trail and AP.LeftFor(trail, r.entry.id)
            local id = r.entry.id
            out[#out + 1] = {
                id = "continue:" .. tostring(id), kind = "guide",
                title = back and (L["Back to %s"]):format(tostring(r.entry.title)) or (L["Carry on with %s"]):format(tostring(r.entry.title)),
                why = t and (L["You left it at %s, %s, for %s."]):format(tostring(r.state), Ago(t.at), TitleOf(t.to))
                    or (L["You left it at %s; your place is kept."]):format(tostring(r.state)),
                minutes = 30, reward = 0.6, relevance = back and 0.85 or 0.35, difficulty = 1, verified = true,
                act = function() E:SelectGuide(id) end,
            }
        end
    end
    return out
end)

---------------------------------------------------------------------------
-- 7008 Milestones
---------------------------------------------------------------------------
-- The steps on the way to a goal: { { at, text } }, lowest first, the goal
-- itself last. f = { level, skill (now), money, chain = { { title,
-- minLevel, maxLevel } }, dungeons = { { title, minLevel } }, training =
-- { [level] = copper } }. Pure.
function AP.Milestones(goal, f)
    f = f or {}
    local out, byAt = {}, {}
    local function Add(at, text)
        at = tonumber(at)
        if not at then return end
        if byAt[at] then
            byAt[at].text = byAt[at].text .. "; " .. text
        else
            byAt[at] = { at = at, text = text }
            out[#out + 1] = byAt[at]
        end
    end
    if goal.kind == "level" then
        local now, target = tonumber(f.level) or 1, tonumber(goal.target) or 60
        for _, g in ipairs(f.chain or {}) do
            local m = tonumber(g.maxLevel)
            if m and m > now and m < target then Add(m, (L["the end of %s"]):format(tostring(g.title))) end
        end
        for _, d in ipairs(f.dungeons or {}) do
            local m = tonumber(d.minLevel)
            if m and m > now and m < target then Add(m, (L["%s fits you"]):format(tostring(d.title))) end
        end
        for l, cost in pairs(f.training or {}) do
            l = tonumber(l)
            if l and l > now and l < target then Add(l, (L["new spells, about %s"]):format(Money(cost))) end
        end
        if #out == 0 and target - now >= 3 then
            local stepBy = math.max(2, math.ceil((target - now) / 3))
            for l = now + stepBy, target - 1, stepBy do Add(l, L["on the way"]) end
        end
        table.sort(out, function(a, b) return a.at < b.at end)
        while #out > AP.MAX_MILESTONES - 1 do table.remove(out) end
        for _, m in ipairs(out) do m.text = (L["Level %d: %s"]):format(m.at, m.text) end
        out[#out + 1] = { at = target, text = (L["Level %d: your goal"]):format(target) }
    elseif goal.kind == "skill" then
        local now, target = tonumber(f.skill) or 0, tonumber(goal.target) or 300
        local name = L[goal.what] or tostring(goal.what)
        for _, r in ipairs(AP.SKILL_RANKS) do
            if r > now and r < target then Add(r, (L["%s %d: the top of this rank; train the next one"]):format(name, r)) end
        end
        if #out == 0 and target - now >= 20 then
            local half = now + math.floor((target - now) / 2)
            Add(half, (L["%s %d: halfway"]):format(name, half))
        end
        table.sort(out, function(a, b) return a.at < b.at end)
        out[#out + 1] = { at = target, text = (L["%s %d: your goal"]):format(name, target) }
    elseif goal.kind == "gold" then
        local now, target = tonumber(f.money) or 0, tonumber(goal.target) or 0
        for i, word in ipairs({ L["a quarter of the way"], L["halfway"], L["three quarters of the way"] }) do
            local at = math.floor(target * i / 4)
            if at > now then Add(at, (L["%s: %s"]):format(Money(at), word)) end
        end
        table.sort(out, function(a, b) return a.at < b.at end)
        out[#out + 1] = { at = target, text = (L["%s: your goal"]):format(Money(target)) }
    end
    return out
end

-- The first milestone still ahead. Pure.
function AP.NextMilestone(list, now)
    for _, m in ipairs(list or {}) do if m.at > (tonumber(now) or 0) then return m end end
end

-- The leveling guides your route leads through, from the one you're on.
local function Chain()
    local out, seen = {}, {}
    local g = E:GetActiveGuide()
    while g and not seen[g.id] and #out < 20 do
        seen[g.id] = true
        out[#out + 1] = { title = g.title or g.id, minLevel = g.minLevel, maxLevel = g.maxLevel }
        g = g.nextGuideId and E:GetGuide(g.nextGuideId)
    end
    local AC = E.AdventureChoices
    local saved = AC and AC.Saved and AC:Saved()
    for _, id in ipairs(saved and saved.ids or {}) do
        local e = AC.EntryFor and AC:EntryFor(id)
        if e and not seen[id] then seen[id] = true; out[#out + 1] = { title = e.title, minLevel = e.minLevel, maxLevel = e.maxLevel } end
    end
    return out
end

local function Dungeons()
    local D = E.Dashboard
    local out = {}
    if not (D and D.Entries) then return out end
    for _, e in ipairs(D:Entries()) do
        if e.kind == "dungeons" and e.owned and e.minLevel then out[#out + 1] = { title = e.title, minLevel = e.minLevel } end
    end
    return out
end

function AP:MilestoneFacts(level)
    local f = { level = level or Level(), money = tonumber(P(GetMoney and GetMoney())) or 0, chain = Chain(), dungeons = Dungeons() }
    local TC = E.TrainingCost
    if TC and TC.Costs then
        local ok, costs = pcall(TC.Costs, TC)
        f.training = ok and costs or nil
    end
    return f
end

function AP:GoalMilestones(goal, f)
    f = f or self:MilestoneFacts()
    if goal.kind == "skill" then
        local B = E.Branches
        f.skill = B and B.GetProfessionSkill and B:GetProfessionSkill(goal.what) or 0
    end
    return AP.Milestones(goal, f)
end

local function GoalNow(goal, f)
    if goal.kind == "level" then return f.level end
    if goal.kind == "gold" then return f.money end
    if goal.kind == "skill" then return f.skill end
end

local function ShowMilestones()
    local G = E.Goals
    local goals = G and G.List and G.List() or {}
    local f = AP:MilestoneFacts()
    local any = false
    for _, goal in ipairs(goals) do
        local list = AP:GoalMilestones(goal, f)
        if #list > 0 then
            if not any then E:Print(L["On the way to your goals:"]) end
            any = true
            AetherGuide.Out("  " .. tostring(G.Name(goal)) .. ":")
            local now = GoalNow(goal, f)
            local nxt = AP.NextMilestone(list, now)
            for _, m in ipairs(list) do
                local mark = m == nxt and E:ThemeText("|cffffd966") .. "> " .. "|r" or "  "
                AetherGuide.Out("    " .. mark .. m.text)
            end
        end
    end
    if not any then E:Print(L["No level, skill or gold goal yet. Try: /ag goals level 40."]) end
end

local function GoalsReady()
    local G = E.Goals
    if G then
        G.subcommands = G.subcommands or {}
        G.subcommands.milestones = ShowMilestones
        G.subcommands.sessions = function(rest) AP:ShowSessions(rest) end
    end
end
GoalsReady()

E:OnGameEvent("PLAYER_LEVEL_UP", "AdventurePlanning", function(_, newLevel)
    newLevel = tonumber(P(newLevel))
    if not newLevel or E:GetSetting("goalMilestones") == false then return end
    local G = E.Goals
    for _, goal in ipairs(G and G.List and G.List() or {}) do
        if goal.kind == "level" and tonumber(goal.target) and goal.target > newLevel then
            local list = AP.Milestones(goal, AP:MilestoneFacts(newLevel - 1))
            for _, m in ipairs(list) do
                if m.at == newLevel then
                    local nxt = AP.NextMilestone(list, newLevel)
                    E:Print((L["Milestone: %s."]):format(m.text) .. (nxt and (" " .. (L["Next: %s."]):format(nxt.text)) or ""))
                    break
                end
            end
        end
    end
end)

E:RegisterOpportunitySource("milestones", function(ctx)
    local G = E.Goals
    local goals = G and G.List and G.List() or {}
    if #goals == 0 then return {} end
    local f = AP:MilestoneFacts(ctx.level)
    local out = {}
    for _, goal in ipairs(goals) do
        if (goal.kind == "level" or goal.kind == "skill" or goal.kind == "gold") and #out < 2 then
            local list = AP:GoalMilestones(goal, f)
            local now = GoalNow(goal, f)
            local m = AP.NextMilestone(list, now)
            if m then
                out[#out + 1] = { id = "milestone:" .. tostring(goal.kind) .. ":" .. tostring(m.at), kind = "milestone",
                    title = (L["Next milestone: %s"]):format(m.text), why = (L["On the way to %s."]):format(tostring(G.Name(goal))),
                    minutes = 60, reward = 0.6, relevance = 0.8, difficulty = 1, verified = false, goal = G.Name(goal),
                    command = "/ag goals milestones" }
            end
        end
    end
    return out
end)

---------------------------------------------------------------------------
-- 7003 Sessions
---------------------------------------------------------------------------
-- Level after gaining `gain` XP from (level, xp into it). xpFor(level) is
-- the XP that level needs. Returns the level and the share into it. Pure.
function AP.LevelAfter(level, xp, gain, xpFor, cap)
    cap = cap or 60
    local have = (tonumber(xp) or 0) + (tonumber(gain) or 0)
    while level < cap do
        local need = tonumber(xpFor(level)) or 0
        if need <= 0 or have < need then break end
        have = have - need
        level = level + 1
    end
    local need = tonumber(xpFor(level)) or 0
    return level, need > 0 and math.min(0.99, have / need) or 0
end

-- The plan: o = { minutes, need, rate (XP an hour or nil), level, xp,
-- xpFor, perHour (steps), steps = { { title, idx } } (applicable steps
-- ahead, in order), max }. Returns { count, sessions = { { n, level,
-- share, stop = { title, idx } } }, basis = "xp" or "steps" } or nil. Pure.
function AP.SessionPlan(o)
    local minutes = tonumber(o.minutes) or 60
    if minutes <= 0 then return nil end
    local perSession = (tonumber(o.perHour) or 0) * minutes / 60
    local plan = { sessions = {} }
    local count
    if o.rate and o.rate > 0 and o.need then
        if o.need <= 0 then return { count = 0, sessions = {}, basis = "xp" } end
        count = math.ceil(o.need / (o.rate * minutes / 60))
        plan.basis = "xp"
    elseif perSession > 0 and o.steps and #o.steps > 0 then
        count = math.ceil(#o.steps / perSession)
        plan.basis = "steps"
    else
        return nil
    end
    plan.count = count
    for k = 1, math.min(count, o.max or AP.MAX_SESSIONS) do
        local s = { n = k }
        if plan.basis == "xp" and o.xpFor then
            s.level, s.share = AP.LevelAfter(o.level, o.xp, math.min(o.need, o.rate * minutes / 60 * k), o.xpFor)
        end
        if perSession > 0 and o.steps and #o.steps > 0 then
            local at = math.min(#o.steps, math.floor(perSession * k + 0.5))
            if at >= 1 then s.stop = o.steps[at] end
            if at >= #o.steps then s.routeEnds = true end
        end
        plan.sessions[#plan.sessions + 1] = s
    end
    return plan
end

-- The applicable steps ahead on your route and the guides it leads to.
function AP:StepsAhead(cap)
    cap = cap or AP.STEP_CAP
    local out = {}
    local _, idx, guide = E:GetActiveStep()
    local seen = {}
    local from = idx
    while guide and not seen[guide.id] and #out < cap do
        seen[guide.id] = true
        for i = from or 1, #(guide.steps or {}) do
            if #out >= cap then break end
            if E:IsStepApplicable(guide.steps[i]) then out[#out + 1] = { title = guide.title or guide.id, idx = i } end
        end
        guide = guide.nextGuideId and E:GetGuide(guide.nextGuideId)
        from = 1
    end
    return out
end

local function LevelTarget(arg)
    local n = tonumber(tostring(arg or ""):match("level%s+(%d+)"))
    if n then return n end
    local G = E.Goals
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if g.kind == "level" and tonumber(g.target) and g.target > Level() then return g.target end
    end
    local S = E.AdventureStats
    return S and S.DefaultTarget and S.DefaultTarget(Level()) or math.min(60, Level() + 5)
end

function AP:SessionFacts(minutes, target)
    local Pc = E.Pace
    local level = Level()
    local xp = tonumber(P(UnitXP and UnitXP("player"))) or 0
    local maxXP = tonumber(P(UnitXPMax and UnitXPMax("player"))) or 0
    local o = { minutes = minutes, level = level, xp = xp, target = target, max = AP.MAX_SESSIONS }
    if Pc and Pc.XPToReach then
        o.need = Pc.XPToReach(level, xp, maxXP, target)
        o.xpFor = function(l) if l == level and maxXP > 0 then return maxXP end return Pc.XPForLevel(l) end
    end
    local S = E.AdventureStats
    local f = S and S.Forecast and select(2, pcall(S.Forecast, S, target))
    if type(f) == "table" and f.rate then o.rate, o.basisText, o.perDay = f.rate, f.basis, f.perDay
    elseif Pc and Pc.EstimateRate then
        local ok, rate, basis = pcall(Pc.EstimateRate, Pc)
        if ok and rate then o.rate, o.basisText = rate, basis end
    end
    local TG = E.Together
    o.perHour = TG and TG.StepsPerHour and TG:StepsPerHour() or 30
    o.steps = self:StepsAhead()
    return o
end

function AP:PlayMinutes()
    local m = tonumber(E:GetSetting("playMinutes"))
    if m and m > 0 then return m end
    local AD = E.AdventureDirector
    return AD and AD.SessionMinutes and AD.SessionMinutes() or 60
end

function AP:Sessions(minutes, target)
    minutes = tonumber(minutes) or self:PlayMinutes()
    target = target or LevelTarget()
    local o = self:SessionFacts(minutes, target)
    return AP.SessionPlan(o), o
end

function AP.SessionLine(s, o)
    local parts = {}
    if s.stop then parts[#parts + 1] = (L["to step %d of %s"]):format(s.stop.idx, tostring(s.stop.title)) end
    if s.level then parts[#parts + 1] = (L["about level %d"]):format(s.level) end
    if s.routeEnds then parts[#parts + 1] = L["the route you have runs out here"] end
    return (L["Session %d: %s"]):format(s.n, #parts > 0 and table.concat(parts, ", ") or L["more of the same"])
end

function AP:ShowSessions(rest)
    rest = tostring(rest or ""):lower()
    local minutes = tonumber(rest:match("^%s*(%d+)")) or self:PlayMinutes()
    local target = LevelTarget(rest)
    if target > Level() then
        local plan, o = self:Sessions(minutes, target)
        if not plan then
            E:Print(L["Not enough to go on yet: play a few minutes with a guide on, then look again."])
        elseif plan.count == 0 then
            E:Print((L["You're level %d already."]):format(target))
        else
            E:Print((L["Level %d in about %d sessions of %d minutes (%s):"]):format(target, plan.count, minutes,
                plan.basis == "xp" and (L["at %s XP an hour, from %s"]):format(E.Pace and E.Pace.FormatXP(math.floor(o.rate)) or tostring(o.rate), tostring(o.basisText or ""))
                or (L["at %d steps an hour"]):format(math.floor(o.perHour + 0.5))))
            for _, s in ipairs(plan.sessions) do AetherGuide.Out("  " .. AP.SessionLine(s, o)) end
            if plan.count > #plan.sessions then AetherGuide.Out("  " .. (L["... and %d more."]):format(plan.count - #plan.sessions)) end
            if o.perDay and o.perDay > 0 then
                AetherGuide.Out("  " .. (L["At your usual %s a day, about %d days."]):format(Hours(o.perDay), math.ceil(plan.count * minutes * 60 / o.perDay)))
            end
        end
    end
    -- A gold goal, by your best farm.
    local G, GP = E.Goals, E.GoldPlans
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if g.kind == "gold" then
            local money = tonumber(P(GetMoney and GetMoney())) or 0
            local okR, rows = pcall(function() return GP and GP:Rows() end)
            local best = okR and rows and rows[1]
            local left = (tonumber(g.target) or 0) - money
            if left <= 0 then
                E:Print((L["%s: you have it."]):format(tostring(G.Name(g))))
            elseif best and best.perHour and best.perHour > 0 then
                E:Print((L["%s: about %d sessions of %d minutes on %s (from your own runs)."]):format(tostring(G.Name(g)),
                    math.ceil(left / (best.perHour * minutes / 60)), minutes, tostring(GP.RowName(best))))
            else
                E:Print((L["%s: %s to go. Time a farm (/ag farm start) and this says how many sessions."]):format(tostring(G.Name(g)), Money(left)))
            end
        end
    end
end
