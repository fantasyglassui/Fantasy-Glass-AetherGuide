-- AetherGuide/QuestJourney.lua
-- 8.1 phase 04, advanced quest completion help, part 3: the bigger picture,
-- and the /ag quest words for the whole phase.
--   * Chain completion (8037): /ag quest chains says how far along each
--     quest chain you're in is, in percent, and what's next. The chains come
--     from the packs, your route, the quest reference and (new) the chain
--     links QuestieDB documents (QuestChains.lua uses them too).
--   * Either-or choices (8038): quests the data documents as ruling each
--     other out now count everywhere conflicts are checked (QuestGraph.lua,
--     so /ag clashes, the line under pickups and the quest card), and when a
--     quest window opens for one, chat says what taking it closes. Optional
--     lead-ins that close once you take the quest they lead to are named
--     too. /ag quest choices lists the choices in your log and ahead.
--   * Missed content (8040): /ag quest missed lists quests you can still
--     take that you left behind: pickups behind you on your route (skipped
--     or missed) and quests from givers in the zones you've passed. Grey
--     ones are marked. /ag quest missed <number> points the arrow there.
-- Home: a "Quest progress" row (order 86): timers, chains, missed quests.
-- Nothing is saved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QM = E.QuestMastery
if not QM then return end

QM.MISSED_SHOW = 10
QM.MISSED_OFF_ROUTE = 6    -- quests from givers near your route shown
QM.CHAINS_SHOW = 8

