-- AetherGuide/StartAnywhere.lua
-- Start anywhere (roadmap #32): install mid-level or come back after a break,
-- and AetherGuide works out the best guide and step from your level, where
-- you are, your quest log and the quests you've already turned in.
--
-- It's offered (never forced) on a character's first load, when your saved
-- place looks wrong for your level, and any time with /ag start.
--
-- It also makes the "already passed" point sturdier: the engine treats every
-- step before your last finished turn-in as passed; one stray quest done far
-- ahead (with a friend, say) no longer jumps you past everything before it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SA = {}
Engine.StartAnywhere = SA

local DENSE_WINDOW = 10   -- turn-ins looked at around a finished one
local OFF_ROUTE_LEVELS = 5 -- this far from the level a step expects = off route
local SAME_GUIDE_JUMP = 25 -- steps ahead before a jump in the same guide is offered
local ASK_AGAIN_LEVELS = 3 -- after "Not now", ask again this many levels later
local CATCHUP_UNDER = 6    -- steps the route expects this many levels under you are passed by
                          -- (quests up to 5 under still give full XP)

local function PlayerLevel()
    return math.max(tonumber(UnitLevel and Engine.Plain(UnitLevel("player"))) or 1, Engine.knownLevel or 0)
end
local function IsOnQuest(q)
    return q and C_QuestLog and C_QuestLog.IsOnQuest and Engine.Plain(C_QuestLog.IsOnQuest(q)) == true or false
end
local function PlayerMap()
    return C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player")) or nil
end

---------------------------------------------------------------------------
-- The passed point
---------------------------------------------------------------------------
-- The last finished (or skipped) route turn-in that has at least half of the
-- turn-ins just before it finished too. Steps before it count as passed.
function SA:DensePassedPoint(guide)
    -- Walk newest first. An unfinished turn-in can only matter while a
    -- later eligible completion still needs its window. Forget every
    -- window on return so branch, skip and quest changes apply immediately.
    local steps, recent = guide.steps, {}
    local head, size, count = 1, 0, 0
    for i = #steps, 1, -1 do
        local s = steps[i]
        if s.action == "TURNIN" and s.questId then
            local done = Engine:IsQuestDone(s.questId) or Engine:IsStepSkipped(guide.id, i)
            if (done or count > 0) and Engine:IsStepApplicable(s)
                and (not Engine.CountsForPassedPoint or Engine:CountsForPassedPoint(guide, s)) then
                recent[(head + size - 1) % DENSE_WINDOW + 1] = done and i or 0
                size = size + 1
                if done then count = count + 1 end
                if size == DENSE_WINDOW then
                    local candidate = recent[head]
                    if candidate ~= 0 then
                        if count * 2 >= size then return candidate end
                        count = count - 1
                    end
                    head = head % DENSE_WINDOW + 1
                    size = count > 0 and size - 1 or 0
                end
            end
        end
    end
    -- Near the start there may be fewer than ten eligible turn-ins.
    while count > 0 do
        local candidate = recent[head]
        if candidate ~= 0 then
            if count * 2 >= size then return candidate end
            count = count - 1
        end
        head = head % DENSE_WINDOW + 1
        size = size - 1
    end
    return 0
end

-- Core calls DensePassedPoint through the StartAnywhere service.

---------------------------------------------------------------------------
-- Where you'd pick up each guide, and how well it fits
---------------------------------------------------------------------------
function SA:LevelRange(guide)
    local lo, hi = tonumber(guide.minLevel), tonumber(guide.maxLevel)
    if lo and hi then return lo, hi end
    local minSeen, maxSeen = nil, nil
    for _, s in ipairs(guide.steps) do
        local l = tonumber(s.minLevel) or (s.action == "GRIND" and tonumber(s.level))
        if l then
            minSeen = math.min(minSeen or l, l)
            maxSeen = math.max(maxSeen or l, l)
        end
    end
    return lo or minSeen or 1, hi or (maxSeen and maxSeen + 2) or 60
end

-- The level the route expects you to be at step idx: the guide's range
-- spread over the steps that are for you. Steps for another class, or for a
-- route choice you didn't take, don't count: a guide with three paths in one
-- step list would otherwise expect level 14 at the end of the first path.
function SA:ExpectedLevel(guide, idx)
    local lo, hi = self:LevelRange(guide)
    local n = #guide.steps
    idx = math.max(1, math.min(idx, n))
    local before, total = 0, 0
    for i = 1, n do
        if Engine:IsStepApplicable(guide.steps[i]) then
            total = total + 1
            if i < idx then before = before + 1 end
        end
    end
    local e = lo + (hi - lo) * (before / math.max(1, total - 1))
    for i = 1, idx - 1 do
        local s = guide.steps[i]
        if s.action == "GRIND" and tonumber(s.level) and Engine:IsStepApplicable(s) then
            e = math.max(e, tonumber(s.level))
        end
    end
    for i = idx, math.min(n, idx + 5) do
        local s = guide.steps[i]
        if s.action == "ACCEPT" and tonumber(s.minLevel) and Engine:IsStepApplicable(s) then
            e = math.max(e, tonumber(s.minLevel))
        end
    end
    return math.min(e, hi + 1)
end

-- The level the route expects at every step (ExpectedLevel for each, in one pass).
function SA:ExpectedLevels(guide)
    local lo, hi = self:LevelRange(guide)
    local steps, n = guide.steps, #guide.steps
    local applies, total = {}, 0
    for i = 1, n do
        applies[i] = Engine:IsStepApplicable(steps[i]) and true or false
        if applies[i] then total = total + 1 end
    end
    local out, before, grind = {}, 0, nil
    for i = 1, n do
        local e = lo + (hi - lo) * (before / math.max(1, total - 1))
        if grind then e = math.max(e, grind) end
        for k = i, math.min(n, i + 5) do
            local s = steps[k]
            if s.action == "ACCEPT" and tonumber(s.minLevel) and applies[k] then e = math.max(e, tonumber(s.minLevel)) end
        end
        out[i] = math.min(e, hi + 1)
        local s = steps[i]
        if applies[i] then
            before = before + 1
            if s.action == "GRIND" and tonumber(s.level) then grind = math.max(grind or 0, tonumber(s.level)) end
        end
    end
    return out
end

-- Catch-up (roadmap, 4.1): joining a route late or from another guide, start where
-- it fits your level. From `from` (the first step you haven't done), steps the route
-- expects CATCHUP_UNDER or more levels under you are passed by, but never past an
-- objective or turn-in for a quest in your log. Returns the step to start at (from
-- when nothing is passed by), or nil when the whole rest of the guide is under you.
function SA:CatchUpIndex(guide, from)
    local level, n = PlayerLevel(), #guide.steps
    if from > n then return from end
    local exp = self:ExpectedLevels(guide)
    if level - exp[from] < CATCHUP_UNDER then return from end
    local target
    for i = from, n do
        if exp[i] > level - CATCHUP_UNDER then target = i; break end
    end
    if not target then return nil end
    for i = from, target - 1 do
        local s = guide.steps[i]
        if (s.action == "COMPLETE" or s.action == "TURNIN") and s.questId and IsOnQuest(s.questId)
            and Engine:IsStepApplicable(s) then
            return i
        end
    end
    return target
end

-- First step of the guide this character hasn't done (or > #steps if all done).
function SA:ResumeIndex(guide)
    local saved = Engine.passedPoint[guide.id]
    Engine.passedPoint[guide.id] = self:DensePassedPoint(guide)
    local i, n = 1, #guide.steps
    while i <= n and (Engine.IsStepDone(Engine, guide, i) or Engine.MovedPast(Engine, guide, i)) do
        i = i + 1
    end
    Engine.passedPoint[guide.id] = saved
    return i
end

local function FactionFits(guide)
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return not guide.faction or guide.faction == "Both" or not faction or guide.faction == faction
end

---------------------------------------------------------------------------
-- Route choices
---------------------------------------------------------------------------
-- For each choice in the guide you haven't made yourself, the path your
-- finished quests show you took: the option with the most of its turn-ins
-- done (the first option when none has more). Returns { [group] = optionId }
-- for picks that differ from what the guide would use now, or nil.
local function ChoiceMatches(value, id)
    if type(value) == "table" then
        for _, v in ipairs(value) do if v == id then return true end end
        return false
    end
    return value == id
end

function SA:PathFromHistory(guide)
    local B = Engine.Branches
    if not (B and B.GuideHasChoices and B:GuideHasChoices(guide)) then return nil end
    local cdb = AetherGuideCharDB
    local saved = cdb and cdb.routeChoices and cdb.routeChoices[guide.id]
    local picks
    for _, group in ipairs(guide.choices) do
        if type(group.options) == "table" and group.options[1] and not (saved and saved[group.group]) then
            local best, bestCount = group.options[1].id, 0
            for _, o in ipairs(group.options) do
                local count = 0
                for _, s in ipairs(guide.steps) do
                    if s.action == "TURNIN" and s.questId and s.choice and ChoiceMatches(s.choice, o.id)
                        and Engine:IsQuestDone(s.questId) then
                        count = count + 1
                    end
                end
                if count > bestCount then best, bestCount = o.id, count end
            end
            if best ~= B:GetChoice(guide, group) then
                picks = picks or {}
                picks[group.group] = best
            end
        end
    end
    return picks
end

-- Runs fn() with picks in place as this character's route choices, then
-- puts the saved choices back as they were.
local function WithChoices(guide, picks, fn)
    if not picks then return fn() end
    local cdb = AetherGuideCharDB
    local hadAll, hadGuide = cdb.routeChoices, cdb.routeChoices and cdb.routeChoices[guide.id]
    cdb.routeChoices = cdb.routeChoices or {}
    cdb.routeChoices[guide.id] = cdb.routeChoices[guide.id] or {}
    for group, id in pairs(picks) do cdb.routeChoices[guide.id][group] = id end
    local ok, a = pcall(fn)
    for group in pairs(picks) do cdb.routeChoices[guide.id][group] = nil end
    if not hadGuide then cdb.routeChoices[guide.id] = nil end
    if not hadAll then cdb.routeChoices = nil end
    if not ok then error(a, 0) end
    return a
end

-- How well starting guide at its resume point fits this character. On a
-- guide with route choices you haven't made, it's weighed on the path your
-- quests show you took (result.choices; saved when you go there).
-- The route family you're following, when it's one you only get by picking it
-- (dungeon leveling, no-grind, gathering and the like): its guides count too.
local function ChosenRoute(guide)
    local active = Engine:GetActiveGuide()
    return active and active.category and active.category == guide.category and Engine:IsRouteGuide(guide)
        and Engine:IsRouteGuide(active) or false
end

function SA:Evaluate(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or #guide.steps == 0 then return nil end
    if (Engine:IsSideGuide(guide) and not ChosenRoute(guide)) or not FactionFits(guide) then return nil end
    local picks = self:PathFromHistory(guide)
    local r = WithChoices(guide, picks, function() return self:EvaluatePath(guide) end)
    if r and picks then r.choices = picks end
    return r
end

-- Evaluate, for the route choices in place now.
function SA:EvaluatePath(guide)
    local idx = self:ResumeIndex(guide)
    local n = #guide.steps
    if idx > n then return { guide = guide, idx = idx, finished = true, score = -math.huge } end
    local why = {}
    local caught = self:CatchUpIndex(guide, idx)
    if not caught then return { guide = guide, idx = n + 1, finished = true, score = -math.huge } end
    local passedBy = caught - idx
    local from = idx
    idx = caught
    if passedBy > 0 then why[#why + 1] = (L["%d steps under your level skipped"]):format(passedBy) end
    -- 9.0 (9151): joining late, start at a step you can do, not in the middle
    -- of a chain whose earlier quests you never had (CampaignContinuity.lua).
    local CC = Engine.CampaignContinuity
    local midChain = 0
    if passedBy > 0 and CC and CC.EntryPoint then
        local entry, n = CC.EntryPoint(guide, idx, CC.EntryLook(guide))
        if entry and entry > idx then
            idx, midChain = entry, n
            why[#why + 1] = (L["%d steps of chains you haven't started passed by"]):format(n)
        end
        -- 9152: what the passed-by quests still open.
        local keep = 0
        for _, r in ipairs(CC.OutleveledReview(guide, from, idx, CC.ReviewLook(guide))) do if r.keep then keep = keep + 1 end end
        if keep > 0 then why[#why + 1] = (L["%d skipped quests still open others (/ag start review)"]):format(keep) end
    end
    local level = PlayerLevel()
    local expected = self:ExpectedLevel(guide, idx)
    local diff = level - expected
    local score = 100 + (diff < 0 and diff * 12 or -diff * 8)

    -- Quests in your log that this guide still does.
    local inLog, seen = 0, {}
    for i = idx, n do
        local s = guide.steps[i]
        local q = s.questId
        if q and not seen[q] and (s.action == "COMPLETE" or s.action == "TURNIN") and IsOnQuest(q)
            and Engine:IsStepApplicable(s) then
            seen[q] = true
            inLog = inLog + 1
        end
    end
    score = score + math.min(50, inLog * 10)
    if inLog > 0 then why[#why + 1] = (L["%d of your quests"]):format(inLog) end

    -- Turn-ins you've already done in this guide.
    local doneHere = 0
    for i = 1, n do
        local s = guide.steps[i]
        if s.action == "TURNIN" and s.questId and Engine:IsQuestDone(s.questId) and Engine:IsStepApplicable(s) then
            doneHere = doneHere + 1
        end
    end
    if doneHere > 0 then
        score = score + math.min(15, doneHere)
        why[#why + 1] = (L["%d quests already done"]):format(doneHere)
    end

    -- Where you are.
    local map = PlayerMap()
    if map and guide.steps[idx].zoneMapId == map then
        score = score + 15
        why[#why + 1] = L["you're in the zone"]
    end

    local active = Engine:GetActiveGuide()
    if active and active.id == guide.id then score = score + 5 end
    -- Stay on the kind of route you picked yourself (no-grind, gathering...): the
    -- campaign's own guides would otherwise win on level alone.
    if active and active.id ~= guide.id and ChosenRoute(guide) and Engine:IsSideGuide(active) then
        score = score + 10
        why[#why + 1] = L["the route you're on"]
    end
    return { guide = guide, idx = idx, score = score, expected = expected, why = why, inLog = inLog, doneHere = doneHere,
        passedBy = passedBy, midChain = midChain }
end

-- Every guide that could suit you, best first.
local ranked,rankAt,rankRevision,rankMap,rankLevel,rankActive
function SA:InvalidateRank() ranked=nil end
for _,event in ipairs({"STEP_CHANGED","ROUTE_CHOICE_CHANGED","SETTING_CHANGED","GUIDE_REGISTERED","GUIDE_UNREGISTERED","ROUTE_LAYOUT_CHANGED","PROGRESS_INPUT_CHANGED"}) do
    Engine:RegisterCallback(event,function() SA:InvalidateRank() end)
end
function SA:Rank()
    local now=GetTime and GetTime(); local map,level=PlayerMap(),PlayerLevel()
    local active=(AetherGuideCharDB or {}).activeGuideId
    if ranked and now and rankAt==now and rankRevision==Engine.registryRevision and rankMap==map and rankLevel==level and rankActive==active then return ranked end
    local list = {}
    for _, guide in pairs(Engine:GetAllGuides()) do
        local ok, r = pcall(self.Evaluate, self, guide)
        if ok and r and not r.finished then list[#list + 1] = r end
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        local la, lb = SA:LevelRange(a.guide), SA:LevelRange(b.guide)
        if la ~= lb then return la < lb end
        return a.guide.id < b.guide.id
    end)
    ranked,rankAt,rankRevision,rankMap,rankLevel,rankActive=list,now,Engine.registryRevision,map,level,active
    return list
end

function SA:Suggest()
    return self:Rank()[1]
end

---------------------------------------------------------------------------
-- Offering it
---------------------------------------------------------------------------
local function CurrentAnchor(guide)
    local cdb = AetherGuideCharDB
    local idx = cdb and cdb.stepIndex or 1
    local mark = cdb and cdb.guideProgress and cdb.guideProgress[guide.id]
    return math.min(idx, mark or idx)
end

-- Is the suggestion worth offering over where you are now? reason: "first"
-- (new character or someone else's data), "check" (login or level up) or "ask".
function SA:IsBetter(s, reason)
    if not s then return false end
    local active = Engine:GetActiveGuide()
    if not active then return true end
    if active.pack=="endgame" and reason~="ask" then return false end
    local cdb = AetherGuideCharDB
    local finished = (cdb.stepIndex or 1) > #active.steps
    if s.guide.id == active.id then
        return not finished and s.idx > CurrentAnchor(active) + SAME_GUIDE_JUMP
    end
    if reason == "first" or reason == "ask" or finished then return true end
    local level = PlayerLevel()
    local here = math.abs(level - self:ExpectedLevel(active, CurrentAnchor(active)))
    local there = math.abs(level - s.expected)
    return here >= OFF_ROUTE_LEVELS and there + 2 <= here
end

function SA:Apply(s)
    if not s or not s.guide then return false end
    local cdb = AetherGuideCharDB
    if s.choices and Engine.Branches then
        for group,id in pairs(s.choices) do
            if not Engine.Branches:SetChoice(s.guide,group,id) then return false end
        end
    end
    cdb.guideProgress[s.guide.id] = s.idx
    cdb.startOffer = nil
    Engine.passedPoint[s.guide.id] = nil
    return Engine:SelectGuide(s.guide.id)
end

local function Describe(s)
    local step = s.guide.steps[s.idx]
    local what = (Engine.DescribeStep and Engine:DescribeStep(step)) or (step and step.note) or ""
    return (L["%s, step %d of %d (%s)"]):format(s.guide.title or s.guide.id, s.idx, #s.guide.steps, what)
end

SA.askedThisSession = false -- offered once per session (unless you ask)
function SA:Offer(s, reason)
    local level = PlayerLevel()
    local why = (#s.why > 0) and (L[" Picked from "] .. table.concat(s.why, ", ") .. ".") or ""
    local lead = reason == "first" and L["Welcome! Start here?"]
        or (reason == "ask" and L["Best place to start:"] or L["You look off route. Start here?"])
    Engine:ShowRouteNotice({
        id = "start",
        text = ("%s %s.%s"):format(lead, Describe(s), why),
        buttons = {
            { text = L["Not now"], fn = function()
                AetherGuideCharDB.startOffer = { guide = s.guide.id, level = level }
            end },
            { text = L["Go there"], fn = function() SA:Apply(s) end },
        },
    })
    self.lastOffer = s
    if reason ~= "ask" and print then
        AetherGuide.Out((AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText(L["%s %s. Click |cffffd966Go there|r above the tracker, or type |cffffd966/ag start|r any time."]))
            :format(lead, Describe(s)))
    end
end

-- Level estimates alone cannot invalidate a saved objective the player
-- is still working on. Smart order may focus a row after the saved anchor.
local function ContinuingQuest()
    local c = AetherGuideCharDB
    if not c or not Engine.CampaignJourney then return false end
    local step, index, guide = Engine:GetActiveStep()
    if not step or not guide or not Engine.CampaignJourney:Managed(guide) then return false end
    local anchor = c.guideProgress and c.guideProgress[guide.id]
    if not anchor or not guide.steps[anchor] or anchor > index then return false end
    return (step.action == "COMPLETE" or step.action == "TURNIN") and IsOnQuest(step.questId)
        and Engine:IsStepApplicable(step) and not Engine:IsStepSkipped(guide.id, index)
end

-- Look for a better place and offer it if there is one. Returns the offer.
function SA:Check(reason)
    if reason ~= "ask" then
        if Engine.CampaignJourney and Engine.CampaignJourney:Starter() then return end
        if Engine.JourneyState and Engine.JourneyState:IsOnHold() then return nil end
        if SA.askedThisSession then return nil end
        if reason == "check" and ContinuingQuest() then return nil end
        local dismissed = AetherGuideCharDB and AetherGuideCharDB.startOffer
        if dismissed and PlayerLevel() < (dismissed.level or 0) + ASK_AGAIN_LEVELS then return nil end
    end
    local s = self:Suggest()
    if not self:IsBetter(s, reason) then return nil end
    if reason ~= "ask" then SA.askedThisSession = true end
    self:Offer(s, reason)
    return s
end

Engine:RegisterCallback("ENGINE_READY", function()
    local reason = (Engine.charDataFresh or Engine.charDataFromElsewhere) and "first" or "check"
    -- A brand-new level 1-4 character with nothing done is fine where the engine put it.
    if reason == "first" and PlayerLevel() < 5 and not next(Engine.completedQuests or {}) then
        reason = "check"
    end
    -- After the login work (Core.lua FinishLoginQuiet): the check reads quest
    -- levels (9152), and the quest names module is compiled a chunk a frame
    -- there rather than all at once here (9042).
    local function Run() Engine:AfterLoginQuiet(function() SA:Check(reason) end) end
    if C_Timer and C_Timer.After then C_Timer.After(4, Engine:Guard("start anywhere", Run)) else Run() end
end)

local events = AetherGuide:EventFrame("StartAnywhere")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("start anywhere", function()
    local function Run() SA:Check("check") end
    if C_Timer and C_Timer.After then C_Timer.After(2, Engine:Guard("start anywhere", Run)) else Run() end
end))

Engine:RegisterSlash("start", function(rest)
    local CC = Engine.CampaignContinuity
    if CC and tostring(rest or ""):lower():match("^%s*review") then return CC:SayReview() end
    local list = SA:Rank()
    local s = list[1]
    if not s then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["no guide fits this character yet. Load a guide pack, or pick one from the list."])
        return
    end
    local active = Engine:GetActiveGuide()
    if active and s.guide.id == active.id and not SA:IsBetter(s, "check") then
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r you're on the best route already: %s."])):format(Describe(s)))
        return
    end
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide|r ") .. L["best places to start:"])
    for i = 1, math.min(3, #list) do AetherGuide.Out(("  %d. %s"):format(i, Describe(list[i]))) end
    SA:Offer(s, "ask")
end, "find the best guide and step for this character (/ag start review: quests under your level and what they open)")
