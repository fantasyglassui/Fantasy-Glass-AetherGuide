-- AetherGuide/QuestObjectives.lua
-- 8.1 phase 04, advanced quest completion help, part 1: what a quest asks
-- for and how far along you are. Built on the quest knowledge center
-- (QuestKnowledge.lua, /ag quest) and the quest facts QuestieDB documents
-- (AetherGuide_QuestFacts, built by tools/quest_facts.py and loaded
-- when one of these commands is used).
--   * Objective inspector (8031): /ag quest explain [quest] goes through
--     every requirement: level, quests needed first, items the quest giver
--     hands you, then each objective (who to kill and where, what to use,
--     where to go, what to collect), then where to hand it in.
--   * Quest item planner (8034): /ag quest items [quest] lists the documented
--     sources of each item a quest needs: vendors, objects and the creatures
--     that drop it, nearest first (the data has no drop rates, so none are
--     given). /ag quest items <quest> go points the arrow at the first one.
--   * Progress prediction (8039): /ag quest left [quest] says how much of a
--     quest is done and, once you've made some progress this session, about
--     how long the rest may take at your pace (an estimate, and labelled so).
--     The pace is kept for this session only, nothing is saved.
--   * Timed quests (8033): /ag quest timed says, for each quest with a timer
--     running, the time left against the trip to its objective and back to
--     the hand-in (an estimate), and whether that looks practical. A line
--     under the step says the same, and chat warns once when it gets tight.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QM = E.QuestMastery or {}
E.QuestMastery = QM

QM.SHOW = 8           -- sources or rows a list shows
QM.PACE_CAP = 30      -- quests whose pace this session is kept
QM.PACE_GAP = 600     -- seconds: a longer gap between two bits of progress isn't counted (a break)
QM.PACE_MIN = 2       -- units of progress before a pace is used
QM.MARGIN = 1.25      -- time left must beat the estimate by this much to be "enough"