E:RegisterSetting({
    key = "questChoiceWarning", section = "quests", default = true,
    label = L["Warn before either-or quests"],
    tooltip = L["When a quest window opens for a quest that rules out another one (as the quest data documents), say what taking it closes."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local Title, Done, OnQuest, PlayerLevel = QM.Title, QM.Done, QM.OnQuest, QM.PlayerLevel

---------------------------------------------------------------------------
-- Indexes over the documented facts (built once per data table)
---------------------------------------------------------------------------
local index, indexOf
-- { excl = { [q] = ids }, prev = { [q] = ids }, leads = { [q] = ids } } from
-- questFacts: either-or both ways, chain links back, lead-ins. Pure.
function QM.BuildIndex(facts)
    local out = { excl = {}, prev = {}, leads = {} }
    local function add(t, k, v)
        local list = t[k]
        if not list then list = {}; t[k] = list end
        for _, x in ipairs(list) do if x == v then return end end
        list[#list + 1] = v
    end
    for q, f in pairs(facts or {}) do
        for _, x in ipairs(f.x or {}) do add(out.excl, q, x); add(out.excl, x, q) end
        if f.nx then add(out.prev, f.nx, q) end
        if f.bc then add(out.leads, f.bc, q) end
    end
    for _, t in pairs(out) do for _, list in pairs(t) do table.sort(list) end end
    return out
end

function QM.Index()
    local d = QM.Data()
    local facts = d and d.questFacts
    if not facts then return nil end
    if indexOf ~= facts then index, indexOf = QM.BuildIndex(facts), facts end
    return index
end

-- Quests the data says q rules out (both ways).
function QM.Exclusive(q)
    local ix = QM.Index()
    return ix and ix.excl[tonumber(q) or 0] or {}
end

---------------------------------------------------------------------------
-- 8037 Chain completion
---------------------------------------------------------------------------
-- A chain from the documented links: back while exactly one quest leads to
-- this one, on through the next quest. { quests, fromData } or nil. Pure on
-- facts and ix.
function QM.ChainFromFacts(q, facts, ix, max)
    q = tonumber(q)
    if not (q and facts and ix) then return nil end
    max = max or 40
    local seen, back = { [q] = true }, {}
    local cur = q
    while #back < max do
        local p = ix.prev[cur]
        if not p or #p ~= 1 or seen[p[1]] then break end
        cur = p[1]; seen[cur] = true
        table.insert(back, 1, cur)
    end
    local list = back
    list[#list + 1] = q
    cur = q
    while #list < max do
        local f = facts[cur]
        local nx = f and f.nx
        if not nx or seen[nx] then break end
        seen[nx] = true
        list[#list + 1] = nx
        cur = nx
    end
    if #list < 2 then return nil end
    return { quests = list, fromData = true }
end

function QM:DataChain(q)
    local d = QM.Data()
    return QM.ChainFromFacts(q, d and d.questFacts, QM.Index())
end

-- { done, total, pct, nextQuest, active } for a chain. look = { done(q), onQuest(q) }. Pure.
function QM.ChainProgress(chain, look)
    local done, active, nextQ = 0, nil, nil
    for _, q in ipairs(chain.quests or {}) do
        if look.done(q) then done = done + 1
        else
            if not nextQ then nextQ = q end
            if not active and look.onQuest(q) then active = q end
        end
    end
    local total = #(chain.quests or {})
    return { done = done, total = total, pct = total > 0 and math.floor(done / total * 100 + 0.5) or 0,
             nextQuest = nextQ, active = active }
end

local function ChainFor(q)
    local QC = E.QuestChains
    return QC and QC.ChainFor and QC:ChainFor(q) or QM:DataChain(q)
end

-- The chains you're in: the ones of the quests in your log and the step's,
-- and the packs' chains you've started. { { chain, name, progress } }, most done first.
function QM:Chains()
    local out, seen = {}, {}
    local look = { done = Done, onQuest = OnQuest }
    local function add(chain)
        if not chain or #(chain.quests or {}) < 2 then return end
        local key = chain.quests[1] .. ":" .. #chain.quests
        if seen[key] then return end
        seen[key] = true
        local p = QM.ChainProgress(chain, look)
        if p.done < p.total then
            out[#out + 1] = { chain = chain, name = chain.name or Title(chain.quests[1]), progress = p }
        end
    end
    for _, e in ipairs(QM.LogIds()) do add(ChainFor(e.id)) end
    local QI = E.QuestIntel
    local sq = QI and QI.StepQuest and QI.StepQuest()
    if sq then add(ChainFor(sq)) end
    local RD = E.RouteData
    for _, c in ipairs(RD and RD.chains or {}) do
        local any = false
        for _, q in ipairs(c.quests or {}) do if Done(q) then any = true; break end end
        if any then add(c) end
    end
    table.sort(out, function(a, b)
        if a.progress.pct ~= b.progress.pct then return a.progress.pct > b.progress.pct end
        return a.name < b.name
    end)
    return out
end

function QM.ChainText(c)
    local p = c.progress
    local text = (L["%s: %d of %d quests (%d%%)"]):format(c.name, p.done, p.total, p.pct)
    if p.active then text = text .. ", " .. (L["on %s now"]):format(Title(p.active))
    elseif p.nextQuest then text = text .. ", " .. (L["next: %s"]):format(Title(p.nextQuest)) end
    return text .. "."
end

function QM:SayChains(q)
    if q then
        local chain = ChainFor(q)
        if not chain then return Say((L["%s isn't part of a chain we know."]):format(Title(q))) end
        local p = QM.ChainProgress(chain, { done = Done, onQuest = OnQuest })
        return Say(QM.ChainText({ name = chain.name or Title(chain.quests[1]), progress = p }))
    end
    local list = self:Chains()
    if #list == 0 then return Say(L["You're not part-way through any quest chain we know."]) end
    Say(L["Quest chains you're part-way through:"])
    for i, c in ipairs(list) do
        if i > QM.CHAINS_SHOW then AetherGuide.Out("  " .. (L["... and %d more."]):format(#list - QM.CHAINS_SHOW)); break end
        AetherGuide.Out("  " .. QM.ChainText(c))
    end
    AetherGuide.Out("  " .. L["/ag chain <quest> draws one."])
end

---------------------------------------------------------------------------
-- 8038 Either-or choices
---------------------------------------------------------------------------
-- cands = { quest ids to look at }; look = { excl(q), leads(q) -> lead-ins,
-- bc(q) -> quest it leads to, done(q), onQuest(q) }. Returns { { kind =
-- "either"|"lead", a, b } }: "either": a and b rule each other out, neither
-- taken or done; "lead": a is an optional lead-in to b that closes once you
-- take b. Pure.
function QM.FindChoices(cands, look)
    local out, seen = {}, {}
    local function open(q) return not look.done(q) and not look.onQuest(q) end
    local function key(k, a, b) return k .. ":" .. math.min(a, b) .. ":" .. math.max(a, b) end
    for _, q in ipairs(cands) do
        if not look.done(q) then
            for _, x in ipairs(look.excl(q) or {}) do
                if open(x) and open(q) then
                    local k = key("e", q, x)
                    if not seen[k] then seen[k] = true; out[#out + 1] = { kind = "either", a = q, b = x } end
                end
            end
            local target = look.bc(q)
            if target and open(q) and open(target) then
                local k = key("l", q, target)
                if not seen[k] then seen[k] = true; out[#out + 1] = { kind = "lead", a = q, b = target } end
            end
            for _, lead in ipairs(look.leads(q) or {}) do
                if open(lead) and open(q) then
                    local k = key("l", lead, q)
                    if not seen[k] then seen[k] = true; out[#out + 1] = { kind = "lead", a = lead, b = q } end
                end
            end
        end
    end
    return out
end

function QM.ChoiceText(c)
    if c.kind == "either" then
        return (L["%s and %s rule each other out: you can only ever do one."]):format(Title(c.a), Title(c.b))
    end
    return (L["%s is an optional lead-in to %s: do it first, or it closes once you take %s."]):format(Title(c.a), Title(c.b), Title(c.b))
end

function QM.ChoiceLook()
    local ix = QM.Index() or { excl = {}, leads = {} }
    return {
        excl = function(q) return ix.excl[q] end,
        leads = function(q) return ix.leads[q] end,
        bc = function(q) local f = QM.Facts(q); return f and f.bc end,
        done = Done, onQuest = OnQuest,
    }
end

-- The quests worth checking: your log, the route's pickups ahead, quests near you.
function QM.ChoiceCandidates()
    local out, seen = {}, {}
    local function add(q) q = tonumber(q); if q and not seen[q] then seen[q] = true; out[#out + 1] = q end end
    for _, e in ipairs(QM.LogIds()) do add(e.id) end
    local QX = E.QuestConflicts
    local _, idx, guide = E:GetActiveStep()
    for _, r in ipairs(QX and QX.Ahead and QX.Ahead(guide, idx) or {}) do add(r.quest) end
    local QI = E.QuestIntel
    for _, r in ipairs(QI and QI.Nearby and QI:Nearby(false) or {}) do add(r.quest) end
    return out
end

function QM:SayChoices()
    local list = QM.FindChoices(QM.ChoiceCandidates(), QM.ChoiceLook())
    if #list == 0 then return Say(L["No either-or quests in your log, on your route ahead or near you, that the data documents."]) end
    Say(L["Choices that can't be undone:"])
    for i, c in ipairs(list) do
        if i > 10 then AetherGuide.Out("  " .. (L["... and %d more."]):format(#list - 10)); break end
        AetherGuide.Out(("  %d. %s"):format(i, QM.ChoiceText(c)))
    end
end

-- What chat says when a quest window opens: lines, or empty. Pure on look.
function QM.DetailWarning(q, look)
    local lines = {}
    local open = {}
    for _, x in ipairs(look.excl(q) or {}) do
        if not look.done(x) and not look.onQuest(x) then open[#open + 1] = Title(x) end
    end
    if #open > 0 then
        lines[#lines + 1] = (L["Taking %s rules out %s for good, the quest data says. Pick one."]):format(Title(q), table.concat(open, ", "))
    end
    local leads = {}
    for _, lead in ipairs(look.leads(q) or {}) do
        if not look.done(lead) and not look.onQuest(lead) then leads[#leads + 1] = Title(lead) end
    end
    if #leads > 0 then
        lines[#lines + 1] = (L["Taking %s closes its optional lead-in %s, which you haven't done."]):format(Title(q), table.concat(leads, ", "))
    end
    return lines
end

local detail = AetherGuide:EventFrame("QuestJourney")
AetherGuide.SafeRegister(detail, "QUEST_DETAIL")
detail:SetScript("OnEvent", E:Guard("questJourney", function()
    if not E:GetSetting("questChoiceWarning") then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local q = GetQuestID and tonumber(Plain(GetQuestID()))
    if not q or OnQuest(q) or Done(q) then return end
    QM.Data(true)
    for _, line in ipairs(QM.DetailWarning(q, QM.ChoiceLook())) do Say(E:ColorText("warning", line)) end
end))

---------------------------------------------------------------------------
-- 8040 Missed content
---------------------------------------------------------------------------
-- Pickups behind idx you can still take. look = { applicable(s), skipped(i),
-- done(q), onQuest(q), availability(s) -> "ok"|..., closed(q) -> bool,
-- grey(level), questLevel(q), zoneOf(map) }. Rows { quest, idx, map,
-- level, skipped, optional, grey }. Pure.
function QM.MissedOnRoute(guide, idx, look)
    local out, seen = {}, {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not idx then return out end
    for i = 1, math.min(idx - 1, #guide.steps) do
        local s = guide.steps[i]
        local q = type(s) == "table" and s.action == "ACCEPT" and tonumber(s.questId)
        if q and not seen[q] and look.applicable(s) and not look.done(q) and not look.onQuest(q)
            and look.availability(s) == "ok" and not look.closed(q) then
            seen[q] = true
            local lvl = look.questLevel(q)
            out[#out + 1] = { quest = q, idx = i, map = s.zoneMapId, level = lvl, skipped = look.skipped(i) or nil,
                optional = s.optional and true or nil, grey = lvl and look.grey(lvl) or false, x = s.x, y = s.y }
        end
    end
    table.sort(out, function(a, b)
        if a.grey ~= b.grey then return not a.grey end
        return a.idx > b.idx
    end)
    return out
end

-- Quests from givers on maps the route visited before idx, open to you and
-- not on the route. index: the quest giver index (QuestIntel), ctx: its
-- context; onRoute = { [q] = true }; grey(level). Pure on its inputs.
function QM.MissedNearRoute(guide, idx, qindex, ctx, onRoute, grey, max)
    local out = {}
    if not (qindex and qindex.byMap and type(guide) == "table" and type(guide.steps) == "table" and idx) then return out end
    local maps, order = {}, {}
    for i = math.min(idx - 1, #guide.steps), 1, -1 do
        local m = tonumber(guide.steps[i].zoneMapId)
        if m and not maps[m] then maps[m] = true; order[#order + 1] = m end
    end
    local QI = E.QuestIntel
    local seen = {}
    for _, m in ipairs(order) do
        for _, g in ipairs(qindex.byMap[m] or {}) do
            local side = g.side
            if type(side) == "string" and ctx.side and side:find(ctx.side, 1, true) then
                for _, q in ipairs(g.quests or {}) do
                    q = tonumber(q)
                    if q and not seen[q] and not onRoute[q] then
                        seen[q] = true
                        local ok, lvl = QI.Available(q, ctx)
                        if ok and lvl and lvl <= ctx.level and not grey(lvl) and not (ctx.closed and ctx.closed(q)) then
                            out[#out + 1] = { quest = q, npc = g.npc, map = m, x = g.x, y = g.y, level = lvl, offRoute = true }
                        end
                    end
                end
            end
        end
        if #out >= (max or QM.MISSED_OFF_ROUTE) then break end
    end
    table.sort(out, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        return a.quest < b.quest
    end)
    for i = #out, (max or QM.MISSED_OFF_ROUTE) + 1, -1 do out[i] = nil end
    return out
end

-- Closed for good by an either-or quest you did or took (documented or the packs').
local function Closed(q)
    for _, x in ipairs(QM.Exclusive(q)) do if Done(x) or OnQuest(x) then return true end end
    local QG = E.QuestGraph
    for _, x in ipairs(QG and QG.RulesOut and QG:RulesOut(q) or {}) do if Done(x) or OnQuest(x) then return true end end
    return false
end
QM.Closed = Closed

function QM:Missed(routeOnly)
    local _, idx, guide = E:GetActiveStep()
    local Tidy = E.QuestLogTidy
    local function grey(lvl) return Tidy and Tidy.IsGrey and Tidy:IsGrey(lvl) or false end
    local rows = QM.MissedOnRoute(guide, idx, {
        applicable = function(s) return E:IsStepApplicable(s) end,
        skipped = function(i) return E:IsStepSkipped(guide.id, i) end,
        done = Done, onQuest = OnQuest,
        availability = function(s) return E:QuestAvailability(s, guide) end,
        closed = Closed, grey = grey, questLevel = function(q) return E:QuestLevel(q) end,
    })
    local QI = E.QuestIntel
    local more, loading = {}, false
    if routeOnly then return rows, more, false end
    if QI and QI.Ready and QI:Ready(true) then
        local ctx = QI.Context()
        ctx.closed = Closed
        more = QM.MissedNearRoute(guide, idx, QI.index, ctx, QI.RouteQuests(guide), grey)
    elseif QI and not QI.noData then
        loading = true
    end
    return rows, more, loading
end

local function RowWhere(r)
    if r.map and r.x and r.y then return (L["%s (%.0f, %.0f)"]):format(QM.MapName(r.map), r.x, r.y) end
    return r.map and QM.MapName(r.map) or nil
end

function QM.MissedText(r)
    local bits = {}
    if r.level then bits[#bits + 1] = (L["level %d"]):format(r.level) end
    local where = RowWhere(r)
    if where then bits[#bits + 1] = where end
    if r.skipped then bits[#bits + 1] = L["you skipped it"] end
    if r.optional then bits[#bits + 1] = L["optional"] end
    if r.grey then bits[#bits + 1] = L["grey: little experience now"] end
    if r.offRoute then bits[#bits + 1] = L["not on your route"] end
    if r.idx then bits[#bits + 1] = (L["step %d"]):format(r.idx) end
    return Title(r.quest) .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
end

QM.lastMissed = nil
function QM:SayMissed(pick)
    local rows, more, loading = self:Missed()
    local all = {}
    for i, r in ipairs(rows) do if i <= QM.MISSED_SHOW then all[#all + 1] = r end end
    for _, r in ipairs(more) do all[#all + 1] = r end
    if pick then
        local list = self.lastMissed or all
        local r = list[pick]
        if not r then return Say(L["No missed quest with that number."]) end
        local x, y = r.x, r.y
        if r.map and x and y then
            local QI = E.QuestIntel
            if QI and QI.Arrow then QI.Arrow(r.map, x, y) end
            return Say((L["The arrow points to where you take %s."]):format(Title(r.quest)))
        end
        return Say(L["We don't know where that quest is given."])
    end
    self.lastMissed = all
    if #all == 0 then
        Say(loading and L["Reading the quest giver data. Ask again in a moment."]
            or L["Nothing left behind that you can still take, that we know of."])
        return
    end
    Say(L["Quests you left behind and can still take:"])
    for i, r in ipairs(all) do AetherGuide.Out(("  %d. %s"):format(i, QM.MissedText(r))) end
    if #rows > QM.MISSED_SHOW then AetherGuide.Out("  " .. (L["... and %d more on your route."]):format(#rows - QM.MISSED_SHOW)) end
    if loading then AetherGuide.Out("  " .. L["Reading the quest giver data: ask again for quests near your route."]) end
    AetherGuide.Out("  " .. L["/ag quest missed <number> points the arrow there."])
end

E:RegisterOpportunitySource("questMissed", function()
    local ok, rows = pcall(function() return (QM:Missed(true)) end)
    local out = {}
    for _, r in ipairs(ok and rows or {}) do
        if #out >= 3 then break end
        if not r.grey then
            out[#out + 1] = { id = "questMissed:" .. r.quest, kind = "quest",
                title = (L["Go back for %s"]):format(Title(r.quest)),
                why = r.skipped and L["You skipped it, and you can still take it."] or L["Your route passed it, and you can still take it."],
                minutes = 10, difficulty = 1, reward = 0.4, relevance = 0.35, verified = true,
                command = "/ag quest missed" }
        end
    end
    return out
end)

---------------------------------------------------------------------------
-- The /ag quest words
---------------------------------------------------------------------------
local QK = E.QuestKnowledge

-- The quest a word is about: the one named, or the step's. rest may end in a flag word.
local function QuestArg(rest, flag)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local on = false
    if flag then
        local low = rest:lower()
        if low == flag then rest, on = "", true
        elseif low:sub(-(#flag + 1)) == " " .. flag then rest, on = (rest:sub(1, -(#flag + 2)):gsub("%s+$", "")), true end
    end
    local QI = E.QuestIntel
    if rest == "" then return QI and QI.StepQuest and QI.StepQuest(), on, true end
    return QI and QI.FindQuest(rest), on, false
end
QM.QuestArg = QuestArg

local function Need(q, word)
    if q then return true end
    Say((L["Name a quest: /ag quest %s <quest name or id>."]):format(word))
    return false
end

if QK and QK.AddSub then
    QK:AddSub("explain", function(rest)
        local q = QuestArg(rest)
        if Need(q, "explain") then QM:SayExplain(q) end
    end, L["each requirement and objective of a quest, explained"])
    QK:AddSub("items", function(rest)
        local q, go, empty = QuestArg(rest, "go")
        if empty and not q then
            local any = false
            for _, e in ipairs(QM.LogIds()) do
                if #QM.NeededItems(QM.Facts(e.id)) > 0 then any = true; QM:SayItems(e.id) end
            end
            if not any then Say(L["No quest in your log asks for items that we know of."]) end
            return
        end
        if Need(q, "items") then QM:SayItems(q, go) end
    end, L["where the items a quest needs come from (add go for the arrow)"])
    QK:AddSub("left", function(rest)
        local q, _, empty = QuestArg(rest)
        QM:SayLeft(not empty and q or nil)
    end, L["how much of your quests is done, and about how long the rest may take"])
    QK:AddSub("timed", function() QM:SayTimed() end, L["whether there's time to finish your timed quests"])
    QK:AddSub("escort", function(rest)
        if tostring(rest or ""):lower():match("^%s*coverage%s*$") then return QM:SayEscortCoverage() end
        -- 9.0 (9215): "short", "full" or "hardcore" first picks the briefing.
        local variant
        local w, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        w = (w or ""):lower()
        if w == "short" or w == "full" or w == "hardcore" then variant, rest = w, more end
        local q, _, empty = QuestArg(rest)
        QM:SayEscort(not empty and q or nil, variant)
    end, L["getting ready for an escort: who, where, the path and what's around"])
    QK:AddSub("group", function(rest)
        local q = QuestArg(rest)
        if Need(q, "group") then QM:SayGroup(q) end
    end, L["whether your group is ready for a group quest"])
    QK:AddSub("elite", function(rest)
        local q = QuestArg(rest)
        if Need(q, "elite") then QM:SayElite(q) end
    end, L["what to do instead when a quest is too hard"])
    QK:AddSub("chains", function(rest)
        local q, _, empty = QuestArg(rest)
        QM:SayChains(not empty and q or nil)
    end, L["how far along your quest chains you are"])
    QK:AddSub("choices", function() QM:SayChoices() end, L["either-or quests that can't be undone"])
    QK:AddSub("missed", function(rest)
        QM:SayMissed(tonumber(tostring(rest or ""):match("^%s*(%d+)%s*$")))
    end, L["quests you left behind and can still take"])
end

---------------------------------------------------------------------------
-- Home: Quest progress (order 86)
---------------------------------------------------------------------------
function QM.HomeItems()
    local out = {}
    for _, t in ipairs(QM.Timers()) do
        local c = QM:TimedCached(t)
        out[#out + 1] = { text = (L["%s: %s left"]):format(Title(t.id), QM.FormatTime(t.left)),
            tip = function() return Title(t.id), { QM.TimedText(c) } end,
            click = function() QM:SayTimed() end }
    end
    for i, c in ipairs(QM:Chains()) do
        if i > 3 then break end
        out[#out + 1] = { text = ("%s %d%%"):format(c.name, c.progress.pct),
            tip = function() return c.name, { QM.ChainText(c) } end,
            click = function() local QC = E.QuestChains; if QC and QC.Show then QC:Show(c.chain.quests[1]) end end }
    end
    local _, idx, guide = E:GetActiveStep()
    if guide then
        local ok, rows = pcall(function() return (QM:Missed(true)) end)
        local n = 0
        for _, r in ipairs(ok and rows or {}) do if not r.grey then n = n + 1 end end
        if n > 0 then
            out[#out + 1] = { text = (L["%d quests left behind"]):format(n),
                tip = function() return L["Quests left behind"], { L["Pickups behind you on your route that you can still take."] } end,
                click = function() QM:SayMissed() end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "questProgress", order = 86, head = L["Quest progress"], items = function() return QM.HomeItems() end })
end
