-- AetherGuide/ClassTimeline.lua
-- 8.1 phase 18, Aether Class Academy (ClassAcademy.lua), part two:
--
--   * Ability unlock timeline (8172): /ag academy timeline [all], your
--     class's important abilities by the level they come, from the
--     Dungeons and classes pack's class cards (the abilities its rotation
--     cards and macros use, with their trainer levels): which you know
--     (asked of the game), which wait at your trainer now, which are
--     talents and whether your build takes them. The ranks your own trainer
--     listed (AbilityCenter.lua) are counted under each level.
--   * Class quest preparation center (8173): /ag academy quests, the class
--     quests ahead of you from your class guides, each with what it needs
--     (level, a quest first, items to collect, a dungeon), the zones it
--     takes you through, and how to get to where it starts (the travel
--     planner's estimate from your flight paths). Click one to follow it in
--     the class guide.
-- Nothing here is saved.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local CA = E.ClassAcademy
if not CA then return end

local CT = {}
E.ClassTimeline = CT

CT.AHEAD = 10      -- levels the timeline shows ahead of you
CT.QUESTS = 8      -- class quests listed
CT.TRAVEL = 3      -- of them, how many get a travel estimate
CT.SOON = 5        -- levels ahead a later class quest is still listed

local function P(v) return E.Plain(v) end
local function Lower(s) return tostring(s or ""):lower() end

---------------------------------------------------------------------------
-- 8172 Ability unlock timeline
---------------------------------------------------------------------------
-- Pure. spells = the pack's { [name] = { spell ID, level, 1 if talent } };
-- o = { known(name, rec) -> true/false/nil, inBuild = { [talent name] = true },
-- onCard = { [name] = true }, trainer = { [level] = { labels } } }.
-- Returns rows sorted by level then name, and { [level] = other trainer
-- entries at that level (ranks and spells the cards don't use) }.
function CT.BuildRows(spells, o)
    o = o or {}
    local rows, names = {}, {}
    for name, rec in pairs(type(spells) == "table" and spells or {}) do
        if type(rec) == "table" and tonumber(rec[2]) then
            names[Lower(name)] = true
            rows[#rows + 1] = { name = name, id = rec[1], level = tonumber(rec[2]), talent = rec[3] == 1 or rec[3] == true,
                known = o.known and o.known(name, rec), inBuild = o.inBuild and o.inBuild[name] or false,
                onCard = o.onCard and o.onCard[name] or false }
        end
    end
    table.sort(rows, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.name < b.name end)
    local extra = {}
    for level, list in pairs(type(o.trainer) == "table" and o.trainer or {}) do
        local n = 0
        for _, label in ipairs(type(list) == "table" and list or {}) do
            local base = Lower(label):gsub("%s*%(.-%)$", "")
            local rank = tonumber(tostring(label):match("(%d+)%)%s*$"))
            if not (names[base] and (not rank or rank <= 1)) then n = n + 1 end
        end
        if n > 0 then extra[tonumber(level)] = n end
    end
    return rows, extra
end

-- Waiting at your trainer (your level or below, not known, not a talent),
-- and the next one to come. Pure.
function CT.Split(rows, level)
    local waiting, nextRow = {}, nil
    for _, r in ipairs(rows) do
        if not r.talent and r.known == false and r.level <= level then waiting[#waiting + 1] = r end
        if not nextRow and r.level > level and r.known ~= true and (not r.talent or r.inBuild) then nextRow = r end
    end
    return waiting, nextRow
end

-- Talents of your build, by name, and the abilities on your class's cards.
local function BuildNames()
    local TO = E.TalentOrder
    local spec = TO and TO.Spec and TO:Spec(true)
    local out = {}
    for _, key in ipairs(spec and spec.picks or {}) do
        local name = tostring(key):match(":%s*(.+)$")
        if name then out[name] = true end
    end
    return out, spec
end

local function CardNames(cd)
    local out = {}
    for _, r in ipairs(cd.rotations or {}) do for _, n in ipairs(r.spells or {}) do out[n] = true end end
    for _, m in ipairs(cd.macros or {}) do for _, n in ipairs(m.spells or {}) do out[n] = true end end
    return out
end

function CT:Rows(load)
    local cd = CA.ClassData(load)
    if not cd then return nil end
    local AC = E.AbilityCenter
    local inBuild = BuildNames()
    return CT.BuildRows(cd.spells, {
        known = function(name) return CA.Known(name, cd) end,
        inBuild = inBuild, onCard = CardNames(cd),
        trainer = AC and AC.TrainerBook and AC.TrainerBook() or nil,
    }), cd
end

function CT.RowText(r, cd)
    local CC = E.ClassCards
    local name = CC and CC.LocalName and cd and CC.LocalName(r.name, cd.spells[r.name]) or r.name
    local tags = {}
    if r.known then tags[#tags + 1] = L["known"] end
    if r.talent then tags[#tags + 1] = r.inBuild and L["talent, your build takes it"] or L["talent, not in your build"] end
    if r.onCard and not r.known then tags[#tags + 1] = L["on a rotation card"] end
    return #tags > 0 and (name .. " (" .. table.concat(tags, ", ") .. ")") or name
end

function CT:TimelineLines(all)
    local level = CA.Level()
    local rows, cd = self:Rows(true)
    local out = {}
    if not rows then
        out[#out + 1] = L["The ability timeline comes with the Dungeons and classes pack (its class cards)."]
        local AC = E.AbilityCenter
        if AC and AC.ListLines then
            out[#out + 1] = L["Meanwhile, what your trainer listed on your last visit:"]
            for _, l in ipairs(AC:ListLines()) do out[#out + 1] = l end
        end
        return out
    end
    local waiting, nextRow = CT.Split(rows, level)
    if #waiting > 0 then
        local names = {}
        for _, r in ipairs(waiting) do names[#names + 1] = CT.RowText(r, cd) end
        out[#out + 1] = CA.Head(L["Waiting at your trainer now"])
        for _, line in ipairs(CA.Wrap(table.concat(names, ", "))) do out[#out + 1] = "  " .. line end
    end
    if nextRow then out[#out + 1] = (L["Next: %s at level %d."]):format(CT.RowText(nextRow, cd), nextRow.level) end
    local byLevel, levels = {}, {}
    for _, r in ipairs(rows) do
        if all or (r.level > level and r.level <= level + CT.AHEAD) then
            if not byLevel[r.level] then byLevel[r.level] = {}; levels[#levels + 1] = r.level end
            table.insert(byLevel[r.level], CT.RowText(r, cd))
        end
    end
    local _, extra = CT.BuildRows(cd.spells, { trainer = E.AbilityCenter and E.AbilityCenter.TrainerBook and E.AbilityCenter.TrainerBook() })
    out[#out + 1] = CA.Head(all and L["Every level"] or (L["Levels %d to %d"]):format(level + 1, math.min(60, level + CT.AHEAD)))
    if #levels == 0 then out[#out + 1] = "  " .. L["No new abilities from the class cards in these levels."] end
    for _, lv in ipairs(levels) do
        local text = (L["Level %d: %s"]):format(lv, table.concat(byLevel[lv], ", "))
        if extra[lv] then text = text .. " " .. (L["(+%d more from your trainer's list)"]):format(extra[lv]) end
        for i, line in ipairs(CA.Wrap(text)) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
    end
    out[#out + 1] = L["Levels from the Dungeons and classes pack's class cards; known or not, from the game."]
    if not all then out[#out + 1] = CA.Link(L["Every level: /ag academy timeline all"], "timeline all") end
    return out
end

CA:AddPart("timeline", function(arg)
    CA.Show("AcademyTimeline", L["Ability timeline"], CT:TimelineLines(Lower(arg) == "all"))
end, L["when your class's important abilities come (/ag academy timeline [all])"], L["Ability timeline"])

---------------------------------------------------------------------------
-- 8173 Class quest preparation
---------------------------------------------------------------------------
-- Pure. guides = { guide, ... }; ctx = { applies(step) -> bool, done(q),
-- onQuest(q), level }. One chain per class quest that has a pickup:
-- { id, guide, acceptIdx, accept, turnin, minLevel, pre, preNeed, items,
-- zones (map ids in order), dungeon, status = "active"|"ready"|"later"|"blocked" }.
-- Sorted active, ready, later (by level), blocked; done quests left out.
CT.STATUS_ORDER = { active = 1, ready = 2, later = 3, blocked = 4 }
function CT.ChainsFrom(guides, ctx)
    local byId, list = {}, {}
    for _, g in ipairs(guides) do
        for i, s in ipairs(g.steps or {}) do
            local q = type(s) == "table" and tonumber(s.questId)
            if q and ctx.applies(s) then
                local c = byId[q]
                if not c then
                    c = { id = q, guide = g.id, items = {}, zones = {}, seenZone = {}, seenItem = {}, order = #list + 1 }
                    byId[q] = c
                    list[#list + 1] = c
                end
                local map = tonumber(s.zoneMapId)
                if map and not c.seenZone[map] then c.seenZone[map] = true; c.zones[#c.zones + 1] = map end
                if s.dungeon then c.dungeon = c.dungeon or s.dungeon end
                if s.action == "ACCEPT" and not c.accept then
                    c.accept, c.acceptIdx = s, i
                    c.minLevel = tonumber(s.minLevel)
                    c.pre, c.preNeed = s.pre, s.preNeed
                    if s.item then c.startItem = s.item end
                elseif s.action == "COMPLETE" and s.objectiveType == "item" and s.objective and not c.seenItem[s.objective] then
                    c.seenItem[s.objective] = true
                    c.items[#c.items + 1] = s.objective
                elseif s.action == "TURNIN" then
                    c.turnin = c.turnin or s
                end
            end
        end
    end
    local out = {}
    local level = tonumber(ctx.level) or 1
    for _, c in ipairs(list) do
        if c.accept and not ctx.done(c.id) then
            if ctx.onQuest(c.id) then c.status = "active"
            else
                local blocked = false
                if type(c.pre) == "table" and #c.pre > 0 then
                    local need, have = tonumber(c.preNeed) or #c.pre, 0
                    for _, p in ipairs(c.pre) do if ctx.done(tonumber(p) or p) then have = have + 1 end end
                    blocked = have < need
                end
                if blocked then c.status = "blocked"
                elseif (c.minLevel or 1) > level then c.status = "later"
                else c.status = "ready" end
            end
            c.seenZone, c.seenItem = nil, nil
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b)
        local sa, sb = CT.STATUS_ORDER[a.status], CT.STATUS_ORDER[b.status]
        if sa ~= sb then return sa < sb end
        if a.status == "later" and (a.minLevel or 0) ~= (b.minLevel or 0) then return (a.minLevel or 0) < (b.minLevel or 0) end
        return a.order < b.order
    end)
    return out
end

-- Your class's loaded guides with class quests: the class guide, then the
-- class extras (epic quests and the like).
function CT:Guides(load)
    local TO = E.TalentOrder
    if load and TO and TO.Builds then TO:Builds() end
    local class = CA.ClassFile()
    local main, extra = {}, {}
    for _, g in pairs(E:GetAllGuides() or {}) do
        if type(g) == "table" and type(g.steps) == "table" and tostring(g.class or ""):upper() == class then
            if g.kind == "class" then main[#main + 1] = g elseif g.kind == "class_extra" then extra[#extra + 1] = g end
        end
    end
    local function ById(a, b) return tostring(a.id) < tostring(b.id) end
    table.sort(main, ById); table.sort(extra, ById)
    for _, g in ipairs(extra) do main[#main + 1] = g end
    return main
end

local function QuestLog()
    local D = E.Dashboard
    local ok, set = pcall(function() return D and D.QuestLogIds and D.QuestLogIds() or {} end)
    return ok and set or {}
end

function CT:Chains(load)
    local log = QuestLog()
    return CT.ChainsFrom(self:Guides(load), {
        applies = function(s) return E:IsStepApplicable(s) end,
        done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end,
        onQuest = function(q)
            if log[q] then return true end
            return C_QuestLog and C_QuestLog.IsOnQuest and P(C_QuestLog.IsOnQuest(q)) and true or false
        end,
        level = CA.Level(),
    })
end

local function ZoneName(map)
    local S = E.Search
    local n = S and S.ZoneName and S.ZoneName(map)
    return n or (L["map %d"]):format(map)
end

-- How to get to the quest's start from where you are: lines, or nil.
function CT.TravelLines(step)
    local T = E.Travel
    if not (T and T.ToWorld and T.Plan and T.Describe and step and step.zoneMapId and step.x and step.y) then return nil end
    local goal = T.ToWorld(step.zoneMapId, step.x / 100, step.y / 100)
    local start = T.PlayerWorld and T:PlayerWorld()
    if not (goal and start) then return nil end
    local ok, plan = pcall(T.Plan, T, start, goal, T.Context and T:Context() or {})
    if not ok then return nil end
    return T:Describe(plan)
end

CT.STATUS_TEXT = {
    active = "in your quest log", ready = "you can take it now", later = "from level %d", blocked = "after another quest",
}

function CT:ChainLines(c, withTravel)
    local out = {}
    local title = E.QuestTitle and E:QuestTitle(c.id) or ("#" .. c.id)
    local status = c.status == "later" and (L[CT.STATUS_TEXT.later]):format(c.minLevel or 0) or L[CT.STATUS_TEXT[c.status]]
    local guide, idx = c.guide, c.acceptIdx
    out[#out + 1] = { text = CA.Head(title) .. " - " .. status,
        onClick = function() if E.SelectGuide then E:SelectGuide(guide, idx) end end,
        tooltip = L["Click to follow it in the class guide."] }
    local a = c.accept
    out[#out + 1] = "  " .. (L["Starts in %s (%.1f, %.1f)."]):format(ZoneName(a.zoneMapId), a.x or 0, a.y or 0)
    if c.startItem then out[#out + 1] = "  " .. L["It starts from an item: the guide says where to find it."] end
    local needs = {}
    if c.minLevel then needs[#needs + 1] = (L["level %d"]):format(c.minLevel) end
    if c.status == "blocked" then
        local names = {}
        for _, p in ipairs(c.pre or {}) do
            local q = tonumber(p)
            if q and not (E.IsQuestDone and E:IsQuestDone(q)) then names[#names + 1] = E:QuestTitle(q) or ("#" .. q) end
        end
        if #names > 0 then needs[#needs + 1] = (L["first: %s"]):format(table.concat(names, L[" or "])) end
    end
    if #needs > 0 then out[#out + 1] = "  " .. (L["Needs: %s."]):format(table.concat(needs, ", ")) end
    if #c.items > 0 then
        for i, line in ipairs(CA.Wrap((L["Collect: %s."]):format(table.concat(c.items, ", ")))) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
    end
    if c.dungeon then out[#out + 1] = "  " .. (L["Part of it is inside %s: bring a group."]):format(c.dungeon) end
    if #c.zones > 1 then
        local names = {}
        for _, m in ipairs(c.zones) do names[#names + 1] = ZoneName(m) end
        for i, line in ipairs(CA.Wrap((L["Takes you to: %s."]):format(table.concat(names, ", ")))) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
    end
    if withTravel and c.status ~= "active" then
        local t = CT.TravelLines(a)
        if t then
            out[#out + 1] = "  " .. (L["Getting there (%s):"]):format(E.ConfidenceLabel and E:ConfidenceLabel(0.5) or L["Estimated"])
            for _, line in ipairs(t) do out[#out + 1] = "    " .. line end
        end
    end
    return out
end

function CT:QuestLines()
    local chains = self:Chains(true)
    local out = {}
    if #self:Guides(false) == 0 then
        return { L["Your class quests come with the Dungeons and classes pack (your class guide)."] }
    end
    local level = CA.Level()
    local shown = 0
    for _, c in ipairs(chains) do
        if shown >= CT.QUESTS then break end
        if c.status ~= "later" or (c.minLevel or 0) <= level + CT.SOON then
            shown = shown + 1
            for _, l in ipairs(self:ChainLines(c, shown <= CT.TRAVEL)) do out[#out + 1] = l end
        end
    end
    if shown == 0 then out[#out + 1] = L["No class quests for you in the next few levels."] end
    out[#out + 1] = L["From your class guides. Travel times are estimates from your flight paths."]
    return out
end

CA:AddPart("quests", function()
    CA.Show("AcademyQuests", L["Class quests ahead"], CT:QuestLines())
end, L["your next class quests: what they need and how to get there"], L["Class quests"])

---------------------------------------------------------------------------
-- 9.0 (9207) Ability rank checklist: ranks your own trainer listed that
-- you don't have, with the level each needs and what that level's training
-- cost when you saw it. Only what your trainer showed counts as supported.
---------------------------------------------------------------------------
-- book = { [level] = { "Name (Rank n)" | "Name" } } (AbilityCenter's
-- trainer book); known = { [lower name] = highest rank (0 for no rank) };
-- costs = { [level] = copper } (TrainingCost's). Rows { name, rank, level,
-- ready, cost } by level then name; nothing for ranks you have. Pure.
function CT.RankChecklist(book, known, level, costs, ahead)
    level = tonumber(level) or 1
    local horizon = level + (ahead or 0)
    local rows = {}
    for lvl, list in pairs(book or {}) do
        lvl = tonumber(lvl)
        if lvl and lvl <= horizon and type(list) == "table" then
            for _, label in ipairs(list) do
                local name, sub = tostring(label):match("^(.-)%s*%((.-)%)$")
                name = name or tostring(label)
                local rank = sub and tonumber(sub:match("(%d+)")) or nil
                local have = known[Lower(name)]
                local missing
                if rank then missing = (have or 0) < rank else missing = have == nil end
                if missing then
                    rows[#rows + 1] = { name = name, rank = rank, level = lvl, ready = lvl <= level,
                        cost = costs and tonumber(costs[lvl]) or nil }
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        if a.name ~= b.name then return a.name < b.name end
        return (a.rank or 0) < (b.rank or 0)
    end)
    return rows
end

function CT:RankLines()
    local AC, TC = E.AbilityCenter, E.TrainingCost
    local book = AC and AC.TrainerBook and AC.TrainerBook() or {}
    if not next(book) then return { L["Open your class trainer once: the ranks it lists are what this checklist goes by."] } end
    local known = {}
    for _, a in ipairs(AC and AC.Known and AC:Known() or {}) do known[Lower(a.name)] = a.rank or 0 end
    local level = CA.Level()
    local rows = CT.RankChecklist(book, known, level, TC and TC.Costs and TC:Costs() or {}, 4)
    local out = { L["Ranks your trainer lists that you don't have yet:"] }
    local lastLevel
    local Money = (E.Accounting and E.Accounting.Money) or function(c) return tostring(c) .. "c" end
    for _, r in ipairs(rows) do
        if r.level ~= lastLevel then
            lastLevel = r.level
            local head = r.ready and (L["Level %d (you can train it now)"]):format(r.level) or (L["Level %d"]):format(r.level)
            if r.cost then head = head .. " - " .. (L["that level's training cost %s when you saw it"]):format(Money(r.cost)) end
            out[#out + 1] = CA.Head(head)
        end
        out[#out + 1] = "  [ ] " .. (r.rank and (L["%s, rank %d"]):format(r.name, r.rank) or r.name)
    end
    if #rows == 0 then out[#out + 1] = L["Nothing: you have every rank your trainer listed up to a few levels ahead."] end
    out[#out + 1] = L["From your own trainer's list; ranks it never showed you aren't counted."]
    return out
end

CA:AddPart("ranks", function()
    CA.Show("AcademyRanks", L["Ranks to train"], CT:RankLines())
end, L["ability ranks your trainer lists that you don't have yet"], L["Ranks to train"])

---------------------------------------------------------------------------
-- 9.0 (9208) Class quest reward cards: each class quest's rewards, linked
-- to the quests before it and whether it's for you.
---------------------------------------------------------------------------
-- c = a chain from CT.ChainsFrom; o = { rewards(q) -> { item ids } or nil,
-- pre(q) -> { quest ids } or nil (nil: the quest isn't in the quest data),
-- done(q), chain(q) -> quests to do first (in order), level }. { id, rewards,
-- chain = { ids }, verified, checks = { { kind, ok, need } }, status }. Pure.
function CT.Card(c, o)
    local card = { id = c.id, status = c.status, rewards = {}, checks = {} }
    local seen = {}
    for _, q in ipairs({ c.id, c.turnin and tonumber(c.turnin.questId) or nil }) do
        for _, id in ipairs(q and o.rewards(q) or {}) do
            if not seen[id] then seen[id] = true; card.rewards[#card.rewards + 1] = id end
        end
    end
    local chain = o.chain and o.chain(c.id) or {}
    card.chain = {}
    for _, q in ipairs(chain) do if q ~= c.id then card.chain[#card.chain + 1] = q end end
    card.verified = o.pre(c.id) ~= nil
    for _, q in ipairs(card.chain) do if o.pre(q) == nil then card.verified = false end end
    local a = c.accept or {}
    local function Add(kind, ok, need) card.checks[#card.checks + 1] = { kind = kind, ok = ok, need = need } end
    if a.class then Add("class", true, a.class) end
    if type(a.race) == "table" then Add("race", true, table.concat(a.race, ", ")) end
    Add("level", (c.minLevel or 1) <= (tonumber(o.level) or 1), c.minLevel or 1)
    if type(c.pre) == "table" and #c.pre > 0 then Add("pre", c.status ~= "blocked", #c.pre) end
    if type(a.excl) == "table" and #a.excl > 0 then Add("excl", nil, #a.excl) end
    return card
end

function CT:CardLines()
    local chains = self:Chains(true)
    if #self:Guides(false) == 0 then return { L["Your class quests come with the Dungeons and classes pack (your class guide)."] } end
    if not E.GuideRewardIndex and E.ReferenceWorld and E.ReferenceWorld.Load and not (InCombatLockdown and InCombatLockdown()) then
        pcall(E.ReferenceWorld.Load, E.ReferenceWorld, "AetherGuide_Rewards")
    end
    local QG = E.QuestGraph
    local look = QG and QG.Look and QG:Look()
    local GL = E.GearLab
    local done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
    -- nil for a quest the quest data doesn't have, so the card can say so.
    local QI = E.QuestIntel
    local pre = function(q)
        if not (QI and QI.Ref and QI.Ref(q)) then return nil end
        return look and look.pre and look.pre(q) or {}
    end
    local out = {}
    for i, c in ipairs(chains) do
        if i > CT.QUESTS then break end
        local card = CT.Card(c, { rewards = function(q) return E.GuideRewardIndex and E.GuideRewardIndex[q] end, pre = pre, done = done,
            chain = function(q) return GL and GL.QuestChain and GL.QuestChain(q, function(x) return pre(x) or {} end, done) or {} end,
            level = CA.Level() })
        local title = E.QuestTitle and E:QuestTitle(c.id) or ("#" .. c.id)
        out[#out + 1] = CA.Head(title)
        if #card.rewards > 0 then
            local names = {}
            for _, id in ipairs(card.rewards) do names[#names + 1] = E:ItemName(id) or ("#" .. id) end
            out[#out + 1] = "  " .. (L["Rewards (listed, not confirmed until the quest shows them): %s."]):format(table.concat(names, ", "))
        else
            out[#out + 1] = "  " .. L["Its rewards aren't in the add-on's data; the class guide's note says what it teaches."]
        end
        if #card.chain > 0 then
            local names = {}
            for _, q in ipairs(card.chain) do names[#names + 1] = E:QuestTitle(q) or ("#" .. q) end
            out[#out + 1] = "  " .. (L["Quests first: %s."]):format(table.concat(names, " > "))
        end
        out[#out + 1] = "  " .. (card.verified and L["The chain is in the quest data."] or L["Part of the chain isn't in the quest data: check it in game."])
        local parts = {}
        for _, ch in ipairs(card.checks) do
            if ch.kind == "level" then parts[#parts + 1] = (ch.ok and "+ " or "x ") .. (L["level %d"]):format(ch.need)
            elseif ch.kind == "pre" then parts[#parts + 1] = (ch.ok and "+ " or "x ") .. L["quests before it"]
            elseif ch.kind == "excl" then parts[#parts + 1] = "! " .. L["it rules out another quest"]
            elseif ch.kind == "class" then parts[#parts + 1] = "+ " .. L["your class"]
            elseif ch.kind == "race" then parts[#parts + 1] = "+ " .. (L["for %s"]):format(ch.need) end
        end
        if #parts > 0 then out[#out + 1] = "  " .. table.concat(parts, ", ") end
    end
    if #out == 0 then out[1] = L["No class quests ahead of you."] end
    return out
end

CA:AddPart("rewards", function()
    CA.Show("AcademyRewards", L["Class quest rewards"], CT:CardLines())
end, L["your class quests' rewards, the quests before them and whether they're for you"], L["Class quest rewards"])

---------------------------------------------------------------------------
-- Dashboard lines
---------------------------------------------------------------------------
CA:AddHomeHook(function()
    local rows, cd = CT:Rows(false)
    if not rows then return nil end
    local level = CA.Level()
    local waiting, nextRow = CT.Split(rows, level)
    if #waiting > 0 then
        local text = (L["At your trainer: %s"]):format(CT.RowText(waiting[1], cd)) .. (#waiting > 1 and (" +" .. (#waiting - 1)) or "")
        return { text = text, click = function() CA:Run("timeline") end,
            tip = function() return L["Ability timeline"], { L["Abilities you can learn now and don't have yet."] } end }
    end
    if nextRow then
        return { text = (L["Next ability: %s at %d"]):format(CT.RowText(nextRow, cd), nextRow.level), click = function() CA:Run("timeline") end,
            tip = function() return L["Ability timeline"], { L["When your class's important abilities come."] } end }
    end
end)

CA:AddHomeHook(function()
    if #CT:Guides(false) == 0 then return nil end
    for _, c in ipairs(CT:Chains(false)) do
        if c.status == "ready" then
            local title = E:QuestTitle(c.id) or ("#" .. c.id)
            return { text = (L["Class quest: %s"]):format(title), click = function() CA:Run("quests") end,
                tip = function() return L["Class quests ahead"], { L["You can take it now. Click for what it needs and how to get there."] } end }
        end
    end
end)