E:RegisterSetting({
    key = "timedQuestAdvice", section = "quests", default = true,
    label = L["Timed quest advice"],
    tooltip = L["For a quest with a timer running, compare the time left with the trip to its objective and the hand-in, under the step and in chat. /ag quest timed shows it."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false end
local function Now() return GetTime and GetTime() or 0 end
QM.Title, QM.Done, QM.OnQuest = Title, Done, OnQuest

local function PlayerLevel()
    return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
end
QM.PlayerLevel = PlayerLevel

---------------------------------------------------------------------------
-- The documented facts (loaded with the guidance data, never in combat)
---------------------------------------------------------------------------
-- The facts module (AetherGuide_QuestFacts) loads when a command, or a
-- quest window, asks with load = true; lines, the home row and the radar
-- only use it once it's there, so logging in doesn't pay for it.
function QM.Data(load)
    local d = E.QuestFactsData
    if d and d.questFacts then return d end
    if not load or (InCombatLockdown and InCombatLockdown()) then return nil end
    local R = E.ReferenceWorld
    if R and R.Load then pcall(R.Load, R, "AetherGuide_QuestFacts") end
    d = E.QuestFactsData
    return d and d.questFacts and d or nil
end

function QM.Facts(q)
    local d = QM.Data()
    return d and d.questFacts and d.questFacts[tonumber(q) or 0] or nil
end

function QM.Item(i)
    local d = QM.Data()
    return d and d.questItems and d.questItems[tonumber(i) or 0] or nil
end

function QM.Object(o)
    local d = QM.Data()
    return d and d.questObjects and d.questObjects[tonumber(o) or 0] or nil
end

function QM.Npc(id)
    local R = E.ReferenceWorld
    if not (R and R.NPC) then return nil end
    local ok, n = pcall(R.NPC, R, id)
    return ok and type(n) == "table" and n or nil
end

function QM.ItemName(i)
    local rec = QM.Item(i)
    if rec and type(rec[1]) == "string" and rec[1] ~= "" then return rec[1] end
    local name = GetItemInfo and Plain((GetItemInfo(i)))
    return type(name) == "string" and name or (L["item %d"]):format(tonumber(i) or 0)
end

function QM.NpcName(id)
    local n = QM.Npc(id)
    return n and n.name or (L["creature %d"]):format(tonumber(id) or 0)
end

function QM.ObjectName(o)
    local rec = QM.Object(o)
    return rec and type(rec[1]) == "string" and rec[1] ~= "" and rec[1] or (L["object %d"]):format(tonumber(o) or 0)
end

function QM.MapName(map)
    local QI = E.QuestIntel
    return QI and QI.MapName and QI.MapName(map) or (L["Map %d"]):format(tonumber(map) or 0)
end

-- Where an NPC is documented: { map, x, y, spots }, a spawn on your map first. Pure on n.
function QM.Where(n, map)
    if type(n) ~= "table" then return nil end
    local best, count = nil, 0
    for m, x, y in tostring(n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
        m = tonumber(m)
        count = count + 1
        if not best or (m == map and best.map ~= map) then best = { map = m, x = tonumber(x), y = tonumber(y) } end
    end
    if best then best.spots = count end
    return best
end

-- "level 10-12, elite" for an NPC. Pure.
function QM.NpcBits(n)
    if type(n) ~= "table" then return "" end
    local bits = {}
    local lo, hi = tonumber(n.minLevel), tonumber(n.maxLevel)
    if lo and hi and hi > lo then bits[#bits + 1] = (L["level %d-%d"]):format(lo, hi)
    elseif lo then bits[#bits + 1] = (L["level %d"]):format(lo) end
    if n.elite then bits[#bits + 1] = L["elite"] end
    if n.rare then bits[#bits + 1] = L["rare"] end
    return table.concat(bits, ", ")
end

local function PlaceText(w)
    if not w then return nil end
    local text = (L["%s (%.0f, %.0f)"]):format(QM.MapName(w.map), w.x, w.y)
    if (w.spots or 1) > 1 then text = text .. " " .. (L["and %d more spots"]):format(w.spots - 1) end
    return text
end
QM.PlaceText = PlaceText

---------------------------------------------------------------------------
-- Your quest log's objectives
---------------------------------------------------------------------------
-- { { text, kind, have, need, done } } for a quest in your log.
function QM.LogObjectives(q)
    local out = {}
    q = tonumber(q)
    if not q or not OnQuest(q) then return out end
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, q)
        for _, o in ipairs(ok and type(list) == "table" and list or {}) do
            local text = Plain(o.text)
            if type(text) == "string" and text ~= "" then
                out[#out + 1] = { text = text, kind = Plain(o.type), done = Plain(o.finished) and true or false,
                    have = tonumber(Plain(o.numFulfilled)), need = tonumber(Plain(o.numRequired)) }
            end
        end
    end
    if #out == 0 and GetQuestLogIndexByID and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
        local idx = tonumber(Plain(GetQuestLogIndexByID(q)))
        if idx and idx > 0 then
            for i = 1, tonumber(Plain(GetNumQuestLeaderBoards(idx))) or 0 do
                local text, kind, finished = GetQuestLogLeaderBoard(i, idx)
                text = Plain(text)
                if type(text) == "string" then
                    local have, need = text:match("(%d+)%s*/%s*(%d+)")
                    out[#out + 1] = { text = text, kind = Plain(kind), done = Plain(finished) and true or false,
                        have = tonumber(have), need = tonumber(need) }
                end
            end
        end
    end
    return out
end

local function StandingWord(value)
    value = tonumber(value) or 0
    if value >= 42000 then return L["Exalted"] elseif value >= 21000 then return L["Revered"]
    elseif value >= 9000 then return L["Honored"] elseif value >= 3000 then return L["Friendly"] end
    return L["Neutral"]
end
QM.StandingWord = StandingWord

local function FactionName(id)
    if GetFactionInfoByID then
        local ok, name = pcall(GetFactionInfoByID, id)
        name = ok and Plain(name)
        if type(name) == "string" and name ~= "" then return name end
    end
    return (L["faction %d"]):format(tonumber(id) or 0)
end

local function SpellName(id)
    if GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, id)
        name = ok and Plain(name)
        if type(name) == "string" and name ~= "" then return name end
    end
    return (L["spell %d"]):format(tonumber(id) or 0)
end

---------------------------------------------------------------------------
-- 8031 Objective inspector (pure on look)
---------------------------------------------------------------------------
-- look = { facts(q), npc(id), itemName(id), object(id) -> { name, map, x,
-- y, spots }, faction(id), spell(id), level, map, ref(q) -> { level, side,
-- pre }, questLevel(q) -> level, min, done(q), onQuest(q), log(q) ->
-- objectives, ender(q) -> { name, map, x, y }, eligible(q) -> ok, why }.
-- Returns { { head, lines } } sections.
function QM.Explain(q, look)
    q = tonumber(q)
    local out = {}
    if not q then return out end
    local f = look.facts(q) or {}
    local function section(head) local s = { head = head, lines = {} }; out[#out + 1] = s; return s.lines end

    -- What it needs before you start.
    local need = section(L["Before you start:"])
    local lvl, min = look.questLevel(q)
    local ref = look.ref(q)
    min = min or (ref and ref.level)
    if lvl then
        local gap = lvl - (look.level or 0)
        local how = gap >= 3 and L["%d levels above you: harder than it looks"]:format(gap)
            or gap <= -8 and L["far below you: it gives little experience"] or nil
        need[#need + 1] = (L["Quest level %d"]):format(lvl) .. (how and (", " .. how) or "") .. "."
    end
    if min and min > 0 then
        need[#need + 1] = min > (look.level or 0) and (L["You can take it from level %d (you're %d)."]):format(min, look.level or 0)
            or (L["You can take it from level %d."]):format(min)
    end
    for _, p in ipairs(ref and ref.pre or {}) do
        need[#need + 1] = (L["Needs %s done first (%s)."]):format(Title(p), look.done(p) and L["done"] or L["not done"])
    end
    if not look.done(q) and not look.onQuest(q) and look.eligible then
        local ok, why = look.eligible(q)
        if not ok and why then need[#need + 1] = (L["You can't take it now: %s"]):format(why) end
    end
    if f.s then
        need[#need + 1] = (L["The quest giver hands you %s: keep it, the quest needs it."]):format(look.itemName(f.s))
    end
    for _, i in ipairs(f.n or {}) do
        need[#need + 1] = (L["Bring %s: it isn't an objective, but the quest needs it."]):format(look.itemName(i))
    end
    if f.bc then
        need[#need + 1] = (L["It's an optional lead-in to %s."]):format(Title(f.bc))
    end

    -- Each objective.
    local obj = section(L["Objectives:"])
    local log = look.log(q) or {}
    local function NpcLine(id, fmt)
        local n = look.npc(id)
        local name = n and n.name or (L["creature %d"]):format(id)
        local bits = QM.NpcBits(n)
        local w = QM.Where(n, look.map)
        local text = fmt:format(name) .. (bits ~= "" and (" (" .. bits .. ")") or "")
        if w then text = text .. ": " .. (L["found in %s"]):format(PlaceText(w)) end
        return text .. "."
    end
    for _, id in ipairs(f.k or {}) do obj[#obj + 1] = NpcLine(id, L["Kill %s"]) end
    for _, id in ipairs(f.c or {}) do obj[#obj + 1] = NpcLine(id, L["Do what the quest asks with %s; it counts when the game credits you"]) end
    for _, id in ipairs(f.o or {}) do
        local o = look.object(id) or {}
        local text = (L["Use %s"]):format(o.name or (L["object %d"]):format(id))
        if o.map then text = text .. ": " .. (L["found in %s"]):format(PlaceText(o)) end
        obj[#obj + 1] = text .. "."
    end
    for _, id in ipairs(f.i or {}) do
        obj[#obj + 1] = (L["Collect %s. /ag quest items %d says where it comes from."]):format(look.itemName(id), q)
    end
    if type(f.r) == "table" and f.r[1] then
        obj[#obj + 1] = (L["Reach %s with %s."]):format(StandingWord(f.r[2]), look.faction(f.r[1]))
    end
    for _, id in ipairs(f.sp or {}) do obj[#obj + 1] = (L["Cast %s where the quest says."]):format(look.spell(id)) end
    if type(f.t) == "table" then
        local text = type(f.t[1]) == "string" and f.t[1] ~= "" and f.t[1] or L["Reach the place the quest names"]
        obj[#obj + 1] = (L["Go there: %s, %s (%.0f, %.0f)."]):format(text, QM.MapName(f.t[2]), f.t[3] or 0, f.t[4] or 0)
    end
    if #log > 0 then
        obj[#obj + 1] = L["In your quest log:"]
        for _, o in ipairs(log) do
            obj[#obj + 1] = "  " .. o.text .. (o.done and (" (" .. L["done"] .. ")") or "")
        end
    elseif #obj == 0 then
        obj[#obj + 1] = L["The quest data lists no objectives: it's likely a delivery or a talk, so take it to whoever it names."]
    end

    -- 9.0 (9141): how each kind of objective counts (QuestState.lua).
    local QS = E.QuestState
    if QS and QS.Adapt then
        local kinds = QS.KindLines(QS.Adapt(q, look))
        if #kinds > 0 then
            local how = section(L["How each objective counts:"])
            for _, l in ipairs(kinds) do how[#how + 1] = l end
        end
    end

    -- Where it ends.
    local fin = section(L["To finish:"])
    local ender = look.ender and look.ender(q)
    if ender and ender.map then
        fin[#fin + 1] = (L["Hand it in to %s in %s (%.0f, %.0f)."]):format(ender.name, QM.MapName(ender.map), ender.x, ender.y)
    elseif ender then
        fin[#fin + 1] = (L["Hand it in to %s."]):format(ender.name)
    else
        fin[#fin + 1] = L["The data doesn't say who takes it: your quest log or route will."]
    end
    for i = #out, 1, -1 do if #out[i].lines == 0 then table.remove(out, i) end end
    return out
end

-- The look in the game.
function QM.Look()
    local QI = E.QuestIntel
    local map = QI and QI.Here and QI.Here()
    return {
        facts = QM.Facts, npc = QM.Npc, itemName = QM.ItemName, faction = FactionName, spell = SpellName,
        object = function(id)
            local rec = QM.Object(id)
            if not rec then return nil end
            return { name = rec[1], map = rec[2], x = rec[3], y = rec[4], spots = rec[5] }
        end,
        level = PlayerLevel(), map = map,
        ref = function(q) return QI and QI.Ref and QI.Ref(q) end,
        questLevel = function(q) return E:QuestLevel(q) end,
        done = Done, onQuest = OnQuest, log = QM.LogObjectives,
        eligible = function(q) if QI and QI.Eligibility then return QI.Eligibility(q, QI.Context()) end return true end,
        ender = function(q)
            local r = E.Entity and E:Entity("quest", q)
            local id = r and tonumber(r.turnIn)
            local n = id and QM.Npc(id)
            if not n then return nil end
            local w = QM.Where(n, map)
            return { name = n.name, map = w and w.map, x = w and w.x, y = w and w.y }
        end,
    }
end

function QM:SayExplain(q)
    Say((L["%s, requirement by requirement:"]):format(E:ColorText("accent", Title(q))))
    local sections = QM.Explain(q, QM.Look())
    for _, s in ipairs(sections) do
        AetherGuide.Out("  " .. s.head)
        for _, line in ipairs(s.lines) do AetherGuide.Out("    " .. line) end
    end
    AetherGuide.Out("  " .. L["From the quest data (QuestieDB) and your quest log; the data may differ from the game."])
end

---------------------------------------------------------------------------
-- 8034 Quest item acquisition planner (pure on look)
---------------------------------------------------------------------------
-- The items a quest needs: objectives and items it needs besides. Pure.
function QM.NeededItems(f)
    local out, seen = {}, {}
    for _, list in ipairs({ f and f.i or {}, f and f.n or {} }) do
        for _, i in ipairs(list) do if not seen[i] then seen[i] = true; out[#out + 1] = i end end
    end
    return out
end

-- Sources of one item: { { kind = "vendor"|"object"|"drop"|"container", id,
-- name, map, x, y, spots, bits, yards } }, vendors first, then objects, then
-- creatures; each kind nearest first (yardsTo(map, x, y) may be nil).
-- look = { item(id) -> record, npc(id), object(id), itemName(id), map }.
function QM.Sources(item, look, yardsTo)
    local rec = look.item(item)
    local out = {}
    if not rec then return out end
    local function add(kind, id, name, w, bits)
        local row = { kind = kind, id = id, name = name, bits = bits }
        if w then row.map, row.x, row.y, row.spots = w.map, w.x, w.y, w.spots end
        if w and yardsTo then row.yards = yardsTo(w.map, w.x, w.y) end
        out[#out + 1] = row
    end
    for _, id in ipairs(rec[4] or {}) do
        local n = look.npc(id)
        add("vendor", id, n and n.name or (L["creature %d"]):format(id), QM.Where(n, look.map))
    end
    for _, id in ipairs(rec[3] or {}) do
        local o = look.object(id)
        add("object", id, o and o.name or (L["object %d"]):format(id), o and o.map and o or nil)
    end
    for _, id in ipairs(rec[2] or {}) do
        local n = look.npc(id)
        add("drop", id, n and n.name or (L["creature %d"]):format(id), QM.Where(n, look.map), QM.NpcBits(n))
    end
    for _, id in ipairs(rec[5] or {}) do add("container", id, look.itemName(id)) end
    local rank = { vendor = 1, object = 2, drop = 3, container = 4 }
    table.sort(out, function(a, b)
        if rank[a.kind] ~= rank[b.kind] then return rank[a.kind] < rank[b.kind] end
        local am, bm = a.map == look.map, b.map == look.map
        if am ~= bm then return am end
        if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
        if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
        return a.id < b.id
    end)
    return out
end

local KIND_WORD = { vendor = L["Sold by %s"], object = L["From %s"], drop = L["Dropped by %s"], container = L["Inside %s"] }

function QM.SourceText(s)
    local text = (KIND_WORD[s.kind] or "%s"):format(s.name)
    if s.bits and s.bits ~= "" then text = text .. " (" .. s.bits .. ")" end
    if s.map then text = text .. ": " .. PlaceText(s) end
    if s.yards then text = text .. ", " .. (L["%d yards away"]):format(math.floor(s.yards + 0.5)) end
    return text
end

local function ItemCount(i)
    return GetItemCount and tonumber(Plain(GetItemCount(i))) or nil
end

local function YardsTo()
    local QI = E.QuestIntel
    if not (QI and QI.Here) then return nil, nil end
    local map, x, y = QI.Here()
    if not map then return nil, nil end
    return function(m, gx, gy) return QI.Between(map, x, y, m, gx, gy) end, map
end

-- The plan for one quest: { { item, name, have, need, sources } }.
function QM:ItemPlan(q)
    local f = QM.Facts(q)
    local yardsTo, map = YardsTo()
    local look = QM.Look()
    look.map = map or look.map
    look.item = QM.Item
    local log = QM.LogObjectives(q)
    local out = {}
    for _, i in ipairs(QM.NeededItems(f)) do
        local name = QM.ItemName(i)
        local need
        for _, o in ipairs(log) do
            if o.need and o.text:lower():find(name:lower(), 1, true) then need = o.need end
        end
        out[#out + 1] = { item = i, name = name, have = ItemCount(i), need = need, sources = QM.Sources(i, look, yardsTo) }
    end
    return out
end

---------------------------------------------------------------------------
-- 9.0 Items to buy (the Guides page "Items to buy", ConceptAGuides.lua)
---------------------------------------------------------------------------
-- Every item the quests from the saved step to the end of the guide ask
-- for that can be bought: from a vendor (the quest data names one) or on
-- the Auction House (the game says it can be traded: it doesn't bind, or
-- binds only when equipped or used). Items that bind when picked up and
-- quest items are left out and counted. How many: the quest log when the
-- quest is in it, else the quest data's count (from its objective text,
-- tools/quest_facts.py), else the guide's own note ("Collect 8 × Goretusk
-- Liver"); otherwise the quantity stays unknown. Nothing is ever bought.
QM.BUY_CAP = 30       -- rows the page lists; the rest are counted
QM.BUY_WAIT = 3       -- seconds to wait for the game's item data before refreshing anyway

-- "vendor", "auction", "bound" or nil (the game hasn't said yet). Pure.
-- bind: the game's bind type (0 none, 1 on pickup, 2 on equip, 3 on use, 4 quest item).
function QM.BuyKind(record, bind)
    if type(record) == "table" and type(record[4]) == "table" and record[4][1] then return "vendor" end
    bind = tonumber(bind)
    if bind == 0 or bind == 2 or bind == 3 then return "auction" end
    if bind ~= nil then return "bound" end
end

-- The game's bind type of an item, and whether the game has the item's data
-- yet (false: ask for it and look again).
function QM.ItemBind(item)
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    if not info then return nil, true end
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bind = pcall(info, item)
    if not ok then return nil, true end
    if Plain(name) == nil then return nil, false end
    return tonumber(Plain(bind)), true
end

-- The count a guide note gives: "Collect 8 × Goretusk Liver." Pure.
function QM.NoteCount(note, name)
    if type(note) ~= "string" or type(name) ~= "string" or name == "" then return nil end
    local low = note:lower()
    local pat = "(%d+) \195\151 " .. name:lower():gsub("(%W)", "%%%1")
    local init = 1
    while true do
        local s, e, n = low:find(pat, init)
        if not s then return nil end
        -- Not the start of a longer name: "8 × Goretusk Liver Pie" isn't Goretusk Liver.
        if not low:sub(e + 1, e + 1):find("[%w']") and not note:sub(e + 1):find("^%s+%u%l") then return tonumber(n) end
        init = e + 1
    end
end

-- How many of an item one quest wants, and where that came from ("log",
-- "data", "note"), or nil. names: the item's names (the data's and the
-- game's); log: the quest log's objectives; facts: the quest's facts;
-- notes: the guide's notes for that quest. Pure.
function QM.QuestItemNeed(item, names, log, facts, notes)
    for _, o in ipairs(log or {}) do
        local text = type(o.text) == "string" and o.text:lower()
        if text and tonumber(o.need) then
            for _, n in ipairs(names) do
                if n ~= "" and text:find(n:lower(), 1, true) then return tonumber(o.need), "log" end
            end
        end
    end
    local ic = facts and facts.ic
    local n = type(ic) == "table" and tonumber(ic[item])
    if n and n > 0 then return n, "data" end
    for _, note in ipairs(notes or {}) do
        for _, name in ipairs(names) do
            n = QM.NoteCount(note, name)
            if n and n > 0 then return n, "note" end
        end
    end
end

-- The list. look = { facts(q), item(id) -> record, itemName(id), gameName(id),
-- bind(id) -> bind, loaded, request(id), count(id), log(q), done(q),
-- applicable(step, index), source(id) -> text, price(id) -> copper, days }.
-- Returns { vendor = rows, auction = rows, more, enough, bound, waiting = {ids},
-- quests }; a row is { item, name, kind, step, quests, need, unknown, have,
-- missing, source, price, days }. Pure on look.
function QM.BuyList(guide, start, look, cap)
    cap = cap or QM.BUY_CAP
    local steps = guide and guide.steps or {}
    start = math.max(1, math.floor(tonumber(start) or 1))
    local out = { vendor = {}, auction = {}, more = 0, enough = 0, bound = 0, waiting = {}, quests = 0 }
    local first, notes = {}, {}
    for i = start, #steps do
        local s = steps[i]
        local q = type(s) == "table" and tonumber(s.questId)
        if q then
            first[q] = first[q] or i
            if type(s.note) == "string" and s.note:find("\195\151", 1, true) then
                notes[q] = notes[q] or {}
                notes[q][#notes[q] + 1] = s.note
            end
        end
    end
    local rows, byItem, seen, skipped = {}, {}, {}, {}
    for i = start, #steps do
        local step = steps[i]
        local q = type(step) == "table" and step.action == "TURNIN" and tonumber(step.questId)
        if q and not seen[q] and look.applicable(step, i) and not look.done(q) then
            seen[q] = true
            out.quests = out.quests + 1
            local facts = look.facts(q)
            local log
            for _, item in ipairs(QM.NeededItems(facts)) do
                local row = byItem[item]
                if not row and not skipped[item] then
                    local bind, loaded = look.bind(item)
                    local kind = QM.BuyKind(look.item(item), bind)
                    if kind == "vendor" or kind == "auction" then
                        row = { item = item, name = look.itemName(item), kind = kind, step = first[q] or i,
                            quests = {}, need = 0, unknown = false }
                        byItem[item] = row
                        rows[#rows + 1] = row
                    elseif kind == "bound" or loaded ~= false then
                        skipped[item] = "bound"
                        out.bound = out.bound + 1
                    else
                        skipped[item] = "waiting"
                        out.waiting[#out.waiting + 1] = item
                        look.request(item)
                    end
                end
                if row then
                    log = log or look.log(q)
                    local names = { row.name }
                    local game = look.gameName(item)
                    if game and game ~= row.name then names[2] = game end
                    local n = QM.QuestItemNeed(item, names, log, facts, notes[q])
                    row.quests[#row.quests + 1] = q
                    if n then row.need = row.need + n else row.unknown = true end
                end
            end
        end
    end
    local keep = {}
    for _, row in ipairs(rows) do
        row.have = tonumber(look.count(row.item)) or 0
        if row.need > 0 then row.missing = math.max(0, row.need - row.have) end
        if not row.unknown and row.missing == 0 then
            out.enough = out.enough + 1
        else
            keep[#keep + 1] = row
        end
    end
    table.sort(keep, function(a, b)
        if a.step ~= b.step then return a.step < b.step end
        return a.item < b.item
    end)
    out.more = math.max(0, #keep - cap)
    for k = 1, math.min(#keep, cap) do
        local row = keep[k]
        row.source = look.source(row.item, row.kind)
        if row.kind == "auction" then row.price, row.days = look.price(row.item) end
        local list = out[row.kind]
        list[#list + 1] = row
    end
    return out
end

local function BagCount(item)
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    if not f then return 0 end
    local ok, n = pcall(f, item)
    return ok and tonumber(Plain(n)) or 0
end

-- The look in the game.
function QM.BuyLook(guide, data)
    local places
    return {
        facts = function(q) return data.questFacts[q] end,
        item = QM.Item, itemName = QM.ItemName, bind = QM.ItemBind, count = BagCount,
        gameName = function(id)
            local info = C_Item and C_Item.GetItemInfo or GetItemInfo
            local ok, name = pcall(info or function() end, id)
            name = ok and Plain(name)
            return type(name) == "string" and name or nil
        end,
        request = function(id)
            if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        end,
        log = QM.LogObjectives, done = Done,
        applicable = function(step, i) return E:IsStepApplicable(step) and not E:IsStepSkipped(guide.id, i) end,
        source = function(item, kind)
            if kind ~= "vendor" then return nil end
            places = places or QM.Look()
            places.item = QM.Item
            for _, place in ipairs(QM.Sources(item, places)) do
                if place.kind == "vendor" then return QM.SourceText(place) end
            end
        end,
        price = function(item)
            local AP = E.AuctionPrices
            if not (AP and AP.Price) then return nil end
            local ok, copper, days = pcall(AP.Price, AP, item, AP.MyHouse())
            if ok and tonumber(copper) then return tonumber(copper), tonumber(days) end
        end,
    }
end

-- Items the game hadn't loaded: the page is built again once, when they
-- have arrived (or after BUY_WAIT seconds), never more than once per list.
QM.buyWait = nil
local function BuyReady()
    local w = QM.buyWait
    if not w or w.refreshed then return end
    w.refreshed = true
    E:OffGameEvent("GET_ITEM_INFO_RECEIVED", "GuideBuyList")
    E:OffGameEvent("ITEM_DATA_LOAD_RESULT", "GuideBuyList")
    if type(QM.OnBuyListReady) == "function" then pcall(QM.OnBuyListReady) end
end
QM.BuyReady = BuyReady

local function ItemArrived(_, id)
    local w = QM.buyWait
    if not w or w.refreshed then return end
    id = tonumber(Plain(id))
    if id then w.pending[id] = nil end
    if next(w.pending) == nil then BuyReady() end
end
QM.ItemArrived = ItemArrived

function QM:WaitForItems(ids, key)
    local w = self.buyWait
    if w and w.key == key and w.refreshed then return false end
    if #ids == 0 then return false end
    if not (w and w.key == key) then
        w = { key = key, pending = {} }
        self.buyWait = w
    end
    for _, id in ipairs(ids) do w.pending[id] = true end
    E:OnGameEvent("GET_ITEM_INFO_RECEIVED", "GuideBuyList", ItemArrived)
    E:OnGameEvent("ITEM_DATA_LOAD_RESULT", "GuideBuyList", ItemArrived)
    if not w.timer and C_Timer and C_Timer.After then
        w.timer = true
        C_Timer.After(self.BUY_WAIT, function() if QM.buyWait == w then BuyReady() end end)
    end
    return true
end

function QM:GuidePurchaseRows(guide, start)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
    local data = self.Data(true)
    if not data then return nil end
    local list = self.BuyList(guide, start, self.BuyLook(guide, data))
    self:WaitForItems(list.waiting, tostring(guide.id) .. ":" .. tostring(start))
    return list
end

function QM:SayItems(q, go)
    local plan = self:ItemPlan(q)
    if #plan == 0 then return Say((L["%s doesn't ask for items that we know of."]):format(Title(q))) end
    Say((L["Items for %s:"]):format(E:ColorText("accent", Title(q))))
    local first
    for _, p in ipairs(plan) do
        local count = p.need and (" (" .. (L["%d of %d"]):format(math.min(p.have or 0, p.need), p.need) .. ")")
            or (p.have and p.have > 0 and (" (" .. (L["you have %d"]):format(p.have) .. ")") or "")
        AetherGuide.Out("  " .. p.name .. count)
        if #p.sources == 0 then AetherGuide.Out("    " .. L["The data names no source: it may come from the quest's own objective, or an event."]) end
        for i, s in ipairs(p.sources) do
            if i > QM.SHOW then AetherGuide.Out("    " .. (L["... and %d more."]):format(#p.sources - QM.SHOW)); break end
            AetherGuide.Out("    " .. QM.SourceText(s))
            if not first and s.map and not (p.need and (p.have or 0) >= p.need) then first = s end
        end
    end
    AetherGuide.Out("  " .. L["Sources come from the quest data; it has no drop rates, so none are given."])
    if go then
        local QI = E.QuestIntel
        if first and QI and QI.Arrow then
            QI.Arrow(first.map, first.x, first.y)
            Say((L["The arrow points to %s."]):format(first.name))
        else
            Say(L["No source with a place to point the arrow at."])
        end
    elseif first then
        Say((L["/ag quest items %d go points the arrow to the first one."]):format(q))
    end
end

---------------------------------------------------------------------------
-- 8039 Progress prediction
---------------------------------------------------------------------------
QM.pace = {}   -- [quest] = { sum, at, units, secs } this session only

-- How much is done and left: { have, need, pct, left, seconds, conf }.
-- objs: log objectives; pace: { units, secs } or nil; travel: seconds or
-- nil (to the hand-in). Pure.
function QM.Predict(objs, pace, travel)
    local have, need = 0, 0
    for _, o in ipairs(objs or {}) do
        if o.need and o.need > 0 then
            need = need + o.need
            have = have + math.min(o.have or 0, o.need)
        else
            need = need + 1
            have = have + (o.done and 1 or 0)
        end
    end
    local out = { have = have, need = need, left = need - have }
    out.pct = need > 0 and math.floor(have / need * 100 + 0.5) or 100
    if out.left == 0 then
        out.seconds, out.conf = travel, travel and 0.4 or nil
    elseif pace and (pace.units or 0) >= QM.PACE_MIN and (pace.secs or 0) > 0 then
        out.seconds = out.left * pace.secs / pace.units + (travel or 0)
        out.conf = 0.45
        out.paced = true
    end
    return out
end

-- The pace: a quest's progress went from old to now. Pure on the table.
function QM.NotePace(pace, q, sum, now)
    local p = pace[q]
    if not p then
        local n = 0
        for _ in pairs(pace) do n = n + 1 end
        if n >= QM.PACE_CAP then
            local oldest, at
            for k, v in pairs(pace) do if not at or v.at < at then oldest, at = k, v.at end end
            pace[oldest] = nil
        end
        pace[q] = { sum = sum, at = now, units = 0, secs = 0 }
        return pace[q]
    end
    if sum > p.sum then
        local gap = now - p.at
        if gap <= QM.PACE_GAP then
            p.units = p.units + (sum - p.sum)
            p.secs = p.secs + gap
        end
        p.at = now
    elseif sum < p.sum then
        p.units, p.secs, p.at = 0, 0, now
    end
    p.sum = sum
    return p
end

local function ProgressSum(objs)
    local s = 0
    for _, o in ipairs(objs) do s = s + (o.have or (o.done and 1 or 0)) end
    return s
end

local function LogIds()
    local Tidy = E.QuestLogTidy
    local out = {}
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        local q = tonumber(Plain(e.questID))
        if q then out[#out + 1] = { id = q, title = Plain(e.title), complete = e.complete } end
    end
    return out
end
QM.LogIds = LogIds

function QM:ScanPace()
    local now = Now()
    for _, e in ipairs(LogIds()) do
        local objs = QM.LogObjectives(e.id)
        if #objs > 0 then QM.NotePace(self.pace, e.id, ProgressSum(objs), now) end
    end
end

local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    s = math.max(0, math.floor((s or 0) + 0.5))
    if s < 60 then return (L["%d sec"]):format(s) end
    return (L["%d min"]):format(math.ceil(s / 60))
end
QM.FormatTime = FormatTime

-- Seconds from you to a map point (x, y 0-1), and how sure: travel planner
-- when it can, straight line on foot otherwise.
function QM.TravelTo(map, x, y, from)
    local IT, T = E.Itinerary, E.Travel
    if not (T and T.ToWorld) then return nil end
    local a = from or (T.PlayerWorld and T:PlayerWorld())
    local b = T.ToWorld(map, x, y)
    if not (a and b) then return nil end
    if IT and IT.Leg then
        local ok, secs = pcall(IT.Leg, a, b)
        if ok and type(secs) == "number" and secs < 1e8 then return secs, b end
        return nil
    end
    if a.cont ~= b.cont then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / (T.Speed and T:Speed() or 7), b
end

-- To the objective (when not complete) and on to the hand-in: seconds or nil, and
-- what was counted.
function QM.TripSeconds(q, complete)
    local RO = E.RouteOptimizer
    if not (RO and RO.QuestPlace) then return nil end
    local hand = RO.QuestPlace(q, true)
    if complete then
        if not hand then return nil end
        return (QM.TravelTo(hand.map, hand.x, hand.y)), "handin"
    end
    local spot = RO.QuestPlace(q, false)
    if not spot then return nil end
    local toObj, at = QM.TravelTo(spot.map, spot.x, spot.y)
    if not toObj then return nil end
    if not hand then return toObj, "objective" end
    local back = QM.TravelTo(hand.map, hand.x, hand.y, at)
    if not back then return toObj, "objective" end
    return toObj + back, "both"
end

function QM:Progress(q)
    local objs = QM.LogObjectives(q)
    local complete = false
    for _, e in ipairs(LogIds()) do if e.id == q then complete = e.complete end end
    local travel = QM.TripSeconds(q, true)
    local p = QM.Predict(objs, self.pace[q], travel)
    p.complete = complete
    return p
end

function QM.ProgressText(q, p)
    local head = (L["%s: %d%% done"]):format(Title(q), p.pct)
    if p.left == 0 or p.complete then
        return head .. (p.seconds and (", " .. (L["about %s to the hand-in (estimate)"]):format(FormatTime(p.seconds))) or "") .. "."
    end
    if p.paced then
        return head .. ", " .. (L["%d to go: about %s at your pace this session (estimate)"]):format(p.left, FormatTime(p.seconds)) .. "."
    end
    return head .. ", " .. (L["%d to go; no pace yet this session"]):format(p.left) .. "."
end

local function PastTime(q)
    local t = AetherGuideDB and AetherGuideDB.questRate
    local r = type(t) == "table" and t[q]
    return type(r) == "table" and tonumber(r.sec) or nil
end

function QM:SayLeft(q)
    local list = q and { { id = q } } or LogIds()
    if #list == 0 then return Say(L["Your quest log is empty."]) end
    if not q then Say(L["How far along your quests are:"]) end
    for _, e in ipairs(list) do
        if OnQuest(e.id) then
            local p = self:Progress(e.id)
            local line = QM.ProgressText(e.id, p)
            local past = PastTime(e.id)
            if past then line = line .. " " .. (L["Last time it took you %s in all."]):format(FormatTime(past)) end
            if q then Say(line) else AetherGuide.Out("  " .. line) end
        elseif q then
            Say((L["%s isn't in your quest log."]):format(Title(e.id)))
        end
    end
    AetherGuide.Out("  " .. L["Times are estimates: your pace this session and the trip to the hand-in."])
end

---------------------------------------------------------------------------
-- 8033 Timed quest feasibility
---------------------------------------------------------------------------
-- "likely", "tight", "unlikely" or "unknown". Pure.
function QM.Feasibility(left, need)
    left, need = tonumber(left), tonumber(need)
    if not left or not need then return "unknown" end
    if need * QM.MARGIN <= left then return "likely" end
    if need <= left then return "tight" end
    return "unlikely"
end

local VERDICT = {
    likely = L["there should be time"],
    tight = L["it's tight: go straight there"],
    unlikely = L["it's unlikely in time: drop it and take it again when you're ready"],
    unknown = L["we can't tell how long the trip is"],
}
QM.VERDICT = VERDICT

-- Quests with a timer running: { { id, left } }.
function QM.Timers()
    local out = {}
    if not (GetQuestTimers and GetQuestIndexForTimer and GetQuestLogTitle) then return out end
    local times = { GetQuestTimers() }
    for i = 1, #times do
        local idx = tonumber(Plain(GetQuestIndexForTimer(i)))
        local qid = idx and tonumber(Plain(select(8, GetQuestLogTitle(idx))))
        local left = tonumber(Plain(times[i]))
        if qid and left then out[#out + 1] = { id = qid, left = left } end
    end
    return out
end

-- One timed quest: { id, left, need, what, verdict, objective }.
function QM:TimedCheck(t)
    local complete = false
    for _, e in ipairs(LogIds()) do if e.id == t.id then complete = e.complete end end
    local trip, what = QM.TripSeconds(t.id, complete)
    local need = trip
    local p = QM.Predict(QM.LogObjectives(t.id), self.pace[t.id], nil)
    if not complete and p.paced and need then need = need + p.seconds end
    return { id = t.id, left = t.left, need = need, what = what, paced = p.paced and not complete,
             verdict = QM.Feasibility(t.left, need), complete = complete }
end

QM.timedCache = {}
function QM:TimedCached(t)
    local c = self.timedCache[t.id]
    if c and Now() - c.at < 3 and c.left - t.left < 4 then return c.check end
    local check = self:TimedCheck(t)
    self.timedCache[t.id] = { at = Now(), check = check, left = t.left }
    return check
end

function QM.TimedText(c)
    local parts = { (L["%s: %s left"]):format(Title(c.id), FormatTime(c.left)) }
    if c.need then
        local what = c.complete and L["the trip to the hand-in"]
            or (c.what == "both" and L["the trip to the objective and the hand-in"] or L["the trip to the objective"])
        if c.paced then what = what .. " " .. L["and the rest at your pace"] end
        parts[#parts + 1] = (L["%s is about %s (estimate)"]):format(what, FormatTime(c.need))
    end
    parts[#parts + 1] = VERDICT[c.verdict]
    return table.concat(parts, "; ") .. "."
end

function QM:SayTimed()
    local list = QM.Timers()
    if #list == 0 then return Say(L["No quest in your log has a timer running."]) end
    Say(L["Timed quests:"])
    for _, t in ipairs(list) do AetherGuide.Out("  " .. QM.TimedText(self:TimedCheck(t))) end
    AetherGuide.Out("  " .. L["Trip times are estimates from the travel planner; fights and waits aren't counted unless you've made progress this session."])
end

QM.warned = {}
local scanDirty = true
E:OnGameEvent("QUEST_LOG_UPDATE", "QuestObjectives", function() scanDirty = true end)
local function HasTimers() return GetQuestTimers and select("#", GetQuestTimers()) > 0 or false end
E:RegisterNavigationTask("questObjectives", 3, function() return scanDirty or HasTimers() end, function()
    if InCombatLockdown and InCombatLockdown() then return end
    if scanDirty then scanDirty = false; QM:ScanPace() end
    if not E:GetSetting("timedQuestAdvice") then return end
    for _, t in ipairs(QM.Timers()) do
        local c = QM:TimedCached(t)
        if (c.verdict == "tight" or c.verdict == "unlikely") and QM.warned[t.id] ~= c.verdict then
            QM.warned[t.id] = c.verdict
            Say(QM.TimedText(c))
        end
    end
end)

E:RegisterNoteLine("timedQuest", function(step)
    if not E:GetSetting("timedQuestAdvice") or type(step) ~= "table" then return nil end
    local q = tonumber(step.questId)
    if not q then return nil end
    for _, t in ipairs(QM.Timers()) do
        if t.id == q then
            local c = QM:TimedCached(t)
            local color = (c.verdict == "unlikely" and "danger") or (c.verdict == "tight" and "warning") or "accent"
            return E:ColorText(color, QM.TimedText(c))
        end
    end
    local QFl = E.QuestFailure
    if step.action == "ACCEPT" and QFl and QFl.timed and QFl.timed[q] then
        return E:ColorText("warning", L["This quest has a timer: be ready to go before you take it."])
    end
    return nil
end, 14)
