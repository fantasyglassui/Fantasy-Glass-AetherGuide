-- AetherGuide/QuestKnowledge.lua
-- Quest knowledge center (7.0, 7020): everything the add-on knows about a
-- quest in one place: what it needs, its objectives, its rewards (items,
-- experience, reputation), where it's given and done, the quests it links
-- to, what it clashes with and how to get it back. It gathers what the
-- quest features already work out (/ag links, /ag story, /ag questrewards,
-- the quest map, conflicts, XP and reputation forecasts, recovery); it
-- keeps nothing of its own.
--   /ag quest <name or id>   the whole card in chat (no name: the step's quest)
-- It's also the "quest" knowledge provider (Ascension.lua): universal
-- search and the Knowledge Center find quests by name or id through it.
-- And the quests you can take nearby (the quest radar) are offered to the
-- Adventure Director, ranked with everything else.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QK = {}
E.QuestKnowledge = QK

QK.MAX_SCAN = 6000   -- quest names one search looks through

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false end

---------------------------------------------------------------------------
-- Search (pure on names)
---------------------------------------------------------------------------

-- names = { [id] = "name" }; query lower-case. Returns { { id, title, score } },
-- best first, at most limit. Pure.
function QK.Match(names, query, limit, maxScan)
    query = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local out = {}
    if query == "" then return out end
    local id = tonumber(query:match("^#?(%d+)$"))
    if id and names[id] then out[1] = { id = id, title = names[id], score = 1 } end
    local n = 0
    for q, name in pairs(names) do
        n = n + 1
        if n > (maxScan or QK.MAX_SCAN) then break end
        if type(name) == "string" and q ~= id then
            local low = name:lower()
            local score = (low == query and 0.95) or (low:sub(1, #query) == query and 0.8)
                or (low:find(query, 1, true) and 0.5) or nil
            if score then out[#out + 1] = { id = q, title = name, score = score } end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    for i = #out, (limit or 20) + 1, -1 do out[i] = nil end
    return out
end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------
local function Objectives(q)
    local out = {}
    if not OnQuest(q) then return out end
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, q)
        for _, o in ipairs(ok and type(list) == "table" and list or {}) do
            local text = Plain(o.text)
            if type(text) == "string" and text ~= "" then
                out[#out + 1] = text .. (Plain(o.finished) and (" (" .. L["done"] .. ")") or "")
            end
        end
    end
    if #out == 0 and GetQuestLogIndexByID and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
        local idx = tonumber(Plain(GetQuestLogIndexByID(q)))
        if idx and idx > 0 then
            for i = 1, tonumber(Plain(GetNumQuestLeaderBoards(idx))) or 0 do
                local text, _, finished = GetQuestLogLeaderBoard(i, idx)
                text = Plain(text)
                if type(text) == "string" then out[#out + 1] = text .. (Plain(finished) and (" (" .. L["done"] .. ")") or "") end
            end
        end
    end
    return out
end

local function Section(lines, head, list)
    if #list == 0 then return end
    lines[#lines + 1] = head
    for _, t in ipairs(list) do lines[#lines + 1] = "  " .. t end
end

-- Everything about a quest: { lines }.
function QK:Lines(q)
    q = tonumber(q)
    if not q then return {} end
    local lines = {}
    local QI, QF, QS, QX, QXP, QRp, RC, QC, QFl = E.QuestIntel, E.QuestForecast, E.QuestStories, E.QuestConflicts,
        E.QuestXP, E.QuestRep, E.QuestRewardChains, E.QuestCombos, E.QuestFailure

    -- What it is and what it needs (/ag links).
    local links = QI and QI.LinkLines and QI:LinkLines(q) or {}
    if #links == 0 then links = { Title(q) } end
    lines[#lines + 1] = E:ColorText("accent", links[1])
    local req = {}
    for i = 2, #links do req[#req + 1] = links[i] end
    local QG = E.QuestGraph
    local graph = QG and QG:For(q)
    local need = graph and QG.NeedText(graph.byId[q])
    if need then req[#req + 1] = (L["It %s."]):format(need) end
    Section(lines, L["Requirements and links:"], req)

    -- Objectives: your quest log, or the text kept from the quest giver.
    local obj = Objectives(q)
    if #obj == 0 and QS and QS.Text and (QS:Taken(q) or E:GetSetting("storySpoilers")) then
        local t = QS:Text(q)
        if t and t.o then obj[1] = QS.Summary(t.o, "short") end
    end
    Section(lines, L["Objectives:"], obj)

    -- Rewards: items, experience, reputation.
    local rew = {}
    local f = QF and QF.Forecast and QF:Forecast(q)
    if f then
        for _, j in ipairs(f.choices) do if #rew < 4 then rew[#rew + 1] = QF.Text(j) end end
        for _, j in ipairs(f.items) do if #rew < 6 then rew[#rew + 1] = QF.Text(j) end end
        if not f.exact and #rew > 0 then rew[#rew] = rew[#rew] .. " " .. L["(from our data, may differ)"] end
        if (f.money or 0) > 0 and E.Guidance and E.Guidance.Money then rew[#rew + 1] = (L["Money: %s"]):format(E.Guidance.Money(f.money)) end
    end
    local xp = QXP and QXP.Line and QXP:Line(q)
    if xp then rew[#rew + 1] = xp end
    for _, r in ipairs(QRp and QRp.Lines and QRp:Lines(q) or {}) do rew[#rew + 1] = (L["Reputation: %s."]):format(r) end
    for _, r in ipairs(RC and RC.Through and RC:Through(q) or {}) do rew[#rew + 1] = (L["Leads on: %s"]):format(r) end
    Section(lines, L["Rewards:"], rew)

    -- Where: the quest giver, your route, the objectives' places.
    local where = {}
    if QI and QI.index then
        local here = QI.Here and QI.Here()
        for i, g in ipairs(QI:Givers(q, here)) do
            if i > 2 then break end
            if g.map then where[#where + 1] = (L["Given by %s in %s (%.0f, %.0f)."]):format(g.name, QI.MapName(g.map), g.x, g.y)
            else where[#where + 1] = (L["Given by %s."]):format(g.name) end
        end
    elseif QI and QI.Ready then
        QI:Ready(true)
        where[#where + 1] = L["Reading the quest giver data. Ask again in a moment for who gives it."]
    end
    local _, ti = E:GetRouteQuestStep(q, "TURNIN")
    if ti then where[#where + 1] = (L["Your route hands it in at step %d."]):format(ti) end
    if QC and QC.Places then
        local seen = 0
        for _, p in ipairs(QC:Places(q, E:GetActiveGuide())) do
            if seen >= 2 then break end
            seen = seen + 1
            where[#where + 1] = (L["Objectives in %s (%.0f, %.0f)."]):format(QI and QI.MapName(p.m) or tostring(p.m), p.x, p.y)
        end
    end
    Section(lines, L["Where:"], where)

    -- Related: quests to do with it, conflicts, failure and recovery.
    local rel = {}
    if QC and QC.Combos and OnQuest(q) then
        for _, g in ipairs(QC:Combos()) do
            local has, others = false, {}
            for _, id in ipairs(g.quests) do if id == q then has = true else others[#others + 1] = Title(id) end end
            if has and #others > 0 then rel[#rel + 1] = (L["Do with: %s."]):format(table.concat(others, ", ")); break end
        end
    end
    for _, t in ipairs(QX and QX.About and QX:About(q) or {}) do rel[#rel + 1] = t end
    if QFl and QFl.told and QFl.told[q] then rel[#rel + 1] = L["It failed: /ag recover failed says how to take it again."] end
    if QS and QS.Story and QS:Taken(q) and E:GetSetting("questStories") then rel[#rel + 1] = (L["/ag story %d tells its story."]):format(q) end
    rel[#rel + 1] = (L["/ag chain graph %d maps the quests it links to."]):format(q)
    if QK.subs and QK.subs.explain then rel[#rel + 1] = (L["/ag quest explain %d goes through each objective; /ag quest help lists more."]):format(q) end
    Section(lines, L["More:"], rel)
    return lines
end

function QK:Say(q)
    for i, line in ipairs(self:Lines(q)) do
        if i == 1 then Say(line) else AetherGuide.Out("  " .. line) end
    end
end

---------------------------------------------------------------------------
-- The "quest" knowledge provider
---------------------------------------------------------------------------
local function Names()
    if E.QuestTitle then E:QuestTitle(1) end -- loads the shipped names
    return E.questNames or {}
end

local function StateWord(q)
    if Done(q) then return L["done"] end
    if OnQuest(q) then return L["in your quest log"] end
    return L["not done"]
end

QK.provider = {
    search = function(query, limit)
        local names = Names()
        -- Your quest log's titles count too (in your language).
        local Tidy = E.QuestLogTidy
        local extra
        for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
            local q = tonumber(Plain(e.questID))
            if q and not names[q] and type(e.title) == "string" then extra = extra or {}; extra[q] = e.title end
        end
        if extra then
            local merged = {}
            for k, v in pairs(names) do merged[k] = v end
            for k, v in pairs(extra) do merged[k] = v end
            names = merged
        end
        local out = {}
        for _, m in ipairs(QK.Match(names, query, limit)) do
            local lvl = E:QuestLevel(m.id)
            out[#out + 1] = { kind = "quest", id = m.id, title = m.title, score = m.score,
                detail = (lvl and ((L["level %d"]):format(lvl) .. ", ") or "") .. StateWord(m.id),
                command = "/ag quest " .. m.id }
        end
        return out
    end,
    inspect = function(id) return QK:Lines(id) end,
}
E:RegisterKnowledgeProvider("quest", QK.provider)

-- 8.1: words after /ag quest (QuestObjectives.lua, QuestPrep.lua,
-- QuestJourney.lua): /ag quest <word> [quest]. A quest whose whole name is
-- what you typed still wins ("/ag quest items of power").
QK.subs, QK.subOrder = {}, {}
function QK:AddSub(word, fn, help)
    word = tostring(word):lower()
    if not self.subs[word] then self.subOrder[#self.subOrder + 1] = word end
    self.subs[word] = { fn = fn, help = help }
end

-- Is text exactly a known quest's name? Pure on names.
function QK.ExactName(names, text)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    for _, name in pairs(names) do
        if type(name) == "string" and name:lower() == text then return true end
    end
    return false
end

function QK:SayWords()
    Say(L["/ag quest <quest> shows everything about a quest. Words to add:"])
    for _, w in ipairs(self.subOrder) do AetherGuide.Out(("  /ag quest %s: %s"):format(w, tostring(self.subs[w].help or ""))) end
end

E:RegisterSlash("quest", function(rest)
    rest = tostring(rest or "")
    local word, after = rest:match("^%s*(%S+)%s*(.-)%s*$")
    word = word and word:lower()
    if word == "help" and after == "" then return QK:SayWords() end
    local sub = word and QK.subs[word]
    if sub and not QK.ExactName(Names(), rest) then
        if E.QuestMastery and E.QuestMastery.Data then E.QuestMastery.Data(true) end
        return sub.fn(after)
    end
    local QI = E.QuestIntel
    local q = rest:match("%S") and QI and QI.FindQuest(rest) or (not rest:match("%S") and QI and QI.StepQuest())
    if not q then
        if not rest:match("%S") then return Say(L["Name a quest: /ag quest <quest name or id>."]) end
        return Say((L["No quest called %s that we know of."]):format(rest))
    end
    QK:Say(q)
    local others = QK.Match(Names(), rest, 4)
    local alt = {}
    for _, m in ipairs(others) do if m.id ~= q then alt[#alt + 1] = ("%s (%d)"):format(m.title, m.id) end end
    if #alt > 0 and not tonumber(rest:match("^%s*#?(%d+)%s*$")) then Say((L["Also called that: %s."]):format(table.concat(alt, ", "))) end
end, L["everything about a quest: needs, objectives, rewards, where, links and conflicts"])

---------------------------------------------------------------------------
-- Quests you can take nearby, for the Adventure Director
---------------------------------------------------------------------------
E:RegisterOpportunitySource("questRadar", function(ctx)
    if not E:GetSetting("questRadar") then return {} end
    local QI = E.QuestIntel
    local rows = QI and QI.Nearby and QI:Nearby(true)
    if not rows then return {} end
    local _, idx, guide = E:GetActiveStep()
    local used = QI.RouteQuests(guide)
    local QF, QXP = E.QuestForecast, E.QuestXP
    local out = {}
    for i, r in ipairs(rows) do
        if i > 8 then break end
        local upgrade = QF and QF.UpgradeSlot and QF:UpgradeSlot(r.quest)
        local opens = #QI:Opens(r.quest)
        local xp = QXP and QXP.ForQuest and QXP:ForQuest(r.quest)
        local reward = 0.35 + (upgrade and 0.35 or 0) + math.min(0.2, opens * 0.1) + (xp and 0.1 or 0)
        local why = { (L["%d yards away"]):format(math.floor((r.yards or 0) + 0.5)) }
        if upgrade then why[#why + 1] = (L["its reward is an upgrade for your %s"]):format(upgrade) end
        if opens > 0 then why[#why + 1] = (L["opens %d quests"]):format(opens) end
        if not used[r.quest] then why[#why + 1] = L["not on your route"] end
        out[#out + 1] = {
            id = "questRadar:" .. r.quest, kind = "quest",
            title = (L["Take %s"]):format(Title(r.quest)),
            why = table.concat(why, ", "),
            minutes = 2 + (r.yards or 0) / 7 / 60, difficulty = 1,
            reward = math.min(1, reward), relevance = used[r.quest] and 0.8 or 0.5,
            verified = true, command = "/ag radar " .. i,
        }
    end
    return out
end)
