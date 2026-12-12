-- AetherGuide/QuestState.lua
-- 9.0 work order 17, quest state and unusual objectives (9141-9150). Built on
-- the quest facts (QuestObjectives.lua, AetherGuide_QuestFacts), the quest
-- reference and giver index (QuestIntel.lua), the escort helper, quest
-- failure and recovery, and the quest log plan. Everything here reads what
-- the add-on already has; where the data says nothing, the text says so.
--   * 9141 Objective kinds: each objective is a kill, an item, a place to
--     explore, a talk, a scripted event, an object, a standing or a spell,
--     each with its own instruction (in /ag quest explain and /ag quest kinds).
--   * 9142 Credit: /ag quest credit says when what you see can't prove the
--     quest will count for you (scripted credit, group kills, shared loot,
--     escorts), and a line under the step says it while you're in a group.
--   * 9143 Item use: /ag quest use says which documented items the quest
--     needs, whether they're in your bags and on what or where to use them.
--     It never uses an item.
--   * 9144 Starter items: /ag quest starters lists the items that begin a
--     quest on the loaded routes, how the data says you get them and what
--     the quest asks of you first.
--   * 9145 Availability: /ag quest when says what the data documents about
--     when a quest is offered (world events, standings, quests that close
--     it), and says plainly when nothing is known.
--   * 9146 Breadcrumbs: /ag quest resume works back through a chain and says
--     which earlier quests you need and which were optional lead-ins.
--   * 9147 Turn-ins: /ag quest turnin lists every place the loaded routes
--     hand a quest in, with the condition for each and which one is yours.
--   * 9148 Reward space: a line under a hand-in step when your bags may not
--     have room for the reward, and says so when a bag can't be read.
--   * 9149 Repeatable: daily, repeatable, one time or unknown, in the quest
--     log plan (/ag tidy plan) and /ag quest repeat.
--   * 9150 Reconcile: /ag quest reconcile compares what the route expects
--     of your quest log with what's in it, and says how to fix each gap by
--     hand. Nothing is changed for you.
-- Nothing is saved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QS = {}
E.QuestState = QS

QS.SHOW = 12          -- rows a list shows

