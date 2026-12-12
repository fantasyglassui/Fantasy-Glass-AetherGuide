-- AetherGuide/GroupPlans.lua
-- 8.3 phase 12, group and social adventure tools, part 2: planning with
-- your group, over GroupAdventure.lua's channel (all off until turned on).
--   * Shared objectives (8111): /ag groupsync objectives add <quest> picks
--     a quest to share (at most GP.MAX_QUESTS); its state and objective
--     counts (numbers only, never the quest's text) go to your group when
--     "Share your chosen quests" is on. /ag groupsync objectives shows
--     yours and the group's.
--   * Party quest compatibility (8112): /ag groupsync quests [quest] asks
--     the group about a quest and compares what everyone voluntarily
--     shared: who has it, who's done it, who can take it and, when not,
--     why (level, an earlier quest, the other faction), worked out by each
--     player's own add-on from their own game.
--   * Group adventure planner (8113): /ag groupsync plan suggests what suits
--     everyone: quests you can all do together, dungeons inside everyone's
--     level range, collection goals you share, materials one of you holds
--     for another, the route you're on together, and who still has
--     preparing to do.
--   * Party preparation overview (8114): built in 7.0 (DungeonPrep.lua,
--     /ag groupsync prep, its own switch); /ag groupsync ready shows it here
--     and the planner and home use it.
--   * Group collection expeditions (8117): your mount and pet goals
--     (/ag collect goal) when "Share collection goals" is on; /ag groupsync
--     collect lists the goals two or more of you share and /ag groupsync
--     collect route plans them as one trip (/ag trip).
--   * Party profession coordination (8118): /ag groupsync materials add
--     <item> [count] (or "plans" for what your crafting plans still want)
--     picks materials to share; the group sees what you need and what of it
--     they hold (counted on their side, never sent).
--   * Adventure mentor mode (8119): /ag mentor tips, for the experienced
--     player: for each player sharing their step with you (mentor mode or
--     leveling together), what they're on and how you can help.
-- Home: "Your group" (order 97) when you're in a group.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.GroupAdventure then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local GA = E.GroupAdventure
local Comms = E.Comms

local GP = {}
E.GroupPlans = GP

GP.MAX_QUESTS = 8
GP.MAX_OBJ = 6
GP.MAX_ASKED = 8
GP.MAX_ANSWERS = 16
GP.MAX_MATS = 15
GP.MAX_GOALS = 20
GP.MAX_COUNT = 9999
GP.HOME = 97

local function Say(text) E:Print(text) end
local function Plain(v) return E.Plain(v) end
local function Title(q) return E:QuestTitle(q) or (L["quest %d"]):format(tonumber(q) or 0) end

-- Your picks, kept per character: { quests = { qid }, mats = { { id, n } } }.
function GP.Store()
    if type(AetherGuideCharDB) ~= "table" then return { quests = {}, mats = {} } end
    local s = AetherGuideCharDB.groupAdventure
    if type(s) ~= "table" then s = {}; AetherGuideCharDB.groupAdventure = s end
    if type(s.quests) ~= "table" then s.quests = {} end
    if type(s.mats) ~= "table" then s.mats = {} end
    while #s.quests > GP.MAX_QUESTS do table.remove(s.quests, 1) end
    while #s.mats > GP.MAX_MATS do table.remove(s.mats, 1) end
    return s
end

---------------------------------------------------------------------------
-- Quests: states and what each player can take (pure on ctx)
---------------------------------------------------------------------------
-- state: 0 not taken, 1 in the log, 2 ready to hand in, 3 done.
-- elig:  0 not known, 1 can take it, 2 needs a higher level, 3 needs an
--        earlier quest, 4 not for them (the other faction).
function GP.Eligible(q, ctx)
    local QI = E.QuestIntel
    local ref = QI and QI.Ref and QI.Ref(q, ctx.ref) or nil
    if ref and ref.side and ctx.side and ref.side ~= ctx.side then return 4 end
    local lvl, min = ctx.questLevel(q)
    min = min or (ref and ref.level)
    if min and min > (ctx.level or 0) then return 2 end
    for _, p in ipairs(ref and ref.pre or {}) do
        if not ctx.done(p) then return 3 end
    end
    if not lvl and not min and not ref then return 0 end
    return 1
end

-- { q, s, e, objs = { { h, n } } }. objectives: include the counts.
function GP.Record(q, ctx, objectives)
    local rec = { q = q, s = 0, e = 0 }
    if ctx.done(q) then rec.s = 3
    elseif ctx.onQuest(q) then rec.s = ctx.ready(q) and 2 or 1
    else rec.e = GP.Eligible(q, ctx) end
    if objectives and rec.s == 1 then
        local objs = {}
        for _, o in ipairs(ctx.objectives(q) or {}) do
            if #objs >= GP.MAX_OBJ then break end
            local h, n = tonumber(o.have), tonumber(o.need)
            if not (h and n) then h, n = o.done and 1 or 0, 1 end
            objs[#objs + 1] = { h = math.max(0, math.min(GP.MAX_COUNT, math.floor(h))), n = math.max(0, math.min(GP.MAX_COUNT, math.floor(n))) }
        end
        if #objs > 0 then rec.objs = objs end
    end
    return rec
end

local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) == true or false end
local function Done(q)
    if E.IsQuestDone and E:IsQuestDone(q) then return true end
    return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and Plain(C_QuestLog.IsQuestFlaggedCompleted(q)) == true or false
end
local function Ready(q)
    if C_QuestLog and C_QuestLog.ReadyForTurnIn then return Plain(C_QuestLog.ReadyForTurnIn(q)) == true end
    return false
end
local function Objectives(q)
    local QM = E.QuestMastery
    if QM and QM.LogObjectives then return QM.LogObjectives(q) end
    local out = {}
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, q)
        for _, o in ipairs(ok and type(list) == "table" and list or {}) do
            out[#out + 1] = { have = tonumber(Plain(o.numFulfilled)), need = tonumber(Plain(o.numRequired)), done = Plain(o.finished) and true or false }
        end
    end
    return out
end
local function MyLevel() return tonumber(UnitLevel and Plain(UnitLevel("player"))) or 0 end
local function MySide()
    local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

function GP.Ctx()
    return { level = MyLevel(), side = MySide(), done = Done, onQuest = OnQuest, ready = Ready, objectives = Objectives,
        questLevel = function(q) return E:QuestLevel(q) end }
end

-- "q:s:e[:h/n;h/n]" records, comma separated, as many as fit in max. Pure.
function GP.EncodeQuests(recs, max)
    local parts, len = {}, 0
    for _, r in ipairs(recs or {}) do
        local text = ("%d:%d:%d"):format(r.q, r.s or 0, r.e or 0)
        if r.objs and #r.objs > 0 then
            local o = {}
            for i = 1, math.min(#r.objs, GP.MAX_OBJ) do o[#o + 1] = ("%d/%d"):format(r.objs[i].h, r.objs[i].n) end
            text = text .. ":" .. table.concat(o, ";")
        end
        local add = #text + (#parts > 0 and 1 or 0)
        if len + add > (max or 230) or #parts >= GP.MAX_ANSWERS then break end
        parts[#parts + 1] = text
        len = len + add
    end
    return table.concat(parts, ",")
end

-- { [q] = rec } or nil when anything in it is malformed. Pure.
function GP.DecodeQuests(body, maxRecords)
    local out, n = {}, 0
    if body == "" then return out end
    if #body > 240 then return nil end
    for rec in (body .. ","):gmatch("([^,]*),") do
        local q, s, e, rest = rec:match("^(%d+):(%d):(%d)(.*)$")
        q, s, e = Comms.QuestId(q), tonumber(s), tonumber(e)
        if not q or not s or s > 3 or not e or e > 4 or out[q] then return nil end
        local r = { q = q, s = s, e = e }
        if rest ~= "" then
            local list = rest:match("^:([%d/;]+)$")
            if not list then return nil end
            r.objs = {}
            for item in (list .. ";"):gmatch("([^;]*);") do
                local h, nn = item:match("^(%d+)/(%d+)$")
                h, nn = tonumber(h), tonumber(nn)
                if not h or not nn or h > GP.MAX_COUNT or nn > GP.MAX_COUNT or #r.objs >= GP.MAX_OBJ then return nil end
                r.objs[#r.objs + 1] = { h = h, n = nn }
            end
        end
        n = n + 1
        if n > (maxRecords or GP.MAX_ANSWERS) then return nil end
        out[q] = r
    end
    return out
end

-- "12,34" -> { 12, 34 } or nil. Pure.
function GP.DecodeQuestList(body)
    local out, seen = {}, {}
    if not tostring(body or ""):match("^[%d,]+$") then return nil end
    for q in body:gmatch("[^,]+") do
        q = Comms.QuestId(q)
        if not q then return nil end
        if not seen[q] then seen[q] = true; out[#out + 1] = q end
        if #out > GP.MAX_ASKED then return nil end
    end
    return out
end

---------------------------------------------------------------------------
-- 8111 Shared objectives
---------------------------------------------------------------------------
GP.asked = {}   -- quests asked about this session (8112), newest last

function GP:MyRecords(list, objectives)
    local ctx = GP.Ctx()
    local out = {}
    for _, q in ipairs(list or {}) do out[#out + 1] = GP.Record(q, ctx, objectives) end
    return out
end

function GP:SendQuests(force)
    if not GA.Feature("quests") then return false end
    return GA:Send("O", GP.EncodeQuests(self:MyRecords(GP.Store().quests, true), GA.MAX_BODY.O), force)
end

-- Add (or remove) a quest to share. Returns true added, false removed, nil full.
function GP:ToggleQuest(q, remove)
    local list = GP.Store().quests
    for i, v in ipairs(list) do
        if v == q then
            if remove ~= false then table.remove(list, i); return false end
            return true
        end
    end
    if remove == true then return false end
    if #list >= GP.MAX_QUESTS then return nil end
    list[#list + 1] = q
    return true
end

GA:Handle("O", function(body, m)
    local recs = GP.DecodeQuests(body, GP.MAX_QUESTS)
    if not recs then return false end
    if GA.Feature("quests") then m.shared = recs end
    return true
end)

GA:Handle("Q", function(body)
    local list = GP.DecodeQuestList(body)
    if not list then return false end
    if GA.Feature("quests") then
        GA:Send("R", GP.EncodeQuests(GP:MyRecords(list, true), GA.MAX_BODY.R), true)
    end
    return true
end)

GA:Handle("R", function(body, m)
    local recs = GP.DecodeQuests(body, GP.MAX_ASKED)
    if not recs then return false end
    if not GA.Feature("quests") then return true end
    m.answers = m.answers or {}
    for q, r in pairs(recs) do m.answers[q] = r end
    local n, oldest = 0, nil
    for q in pairs(m.answers) do n = n + 1; if not oldest or q < oldest then oldest = q end end
    if n > GP.MAX_ANSWERS and oldest then m.answers[oldest] = nil end
    return true
end)

GA:OnShare(function(force) GP:SendQuests(force) end)

-- The quest a player means: a number, a quest link, or "current" (or
-- nothing) for the quest of your step.
function GP.ParseQuest(arg)
    arg = tostring(arg or "")
    local id = arg:match("|Hquest:(%d+)") or arg:match("^%s*(%d+)%s*$")
    if id then return Comms.QuestId(id) end
    if arg:match("^%s*$") or arg:lower():match("^%s*current%s*$") then
        local step = E:GetActiveStep()
        return step and Comms.QuestId(step.questId) or nil
    end
    return nil
end

local function ObjText(r)
    if not r.objs or #r.objs == 0 then return nil end
    local parts = {}
    for _, o in ipairs(r.objs) do parts[#parts + 1] = ("%d/%d"):format(o.h, o.n) end
    return table.concat(parts, ", ")
end

local ELIG_TEXT = { [0] = L["hasn't taken it"], [1] = L["can take it"], [2] = L["needs a higher level"],
    [3] = L["needs an earlier quest first"], [4] = L["can't take it (other faction)"] }

-- How a player stands with a quest, in words. Pure.
function GP.StateText(r)
    if not r then return L["hasn't said"] end
    if r.s == 3 then return L["has done it"] end
    if r.s == 2 then return L["ready to hand in"] end
    if r.s == 1 then
        local o = ObjText(r)
        return o and (L["in their log (%s)"]):format(o) or L["in their log"]
    end
    return ELIG_TEXT[r.e] or ELIG_TEXT[0]
end

-- Can this player do the quest now (in the log, or can take it)? Pure.
function GP.CanDo(r) return r ~= nil and (r.s == 1 or r.s == 2 or (r.s == 0 and r.e == 1)) end

---------------------------------------------------------------------------
-- 8112 Party quest compatibility (pure on its inputs)
---------------------------------------------------------------------------
-- mine: { [q] = rec }; members: { { name, m } } (m.shared, m.answers);
-- wanted: quest ids to include. Rows: { q, people = { { name, rec } },
-- can, known, together }. "You" first, then members by name.
function GP.Compare(mine, members, wanted)
    local order, seen = {}, {}
    local function want(q) if q and not seen[q] then seen[q] = true; order[#order + 1] = q end end
    for _, q in ipairs(wanted or {}) do want(q) end
    for _, it in ipairs(members or {}) do
        local qs = {}
        for q in pairs(it.m.shared or {}) do qs[#qs + 1] = q end
        table.sort(qs)
        for _, q in ipairs(qs) do want(q) end
    end
    local rows = {}
    for _, q in ipairs(order) do
        local row = { q = q, people = { { name = L["You"], rec = mine[q], me = true } }, can = 0, known = 0 }
        for _, it in ipairs(members or {}) do
            local r = (it.m.shared or {})[q] or (it.m.answers or {})[q]
            row.people[#row.people + 1] = { name = it.name, rec = r }
        end
        for _, p in ipairs(row.people) do
            if p.rec then row.known = row.known + 1 end
            if GP.CanDo(p.rec) then row.can = row.can + 1 end
        end
        row.together = #row.people > 1 and row.can == #row.people
        rows[#rows + 1] = row
    end
    return rows
end

function GP.CompareLines(row)
    local out = { (L["%s: %d of %d can do it now"]):format(Title(row.q), row.can, #row.people) .. (row.together and (" - " .. L["do it together"]) or "") }
    for _, p in ipairs(row.people) do
        out[#out + 1] = "  " .. ("%s: %s"):format(p.name, p.me and GP.MyStateText(p.rec) or GP.StateText(p.rec))
    end
    return out
end

local MY_TEXT = { [0] = L["you haven't taken it"], [1] = L["you can take it"], [2] = L["you need a higher level"],
    [3] = L["you need an earlier quest first"], [4] = L["it's for the other faction"] }
function GP.MyStateText(r)
    if not r then return L["not known"] end
    if r.s == 3 then return L["you've done it"] end
    if r.s == 2 then return L["ready to hand in"] end
    if r.s == 1 then
        local o = ObjText(r)
        return o and (L["in your log (%s)"]):format(o) or L["in your log"]
    end
    return MY_TEXT[r.e] or MY_TEXT[0]
end

function GP:Wanted()
    local out = {}
    for _, q in ipairs(GP.Store().quests) do out[#out + 1] = q end
    for _, q in ipairs(GP.asked) do out[#out + 1] = q end
    return out
end

function GP:CompareNow()
    local wanted = self:Wanted()
    local members = GA:Sorted()
    local all = {}
    for _, q in ipairs(wanted) do all[#all + 1] = q end
    for _, it in ipairs(members) do for q in pairs(it.m.shared or {}) do all[#all + 1] = q end end
    local mine = {}
    for _, r in ipairs(self:MyRecords(all, true)) do mine[r.q] = r end
    return GP.Compare(mine, members, wanted)
end

function GP:Ask(q)
    for i, v in ipairs(GP.asked) do if v == q then table.remove(GP.asked, i); break end end
    GP.asked[#GP.asked + 1] = q
    while #GP.asked > GP.MAX_ASKED do table.remove(GP.asked, 1) end
    if not GA.Feature("quests") then return false end
    return (GA:Send("Q", table.concat(GP.asked, ","), true))
end

function GP:SayQuests(rest)
    if tostring(rest or ""):match("%S") then
        local q = GP.ParseQuest(rest)
        if not q then return Say(L["Which quest? Use its number or a quest link: /ag groupsync quests 123."]) end
        if GP:Ask(q) then Say((L["Asked your group about %s."]):format(Title(q))) end
    end
    if not GA.Feature("quests") then Say(L["Quest sharing is off: /ag groupsync share quests on (and /ag groupsync share on)."]) end
    local rows = self:CompareNow()
    if #rows == 0 then return Say(L["No quests to compare yet. /ag groupsync quests <quest> asks the group about one."]) end
    Say(L["Your group's quests:"])
    for _, row in ipairs(rows) do for _, line in ipairs(GP.CompareLines(row)) do AetherGuide.Out("  " .. line) end end
end

function GP:SayObjectives(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    if word == "add" or word == "remove" then
        local q = GP.ParseQuest(arg)
        if not q then return Say(L["Which quest? Use its number or a quest link: /ag groupsync objectives add 123."]) end
        local res = self:ToggleQuest(q, word == "remove")
        if res == nil then return Say((L["You share %d quests already: remove one first."]):format(GP.MAX_QUESTS)) end
        self:SendQuests(true)
        if word == "remove" then return Say((L["%s is no longer shared."]):format(Title(q))) end
        Say((L["%s is shared with your group."]):format(Title(q)))
        if not GA.Feature("quests") then Say(L["It goes out once quest sharing is on: /ag groupsync share quests on."]) end
        return
    elseif word == "clear" then
        local list = GP.Store().quests
        for i = #list, 1, -1 do list[i] = nil end
        self:SendQuests(true)
        return Say(L["You no longer share any quests."])
    end
    local list = GP.Store().quests
    if #list == 0 then
        Say(L["You share no quests. /ag groupsync objectives add <quest> picks one (current: the quest of your step)."])
    else
        Say(L["Quests you share:"])
        for _, r in ipairs(self:MyRecords(list, true)) do AetherGuide.Out("  " .. ("%s: %s"):format(Title(r.q), GP.MyStateText(r))) end
    end
    for _, it in ipairs(GA:Sorted()) do
        local qs = {}
        for q in pairs(it.m.shared or {}) do qs[#qs + 1] = q end
        table.sort(qs)
        if #qs > 0 then
            Say((L["%s shares:"]):format(it.name))
            for _, q in ipairs(qs) do AetherGuide.Out("  " .. ("%s: %s"):format(Title(q), GP.StateText(it.m.shared[q]))) end
        end
    end
end

---------------------------------------------------------------------------
-- 8118 Party profession coordination
---------------------------------------------------------------------------
-- "id:n,..." as many as fit. Pure.
function GP.EncodeMats(list, max)
    local parts, len = {}, 0
    for _, r in ipairs(list or {}) do
        local text = ("%d:%d"):format(r.id, r.n)
        local add = #text + (#parts > 0 and 1 or 0)
        if len + add > (max or 230) or #parts >= GP.MAX_MATS then break end
        parts[#parts + 1] = text
        len = len + add
    end
    return table.concat(parts, ",")
end

function GP.DecodeMats(body)
    local out, seen = {}, {}
    if body == "" then return out end
    for rec in (body .. ","):gmatch("([^,]*),") do
        local id, n = rec:match("^(%d+):(%d+)$")
        id, n = tonumber(id), tonumber(n)
        if not id or id < 1 or id > 2147483647 or not n or n < 1 or n > GP.MAX_COUNT or seen[id] then return nil end
        seen[id] = true
        out[#out + 1] = { id = id, n = n }
        if #out > GP.MAX_MATS then return nil end
    end
    return out
end

GA:Handle("M", function(body, m)
    local list = GP.DecodeMats(body)
    if not list then return false end
    if GA.Feature("materials") then m.mats = list end
    return true
end)

function GP:SendMats(force)
    if not GA.Feature("materials") then return false end
    return GA:Send("M", GP.EncodeMats(GP.Store().mats, GA.MAX_BODY.M), force)
end
GA:OnShare(function(force) GP:SendMats(force) end)

-- Set a need (n = 0 removes it). Returns true, or nil when the list is full.
function GP.SetMat(list, id, n)
    for i, r in ipairs(list) do
        if r.id == id then
            if n <= 0 then table.remove(list, i) else r.n = n end
            return true
        end
    end
    if n <= 0 then return true end
    if #list >= GP.MAX_MATS then return nil end
    list[#list + 1] = { id = id, n = n }
    return true
end

-- What your crafting plans still want (MaterialPlanner's note), biggest first.
function GP.PlanNeeds()
    local MPl = E.MaterialPlanner
    local out = {}
    if not (MPl and MPl.Publish) then return out end
    local ok, needs = pcall(MPl.Publish, MPl)
    for id, n in pairs(ok and type(needs) == "table" and needs or {}) do
        local have = (C_Item and C_Item.GetItemCount and tonumber(Plain(C_Item.GetItemCount(id, true)))) or 0
        if n - have > 0 then out[#out + 1] = { id = tonumber(id), n = math.min(GP.MAX_COUNT, n - have) } end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.id < b.id end)
    return out
end

-- What the group needs that you hold: { { name, id, need, have } }. Pure on have(id).
function GP.MaterialMatches(members, have)
    local out = {}
    for _, it in ipairs(members or {}) do
        for _, r in ipairs(it.m.mats or {}) do
            local n = tonumber(have(r.id)) or 0
            out[#out + 1] = { name = it.name, id = r.id, need = r.n, have = n }
        end
    end
    table.sort(out, function(a, b)
        if (a.have > 0) ~= (b.have > 0) then return a.have > 0 end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return out
end

local function Held(id)
    if C_Item and C_Item.GetItemCount then return tonumber(Plain(C_Item.GetItemCount(id, true))) or 0 end
    if GetItemCount then return tonumber(Plain(GetItemCount(id, true))) or 0 end
    return 0
end
GP.Held = Held

local function ItemName(id) return E:ItemName(id) or (L["item %d"]):format(id) end

function GP.ParseItem(arg)
    arg = tostring(arg or "")
    local id = arg:match("|Hitem:(%d+)") or arg:match("^%s*(%d+)")
    id = tonumber(id)
    if not id or id < 1 or id > 2147483647 then return nil end
    local n = tonumber(arg:match("|h|r%s*(%d+)%s*$") or arg:match("^%s*%d+%s+(%d+)%s*$"))
    return id, n
end

function GP:SayMaterials(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    local list = GP.Store().mats
    if word == "add" or word == "remove" then
        local id, n = GP.ParseItem(arg)
        if not id then return Say(L["Which item? Use its number or an item link: /ag groupsync materials add 2840 10."]) end
        n = word == "remove" and 0 or math.max(1, math.min(GP.MAX_COUNT, n or 1))
        if not GP.SetMat(list, id, n) then return Say((L["You share %d materials already: remove one first."]):format(GP.MAX_MATS)) end
        self:SendMats(true)
        if word == "remove" then return Say((L["%s is no longer shared."]):format(ItemName(id))) end
        Say((L["Shared: you need %d %s."]):format(n, ItemName(id)))
        if not GA.Feature("materials") then Say(L["It goes out once material sharing is on: /ag groupsync share materials on."]) end
        return
    elseif word == "plans" then
        local added = 0
        for _, r in ipairs(GP.PlanNeeds()) do
            if GP.SetMat(list, r.id, r.n) then added = added + 1 end
        end
        self:SendMats(true)
        return Say(added > 0 and (L["%d materials your crafting plans still want are shared."]):format(added)
            or L["Your crafting plans don't need anything you don't hold."])
    elseif word == "clear" then
        for i = #list, 1, -1 do list[i] = nil end
        self:SendMats(true)
        return Say(L["You no longer share any material needs."])
    end
    if #list == 0 then
        Say(L["You share no material needs. /ag groupsync materials add <item> <count>, or /ag groupsync materials plans."])
    else
        Say(L["Materials you need (shared):"])
        for _, r in ipairs(list) do AetherGuide.Out("  " .. ("%d %s"):format(r.n, ItemName(r.id))) end
    end
    local rows = GP.MaterialMatches(GA:Sorted(), Held)
    if #rows > 0 then Say(L["What your group needs:"]) end
    for _, r in ipairs(rows) do
        local text = (L["%s needs %d %s"]):format(r.name, r.need, ItemName(r.id))
        if r.have > 0 then text = text .. " - " .. E:ColorText("success", (L["you hold %d"]):format(r.have)) end
        AetherGuide.Out("  " .. text)
    end
end

---------------------------------------------------------------------------
-- 8117 Group collection expeditions
---------------------------------------------------------------------------
-- Goal keys come from the Mounts and pets pack (Collections.lua).
function GP.ValidKey(k) return type(k) == "string" and #k <= 80 and k:match("^[%w:_,%-%.]+$") ~= nil end

function GP.EncodeGoals(keys, max)
    local parts, len = {}, 0
    for _, k in ipairs(keys or {}) do
        if GP.ValidKey(k) then
            local add = #k + (#parts > 0 and 1 or 0)
            if len + add > (max or 230) or #parts >= GP.MAX_GOALS then break end
            parts[#parts + 1] = k
            len = len + add
        end
    end
    return table.concat(parts, ";")
end

function GP.DecodeGoals(body)
    local out, seen = {}, {}
    if body == "" then return out end
    for k in (body .. ";"):gmatch("([^;]*);") do
        if not GP.ValidKey(k) or seen[k] then return nil end
        seen[k] = true
        out[#out + 1] = k
        if #out > GP.MAX_GOALS then return nil end
    end
    return out
end

local function MyGoals()
    local CO = E.Collections
    if not (CO and CO.Goals) then return {} end
    local ok, list = pcall(CO.Goals)
    return ok and type(list) == "table" and list or {}
end

GA:Handle("C", function(body, m)
    local list = GP.DecodeGoals(body)
    if not list then return false end
    if GA.Feature("collections") then m.goals = list end
    return true
end)

function GP:SendGoals(force)
    if not GA.Feature("collections") then return false end
    return GA:Send("C", GP.EncodeGoals(MyGoals(), GA.MAX_BODY.C), force)
end
GA:OnShare(function(force) GP:SendGoals(force) end)

-- Goals two or more of you share: { { key, e, who = { names } } }, the most
-- shared first. lookup(key) -> entry or nil (your data; entries you can't
-- get are left out by it). Pure.
function GP.Expedition(myKeys, members, lookup)
    local who, order = {}, {}
    local function add(k, name)
        if not who[k] then who[k] = {}; order[#order + 1] = k end
        for _, n in ipairs(who[k]) do if n == name then return end end
        who[k][#who[k] + 1] = name
    end
    for _, k in ipairs(myKeys or {}) do add(k, L["You"]) end
    for _, it in ipairs(members or {}) do for _, k in ipairs(it.m.goals or {}) do add(k, it.name) end end
    local out = {}
    for _, k in ipairs(order) do
        local e = #who[k] >= 2 and lookup(k) or nil
        if e then out[#out + 1] = { key = k, e = e, who = who[k] } end
    end
    table.sort(out, function(a, b)
        if #a.who ~= #b.who then return #a.who > #b.who end
        return a.key < b.key
    end)
    return out
end

function GP:ExpeditionNow()
    local CO = E.Collections
    if not (CO and CO.Data) then return {} end
    local ok, data = pcall(CO.Data, CO)
    if not ok or type(data) ~= "table" or type(data.byKey) ~= "table" then return {} end
    return GP.Expedition(MyGoals(), GA:Sorted(), function(k)
        local e = data.byKey[k]
        if e and CO.Fits and not CO.Fits(e) then return nil end
        return e
    end)
end

local function GoalName(e)
    local CO = E.Collections
    return CO and CO.Name and CO.Name(e) or tostring(e.name or "?")
end

function GP:SayCollect(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if not GA.Feature("collections") then Say(L["Collection sharing is off: /ag groupsync share collections on (and /ag groupsync share on)."]) end
    local CO = E.Collections
    if CO and CO.Ensure then pcall(CO.Ensure, CO) end
    local rows = self:ExpeditionNow()
    if #rows == 0 then
        return Say(L["No collection goals in common yet. Each of you adds goals with /ag collect goal <name>."])
    end
    if word == "route" then
        local stops = {}
        for _, r in ipairs(rows) do if r.e.step then stops[#stops + 1] = { e = r.e } end end
        if #stops == 0 or not (CO and CO.Route) then return Say(L["None of the shared goals has a place to go to."]) end
        local route = CO:Route(stops)
        local n = CO.ToTrip and CO:ToTrip(route) or 0
        return Say((L["%d stops for your group's goals added to your trip (/ag trip)."]):format(n or 0))
    end
    Say(L["Collection goals you share:"])
    for _, r in ipairs(rows) do AetherGuide.Out("  " .. ("%s: %s"):format(GoalName(r.e), table.concat(r.who, ", "))) end
    AetherGuide.Out("  " .. L["/ag groupsync collect route plans them as one trip."])
end

---------------------------------------------------------------------------
-- 8114 Party preparation (DungeonPrep.lua)
---------------------------------------------------------------------------
-- { name, met, total } for members who still have something to sort out.
function GP.PrepGaps(members)
    local out = {}
    for name, m in pairs(members or {}) do
        if (m.met or 0) < (m.total or 0) then out[#out + 1] = { name = name, left = m.total - m.met } end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function GP:SayReady()
    local DP = E.DungeonPrep
    if not DP then return Say(L["Preparation sharing isn't available."]) end
    if not (DP.On and DP.On()) then
        return Say(L["Preparation sharing is off. /ag groupsync prep on turns it on: a short summary (repairs, bags, food, drinks, ammo) goes to your group."])
    end
    if DP.Ask and Comms:GroupChannel() then DP:Ask() end
    return DP:GroupCommand("")
end

---------------------------------------------------------------------------
-- 8113 Group adventure planner (pure on f)
---------------------------------------------------------------------------
-- f = { levels = { [name] = level } (you included), rows (GP.Compare),
-- dungeons = { { name, min, max } }, expedition (GP.Expedition),
-- mats (GP.MaterialMatches), sameRoute = { names }, routeTitle, prep
-- (GP.PrepGaps) }. Returns { { text, score } }, best first.
function GP.Plan(f)
    local ideas = {}
    local function add(score, text) ideas[#ideas + 1] = { score = score, text = text } end
    local lo, hi, n = nil, nil, 0
    for _, lvl in pairs(f.levels or {}) do
        if lvl and lvl > 0 then lo = math.min(lo or lvl, lvl); hi = math.max(hi or lvl, lvl); n = n + 1 end
    end
    for _, p in ipairs(f.prep or {}) do
        add(95, (L["%s has %d things to sort out before you set off (/ag groupsync ready)."]):format(p.name, p.left))
    end
    for _, row in ipairs(f.rows or {}) do
        if row.together then
            add(90 + row.can, (L["Do %s together: everyone has it or can take it."]):format(Title(row.q)))
        elseif row.can >= 2 then
            add(60 + row.can, (L["%s: %d of %d of you can do it now."]):format(Title(row.q), row.can, #row.people))
        end
    end
    if f.sameRoute and #f.sameRoute > 0 then
        add(80, (L["You're on the same route as %s (%s): follow the group leader's step with /ag groupsync follow."]):format(table.concat(f.sameRoute, ", "), tostring(f.routeTitle or "?")))
    end
    if lo and n >= 2 then
        local fits = {}
        for _, d in ipairs(f.dungeons or {}) do
            if d.min and d.max and lo >= d.min and hi <= d.max then fits[#fits + 1] = d end
        end
        table.sort(fits, function(a, b) if a.min ~= b.min then return a.min > b.min end return a.name < b.name end)
        for i = 1, math.min(3, #fits) do
            local d = fits[i]
            add(70 - i, (L["%s (levels %d-%d) suits everyone's level."]):format(d.name, d.min, d.max))
        end
        if hi - lo >= 6 then
            add(65, (L["Your levels are far apart (%d to %d): the higher players can help with /ag mentor tips."]):format(lo, hi))
        end
    end
    for i, r in ipairs(f.expedition or {}) do
        if i > 3 then break end
        add(50 + #r.who, (L["Collection goal for %s: %s (/ag groupsync collect route)."]):format(table.concat(r.who, ", "), GoalName(r.e)))
    end
    for _, r in ipairs(f.mats or {}) do
        if r.have > 0 then
            add(40, (L["You hold %d %s, which %s needs %d of."]):format(r.have, ItemName(r.id), r.name, r.need))
        end
    end
    table.sort(ideas, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.text < b.text end)
    return ideas
end

local function UnitShort(unit)
    local name, realm = UnitName(unit)
    name, realm = Plain(name), Plain(realm)
    if type(name) ~= "string" then return nil end
    return (type(realm) == "string" and realm ~= "") and (name .. "-" .. realm) or name
end

function GP:PlanFacts()
    local levels = { [L["You"]] = MyLevel() }
    local Party = E.Party
    for _, unit in ipairs(Party and Party:Units() or {}) do
        local name = UnitShort(unit)
        if name then levels[name] = tonumber(Plain(UnitLevel(unit))) or 0 end
    end
    local GF = E.GroupFinder
    local dungeons = {}
    if GF and GF.Dungeons then
        local ok, list = pcall(GF.Dungeons, GF)
        if ok and type(list) == "table" then dungeons = list end
    end
    local same, title = {}, nil
    local guide = E:GetActiveGuide()
    if guide and Party then
        title = guide.title
        for name, m in pairs(Party.members or {}) do
            if m.guideId == guide.id and Party:InGroup(name) then same[#same + 1] = name end
        end
        table.sort(same)
    end
    local DP = E.DungeonPrep
    local prep = {}
    if DP and DP.On and DP.On() then
        if DP.Prune then pcall(DP.Prune, DP) end
        prep = GP.PrepGaps(DP.members)
    end
    return { levels = levels, rows = self:CompareNow(), dungeons = dungeons, expedition = self:ExpeditionNow(),
        mats = GP.MaterialMatches(GA:Sorted(), Held), sameRoute = same, routeTitle = title, prep = prep }
end

function GP:PlanNow() return GP.Plan(self:PlanFacts()) end

function GP:SayPlan()
    if not Comms:GroupChannel() then return Say(L["You're not in a group."]) end
    if GA.On() then GA:Ask() end
    local ideas = self:PlanNow()
    if #ideas == 0 then
        Say(L["Nothing to suggest yet. Share quests (/ag groupsync objectives add) or collection goals, and ask your group to do the same."])
        if not GA.On() then Say(L["Sharing adventure plans is off. /ag groupsync share on turns it on."]) end
        return
    end
    Say(L["Ideas for your group:"])
    for i, idea in ipairs(ideas) do
        if i > 8 then break end
        AetherGuide.Out(("  %d. %s"):format(i, idea.text))
    end
end

---------------------------------------------------------------------------
-- 8119 Adventure mentor mode (pure on f)
---------------------------------------------------------------------------
-- f = { myLevel, name, level, questId, idx, total, title (their route),
-- groupStep (their step needs a group), mine (GP.Record of their quest for
-- you), shared ({ [q] = rec }, what they share), inGroup }. Lines of advice.
function GP.MentorTips(f)
    local out = {}
    if f.title and f.total and f.total > 0 then
        out[#out + 1] = (L["%s is on step %d of %d of %s."]):format(f.name, f.idx or 0, f.total, f.title)
    end
    local q = f.questId
    if q and q > 0 then
        local r = f.mine
        if r and (r.s == 1 or r.s == 2) then
            out[#out + 1] = (L["You have %s too: do it together."]):format(Title(q))
        elseif r and r.s == 3 then
            out[#out + 1] = (L["You've done %s, so you can't share it, but you can help with what it asks for."]):format(Title(q))
        elseif r and r.e == 1 then
            out[#out + 1] = (L["You could take %s as well and do it with them."]):format(Title(q))
        end
        local theirs = f.shared and f.shared[q]
        if theirs and theirs.objs then
            out[#out + 1] = (L["Their progress on it: %s."]):format(ObjText(theirs))
        end
    end
    if f.groupStep then
        out[#out + 1] = L["Their step is meant for a group: join them for it."]
    end
    local gap = (f.myLevel or 0) - (f.level or 0)
    if f.level and f.level > 0 and gap >= 5 then
        out[#out + 1] = (L["You're %d levels above them: let them lead, and point out the way with /ag sendstep."]):format(gap)
    end
    if not f.inGroup then
        out[#out + 1] = L["Invite them to a group to see their quests and send them your step."]
    end
    return out
end

function GP:MentorPeople()
    local Party, M = E.Party, E.Mentor
    local people = {}
    for name, m in pairs(M and M.mentees or {}) do people[name] = m end
    for name, m in pairs(Party and Party.members or {}) do
        if Party:InGroup(name) and (m.level or 0) < MyLevel() then people[name] = m end
    end
    local names = {}
    for name in pairs(people) do names[#names + 1] = name end
    table.sort(names)
    return names, people
end

function GP:SayMentorTips()
    local names, people = self:MentorPeople()
    if #names == 0 then
        return Say(L["Nobody is sharing their step with you. Ask them to type /ag mentor <your name>, or group up with leveling together on."])
    end
    local ctx = GP.Ctx()
    local Party = E.Party
    for _, name in ipairs(names) do
        local m = people[name]
        local guide = m.guideId and E:GetGuide(m.guideId)
        local step = guide and guide.steps and guide.steps[m.idx]
        local q = Comms.QuestId(m.questId)
        local member = GA.members[name]
        Say((L["Helping %s:"]):format(Party and Party.NameWithLevel and Party.NameWithLevel(name, m.level) or name))
        local lines = GP.MentorTips({ myLevel = ctx.level, name = name, level = m.level, questId = q, idx = m.idx, total = m.total,
            title = guide and guide.title or nil, groupStep = step and ((tonumber(step.group) or tonumber(step.groupSize) or 0) > 1) or false,
            mine = q and GP.Record(q, ctx, false) or nil, shared = member and member.shared or nil,
            inGroup = Party and Party:InGroup(name) ~= nil })
        for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
    end
end

---------------------------------------------------------------------------
-- When to send: quest progress (a quiet task) and the words
---------------------------------------------------------------------------
local dirty = false
E:OnGameEvent("QUEST_LOG_UPDATE", "GroupPlans", function() if GA.Feature("quests") and #GP.Store().quests > 0 then dirty = true end end)
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("groupPlans", 10, function() return dirty and GA.Feature("quests") and Comms:GroupChannel() ~= nil end, function()
        dirty = false
        GP:SendQuests(false)
    end)
end

GA:AddWord("objectives", function(rest) GP:SayObjectives(rest) end)
GA:AddWord("quests", function(rest) GP:SayQuests(rest) end)
GA:AddWord("plan", function() GP:SayPlan() end)
GA:AddWord("ready", function() GP:SayReady() end)
GA:AddWord("collect", function(rest) GP:SayCollect(rest) end)
GA:AddWord("materials", function(rest) GP:SayMaterials(rest) end)

---------------------------------------------------------------------------
-- Home: "Your group" (order 97)
---------------------------------------------------------------------------
GP.homeExtras = {}  -- fn() -> items, from GroupExchange.lua
function GP.HomeItems()
    local out = {}
    for _, fn in ipairs(GP.homeExtras) do
        local ok, items = pcall(fn)
        for _, it in ipairs(ok and items or {}) do out[#out + 1] = it end
    end
    if not Comms:GroupChannel() then return out end
    if not GA.On() then
        out[#out + 1] = { text = L["Share plans with your group"],
            tip = function() return L["Your group"], { L["Off until you turn it on: nothing is sent or taken in."] } end,
            click = function() GA:SayStatus() end }
        return out
    end
    local n = #GA:Sorted()
    out[#out + 1] = { text = (L["%d sharing with you"]):format(n),
        tip = function() return L["Your group"], { L["Click to check that sharing works with everyone."] } end,
        click = function() GA:SayCheck() end }
    local ok, ideas = pcall(GP.PlanNow, GP)
    for i, idea in ipairs(ok and ideas or {}) do
        if i > 2 then break end
        out[#out + 1] = { text = idea.text, tip = function() return L["Ideas for your group"], { idea.text } end,
            click = function() GP:SayPlan() end }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "groupAdventure", order = GP.HOME, head = L["Your group"], items = function() return GP.HomeItems() end })
end
