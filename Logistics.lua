-- AetherGuide/Logistics.lua
-- 8.1 Aether Logistics (phase 19), part one: what you carry and why.
--   * Inventory center (8181): every item in your bags sorted by what it's
--     for: your quests and route, your crafting projects, your goals, food
--     and supplies, quest leftovers, grey items, gear, trade goods, the rest.
--   * Quest items to keep (8182): each item objective in your quest log and
--     each item the route documents for a quest you're on, with how many you
--     hold in your bags and your bank, kept until the quest is handed in.
--   * Bank planner (8183): what to take out of the bank (needed soon), what
--     to put in (materials for a project that isn't your current one, trade
--     goods nothing needs yet), and what in the bank nothing you picked uses.
--   * Supply directory (8184): what your other characters on this realm and
--     side hold, as the game showed it the last time they logged in or
--     opened the bank (ProfessionAlts.lua notes it; nothing new is saved).
--   * Spare materials (8189): more than your projects need, the same thing
--     on several characters, split stacks, and trade goods no plan uses.
-- Everything here is advice. Nothing is ever moved, sold, deleted or mailed.
-- The pure functions work on a facts table (LG:Facts() reads the game), so
-- they are tested without the game. Part two is LogisticsPlans.lua.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LG = {}
E.Logistics = LG

LG.SHOW = 8             -- items listed per group before "and n more"
LG.LOOK = 40            -- route steps looked at ahead
LG.SPREAD = 2           -- the same material on this many characters is worth gathering on one
LG.CLASS_WEAPON, LG.CLASS_ARMOR, LG.CLASS_TRADE = 2, 4, 7

LG.PURPOSES = { "quest", "project", "goal", "supplies", "leftover", "junk", "gear", "trade", "other" }
LG.PURPOSE_LABEL = {
    quest = "Quests and your route", project = "Crafting projects", goal = "Your goals",
    supplies = "Food, drink, ammo and reagents", leftover = "Quest leftovers", junk = "Grey items",
    gear = "Gear", trade = "Trade goods", other = "Everything else",
}
LG.SUPPLY_LABEL = { food = "food", water = "drinks", ammo = "ammo", reagents = "reagents" }