E:RegisterSetting({
    key = "questCreditNotes", section = "quests", default = true,
    label = L["Quest credit notes"],
    tooltip = L["In a group, a line under the step when the quest data can't say whether your party's kills or loot count for you. /ag quest credit shows it for any quest."],
})
E:RegisterSetting({
    key = "rewardSpaceCheck", section = "quests", default = true,
    label = L["Reward bag space"],
    tooltip = L["A line under a hand-in step when your bags may not have room for the reward."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function QM() return E.QuestMastery or {} end

---------------------------------------------------------------------------
-- 9141 Objective type adapter (pure)
---------------------------------------------------------------------------
QS.KINDS = { "kill", "item", "explore", "dialogue", "scripted", "object", "reputation", "spell", "unknown" }

QS.INSTRUCTION = {
    kill = L["Kill: defeat the creatures named. Each kill the game credits to you counts."],
    item = L["Collect: loot or gather the items. They count while they're in your bags, so don't sell or destroy them."],
    explore = L["Explore: walk into the place the quest names. It counts when you arrive."],
    dialogue = L["Talk: speak to the person the quest names and pick the quest's line in the conversation."],
    scripted = L["Event: do what the quest text says (use an item, help or watch). It counts when the game's script credits you, not on a kill alone."],
    object = L["Use: click the object the quest names."],
    reputation = L["Standing: earn reputation with the faction until you reach the standing named."],
    spell = L["Cast: use the spell or ability on the target or at the place the quest names."],
    unknown = L["The game doesn't say what kind of objective this is: read the quest text."],
}

QS.LABEL = {
    kill = L["kill"], item = L["item"], explore = L["explore"], dialogue = L["talk"], scripted = L["event"],
    object = L["object"], reputation = L["standing"], spell = L["spell"], unknown = L["unknown"],
}

-- The quest log's objective type, by what the game calls it.
QS.LOG_KIND = { monster = "kill", player = "kill", item = "item", object = "object", event = "scripted",
    log = "scripted", progressbar = "scripted", reputation = "reputation", spell = "spell" }

-- The kind of one quest log objective, helped by the facts. Pure.
function QS.LogKind(o, f)
    f = f or {}
    local kind = QS.LOG_KIND[tostring(o and o.kind or ""):lower()]
    if kind == "scripted" and type(f.t) == "table" then return "explore" end
    if kind == "kill" and f.c and not f.k then return "scripted" end
    return kind or "unknown"
end

-- Each objective with its kind and instruction: { { kind, text, done,
-- instruction } }. From the quest log when the quest is in it, else from the
-- facts. A quest with no objectives at all is a talk or delivery. Pure on look
-- (facts(q), log(q), npc(id), itemName(id), object(id)).
function QS.Adapt(q, look)
    local out = {}
    q = tonumber(q)
    if not q then return out end
    local f = look.facts(q) or {}
    local function add(kind, text, done)
        out[#out + 1] = { kind = kind, text = text, done = done, instruction = QS.INSTRUCTION[kind] }
    end
    local log = look.log and look.log(q) or {}
    if #log > 0 then
        for _, o in ipairs(log) do add(QS.LogKind(o, f), o.text, o.done) end
        return out
    end
    local function npc(id) local n = look.npc and look.npc(id); return n and n.name or (L["creature %d"]):format(id) end
    for _, id in ipairs(f.k or {}) do add("kill", npc(id)) end
    for _, id in ipairs(f.c or {}) do add("scripted", npc(id)) end
    for _, id in ipairs(f.o or {}) do
        local o = look.object and look.object(id)
        add("object", o and o.name or (L["object %d"]):format(id))
    end
    for _, id in ipairs(f.i or {}) do add("item", look.itemName and look.itemName(id) or (L["item %d"]):format(id)) end
    if type(f.t) == "table" then add("explore", type(f.t[1]) == "string" and f.t[1] or L["Reach the place the quest names"]) end
    if type(f.r) == "table" and f.r[1] then add("reputation", look.faction and look.faction(f.r[1]) or (L["faction %d"]):format(f.r[1])) end
    for _, id in ipairs(f.sp or {}) do add("spell", look.spell and look.spell(id) or (L["spell %d"]):format(id)) end
    if #out == 0 and look.facts(q) then add("dialogue", L["Talk to whoever the quest names, or deliver what it gives you"]) end
    return out
end

-- One instruction per kind, in the order they first appear. Pure.
function QS.KindLines(rows)
    local seen, out = {}, {}
    for _, r in ipairs(rows) do
        if not seen[r.kind] then seen[r.kind] = true; out[#out + 1] = r.instruction end
    end
    return out
end

---------------------------------------------------------------------------
-- 9142 Credit uncertainty (pure)
---------------------------------------------------------------------------
-- look = { facts(q), grouped, escort(q) -> true, log(q) }. Returns lines, empty
-- when what you see is enough to tell. Pure.
function QS.CreditNotes(q, look)
    local out = {}
    q = tonumber(q)
    if not q then return out end
    local f = look.facts(q)
    if not f then
        out[#out + 1] = L["The quest data doesn't cover this quest, so it can't say how credit works for it."]
        return out
    end
    if f.c then
        out[#out + 1] = L["Credit comes from the game's script: a kill or click you saw may not count until the quest log moves."]
    end
    if look.escort and look.escort(q) then
        out[#out + 1] = L["The data doesn't say how close to the escort you must stay for it to count."]
    end
    if look.grouped then
        if f.k or f.c then
            out[#out + 1] = L["In a group: the data doesn't say whether your party's kills count for you on this quest. Check the quest log after each kill."]
        end
        if f.i then
            out[#out + 1] = L["In a group: the data doesn't say whether these items drop for everyone or only for one looter."]
        end
    end
    local log = look.log and look.log(q) or {}
    for _, o in ipairs(log) do
        if QS.LogKind(o, f) == "unknown" then
            out[#out + 1] = (L["The game doesn't say what kind of objective \"%s\" is, so progress you see may not be the whole rule."]):format(o.text)
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9143 Quest item use readiness (pure; never uses an item)
---------------------------------------------------------------------------
-- look = { facts(q), itemName(id), count(id), npc(id), object(id), mapName(map) }.
-- Returns { { item, name, have, given, targets = { text } } } for each item the
-- quest giver hands you (s) or the quest needs (n). Pure.
function QS.ItemUse(q, look)
    local out = {}
    local f = look.facts(tonumber(q) or 0)
    if not f then return out end
    local targets = {}
    for _, id in ipairs(f.c or {}) do
        local n = look.npc and look.npc(id)
        targets[#targets + 1] = (L["Use it on %s."]):format(n and n.name or (L["creature %d"]):format(id))
    end
    for _, id in ipairs(f.o or {}) do
        local o = look.object and look.object(id)
        targets[#targets + 1] = (L["Use it at %s."]):format(o and o.name or (L["object %d"]):format(id))
    end
    if type(f.t) == "table" and f.t[2] then
        local map = look.mapName and look.mapName(f.t[2]) or (L["Map %d"]):format(f.t[2])
        targets[#targets + 1] = (L["Use it at %s (%.0f, %.0f)."]):format(map, f.t[3] or 0, f.t[4] or 0)
    end
    local items = {}
    if f.s then items[#items + 1] = { id = f.s, given = true } end
    for _, i in ipairs(f.n or {}) do items[#items + 1] = { id = i } end
    for _, it in ipairs(items) do
        out[#out + 1] = { item = it.id, name = look.itemName(it.id), have = tonumber(look.count(it.id)) or 0,
            given = it.given or false, targets = targets }
    end
    return out
end

-- The lines for ItemUse's rows. Pure.
function QS.ItemUseLines(rows)
    local out = {}
    if #rows == 0 then return { L["The quest data lists no item to use for this quest."] } end
    for _, r in ipairs(rows) do
        if r.have > 0 then
            out[#out + 1] = (L["%s: in your bags, ready."]):format(r.name)
        elseif r.given then
            out[#out + 1] = (L["%s: not in your bags. The quest giver hands it out: /ag recover says how to get it back."]):format(r.name)
        else
            out[#out + 1] = (L["%s: not in your bags yet. /ag quest items says where it comes from."]):format(r.name)
        end
    end
    if #rows[1].targets > 0 then
        for _, t in ipairs(rows[1].targets) do out[#out + 1] = "  " .. t end
    else
        out[#out + 1] = "  " .. L["The data doesn't say where or on what to use it: read the quest text."]
    end
    out[#out + 1] = L["AetherGuide never uses an item for you."]
    return out
end

---------------------------------------------------------------------------
-- 9144 Quest starter item index (pure)
---------------------------------------------------------------------------
-- From the guides' pickups that start from an item (step.item). look = {
-- item(id) -> questItems record or nil, ref(q) -> { level, side, pre }, rep(q)
-- -> questRep record, itemName(id) }. Returns { [item] = { item, name, quests
-- = { q }, how ("drop", "vendor", "container", "unknown"), level, side, pre } }.
function QS.StarterIndex(guides, look)
    local out = {}
    for _, g in pairs(guides or {}) do
        for _, s in ipairs(type(g) == "table" and g.steps or {}) do
            local item, q = tonumber(s.item), tonumber(s.questId)
            if s.action == "ACCEPT" and item and q then
                local e = out[item]
                if not e then
                    local rec = look.item and look.item(item)
                    local how = "unknown"
                    if type(rec) == "table" then
                        if type(rec[4]) == "table" and #rec[4] > 0 then how = "vendor"
                        elseif type(rec[2]) == "table" and #rec[2] > 0 then how = "drop"
                        elseif type(rec[5]) == "table" and #rec[5] > 0 then how = "container" end
                    end
                    e = { item = item, name = s.itemName or (look.itemName and look.itemName(item)) or (L["item %d"]):format(item),
                        quests = {}, how = how, seen = {} }
                    out[item] = e
                end
                if not e.seen[q] then
                    e.seen[q] = true
                    e.quests[#e.quests + 1] = q
                    local ref = look.ref and look.ref(q)
                    local rep = look.rep and look.rep(q)
                    local lvl = tonumber(s.minLevel) or (rep and tonumber(rep.rl)) or (ref and ref.level)
                    if lvl and (not e.level or lvl < e.level) then e.level = lvl end
                    e.side = e.side or (ref and ref.side) or (rep and rep.sd)
                    for _, p in ipairs(ref and ref.pre or {}) do e.pre = e.pre or {}; e.pre[#e.pre + 1] = p end
                end
            end
        end
    end
    for _, e in pairs(out) do e.seen = nil; table.sort(e.quests) end
    return out
end

QS.HOW = {
    drop = L["dropped by creatures"], vendor = L["sold by a vendor"], container = L["found in a container"],
    unknown = L["the data doesn't say how you get it"],
}

function QS.StarterLine(e)
    local names = {}
    for _, q in ipairs(e.quests) do names[#names + 1] = Title(q) end
    local text = (L["%s starts %s: %s"]):format(e.name, table.concat(names, ", "), QS.HOW[e.how] or QS.HOW.unknown)
    local needs = {}
    if e.level then needs[#needs + 1] = (L["level %d"]):format(e.level) end
    if e.side == "A" then needs[#needs + 1] = L["Alliance"] elseif e.side == "H" then needs[#needs + 1] = L["Horde"] end
    for _, p in ipairs(e.pre or {}) do needs[#needs + 1] = (L["%s first"]):format(Title(p)) end
    if #needs > 0 then text = text .. " (" .. (L["needs %s"]):format(table.concat(needs, ", ")) .. ")" end
    return text .. "."
end

---------------------------------------------------------------------------
-- 9145 Quest giver availability windows (pure)
---------------------------------------------------------------------------
-- look = { facts(q), rep(q), event(q) -> { title, start, finish } or title,
-- now, standing(faction) -> 1-8, done(q), onQuest(q), factionName(id),
-- standingWord(n), duration(seconds) }. Returns { known, lines }.
QS.STANDING = { L["Hated"], L["Hostile"], L["Unfriendly"], L["Neutral"], L["Friendly"], L["Honored"], L["Revered"], L["Exalted"] }

function QS.Availability(q, look)
    q = tonumber(q)
    local lines, known = {}, false
    local f = look.facts and look.facts(q) or {}
    local rep = look.rep and look.rep(q)
    local ev = look.event and look.event(q)
    if ev then
        known = true
        local title = type(ev) == "table" and ev.title or tostring(ev)
        local now = look.now or 0
        if type(ev) == "table" and ev.start and ev.finish then
            local dur = look.duration or function(s) return tostring(math.floor(s / 3600)) .. "h" end
            if ev.start <= now and ev.finish > now then
                lines[#lines + 1] = (L["Only during %s: on now, %s left."]):format(title, dur(ev.finish - now))
            elseif ev.start > now then
                lines[#lines + 1] = (L["Only during %s: starts in %s."]):format(title, dur(ev.start - now))
            else
                lines[#lines + 1] = (L["Only during %s, and the calendar shows no date for it."]):format(title)
            end
        else
            lines[#lines + 1] = (L["Only during %s, and the calendar shows no date for it."]):format(title)
        end
    end
    local function standing(t, fmt)
        if type(t) ~= "table" or not t[1] then return end
        known = true
        local name = look.factionName and look.factionName(t[1]) or (L["faction %d"]):format(t[1])
        local now = look.standing and look.standing(t[1])
        local text = fmt:format(QS.STANDING[tonumber(t[2]) or 4] or "?", name)
        if now then text = text .. " " .. (L["(you're %s)"]):format(QS.STANDING[now] or "?") end
        lines[#lines + 1] = text
    end
    standing(rep and rep.mn, L["Offered from %s with %s."])
    standing(rep and rep.mx, L["No longer offered at %s with %s."])
    for _, x in ipairs(f.x or {}) do
        known = true
        local state = look.done and look.done(x) and L["done"] or (look.onQuest and look.onQuest(x)) and L["in your log"] or L["not taken"]
        lines[#lines + 1] = (L["Closed for good once you take %s (%s)."]):format(Title(x), state)
    end
    if not known then
        lines[#lines + 1] = L["Availability unknown: the data has no time, event or phase limits for this quest giver. That doesn't mean there are none."]
    end
    return { known = known, lines = lines }
end

---------------------------------------------------------------------------
-- 9146 Quest chain breadcrumb recovery (pure)
---------------------------------------------------------------------------
-- Works back from q through the quests it needs first. look = { ref(q), facts(q),
-- done(q), onQuest(q), leadIns(q) -> { breadcrumb quests that point at q },
-- giver(q) -> { name, mapName, x, y } }. Returns { need = { q, ... } (in the
-- order to do them), optional = { q, ... } (skipped lead-ins you don't need),
-- start = q (the first quest to take now), lines }.
function QS.ChainRecovery(q, look, maxDepth)
    q = tonumber(q)
    local out = { need = {}, optional = {}, lines = {} }
    if not q then return out end
    local seen, order = {}, {}
    local function walk(cur, depth)
        if seen[cur] or depth > (maxDepth or 12) then return end
        seen[cur] = true
        local ref = look.ref(cur)
        for _, p in ipairs(ref and ref.pre or {}) do
            if not look.done(p) then walk(p, depth + 1) end
        end
        if cur ~= q and not look.done(cur) then order[#order + 1] = cur end
    end
    walk(q, 0)
    out.need = order
    for _, b in ipairs(look.leadIns and look.leadIns(q) or {}) do
        if not look.done(b) and not look.onQuest(b) then out.optional[#out.optional + 1] = b end
    end
    local function where(x)
        local g = look.giver and look.giver(x)
        if not g then return "" end
        if g.x then return " " .. (L["from %s in %s (%.0f, %.0f)"]):format(g.name, g.mapName or "?", g.x, g.y) end
        return " " .. (L["from %s"]):format(g.name)
    end
    if look.done(q) then
        out.lines[#out.lines + 1] = (L["%s is done already."]):format(Title(q))
        return out
    end
    if #order == 0 then
        out.start = q
        out.lines[#out.lines + 1] = (L["Nothing earlier is missing: take %s%s."]):format(Title(q), where(q))
    else
        local first
        for _, x in ipairs(order) do if not look.onQuest(x) then first = x; break end end
        out.start = first or order[1]
        out.lines[#out.lines + 1] = (L["%s needs %d earlier quests you haven't done:"]):format(Title(q), #order)
        for i, x in ipairs(order) do
            local state = look.onQuest(x) and (" (" .. L["in your log"] .. ")") or ""
            out.lines[#out.lines + 1] = ("  %d. %s%s%s"):format(i, Title(x), state, where(x))
        end
        out.lines[#out.lines + 1] = (L["Start with %s."]):format(Title(out.start))
    end
    for _, b in ipairs(out.optional) do
        out.lines[#out.lines + 1] = (L["You skipped %s: it's only a lead-in, so you don't need it."]):format(Title(b))
    end
    return out
end

---------------------------------------------------------------------------
-- 9147 Quest turn-in destination resolver (pure)
---------------------------------------------------------------------------
QS.CONDITION_FIELDS = { "faction", "class", "race", "choice", "profession" }
QS.CONDITION_WORD = { faction = L["faction"], class = L["class"], race = L["race"], choice = L["route choice"], profession = L["profession"] }

-- Every distinct hand-in for q in the guides: { { npc, map, x, y, guide,
-- conditions = { field = value }, applies } }, the ones that apply to you
-- first. applies(step) says whether a step is for you. Pure.
function QS.TurnIns(q, guides, applies)
    q = tonumber(q)
    local out, byKey = {}, {}
    for _, g in pairs(guides or {}) do
        for _, s in ipairs(type(g) == "table" and g.steps or {}) do
            if s.action == "TURNIN" and tonumber(s.questId) == q then
                local key = ("%s|%s|%s|%s"):format(tostring(s.npc or s.npcId or ""), tostring(s.zoneMapId or ""),
                    s.x and math.floor(s.x + 0.5) or "", s.y and math.floor(s.y + 0.5) or "")
                local cond = {}
                for _, k in ipairs(QS.CONDITION_FIELDS) do
                    if s[k] ~= nil and s[k] ~= "Both" then cond[k] = type(s[k]) == "table" and table.concat(s[k], "/") or tostring(s[k]) end
                end
                local ok = applies and applies(s) and true or false
                local e = byKey[key]
                if not e then
                    e = { npc = s.npc or s.npcName, map = tonumber(s.zoneMapId), x = s.x, y = s.y, guide = g.id,
                        conditions = cond, applies = ok }
                    byKey[key] = e
                    out[#out + 1] = e
                elseif ok then
                    e.applies = true
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.applies ~= b.applies then return a.applies end
        return tostring(a.guide) < tostring(b.guide)
    end)
    return out
end

function QS.TurnInLine(e, mapName)
    local who = e.npc and tostring(e.npc) or L["the quest's ender"]
    local text = who
    if e.map and e.x then text = (L["%s in %s (%.0f, %.0f)"]):format(who, mapName(e.map), e.x, e.y) end
    local cond = {}
    for _, k in ipairs(QS.CONDITION_FIELDS) do if e.conditions[k] then cond[#cond + 1] = QS.CONDITION_WORD[k] .. " " .. e.conditions[k] end end
    if #cond > 0 then text = text .. ": " .. (L["only for %s"]):format(table.concat(cond, ", ")) end
    return text .. (e.applies and (" (" .. L["yours"] .. ")") or "")
end

---------------------------------------------------------------------------
-- 9148 Quest reward capacity check (pure)
---------------------------------------------------------------------------
-- bags = { { free = n or nil (unknown), family = n or nil } }; rewards = items
-- the reward adds (nil when unknown). Returns { status ("ok", "short", "full",
-- "unknown", "noreward"), free, unknownBags, need }.
function QS.RewardSpace(bags, rewards)
    local free, unknown = 0, 0
    for _, b in ipairs(bags or {}) do
        if b.free == nil then unknown = unknown + 1
        elseif (b.family or 0) == 0 then free = free + b.free end
    end
    local r = { free = free, unknownBags = unknown, need = rewards }
    if rewards == 0 then r.status = "noreward"; return r end
    if rewards == nil then
        -- How many items the reward is isn't known: only a full bag is certain.
        if free > 0 then r.status = "ok" elseif unknown > 0 then r.status = "unknown" else r.status = "full" end
        return r
    end
    if free >= rewards then r.status = "ok"
    elseif unknown > 0 then r.status = "unknown"
    elseif free == 0 then r.status = "full"
    else r.status = "short" end
    return r
end

function QS.RewardSpaceLine(r)
    if r.status == "full" then return L["Your bags are full: make room before you hand this in, or the reward can't be taken."] end
    if r.status == "short" then
        return (L["The reward needs %d bag slots and you have %d free: make room first."]):format(r.need, r.free)
    end
    if r.status == "unknown" then
        return (L["%d free bag slots counted, but %d bags couldn't be read: check you have room for the reward."]):format(r.free, r.unknownBags)
    end
    return nil
end

---------------------------------------------------------------------------
-- 9149 Quest repeatability classifier (pure)
---------------------------------------------------------------------------
-- look = { rep(q), daily(q) -> true/false/nil (the game's own word, when the
-- quest window or log said), steps(q) -> route steps for q }. Returns kind
-- ("daily", "repeatable", "once", "unknown") and where it came from.
function QS.Repeatability(q, look)
    q = tonumber(q)
    local daily = look.daily and look.daily(q)
    if daily == true then return "daily", L["the game"] end
    for _, s in ipairs(look.steps and look.steps(q) or {}) do
        if s.daily then return "daily", L["the route"] end
        if s.repeatable then return "repeatable", L["the route"] end
    end
    local rep = look.rep and look.rep(q)
    if rep and rep.p then return "repeatable", L["the quest data"] end
    for _, s in ipairs(look.steps and look.steps(q) or {}) do
        if s.oneTime then return "once", L["the route"] end
    end
    if rep then return "once", L["the quest data"] end
    return "unknown", nil
end

QS.REPEAT_WORD = { daily = L["daily"], repeatable = L["repeatable"], once = L["one time"], unknown = L["unknown"] }

-- Rows grouped by kind, in a fixed order. rows = { { questID, ... } }. Pure.
function QS.GroupByRepeat(rows, look)
    local groups = { daily = {}, repeatable = {}, once = {}, unknown = {} }
    for _, r in ipairs(rows) do
        local kind = QS.Repeatability(r.questID, look)
        r.repeatKind = kind
        table.insert(groups[kind], r)
    end
    return groups
end

---------------------------------------------------------------------------
-- 9150 Quest log reconciliation (pure)
---------------------------------------------------------------------------
-- What the route assumes at idx against what the game shows. look = {
-- applies(step, i), done(q), onQuest(q), logIds = { q, ... }, mapName(map) }.
-- Returns { issues = { { quest, kind, step, fix } }, ok = n }.
--   kind "stillInLog"  route passed the hand-in, the quest is still in your log
--   kind "missing"     route passed the pickup (not the hand-in), the quest is in neither
--   kind "notHandedIn" route passed the hand-in, the game has it neither done nor in the log
--   kind "offRoute"    in your log, but this route never mentions it
function QS.Reconcile(guide, idx, look)
    local out = { issues = {}, ok = 0 }
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return out end
    idx = tonumber(idx) or 1
    local acc, tin, mentioned = {}, {}, {}
    for i, s in ipairs(guide.steps) do
        local q = tonumber(s.questId)
        if q then
            mentioned[q] = true
            if look.applies(s, i) then
                if s.action == "ACCEPT" and not acc[q] then acc[q] = i end
                if s.action == "TURNIN" then tin[q] = i end
            end
        end
    end
    local function add(q, kind, step, fix) out.issues[#out.issues + 1] = { quest = q, kind = kind, step = step, fix = fix } end
    local qs = {}
    for q in pairs(acc) do qs[#qs + 1] = q end
    for q in pairs(tin) do if not acc[q] then qs[#qs + 1] = q end end
    table.sort(qs)
    for _, q in ipairs(qs) do
        local a, t = acc[q], tin[q]
        local done, on = look.done(q), look.onQuest(q)
        if t and t < idx then
            if done then out.ok = out.ok + 1
            elseif on then add(q, "stillInLog", t, (L["Hand it in (step %d): click that step in the step list to go back to it."]):format(t))
            else add(q, "notHandedIn", t, a and (L["Take it again from step %d, or skip its steps if you've dropped it on purpose."]):format(a)
                or L["Skip its steps if you've dropped it on purpose."]) end
        elseif a and a < idx then
            if done or on then out.ok = out.ok + 1
            else add(q, "missing", a, (L["Go back to step %d to pick it up, or skip its steps."]):format(a)) end
        else
            out.ok = out.ok + 1
        end
    end
    for _, q in ipairs(look.logIds or {}) do
        if not mentioned[q] then add(q, "offRoute", nil, L["This route doesn't use it: keep it, or drop it to free a slot (/ag tidy)."]) end
    end
    return out
end

QS.RECONCILE_WORD = {
    stillInLog = L["the route counts it handed in, but it's still in your log"],
    missing = L["the route expects it in your log, but it isn't"],
    notHandedIn = L["the route counts it handed in, but the game doesn't"],
    offRoute = L["in your log, not on this route"],
}

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Rep(q)
    local d = E.QuestFactsData
    return d and d.questRep and d.questRep[tonumber(q) or 0] or nil
end
QS.Rep = Rep

local function Grouped()
    return (Plain(IsInGroup and IsInGroup()) or Plain(IsInRaid and IsInRaid())) and true or false
end

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then return tonumber(Plain(C_Item.GetItemCount(id))) or 0 end
    return tonumber(Plain(GetItemCount and GetItemCount(id))) or 0
end

local function Standing(faction)
    local B = E.Branches
    return B and B.GetStanding and B:GetStanding(faction) or nil
end

local function FactionName(id)
    if GetFactionInfoByID then
        local ok, name = pcall(GetFactionInfoByID, id)
        name = ok and Plain(name)
        if type(name) == "string" and name ~= "" then return name end
    end
    return (L["faction %d"]):format(tonumber(id) or 0)
end

local function MapName(map) local m = QM().MapName; return m and m(map) or (L["Map %d"]):format(tonumber(map) or 0) end

-- The guides' pickups that are lead-ins for q (facts bc = q).
local function LeadIns(q)
    local d = E.QuestFactsData
    local out = {}
    for id, f in pairs(d and d.questFacts or {}) do if f.bc == q then out[#out + 1] = id end end
    table.sort(out)
    return out
end

local function Giver(q)
    local rep = Rep(q)
    local QI = E.QuestIntel
    if QI and QI.Givers then
        local ok, rows = pcall(QI.Givers, QI, q)
        local g = ok and type(rows) == "table" and rows[1]
        if g then
            local n = QM().Npc and QM().Npc(g.npc)
            return { name = n and n.name or (L["creature %d"]):format(tonumber(g.npc) or 0), map = g.map, mapName = MapName(g.map), x = g.x, y = g.y }
        end
    end
    if rep and type(rep.g) == "table" then
        return { name = L["the quest giver"], map = rep.g[1], mapName = MapName(rep.g[1]), x = rep.g[2], y = rep.g[3] }
    end
    return nil
end

-- The world event a quest belongs to, from the event guides' eventQuests.
local function EventFor(q)
    q = tonumber(q)
    for _, g in pairs(E:GetAllGuides() or {}) do
        local title = g.eventTitle
        if title then
            for _, s in ipairs(g.steps or {}) do
                local hit = tonumber(s.questId) == q
                for _, eq in ipairs(type(s.eventQuests) == "table" and s.eventQuests or {}) do if tonumber(eq) == q then hit = true end end
                if hit then
                    local EC = E.EventCountdown
                    local list = EC and EC.Read and select(2, pcall(EC.Read)) or {}
                    for _, ev in ipairs(type(list) == "table" and list or {}) do
                        if type(ev.title) == "string" and ev.title:lower():find(tostring(title):lower(), 1, true) then return ev end
                    end
                    return tostring(title)
                end
            end
        end
    end
    return nil
end

local function RouteStepsFor(q)
    local out = {}
    for _, g in pairs(E:GetAllGuides() or {}) do
        for _, s in ipairs(g.steps or {}) do if tonumber(s.questId) == q then out[#out + 1] = s end end
    end
    return out
end

local function Daily(q)
    if C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetLogIndexForQuestID then
        local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, q)
        i = ok and tonumber(Plain(i))
        if i then
            local ok2, info = pcall(C_QuestLog.GetInfo, i)
            local fr = ok2 and type(info) == "table" and tonumber(Plain(info.frequency))
            if fr then return fr == 1 end
        end
    end
    return nil
end

function QS.Look()
    local base = QM().Look and QM().Look() or {}
    base.facts = base.facts or QM().Facts or function() return nil end
    base.grouped = Grouped()
    base.escort = function(q)
        local d = E.QuestFactsData
        local ES = E.Escorts
        return (d and d.escortPaths and d.escortPaths[q]) and true or (ES and ES.IsEscort and ES:IsEscort(q)) or false
    end
    base.count = ItemCount
    base.mapName = MapName
    base.item = QM().Item
    base.rep = Rep
    base.event = EventFor
    base.now = (time and time()) or 0
    base.standing = Standing
    base.factionName = FactionName
    base.duration = function(s) local EC = E.EventCountdown; return EC and EC.Duration and EC.Duration(s) or tostring(math.floor(s / 60)) .. "m" end
    base.leadIns = LeadIns
    base.giver = Giver
    base.daily = Daily
    base.steps = RouteStepsFor
    base.done = base.done or QM().Done
    base.onQuest = base.onQuest or QM().OnQuest
    return base
end

-- Bags as RewardSpace reads them; a value the game hides counts as unknown.
function QS.ReadBags()
    local out = {}
    local f = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    if not f then return out end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local ok, n, family = pcall(f, bag)
        out[#out + 1] = { free = ok and tonumber(Plain(n)) or nil, family = ok and tonumber(Plain(family)) or nil }
    end
    return out
end

-- Reward items a hand-in adds: from the open quest window, else the route
-- step (a reward to pick or a set reward counts as one), else nil (unknown).
function QS.RewardCount(step)
    if QuestFrame and E.Plain(QuestFrame:IsShown()) == true and GetNumQuestRewards then
        local n = tonumber(Plain(GetNumQuestRewards())) or 0
        local c = tonumber(Plain(GetNumQuestChoices and GetNumQuestChoices())) or 0
        return n + (c > 0 and 1 or 0)
    end
    if type(step) == "table" and (step.reward or step.rewardByClass) then return 1 end
    if type(step) == "table" and step.noReward then return 0 end
    return nil
end

---------------------------------------------------------------------------
-- Under the step
---------------------------------------------------------------------------
E:RegisterNoteLine("questCredit", function(step)
    if not E:GetSetting("questCreditNotes") or type(step) ~= "table" or step.action ~= "COMPLETE" then return nil end
    if not Grouped() then return nil end
    local q = tonumber(step.questId)
    local f = q and QM().Facts and QM().Facts(q)
    if not (f and (f.k or f.c or f.i)) then return nil end
    return E:ColorText("muted", L["In a group, the data can't say whether shared kills or loot count for you. /ag quest credit says more."])
end, 75)

E:RegisterNoteLine("rewardSpace", function(step)
    if not E:GetSetting("rewardSpaceCheck") or type(step) ~= "table" or step.action ~= "TURNIN" then return nil end
    local r = QS.RewardSpace(QS.ReadBags(), QS.RewardCount(step))
    local line = QS.RewardSpaceLine(r)
    return line and E:ColorText("warning", line) or nil
end, 45)

---------------------------------------------------------------------------
-- /ag quest <word>
---------------------------------------------------------------------------
local function Arg(rest)
    local f = QM().QuestArg
    if f then return f(rest) end
    local QI = E.QuestIntel
    rest = tostring(rest or "")
    if rest:match("%S") then return QI and QI.FindQuest and QI.FindQuest(rest) end
    return QI and QI.StepQuest and QI.StepQuest()
end

local function Need(q, word)
    if q then return true end
    Say((L["Name a quest: /ag quest %s <quest name or id>."]):format(word))
    return false
end

function QS:SayKinds(q)
    Say((L["%s, by kind of objective:"]):format(E:ColorText("accent", Title(q))))
    local rows = QS.Adapt(q, QS.Look())
    if #rows == 0 then return AetherGuide.Out("  " .. L["The quest data doesn't cover this quest."]) end
    for _, r in ipairs(rows) do
        AetherGuide.Out(("  [%s] %s%s"):format(QS.LABEL[r.kind], tostring(r.text), r.done and (" (" .. L["done"] .. ")") or ""))
    end
    for _, l in ipairs(QS.KindLines(rows)) do AetherGuide.Out("  " .. l) end
end

function QS:SayCredit(q)
    local lines = QS.CreditNotes(q, QS.Look())
    Say((L["%s, how credit works:"]):format(E:ColorText("accent", Title(q))))
    if #lines == 0 then lines = { L["Nothing uncertain: what your quest log shows is what counts."] } end
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

function QS:SayUse(q)
    Say((L["%s, items to use:"]):format(E:ColorText("accent", Title(q))))
    for _, l in ipairs(QS.ItemUseLines(QS.ItemUse(q, QS.Look()))) do AetherGuide.Out("  " .. l) end
end

function QS:Starters()
    local look = QS.Look()
    look.ref = function(q) local QI = E.QuestIntel; return QI and QI.Ref and QI.Ref(q) end
    return QS.StarterIndex(E:GetAllGuides(), look)
end

function QS:SayStarters()
    local idx = self:Starters()
    local rows = {}
    for _, e in pairs(idx) do rows[#rows + 1] = e end
    table.sort(rows, function(a, b) return (a.level or 0) < (b.level or 0) or ((a.level or 0) == (b.level or 0) and a.item < b.item) end)
    if #rows == 0 then return Say(L["No loaded route starts a quest from an item."]) end
    Say(L["Items that start a quest on your loaded routes:"])
    for i, e in ipairs(rows) do
        if i > QS.SHOW then AetherGuide.Out(("  " .. L["and %d more"]):format(#rows - QS.SHOW)); break end
        AetherGuide.Out("  " .. QS.StarterLine(e))
    end
end

function QS:SayWhen(q)
    local r = QS.Availability(q, QS.Look())
    Say((L["%s, when it's offered:"]):format(E:ColorText("accent", Title(q))))
    for _, l in ipairs(r.lines) do AetherGuide.Out("  " .. l) end
end

function QS:SayResume(q)
    local QI = E.QuestIntel
    local look = QS.Look()
    look.ref = function(x) return QI and QI.Ref and QI.Ref(x) end
    for _, l in ipairs(QS.ChainRecovery(q, look).lines) do Say(l) end
end

function QS:SayTurnIn(q)
    local list = QS.TurnIns(q, E:GetAllGuides(), function(s) return E:IsStepApplicable(s) end)
    Say((L["%s, where to hand it in:"]):format(E:ColorText("accent", Title(q))))
    if #list == 0 then
        local ender = QM().Look and QM().Look().ender(q)
        return AetherGuide.Out("  " .. (ender and (L["Hand it in to %s."]):format(ender.name) or L["No loaded route hands it in, and the data doesn't say who takes it."]))
    end
    for _, e in ipairs(list) do AetherGuide.Out("  " .. QS.TurnInLine(e, MapName)) end
end

function QS:SayRepeat(q)
    local kind, from = QS.Repeatability(q, QS.Look())
    Say((L["%s: %s"]):format(Title(q), QS.REPEAT_WORD[kind]) .. (from and (" (" .. (L["from %s"]):format(from) .. ")") or ""))
end

function QS:SayReconcile()
    local _, idx, guide = E:GetActiveStep()
    if not guide then return Say(L["No guide is running."]) end
    local logIds = {}
    for _, e in ipairs(QM().LogIds and QM().LogIds() or {}) do logIds[#logIds + 1] = e.id end
    local r = QS.Reconcile(guide, idx, {
        applies = function(s, i) return E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) end,
        done = QM().Done or function() return false end, onQuest = QM().OnQuest or function() return false end,
        logIds = logIds,
    })
    if #r.issues == 0 then return Say((L["Your quest log matches the route (%d quests checked)."]):format(r.ok)) end
    Say((L["Your quest log against the route: %d to look at, %d fine."]):format(#r.issues, r.ok))
    for i, it in ipairs(r.issues) do
        if i > QS.SHOW then break end
        AetherGuide.Out(("  %s: %s. %s"):format(Title(it.quest), QS.RECONCILE_WORD[it.kind], it.fix))
    end
    Say(L["Nothing was changed: fix what you want by hand."])
end

local QK = E.QuestKnowledge
if QK and QK.AddSub then
    QK:AddSub("kinds", function(rest) local q = Arg(rest); if Need(q, "kinds") then QS:SayKinds(q) end end,
        L["each objective of a quest by kind, with how it counts"])
    QK:AddSub("credit", function(rest) local q = Arg(rest); if Need(q, "credit") then QS:SayCredit(q) end end,
        L["when what you see can't prove a quest counts for you"])
    QK:AddSub("use", function(rest) local q = Arg(rest); if Need(q, "use") then QS:SayUse(q) end end,
        L["the items a quest needs you to use, and on what"])
    QK:AddSub("starters", function() QS:SayStarters() end, L["items that start a quest on your routes"])
    QK:AddSub("when", function(rest) local q = Arg(rest); if Need(q, "when") then QS:SayWhen(q) end end,
        L["when a quest is offered, as far as the data knows"])
    QK:AddSub("resume", function(rest) local q = Arg(rest); if Need(q, "resume") then QS:SayResume(q) end end,
        L["how to get back into a chain you skipped into"])
    QK:AddSub("turnin", function(rest) local q = Arg(rest); if Need(q, "turnin") then QS:SayTurnIn(q) end end,
        L["every place a quest is handed in, and which is yours"])
    QK:AddSub("repeat", function(rest) local q = Arg(rest); if Need(q, "repeat") then QS:SayRepeat(q) end end,
        L["whether a quest is daily, repeatable or one time"])
    QK:AddSub("reconcile", function() QS:SayReconcile() end, L["your quest log against the route, with fixes to make by hand"])
end
