-- AetherGuide/LogisticsPlans.lua
-- 8.1 Aether Logistics (phase 19), part two: getting ready.
--   * Transfer checklist (8185): materials your other characters hold for
--     your projects and goals, as a list of who sends what to whom. You mail
--     or trade them yourself; a row ticks itself once the items arrive.
--   * Bag space ahead (8186): slots the coming route steps, quest items,
--     shopping, bank take-outs and transfers will take, against what's free.
--   * Restocking (8187): food, drink, ammo and reagents up to the amounts you
--     keep (/ag shop), and a raid's consumables when you pick one.
--   * One vendor stop (8188): what to sell and what to buy in one visit, and
--     the next route stop that sells it.
--   * Trip manifest (8190): one preparation list before you set out: the
--     departure checklist, the bank, shopping, selling, bag space, transfers
--     and the quest items to keep.
-- /ag inventory has it all (SlashHelp: "Gear and gold"). Advice only: the
-- add-on never moves, sells, deletes or mails anything.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local LG = E.Logistics
if not LG then return end

LG.MAX_TRANSFERS = 40   -- transfer checklist rows kept (account-wide)
LG.LOOT_ROOM = 4        -- free slots we suggest keeping for loot (the departure checklist's number)
LG.SPACE_ACTIONS = { BUY = true, ACQUIRE = true, GATHER = true, CRAFT = true, COLLECT = true, LOOT = true, COMPLETE = true }

E:RegisterSetting({
    key = "vendorTripLine", section = "gear", default = true,
    label = L["One vendor stop"],
    tooltip = L["Under a route step at a merchant, say what to sell and buy there in one visit. It only advises: nothing is bought or sold for you."],
})

local function Count(map, id) return map and tonumber(map[id]) or 0 end

---------------------------------------------------------------------------
-- 8185 Transfer checklist (pure parts)
---------------------------------------------------------------------------
-- Who could send what: { {id, n, from, fromKey, to, toKey, why} }. Pure on f.
function LG.SuggestTransfers(f)
    local out = {}
    local needs = LG.Needs(f)
    local mine = (f.chars or {})[f.me] or {}
    local ids = {}
    for id in pairs(needs) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local short = needs[id].n
        for _, h in ipairs(LG.Holders(f, id)) do
            if short <= 0 then break end
            local n = math.min(short, h.n)
            out[#out + 1] = { id = id, n = n, from = h.name, fromKey = h.key, to = mine.name or f.me, toKey = f.me, why = needs[id].why }
            short = short - n
        end
    end
    return out
end

-- Adds suggestions not already on the list. base = what the receiver held,
-- so a row ticks once base + n arrive. Returns how many were added. Pure.
function LG.AddTransfers(list, sugg, f, now, cap)
    cap = cap or LG.MAX_TRANSFERS
    local added = 0
    for _, s in ipairs(sugg or {}) do
        local dup = false
        for _, r in ipairs(list) do
            if not r.done and r.id == s.id and r.fromKey == s.fromKey and r.toKey == s.toKey then dup = true end
        end
        if not dup and #list < cap then
            list[#list + 1] = { id = s.id, n = s.n, from = s.from, fromKey = s.fromKey, to = s.to, toKey = s.toKey,
                at = now, base = Count(f.bags, s.id) + Count(f.bank, s.id) }
            added = added + 1
        end
    end
    return added
end

-- Ticks rows whose items reached you. Returns how many were ticked. Pure.
function LG.TickArrived(list, f, now)
    local n = 0
    for _, r in ipairs(list or {}) do
        if not r.done and r.toKey == f.me and Count(f.bags, r.id) + Count(f.bank, r.id) >= (r.base or 0) + (r.n or 1) then
            r.done = now or true
            n = n + 1
        end
    end
    return n
end

-- Open rows this character sends, and open rows it receives. Pure.
function LG.TransfersFor(list, me)
    local send, get = {}, {}
    for i, r in ipairs(list or {}) do
        if not r.done then
            if r.fromKey == me then send[#send + 1] = { i = i, row = r } end
            if r.toKey == me then get[#get + 1] = { i = i, row = r } end
        end
    end
    return send, get
end

local function TransferList()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.logisticsTransfers) ~= "table" then AetherGuideDB.logisticsTransfers = {} end
    return AetherGuideDB.logisticsTransfers
end
LG.TransferList = TransferList

---------------------------------------------------------------------------
-- 8187 Restocking (pure)
---------------------------------------------------------------------------
-- raid = { name, rows = { {id, n, why, src, roles} } } or nil, roles = { role = true }.
-- Returns { {kind, id, name, have, target, buy, why, src} }. Pure on f.
function LG.Restock(f, raid, roles)
    local out = {}
    for _, s in ipairs(f.supplies or {}) do
        -- What your bank holds of the kind is taken out (the bank planner), not bought.
        local bank = 0
        for id, n in pairs(f.bank or {}) do if f.supply and f.supply(id) == s.kind then bank = bank + n end end
        local short = (tonumber(s.target) or 0) - (tonumber(s.have) or 0)
        local buy = short - bank
        if buy > 0 then
            out[#out + 1] = { kind = s.kind, name = L[LG.SUPPLY_LABEL[s.kind] or s.kind], have = s.have, target = s.target, buy = buy,
                why = L["your /ag shop amount"], bank = bank }
        end
    end
    local rt = tonumber(f.reagentTarget) or 0
    for _, r in ipairs(f.reagents or {}) do
        if rt > 0 and (r.count or 0) < rt then
            out[#out + 1] = { kind = "reagents", id = r.id, name = LG.Name(f, r.id), have = r.count, target = rt, buy = rt - r.count,
                why = L["your /ag shop amount"] }
        end
    end
    if raid and type(raid.rows) == "table" then
        for _, row in ipairs(raid.rows) do
            local fits = type(row.roles) ~= "table" or #row.roles == 0
            for _, rl in ipairs(type(row.roles) == "table" and row.roles or {}) do if (roles or {})[rl] then fits = true end end
            local id = tonumber(row.id)
            if fits and id then
                local have = Count(f.bags, id)
                local want = tonumber(row.n) or 1
                if have < want then
                    out[#out + 1] = { kind = "raid", id = id, name = LG.Name(f, id), have = have, target = want, buy = want - have,
                        why = (L["for %s"]):format(tostring(raid.name)), src = row.src, bank = Count(f.bank, id) }
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8186 Bag space ahead (pure)
---------------------------------------------------------------------------
-- Slots n more of an item take: holding have in `slots` slots, stacks of
-- `stack`. Unknown stack: one new slot if you hold none (an estimate). Pure.
function LG.SlotsFor(have, slots, n, stack)
    have, slots, n = tonumber(have) or 0, tonumber(slots) or 0, tonumber(n) or 0
    if n <= 0 then return 0, true end
    stack = tonumber(stack)
    if not stack or stack < 1 then return (have > 0 and 0 or 1), false end
    local used = math.max(slots, math.ceil(have / stack))
    return math.max(0, math.ceil((have + n) / stack) - used), true
end

-- What's coming into your bags: { {key, id, name, n, why} }. parts =
-- { restock, bank (BankPlan), transfers (rows you receive) }. Pure on f.
function LG.Incoming(f, parts)
    parts = parts or {}
    local byKey, order = {}, {}
    local function Add(key, id, name, n, why)
        n = tonumber(n) or 0
        if n <= 0 then return end
        local e = byKey[key]
        if e then
            if n > e.n then e.n, e.why = n, why end
            return
        end
        e = { key = key, id = id, name = name, n = n, why = why }
        byKey[key] = e
        order[#order + 1] = e
    end
    for _, r in ipairs(f.route or {}) do
        if LG.SPACE_ACTIONS[r.action or ""] then
            Add("i" .. r.id, r.id, LG.Name(f, r.id), (tonumber(r.n) or 1) - Count(f.bags, r.id), L["the route ahead"])
        end
    end
    for _, q in ipairs(LG.QuestDeps(f)) do
        if q.source == "log" and q.state == "get" then
            Add(q.id and ("i" .. q.id) or ("n" .. q.name), q.id, q.name, q.need - q.have, q.title and (L["for %s"]):format(q.title) or nil)
        end
    end
    for _, r in ipairs(parts.restock or {}) do
        Add(r.id and ("i" .. r.id) or ("k" .. r.kind), r.id, r.name, r.buy, L["shopping"])
    end
    for _, r in ipairs(parts.bank and parts.bank.takeOut or {}) do
        Add("i" .. r.id, r.id, r.name, r.n, L["from the bank"])
    end
    for _, x in ipairs(parts.transfers or {}) do
        Add("i" .. x.row.id, x.row.id, LG.Name(f, x.row.id), x.row.n, (L["from %s"]):format(tostring(x.row.from)))
    end
    return order
end

-- { free, need, short, rows = { {name, n, slots, sure, why} }, sure }. Ammo
-- and supplies of a kind without an id are counted as new stacks of
-- `kindStack` (20 when not known). Pure.
function LG.Forecast(f, incoming, loot)
    local out = { free = tonumber(f.free), rows = {}, need = 0, sure = true }
    for _, e in ipairs(incoming or {}) do
        local slots, sure
        if e.id then
            slots, sure = LG.SlotsFor(Count(f.bags, e.id), Count(f.bagSlots, e.id), e.n, LG.Item(f, e.id).stack)
        else
            slots, sure = math.ceil(e.n / 20), false
        end
        if slots > 0 then
            out.rows[#out.rows + 1] = { name = e.name, n = e.n, slots = slots, sure = sure, why = e.why }
            out.need = out.need + slots
            if not sure then out.sure = false end
        end
    end
    loot = tonumber(loot) or LG.LOOT_ROOM
    if loot > 0 then
        out.rows[#out.rows + 1] = { name = L["room for loot"], n = 0, slots = loot, sure = false, why = L["our suggestion"] }
        out.need = out.need + loot
        out.sure = false
    end
    out.short = out.free and math.max(0, out.need - out.free) or nil
    return out
end

---------------------------------------------------------------------------
-- 8188 One vendor stop (pure)
---------------------------------------------------------------------------
-- { sell = { {id, name, n, why} }, buy = restock, greys = n, quest = rows,
-- questAll = rows }. quest: the quest items ahead (f.questBuy, BuyList.lua)
-- that the merchant npc sells (only when npc is given and the quest data
-- names it); questAll: every quest item ahead a vendor sells. Pure on f.
function LG.VendorTrip(f, restock, npc)
    local out = { sell = {}, buy = restock or {}, greys = 0, quest = {}, questAll = {} }
    npc = tonumber(npc)
    for _, r in ipairs(f.questBuy and f.questBuy.vendor or {}) do
        out.questAll[#out.questAll + 1] = r
        for _, id in ipairs(npc and r.vendors or {}) do
            if tonumber(id) == npc then out.quest[#out.quest + 1] = r; break end
        end
    end
    local ids = {}
    for id in pairs(f.bags or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local p, why = LG.Purpose(f, id)
        if p == "leftover" then
            out.sell[#out.sell + 1] = { id = id, name = LG.Name(f, id), n = Count(f.bags, id), why = why }
        elseif p == "junk" then
            out.greys = out.greys + 1
        end
    end
    return out
end

-- "sell 3 quest leftovers and 5 grey items, buy 20 food, 10 drinks". Pure.
function LG.VendorText(trip)
    local parts = {}
    local sell = {}
    if #trip.sell > 0 then sell[#sell + 1] = (L["%d quest leftovers"]):format(#trip.sell) end
    if trip.greys > 0 then sell[#sell + 1] = (L["%d grey items"]):format(trip.greys) end
    if #sell > 0 then parts[#parts + 1] = (L["sell %s"]):format(table.concat(sell, L[" and "])) end
    local buy = {}
    local all = {}
    for _, r in ipairs(trip.buy) do all[#all + 1] = { n = r.buy, name = r.name } end
    for _, r in ipairs(trip.quest or {}) do all[#all + 1] = { n = E.BuyList and E.BuyList.ToBuy(r), name = r.name } end
    for i, r in ipairs(all) do
        if i > 3 then buy[#buy + 1] = (L["%d more"]):format(#all - 3); break end
        buy[#buy + 1] = r.n and r.n > 0 and ("%d %s"):format(r.n, r.name) or r.name
    end
    if #buy > 0 then parts[#parts + 1] = (L["buy %s"]):format(table.concat(buy, ", ")) end
    if #parts == 0 then return nil end
    return table.concat(parts, "; ")
end

-- One quest item to buy: "Flask of Oil: Need 5 · Sold by Mogul: Ironforge (54, 60)". Pure.
function LG.QuestBuyText(r)
    local BL = E.BuyList
    return ("%s: %s \194\183 %s"):format(r.name, BL.QuantityText(r), BL.PlaceText(r))
end

---------------------------------------------------------------------------
-- 8190 Trip manifest (pure)
---------------------------------------------------------------------------
-- p = { depart = DC.Check items, bank, restock, trip, forecast, transfers
-- (rows you receive), quests (QuestDeps), questBuy (BuyList.lua's list for
-- the quests ahead), title }. Returns { {title, lines, todo} }.
function LG.Manifest(p)
    local out = {}
    local function Section(title, lines, todo) if #lines > 0 then out[#out + 1] = { title = title, lines = lines, todo = todo } end end
    local d = {}
    -- Food, supplies and bag space have their own sections below.
    local own = { food = true, supplies = true, bags = true }
    for _, it in ipairs(p.depart or {}) do if it.ok == false and not own[it.id] then d[#d + 1] = it.text end end
    Section(L["Before you go"], d, #d)
    local b = {}
    for _, r in ipairs(p.bank and p.bank.takeOut or {}) do b[#b + 1] = (L["Take %d %s (%s)"]):format(r.n, r.name, r.why or "") end
    Section(L["From the bank"], b, #b)
    local buy = {}
    for _, r in ipairs(p.restock or {}) do
        buy[#buy + 1] = (L["Buy %d %s: you have %d of %d (%s)"]):format(r.buy, r.name, r.have or 0, r.target or 0, r.why or "")
    end
    local BL = E.BuyList
    for _, kind in ipairs({ "vendor", "auction" }) do
        for _, r in ipairs(BL and p.questBuy and p.questBuy[kind] or {}) do
            buy[#buy + 1] = LG.QuestBuyText(r)
        end
    end
    Section(L["Shopping"], buy, #buy)
    local sell = {}
    local text = p.trip and LG.VendorText({ sell = p.trip.sell, greys = p.trip.greys, buy = {} })
    if text then sell[1] = text end
    Section(L["Make room"], sell, #sell)
    local fc = p.forecast
    if fc and fc.free then
        local word = E:ConfidenceLabel(fc.sure and 1 or 0.6)
        local line = (L["About %d slots needed, %d free (%s)."]):format(fc.need, fc.free, word)
        if fc.short and fc.short > 0 then line = line .. " " .. (L["Free %d more first."]):format(fc.short) end
        Section(L["Bag space"], { line }, (fc.short or 0) > 0 and 1 or 0)
    end
    local tr = {}
    for _, x in ipairs(p.transfers or {}) do tr[#tr + 1] = (L["%d %s from %s"]):format(x.row.n, x.name or ("#" .. x.row.id), tostring(x.row.from)) end
    Section(L["Still to come from your other characters"], tr, 0)
    local q = {}
    for _, r in ipairs(p.quests or {}) do
        if r.state ~= "get" then q[#q + 1] = (L["Keep %s (%d) for %s"]):format(r.name, r.need, r.title or L["your route"]) end
    end
    Section(L["Quest items to keep"], q, 0)
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Say(text) E:Print(text) end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return E:ThemeText("|cff99aabb") .. text .. "|r" end

local function Show(title, items)
    local S = E.Social
    if S and S.ShowList then
        local ok = pcall(S.ShowList, S, "Logistics", title, items)
        if ok then return end
    end
    Say(title)
    for _, it in ipairs(items) do AetherGuide.Out("  " .. (it.text or "")) end
end
LG.Show = Show

local function Facts()
    local f = LG:Facts()
    local SU = E.Supplies
    if SU and SU.Reagents then
        local ok, list = pcall(SU.Reagents, SU)
        f.reagents = ok and type(list) == "table" and list or {}
    end
    local Shop = E.Shopping
    if Shop and Shop.Targets then f.reagentTarget = tonumber(Shop:Targets().reagents) end
    LG.TickArrived(TransferList(), f, E.Now and E.Now() or 0)
    -- 9.0: what the quests ahead ask for that you can buy (BuyList.lua).
    local BL = E.BuyList
    if BL and BL.Ahead then
        local ok, list = pcall(BL.Ahead, BL.TOWN_CAP)
        f.questBuy = ok and type(list) == "table" and list or nil
    end
    return f
end
LG.FullFacts = Facts

-- A raid picked by words: { name, rows }, roles; or nil.
local function Raid(words)
    if not words or words == "" then return nil end
    local CP = E.Consumables
    if not CP then return nil end
    if E.LoadEndgame then pcall(E.LoadEndgame, E) end
    local ok, data = pcall(E.PackData, E, "consumables")
    data = ok and type(data) == "table" and data or {}
    local key = CP.Find(data, words)
    if not key then return nil end
    local okR, roles = pcall(CP.Roles, CP)
    return { name = data[key].raid or key, rows = data[key].items or {} }, okR and roles or nil
end

local function Ago(sec)
    if E.Ago then return E.Ago(sec) end
    return tostring(math.floor((sec or 0) / 60)) .. " min"
end

-- Rows for each view.
local V = {}

function V.center(f)
    local items = {}
    for _, g in ipairs(LG.Center(f)) do
        items[#items + 1] = { text = Head(("%s (%d)"):format(g.label, #g.items)) }
        for i, it in ipairs(g.items) do
            if i > LG.SHOW then items[#items + 1] = { text = "  " .. Dim((L["and %d more"]):format(#g.items - LG.SHOW)) }; break end
            items[#items + 1] = { text = ("  %s x%d%s"):format(it.name, it.n, it.why and (" " .. Dim("· " .. it.why)) or "") }
        end
    end
    if #items == 0 then items[1] = { text = L["Your bags are empty."] } end
    items[#items + 1] = { text = Dim(L["More: /ag inventory quests, bank, alts, transfer, space, restock, vendor, spare, trip"]) }
    return L["Your inventory by purpose"], items
end

function V.quests(f)
    local items = {}
    local word = { ok = L["in your bags"], bank = L["in your bank: take it out"], get = L["still to get"] }
    for _, r in ipairs(LG.QuestDeps(f)) do
        local text = ("%s %d/%d · %s"):format(r.name, math.min(r.have, r.need), r.need, word[r.state])
        local whom = r.title and (L["for %s"]):format(r.title) or L["a later route step needs it"]
        items[#items + 1] = { text = (r.state == "ok" and "  " or "  " .. E:ThemeText("|cffffd966")) .. text .. (r.state == "ok" and "" or "|r") .. " " .. Dim("· " .. whom) }
    end
    if #items == 0 then items[1] = { text = L["No quest or route step needs an item you should keep right now."] } end
    items[#items + 1] = { text = Dim(L["Keep these until the quest is handed in."]) }
    return L["Quest items to keep"], items
end

function V.bank(f)
    local items = {}
    local plan = LG.BankPlan(f)
    if not plan.known then
        items[#items + 1] = { text = L["Open your bank once so the add-on can see what's in it."] }
    elseif f.bankTime and f.now then
        items[#items + 1] = { text = Dim((L["Your bank as you last saw it, %s ago."]):format(Ago(math.max(0, f.now - f.bankTime)))) }
    end
    local function Part(title, list, fmt)
        if #list == 0 then return end
        items[#items + 1] = { text = Head(title) }
        for i, r in ipairs(list) do
            if i > LG.SHOW * 2 then items[#items + 1] = { text = "  " .. Dim((L["and %d more"]):format(#list - LG.SHOW * 2)) }; break end
            items[#items + 1] = { text = "  " .. fmt(r) }
        end
    end
    Part(L["Take out"], plan.takeOut, function(r) return ("%s x%d %s"):format(r.name, r.n, Dim("· " .. (r.why or ""))) end)
    Part(L["Put in the bank"], plan.putIn, function(r) return ("%s x%d %s"):format(r.name, r.n, Dim("· " .. (r.why or ""))) end)
    Part(L["In the bank, and nothing you picked needs it"], plan.idle, function(r) return ("%s x%d"):format(r.name, r.n) end)
    if #plan.takeOut + #plan.putIn + #plan.idle == 0 and plan.known then items[#items + 1] = { text = L["Your bank and bags are in order."] } end
    items[#items + 1] = { text = Dim(L["Your projects (/ag project) and goals (/ag goals) decide what's needed. Move things yourself at the bank."]) }
    return L["Bank planner"], items
end

function V.alts(f, words)
    local items = {}
    local rows = LG.Directory(f, words ~= "" and words or nil)
    for _, r in ipairs(rows) do
        local who = {}
        for _, h in ipairs(r.holders) do who[#who + 1] = ("%s %d"):format(h.name, h.n) end
        local text = ("%s: %s"):format(r.name, #who > 0 and table.concat(who, ", ") or L["only you"])
        if r.mine > 0 then text = text .. " " .. Dim((L["(you %d)"]):format(r.mine)) end
        if r.need then text = text .. " " .. E:ThemeText("|cffffd966") .. (L["you still need %d for %s"]):format(r.need, r.why or "") .. "|r" end
        items[#items + 1] = { text = text }
    end
    if #items == 0 then
        items[1] = { text = words ~= "" and L["None of your characters holds anything by that name."]
            or L["Your other characters hold nothing your projects or goals still need. /ag inventory alts <name> looks up any item."] }
    end
    items[#items + 1] = { text = Dim(L["As each character last saw its bags and bank. Log in on each one (and open the bank) to update."]) }
    return L["What your characters hold"], items
end

function V.transfer(f, words)
    local list = TransferList()
    local cmd, n = (words or ""):match("^(%a+)%s*(%d*)")
    if cmd == "add" then
        local added = LG.AddTransfers(list, LG.SuggestTransfers(f), f, E.Now and E.Now() or 0)
        Say((L["Added %d to your transfer checklist."]):format(added))
    elseif cmd == "done" and tonumber(n) and list[tonumber(n)] then
        list[tonumber(n)].done = E.Now and E.Now() or true
    elseif cmd == "clear" then
        local all = (words or ""):lower():match("all") ~= nil
        for i = #list, 1, -1 do if all or list[i].done then table.remove(list, i) end end
    end
    local items = {}
    local send, get = LG.TransfersFor(list, f.me)
    if #send > 0 then
        items[#items + 1] = { text = Head(L["Send from this character"]) }
        for _, x in ipairs(send) do
            items[#items + 1] = { text = "  " .. (L["%d. %d %s to %s"]):format(x.i, x.row.n, LG.Name(f, x.row.id), tostring(x.row.to)) }
        end
    end
    if #get > 0 then
        items[#items + 1] = { text = Head(L["Coming to this character"]) }
        for _, x in ipairs(get) do
            items[#items + 1] = { text = "  " .. (L["%d. %d %s from %s"]):format(x.i, x.row.n, LG.Name(f, x.row.id), tostring(x.row.from)) }
        end
    end
    local others = 0
    for _, r in ipairs(list) do if not r.done and r.fromKey ~= f.me and r.toKey ~= f.me then others = others + 1 end end
    if others > 0 then items[#items + 1] = { text = Dim((L["%d more between your other characters."]):format(others)) } end
    local sugg = LG.SuggestTransfers(f)
    if #sugg > 0 and cmd ~= "add" then
        items[#items + 1] = { text = Head(L["Your other characters could send"]) }
        for _, s in ipairs(sugg) do
            items[#items + 1] = { text = "  " .. (L["%d %s from %s"]):format(s.n, LG.Name(f, s.id), s.from) .. " " .. Dim("· " .. (s.why or "")) }
        end
        items[#items + 1] = { text = Dim(L["/ag inventory transfer add puts these on the checklist."]) }
    end
    if #items == 0 then items[1] = { text = L["Nothing to move between your characters."] } end
    items[#items + 1] = { text = Dim(L["Send them yourself by mail or trade. A row ticks itself when the items arrive; /ag inventory transfer done <n> ticks one, clear removes ticked rows."]) }
    return L["Transfer checklist"], items
end

local function Parts(f, words)
    local raid, roles = Raid(words)
    local restock = LG.Restock(f, raid, roles)
    local bank = LG.BankPlan(f)
    local _, get = LG.TransfersFor(TransferList(), f.me)
    return { restock = restock, bank = bank, transfers = get, raid = raid }
end

function V.space(f, words)
    local p = Parts(f, words)
    local fc = LG.Forecast(f, LG.Incoming(f, p))
    local items = {}
    local word = E:ConfidenceLabel(fc.sure and 1 or 0.6)
    items[#items + 1] = { text = Head((L["About %d slots needed, %d free (%s)."]):format(fc.need, fc.free or 0, word)) }
    for _, r in ipairs(fc.rows) do
        local text = r.n > 0 and ("%s x%d: %d"):format(r.name, r.n, r.slots) or ("%s: %d"):format(r.name, r.slots)
        items[#items + 1] = { text = "  " .. text .. " " .. Dim("· " .. (r.why or "")) }
    end
    if fc.short and fc.short > 0 then
        items[#items + 1] = { text = E:ThemeText("|cffffd966") .. (L["Free %d more slots before you go: /ag inventory spare and /ag inventory bank say what can go."]):format(fc.short) .. "|r" }
    end
    return L["Bag space ahead"], items
end

function V.restock(f, words)
    local raid, roles = Raid(words)
    local items = {}
    if words ~= "" and not raid then items[#items + 1] = { text = L["No raid by that name. /ag consumables lists them."] } end
    for _, r in ipairs(LG.Restock(f, raid, roles)) do
        local text = (L["Buy %d %s: you have %d of %d (%s)"]):format(r.buy, r.name, r.have or 0, r.target or 0, r.why or "")
        if r.bank and r.bank > 0 then text = text .. " " .. Dim((L["%d in your bank"]):format(r.bank)) end
        items[#items + 1] = { text = text, tooltip = r.src and (L["Where to get it: %s"]):format(r.src) or nil }
    end
    if #items == 0 then items[1] = { text = L["You're stocked up."] } end
    items[#items + 1] = { text = Dim(L["Amounts from /ag shop. Add a raid: /ag inventory restock molten"]) }
    return L["Restocking"], items
end

local function NextStop()
    local _, idx, guide = E:GetActiveStep()
    local SU = E.Supplies
    if not (guide and idx and SU and SU.NextStop) then return nil end
    local stop = SU.SellsHere(guide.steps[idx]) and idx or SU.NextStop(guide, idx)
    if not stop then return nil end
    local m = SU.MinutesToShop and stop ~= idx and SU:MinutesToShop(guide, idx) or 0
    local name = E.DescribeStep and select(2, pcall(E.DescribeStep, E, guide.steps[stop])) or nil
    return { idx = stop, minutes = m, name = type(name) == "string" and name or nil }
end

function V.vendor(f, words)
    local raid, roles = Raid(words)
    local trip = LG.VendorTrip(f, LG.Restock(f, raid, roles))
    local items = {}
    local text = LG.VendorText(trip)
    items[#items + 1] = { text = Head(text and ((L["In one visit: %s."]):format(text)) or L["Nothing to sell or buy right now."]) }
    for _, s in ipairs(trip.sell) do items[#items + 1] = { text = "  " .. (L["Sell %s x%d"]):format(s.name, s.n) .. " " .. Dim("· " .. (s.why or "")) } end
    local VS = E.VendorStock
    for _, r in ipairs(trip.buy) do
        local where
        if VS and VS.List and r.id then
            local ok, seen = pcall(VS.List, VS, r.id)
            if ok and seen and seen[1] then where = (L["seen at %s"]):format(tostring(seen[1].vendor)) end
        end
        items[#items + 1] = { text = "  " .. (L["Buy %d %s"]):format(r.buy, r.name) .. (where and (" " .. Dim("· " .. where)) or "") }
    end
    for _, r in ipairs(trip.questAll) do items[#items + 1] = { text = "  " .. LG.QuestBuyText(r) } end
    local ok, stop = pcall(NextStop)
    if ok and stop then
        local at = stop.name or ((L["step %d"]):format(stop.idx))
        if (stop.minutes or 0) > 0 and stop.minutes ~= math.huge then
            items[#items + 1] = { text = Dim((L["Next merchant on your route: %s, about %d min away."]):format(at, math.floor(stop.minutes + 0.5))) }
        else
            items[#items + 1] = { text = Dim((L["Next merchant on your route: %s."]):format(at)) }
        end
    end
    items[#items + 1] = { text = Dim(L["Grey items sell themselves only if you turn that on (/ag bags greys on). Nothing else is sold for you."]) }
    return L["One vendor stop"], items
end

function V.spare(f)
    local items = {}
    local head = { leftover = L["Quest leftovers"], surplus = L["More than your projects need"], stacks = L["Split stacks"],
        split = L["Half in the bank"], spread = L["On several characters"], unused = L["Trade goods nothing uses"] }
    local last
    for _, r in ipairs(LG.Redundancy(f)) do
        if r.kind ~= last then items[#items + 1] = { text = Head(head[r.kind]) }; last = r.kind end
        items[#items + 1] = { text = ("  %s: %s"):format(r.name, r.text) }
    end
    if #items == 0 then items[1] = { text = L["Nothing spare: everything you hold has a use."] } end
    items[#items + 1] = { text = Dim(L["Only advice: sell, bank or destroy things yourself."]) }
    return L["Spare materials"], items
end

function V.trip(f, words)
    local p = Parts(f, words)
    local DC = E.Departure
    local depart = {}
    if DC and DC.Check and DC.Facts then
        local ok, items = pcall(function() return DC.Check(DC:Facts()) end)
        depart = ok and items or {}
    end
    local tr = {}
    for _, x in ipairs(p.transfers) do tr[#tr + 1] = { row = x.row, name = LG.Name(f, x.row.id) } end
    local sections = LG.Manifest({ depart = depart, bank = p.bank, restock = p.restock, trip = LG.VendorTrip(f, p.restock),
        forecast = LG.Forecast(f, LG.Incoming(f, p)), transfers = tr, quests = LG.QuestDeps(f), questBuy = f.questBuy })
    local items = {}
    local todo = 0
    for _, s in ipairs(sections) do
        todo = todo + (s.todo or 0)
        items[#items + 1] = { text = Head(s.title) }
        for _, line in ipairs(s.lines) do items[#items + 1] = { text = "  " .. line } end
    end
    table.insert(items, 1, { text = todo == 0 and L["All set. Have a good trip."] or (L["%d things to do before you set out."]):format(todo) })
    local title = p.raid and (L["Supplies for %s"]):format(tostring(p.raid.name)) or L["Supplies for the road ahead"]
    return title, items
end
LG.Views = V

LG.WORDS = { quests = "quests", quest = "quests", bank = "bank", alts = "alts", alt = "alts", find = "alts",
    transfer = "transfer", transfers = "transfer", mail = "transfer", space = "space", bags = "space",
    restock = "restock", supplies = "restock", vendor = "vendor", sell = "vendor", spare = "spare", extra = "spare",
    trip = "trip", manifest = "trip", prepare = "trip" }

function LG:Run(rest)
    rest = tostring(rest or "")
    local word, more = rest:match("^%s*(%S*)%s*(.-)%s*$")
    local view = LG.WORDS[(word or ""):lower()] or "center"
    if view == "center" then more = "" end
    local f = Facts()
    local title, items = V[view](f, more or "")
    Show(title, items)
    return title, items
end

E:RegisterSlash("inventory", function(rest) LG:Run(rest) end,
    L["your bags by purpose, quest items to keep, the bank, your other characters, bag space and supplies before a trip"])

---------------------------------------------------------------------------
-- Hooks: a line under merchant steps, opportunities, knowledge search
---------------------------------------------------------------------------
function LG:VendorLine(step)
    if E:GetSetting("vendorTripLine") == false then return nil end
    local SU = E.Supplies
    if not (SU and SU.SellsHere and SU.SellsHere(step)) then return nil end
    local f = LG:FactsSoon()
    -- Quest items this merchant sells, when the step names the merchant.
    local npc = tonumber(step.npcId)
    local BL = E.BuyList
    if npc and BL and BL.Ahead and f.questBuy == nil then
        local ok, list = pcall(BL.Ahead, BL.TOWN_CAP)
        f.questBuy = ok and type(list) == "table" and list or false
    end
    local text = LG.VendorText(LG.VendorTrip(f, LG.Restock(f), npc))
    if not text then return nil end
    return E:ThemeText("|cffbfe4ff") .. (L["At this merchant: %s (/ag inventory vendor)."]):format(text) .. "|r"
end
E:RegisterNoteLine("logisticsVendor", function(step) return LG:VendorLine(step) end, 47)

if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("logistics", function()
        local ok, f = pcall(LG.FactsSoon, LG)
        if not (ok and f) then return {} end
        local out = {}
        local send = LG.TransfersFor(TransferList(), f.me)
        if #send > 0 then
            local parts = {}
            for i, x in ipairs(send) do
                if i > 3 then break end
                parts[#parts + 1] = (L["%d %s to %s"]):format(x.row.n, LG.Name(f, x.row.id), tostring(x.row.to))
            end
            out[#out + 1] = { id = "logistics:send", kind = "logistics", title = L["Send materials to your other characters"],
                why = table.concat(parts, ", "), minutes = 5, difficulty = 1, reward = 0.4, relevance = 0.6, verified = true,
                command = "/ag inventory transfer" }
        end
        local quest = 0
        for _, r in ipairs(LG.QuestDeps(f)) do if r.state == "bank" then quest = quest + 1 end end
        if quest > 0 then
            out[#out + 1] = { id = "logistics:bank", kind = "logistics", title = L["Quest items are in your bank"],
                why = (L["Take out %d items your quests need."]):format(quest), minutes = 5, difficulty = 1,
                reward = 0.5, relevance = 0.7, verified = true, command = "/ag inventory bank" }
        end
        return out
    end)
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("supply", {
        search = function(query, limit)
            if #query < 3 then return {} end
            local ok, f = pcall(LG.FactsSoon, LG)
            if not (ok and f) then return {} end
            local out = {}
            for _, r in ipairs(LG.Directory(f, query)) do
                local who = { (L["you %d"]):format(r.mine) }
                for _, h in ipairs(r.holders) do who[#who + 1] = ("%s %d"):format(h.name, h.n) end
                out[#out + 1] = { id = r.id, title = r.name, detail = table.concat(who, ", "), command = "/ag inventory alts " .. r.name }
                if #out >= limit then break end
            end
            return out
        end,
        inspect = function(id)
            local ok, f = pcall(LG.FactsSoon, LG)
            if not (ok and f) then return nil end
            id = tonumber(id)
            local lines = { (L["You: %d in your bags, %d in the bank"]):format(f.bags[id] or 0, f.bank and f.bank[id] or 0) }
            for _, h in ipairs(LG.Holders(f, id)) do lines[#lines + 1] = ("%s: %d"):format(h.name, h.n) end
            return lines
        end,
    })
end