local function Plain(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- Small pure helpers
---------------------------------------------------------------------------
local function Count(map, id) return map and tonumber(map[id]) or 0 end

-- An item's facts through the facts table's lookup (pure on f).
function LG.Item(f, id)
    local info = f and f.item and f.item(id)
    return type(info) == "table" and info or {}
end

function LG.Name(f, id)
    local n = LG.Item(f, id).name
    if type(n) == "string" and n ~= "" then return n end
    return (L["item #%s"]):format(tostring(id))
end

local function SortedIds(map)
    local ids = {}
    for id in pairs(map or {}) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    return ids
end

-- "Wolf Pelt: 3/8" -> "wolf pelt", 3, 8. Pure.
function LG.ParseObjective(text)
    if type(text) ~= "string" then return nil end
    local name, have, need = text:match("^%s*(.-)%s*:%s*(%d+)%s*/%s*(%d+)")
    if not name then
        have, need, name = text:match("^%s*(%d+)%s*/%s*(%d+)%s+(.-)%s*$")
    end
    if not name or name == "" then return nil end
    return name:lower(), tonumber(have), tonumber(need), name
end

-- Your id among what's held, by a lowercase name. Pure on f.
function LG.IdByName(f, name)
    if not name then return nil end
    for _, part in ipairs({ f.bags or {}, f.bank or {} }) do
        for id in pairs(part) do
            local n = LG.Item(f, id).name
            if type(n) == "string" and n:lower() == name then return id end
        end
    end
    return nil
end

-- The other characters' snapshots on your realm and side: { {key, name, bags, bank, time, bankTime} }.
function LG.Others(f)
    local out = {}
    local mine = (f.chars or {})[f.me] or {}
    for key, c in pairs(f.chars or {}) do
        if key ~= f.me and type(c) == "table" and (not mine.realm or c.realm == mine.realm)
            and (not mine.faction or c.faction == mine.faction) then
            out[#out + 1] = { key = key, name = c.name or key, bags = c.bags or {}, bank = c.bank or {},
                time = c.time, bankTime = c.bankTime }
        end
    end
    table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return out
end

-- Who else holds an item: { {name, n} }, most first. Pure.
function LG.Holders(f, id)
    local out = {}
    for _, c in ipairs(LG.Others(f)) do
        local n = Count(c.bags, id) + Count(c.bank, id)
        if n > 0 then out[#out + 1] = { name = c.name, key = c.key, n = n } end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- 8181 Inventory center
---------------------------------------------------------------------------
-- What one item is for: purpose, why. Pure on f.
function LG.Purpose(f, id)
    local st = (f.status or {})[id]
    if st and st.kind == "keep" then return "quest", st.why end
    local r = (f.reserved or {})[id]
    if r and (tonumber(r.need) or 0) > 0 then return "project", table.concat(r.why or {}, ", ") end
    local g = (f.goals or {})[id]
    if g then return "goal", g.why or L["one of your goals"] end
    local kind = f.supply and f.supply(id)
    if kind then return "supplies", L[LG.SUPPLY_LABEL[kind] or kind] end
    if st and st.kind == "sell" then return "leftover", st.why end
    local info = LG.Item(f, id)
    if info.quality == 0 then return "junk", nil end
    if info.class == LG.CLASS_WEAPON or info.class == LG.CLASS_ARMOR then return "gear", nil end
    if info.class == LG.CLASS_TRADE then return "trade", L["nothing you picked uses it yet"] end
    return "other", nil
end

-- Your bags by purpose: { { purpose, label, items = { {id, n, why} }, slots } }, in LG.PURPOSES order.
function LG.Center(f)
    local groups = {}
    for _, id in ipairs(SortedIds(f.bags)) do
        local p, why = LG.Purpose(f, id)
        groups[p] = groups[p] or { purpose = p, label = L[LG.PURPOSE_LABEL[p]], items = {}, slots = 0 }
        local g = groups[p]
        g.items[#g.items + 1] = { id = id, n = Count(f.bags, id), why = why, name = LG.Name(f, id) }
        g.slots = g.slots + math.max(1, Count(f.bagSlots, id))
    end
    local out = {}
    for _, p in ipairs(LG.PURPOSES) do
        local g = groups[p]
        if g then
            table.sort(g.items, function(a, b) return a.name < b.name end)
            out[#out + 1] = g
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8182 Quest items to keep
---------------------------------------------------------------------------
-- Rows: { quest, title, name, id, need, have, bank, state, source }.
-- state: "ok" (in your bags), "bank" (take it out), "get" (still to get).
-- source: "log" (an objective in your quest log) or "route" (the route
-- documents the item for this quest, or a later step needs it). Pure.
function LG.QuestDeps(f)
    local rows, seen = {}, {}
    local function State(have, bank, need)
        if have >= need then return "ok" end
        if have + bank >= need then return "bank" end
        return "get"
    end
    for _, o in ipairs(f.objectives or {}) do
        local name, _, need, shown = LG.ParseObjective(o.text)
        if name then
            need = tonumber(o.need) or need or 1
            local id = LG.IdByName(f, name)
            local have = id and Count(f.bags, id) or (tonumber(o.have) or 0)
            local bank = id and Count(f.bank, id) or 0
            if id then seen[o.quest .. ":" .. id] = true end
            rows[#rows + 1] = { quest = o.quest, title = o.title, name = id and LG.Name(f, id) or shown, id = id,
                need = need, have = have, bank = bank, state = State(have, bank, need), source = "log" }
        end
    end
    for _, q in ipairs(SortedIds(f.questItems)) do
        for _, id in ipairs(SortedIds(f.questItems[q])) do
            local have, bank = Count(f.bags, id), Count(f.bank, id)
            if not seen[q .. ":" .. id] and (have + bank) > 0 then
                seen[q .. ":" .. id] = true
                rows[#rows + 1] = { quest = q, title = (f.titles or {})[q], name = LG.Name(f, id), id = id,
                    need = 1, have = have, bank = bank, state = State(have, bank, 1), source = "route" }
            end
        end
    end
    for _, r in ipairs(f.route or {}) do
        if r.quest == nil or not seen[tostring(r.quest) .. ":" .. r.id] then
            local key = "route:" .. tostring(r.id)
            if not seen[key] then
                seen[key] = true
                local have, bank = Count(f.bags, r.id), Count(f.bank, r.id)
                local need = math.max(1, tonumber(r.n) or 1)
                rows[#rows + 1] = { quest = r.quest, title = r.title, name = LG.Name(f, r.id), id = r.id, need = need,
                    have = have, bank = bank, state = State(have, bank, need), source = "route", step = r.step }
            end
        end
    end
    local order = { bank = 1, get = 2, ok = 3 }
    table.sort(rows, function(a, b)
        if order[a.state] ~= order[b.state] then return order[a.state] < order[b.state] end
        if tostring(a.title) ~= tostring(b.title) then return tostring(a.title) < tostring(b.title) end
        return tostring(a.name) < tostring(b.name)
    end)
    return rows
end

---------------------------------------------------------------------------
-- 8183 Bank planner
---------------------------------------------------------------------------
-- { takeOut = { {id, n, why} }, putIn = { {id, n, why} }, idle = { {id, n} },
--   known = bank seen at all }. Pure.
function LG.BankPlan(f)
    local out = { takeOut = {}, putIn = {}, idle = {}, known = f.bank ~= nil }
    local taking = {}
    local function Take(id, n, why)
        if not id or n <= 0 or taking[id] then return end
        taking[id] = true
        out.takeOut[#out.takeOut + 1] = { id = id, n = n, why = why, name = LG.Name(f, id) }
    end
    if f.bank then
        for _, r in ipairs(LG.QuestDeps(f)) do
            if r.state == "bank" and r.id then
                Take(r.id, math.min(r.bank, r.need - r.have), r.title and (L["for %s"]):format(r.title) or L["a later route step needs it"])
            end
        end
        local current = f.currentProject
        for _, id in ipairs(SortedIds(f.reserved)) do
            local r = f.reserved[id]
            local inCurrent = false
            for _, w in ipairs(r.why or {}) do if w == current then inCurrent = true end end
            local short = (tonumber(r.need) or 0) - Count(f.bags, id)
            if inCurrent and short > 0 and Count(f.bank, id) > 0 then
                Take(id, math.min(short, Count(f.bank, id)), (L["your project %s"]):format(current))
            end
        end
        for _, s in ipairs(f.supplies or {}) do
            local short = (tonumber(s.target) or 0) - (tonumber(s.have) or 0)
            if short > 0 and f.supply then
                for _, id in ipairs(SortedIds(f.bank)) do
                    if short > 0 and f.supply(id) == s.kind then
                        local n = math.min(short, Count(f.bank, id))
                        Take(id, n, (L["you keep %d %s"]):format(s.target, L[LG.SUPPLY_LABEL[s.kind] or s.kind]))
                        short = short - n
                    end
                end
            end
        end
    end
    for _, id in ipairs(SortedIds(f.bags)) do
        local p = LG.Purpose(f, id)
        if p == "project" then
            local r = f.reserved[id]
            local inCurrent = false
            for _, w in ipairs(r.why or {}) do if w == f.currentProject then inCurrent = true end end
            if not inCurrent then
                out.putIn[#out.putIn + 1] = { id = id, n = Count(f.bags, id), name = LG.Name(f, id),
                    why = (L["for %s, not your current project"]):format(table.concat(r.why or {}, ", ")) }
            end
        elseif p == "trade" then
            out.putIn[#out.putIn + 1] = { id = id, n = Count(f.bags, id), name = LG.Name(f, id), why = L["nothing you picked uses it yet"] }
        end
    end
    for _, id in ipairs(SortedIds(f.bank)) do
        if not taking[id] then
            local p = LG.Purpose(f, id)
            if p == "trade" or p == "junk" or p == "leftover" then
                out.idle[#out.idle + 1] = { id = id, n = Count(f.bank, id), name = LG.Name(f, id), purpose = p }
            end
        end
    end
    for _, list in ipairs({ out.takeOut, out.putIn, out.idle }) do
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    return out
end

---------------------------------------------------------------------------
-- 8184 Supply directory
---------------------------------------------------------------------------
-- What you need that other characters hold, or (with a query) every item
-- whose name has the words: { {id, name, mine, holders = { {name, n} }, total, need} }. Pure.
function LG.Needs(f)
    local needs = {}
    for id, r in pairs(f.reserved or {}) do
        local short = (tonumber(r.need) or 0) - Count(f.bags, id) - Count(f.bank, id)
        if short > 0 then needs[id] = { n = short, why = table.concat(r.why or {}, ", ") } end
    end
    for id, g in pairs(f.goals or {}) do
        if Count(f.bags, id) + Count(f.bank, id) < (tonumber(g.n) or 1) and not needs[id] then
            needs[id] = { n = (tonumber(g.n) or 1) - Count(f.bags, id) - Count(f.bank, id), why = g.why or L["one of your goals"] }
        end
    end
    return needs
end

function LG.Directory(f, query)
    local rows = {}
    local needs = LG.Needs(f)
    local ids = {}
    if query and query ~= "" then
        local q = query:lower()
        local seen = {}
        local function Look(map)
            for id in pairs(map or {}) do
                if not seen[id] then
                    seen[id] = true
                    local n = LG.Item(f, id).name
                    if type(n) == "string" and n:lower():find(q, 1, true) then ids[#ids + 1] = id end
                end
            end
        end
        Look(f.bags); Look(f.bank)
        for _, c in ipairs(LG.Others(f)) do Look(c.bags); Look(c.bank) end
    else
        ids = SortedIds(needs)
    end
    for _, id in ipairs(ids) do
        local holders = LG.Holders(f, id)
        if query or #holders > 0 then
            local total = 0
            for _, h in ipairs(holders) do total = total + h.n end
            rows[#rows + 1] = { id = id, name = LG.Name(f, id), mine = Count(f.bags, id) + Count(f.bank, id),
                holders = holders, total = total, need = needs[id] and needs[id].n, why = needs[id] and needs[id].why }
        end
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
end

---------------------------------------------------------------------------
-- 8189 Spare materials
---------------------------------------------------------------------------
-- { {kind, id, name, n, text} }; kind: "surplus", "spread", "split",
-- "stacks", "unused", "leftover". Pure.
function LG.Redundancy(f)
    local out = {}
    local function Add(kind, id, n, text) out[#out + 1] = { kind = kind, id = id, name = LG.Name(f, id), n = n, text = text } end
    for _, id in ipairs(SortedIds(f.reserved)) do
        local r = f.reserved[id]
        local need = tonumber(r.need) or 0
        local held = Count(f.bags, id) + Count(f.bank, id)
        if need > 0 and held > need and LG.Item(f, id).class == LG.CLASS_TRADE then
            Add("surplus", id, held - need, (L["%d more than your projects need (%d)"]):format(held - need, need))
        end
    end
    local all = {}
    for _, part in ipairs({ f.bags or {}, f.bank or {} }) do for id in pairs(part) do all[id] = true end end
    for _, c in ipairs(LG.Others(f)) do
        for _, part in ipairs({ c.bags, c.bank }) do for id in pairs(part) do all[id] = true end end
    end
    for _, id in ipairs(SortedIds(all)) do
        if LG.Item(f, id).class == LG.CLASS_TRADE then
            local who = {}
            if Count(f.bags, id) + Count(f.bank, id) > 0 then who[#who + 1] = L["you"] end
            for _, h in ipairs(LG.Holders(f, id)) do who[#who + 1] = h.name end
            if #who >= LG.SPREAD then
                Add("spread", id, #who, (L["on %d characters (%s): gather it on one"]):format(#who, table.concat(who, ", ")))
            end
        end
    end
    for _, id in ipairs(SortedIds(f.bags)) do
        local p = LG.Purpose(f, id)
        local n, slots = Count(f.bags, id), Count(f.bagSlots, id)
        local stack = tonumber(LG.Item(f, id).stack)
        if stack and stack > 1 and slots > math.ceil(n / stack) then
            Add("stacks", id, slots - math.ceil(n / stack), (L["split over %d slots: stacking it frees %d"]):format(slots, slots - math.ceil(n / stack)))
        end
        if (p == "trade" or p == "other") and Count(f.bank, id) > 0 and stack and stack > 1 then
            Add("split", id, n, (L["%d in your bags and %d in the bank: keep them together"]):format(n, Count(f.bank, id)))
        end
        if p == "trade" then Add("unused", id, n, L["no project, goal or quest uses it"]) end
        if p == "leftover" then Add("leftover", id, n, (f.status[id] and f.status[id].why) or L["its quest is done"]) end
    end
    local order = { leftover = 1, surplus = 2, stacks = 3, split = 4, spread = 5, unused = 6 }
    table.sort(out, function(a, b)
        if order[a.kind] ~= order[b.kind] then return order[a.kind] < order[b.kind] end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------
-- Facts from the game
---------------------------------------------------------------------------
local BAGS = { 0, 1, 2, 3, 4 }

local function ItemFacts(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, quality, stack, class
    if get then
        local ok, n, _, q, _, _, _, _, st, _, _, _, cl = pcall(get, id)
        if ok then name, quality, stack, class = Plain(n), Plain(q), Plain(st), Plain(cl) end
    end
    if not name and E.ItemName then
        local ok, n = pcall(E.ItemName, E, id)
        if ok and type(n) == "string" and not n:find("#", 1, true) then name = n end
    end
    if not class then
        local inst = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if inst then
            local ok, _, _, _, _, _, cl = pcall(inst, id)
            if ok then class = Plain(cl) end
        end
    end
    return { name = name, quality = tonumber(quality), stack = tonumber(stack), class = tonumber(class) }
end

local itemCache = {}
local function CachedItem(id)
    local hit = itemCache[id]
    if hit and hit.name then return hit end
    hit = ItemFacts(id)
    if AetherGuide.BoundedSet then AetherGuide.BoundedSet(itemCache, id, hit, 1024) else itemCache[id] = hit end
    return hit
end
LG.CachedItem = CachedItem

local function NumSlots(bag)
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local ok, n = pcall(f or function() return 0 end, bag)
    return ok and tonumber(Plain(n)) or 0
end

local function SlotItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" then return tonumber(Plain(info.itemID)), tonumber(Plain(info.stackCount)) or 1 end
        return nil
    end
    if GetContainerItemLink then
        local link = Plain(GetContainerItemLink(bag, slot))
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then
            local _, count = GetContainerItemInfo(bag, slot)
            return id, tonumber(Plain(count)) or 1
        end
    end
end

-- Your bags: { [id] = n }, { [id] = slots used }.
function LG.ReadBags()
    local counts, slots = {}, {}
    for _, bag in ipairs(BAGS) do
        for slot = 1, NumSlots(bag) do
            local id, n = SlotItem(bag, slot)
            if id then
                counts[id] = (counts[id] or 0) + (n or 1)
                slots[id] = (slots[id] or 0) + 1
            end
        end
    end
    return counts, slots
end

local function Me()
    local P = E.Packs
    return P and P.CharacterKey and P.CharacterKey() or nil
end

local function QuestTitle(q)
    if E.QuestTitle then
        local ok, t = pcall(E.QuestTitle, E, q)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    return ("#" .. tostring(q))
end

-- Item objectives in your log: { {quest, title, text, need, have, finished} }.
local function LogObjectives()
    local out = {}
    local Tidy = E.QuestLogTidy
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives and Tidy and Tidy.LogQuests) then return out, {} end
    local ok, list = pcall(Tidy.LogQuests, Tidy)
    local quests = {}
    for _, e in ipairs(ok and list or {}) do
        local q = tonumber(Plain(e.questID))
        if q then
            quests[#quests + 1] = q
            local okO, objs = pcall(C_QuestLog.GetQuestObjectives, q)
            for _, o in ipairs(okO and type(objs) == "table" and objs or {}) do
                local text = Plain(o.text)
                if Plain(o.type) == "item" and type(text) == "string" and text ~= "" then
                    out[#out + 1] = { quest = q, title = Plain(e.title) or QuestTitle(q), text = text,
                        need = tonumber(Plain(o.numRequired)), have = tonumber(Plain(o.numFulfilled)), finished = Plain(o.finished) }
                end
            end
        end
    end
    return out, quests
end

-- Upcoming route steps that name an item: { {id, n, quest, title, step} }.
local function RouteNeeds()
    local out = {}
    local _, idx, guide = E:GetActiveStep()
    if not (guide and idx and E.GetUpcomingSteps) then return out end
    local ok, list = pcall(E.GetUpcomingSteps, E, guide, idx, LG.LOOK, LG.LOOK * 2)
    for _, i in ipairs(ok and list or {}) do
        local s = guide.steps[i]
        local id = s and (tonumber(s.itemId) or tonumber(s.item))
        if id then
            local q = tonumber(s.questId)
            out[#out + 1] = { id = id, n = tonumber(s.count) or 1, quest = q, title = q and QuestTitle(q) or nil,
                step = i, action = s.action }
        end
    end
    return out
end

local function Goals()
    local out = {}
    local G = E.Goals
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if g.kind == "item" and tonumber(g.what) then out[tonumber(g.what)] = { n = tonumber(g.target) or 1, why = L["one of your goals"] } end
    end
    return out
end

local function Supplies()
    local out = {}
    local Shop = E.Shopping
    if not (Shop and Shop.Targets and Shop.Wants and Shop.Have) then return out end
    local t = Shop:Targets()
    for _, kind in ipairs({ "food", "water", "ammo" }) do
        local okW, wants = pcall(Shop.Wants, Shop, kind)
        if okW and wants and (tonumber(t[kind]) or 0) > 0 then
            local ammoKind = kind == "ammo" and Shop:AmmoKind() or nil
            local okH, have = pcall(Shop.Have, Shop, kind, ammoKind)
            out[#out + 1] = { kind = kind, have = okH and tonumber(have) or 0, target = tonumber(t[kind]) }
        end
    end
    return out
end

-- Everything the pure functions read. Cheap enough for a command; the note
-- line keeps it a few seconds.
function LG:Facts()
    local f = { item = CachedItem }
    f.bags, f.bagSlots = LG.ReadBags()
    local B = E.Bags
    f.free = B and B.FreeSlots and B:FreeSlots() or nil
    local okS, status = pcall(function() return B and B:Scan() end)
    f.status = okS and type(status) == "table" and status or {}
    f.me = Me()
    f.chars = type(AetherGuideDB) == "table" and type(AetherGuideDB.profChars) == "table" and AetherGuideDB.profChars or {}
    local mine = f.me and f.chars[f.me]
    if mine and type(mine.bank) == "table" then f.bank, f.bankTime = mine.bank, mine.bankTime end
    f.objectives, f.quests = LogObjectives()
    f.questItems, f.titles = {}, {}
    for _, q in ipairs(f.quests) do
        f.titles[q] = QuestTitle(q)
        local okE, rec = pcall(E.Entity, E, "quest", q)
        if okE and type(rec) == "table" and type(rec.items) == "table" then f.questItems[q] = rec.items end
    end
    f.route = RouteNeeds()
    local CPJ = E.CraftProjects
    local okR, res = pcall(function() return CPJ and CPJ:ReservedNow() end)
    f.reserved = okR and type(res) == "table" and res or {}
    local okC, p = pcall(function() return CPJ and CPJ:Current() end)
    f.currentProject = okC and type(p) == "table" and p.name or nil
    f.goals = Goals()
    local Shop = E.Shopping
    f.supply = function(id)
        if not (Shop and Shop.Classify) then return nil end
        local ok, kind = pcall(Shop.Classify, Shop, id)
        return ok and kind or nil
    end
    f.supplies = Supplies()
    f.now = time and time() or 0
    return f
end

local cached
function LG:FactsSoon()
    local now = GetTime and GetTime() or 0
    if cached and now - cached.at < 5 then return cached.f end
    cached = { at = now, f = self:Facts() }
    return cached.f
end
function LG:Forget() cached = nil end
E:OnGameEvent("BAG_UPDATE_DELAYED", "Logistics", function() LG:Forget() end)
E:OnGameEvent("BANKFRAME_OPENED", "Logistics", function() LG:Forget() end)
