-- AetherGuide/ForeverPlanner.lua
-- With the Forever extras pack (roadmap 4.0):
--  * Writ optimizer (#200): /ag writs puts the Craftsman's Writs you carry in
--    order: the ones whose items you already have first, as a short trip from
--    where you stand; then the rest, cheapest to buy first (your own auction
--    scans), with the ones that pay a coin pouch named. /ag writs <n> points
--    the arrow at one.
--  * Crate value planner (#201): /ag crates says what each Waylaid Crate pays
--    in Merchant's Favor (the pack's data) and what filling it cost you: when
--    you seal a crate, the items it took are noted, then priced from your
--    scans. Best favor for your gold first.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local FP = {}
Engine.ForeverPlanner = FP
FP.PACK = "AetherGuide_ForeverExtras"

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c) return Engine.AuctionPrices and Engine.AuctionPrices.Money(c) or tostring(c) end
local function Cost(id) return Engine.CraftProfit and Engine.CraftProfit.Cost(id) end
local function Count(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, n = pcall(get, id, false)
    return ok and tonumber(Plain(n)) or 0
end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) == true end

---------------------------------------------------------------------------
-- Writs: pack data { [questId] = { item, count, map, x, y, rank, coin, writ, name, who } }
---------------------------------------------------------------------------
local function Yards(a, b)
    if not (a and b and a[1] == b[1]) then return math.huge end
    return math.sqrt((a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

local function WorldPos(w)
    if not (w.map and w.x and Engine.GetStepWorldPos) then return nil end
    local c, x, y = Engine:GetStepWorldPos({ zoneMapId = w.map, x = w.x, y = w.y })
    return x and { c, x, y } or nil
end

-- { ready = { in travel order }, buy = { cheapest first }, unopened = { writ items in bags } }
function FP:Writs(data, here)
    local ready, buy, unopened = {}, {}, {}
    for qid, w in pairs(data) do
        if OnQuest(qid) then
            local have, need = Count(w.item), w.count or 1
            local e = { quest = qid, w = w, have = have, need = need, pos = WorldPos(w) }
            if have >= need then ready[#ready + 1] = e
            else
                local p = Cost(w.item)
                e.cost = p and p * (need - have)
                buy[#buy + 1] = e
            end
        elseif w.writ and Count(w.writ) > 0 then
            unopened[#unopened + 1] = { quest = qid, w = w }
        end
    end
    -- Nearest first from where you stand; coin pouches break ties.
    local order, at = {}, here
    while #ready > 0 do
        local bi, bd = 1, math.huge
        for i, e in ipairs(ready) do
            local d = Yards(at, e.pos) - (e.w.coin and 1 or 0)
            if d < bd or (d == bd and e.quest < ready[bi].quest) then bi, bd = i, d end
        end
        local e = table.remove(ready, bi)
        order[#order + 1] = e
        at = e.pos or at
    end
    table.sort(buy, function(a, b)
        if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
        if a.cost and a.cost ~= b.cost then return a.cost < b.cost end
        if (a.w.coin and true or false) ~= (b.w.coin and true or false) then return a.w.coin and true or false end
        return a.quest < b.quest
    end)
    table.sort(unopened, function(a, b) return a.quest < b.quest end)
    return order, buy, unopened
end

function FP:WritLine(e)
    local w = e.w
    local text = (L["%s: %d %s to %s"]):format(w.name or ("#" .. e.quest), e.need, w.itemName or ("item " .. w.item), w.who or L["the customer on your map"])
    if w.coin then text = text .. L[" (pays a coin pouch)"] end
    if e.have < e.need then
        text = text .. (e.cost and (L["; you need %d more, about %s"]):format(e.need - e.have, Money(e.cost))
            or (L["; you need %d more, no price yet"]):format(e.need - e.have))
    end
    return text
end

---------------------------------------------------------------------------
-- Crates: pack data { [labelItem] = { name, kind, sealed, favor } }
---------------------------------------------------------------------------
function FP:Fills()
    if type(AetherGuideDB) ~= "table" then return {} end
    AetherGuideDB.crateFills = type(AetherGuideDB.crateFills) == "table" and AetherGuideDB.crateFills or {}
    return AetherGuideDB.crateFills
end

-- What's in your bags: { [itemId] = count }.
function FP.BagCounts()
    local out = {}
    local num = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not num then return out end
    for bag = 0, 4 do
        for slot = 1, (Plain(num(bag)) or 0) do
            local id, n
            if C_Container and C_Container.GetContainerItemInfo then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if type(info) == "table" then id, n = Plain(info.itemID), Plain(info.stackCount) end
            elseif GetContainerItemInfo then
                local _, c, _, _, _, _, _, _, _, i = GetContainerItemInfo(bag, slot)
                id, n = Plain(i), Plain(c)
            end
            if id then out[id] = (out[id] or 0) + (n or 1) end
        end
    end
    return out
end

-- Between two bag snapshots, did a crate get sealed? Then note what it took.
function FP:Compare(before, after, crates)
    local learned = 0
    for label, c in pairs(crates) do
        if c.sealed and (before[label] or 0) - (after[label] or 0) == 1 and (after[c.sealed] or 0) - (before[c.sealed] or 0) == 1 then
            local used = {}
            for id, n in pairs(before) do
                local gone = n - (after[id] or 0)
                if gone > 0 and id ~= label then used[id] = gone end
            end
            if next(used) then self:Fills()[label] = used; learned = learned + 1 end
        end
    end
    return learned
end

-- { label, c, favor, cost (nil when not known), have } best favor per gold first.
function FP:Crates(crates)
    local out = {}
    for label, c in pairs(crates) do
        local fill, cost = self:Fills()[label], nil
        if fill then
            cost = 0
            for id, n in pairs(fill) do
                local p = Cost(id)
                if not p then cost = nil; break end
                cost = cost + p * n
            end
        end
        out[#out + 1] = { label = label, c = c, favor = c.favor or 0, cost = cost, have = Count(label) }
    end
    local function rate(e) return e.cost and e.favor / math.max(1, e.cost) or -1 end
    table.sort(out, function(a, b)
        if (a.have > 0) ~= (b.have > 0) then return a.have > 0 end
        if rate(a) ~= rate(b) then return rate(a) > rate(b) end
        if a.favor ~= b.favor then return a.favor > b.favor end
        return a.label < b.label
    end)
    return out
end

-- Bag changes are compared only once the pack's crate list is in (it is
-- asked for at most every few minutes, outside combat).
local snapshot, asked
local events = AetherGuide:EventFrame("ForeverPlanner")
AetherGuide.SafeRegister(events, "BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", Engine:Guard("crate fills", function()
    local crates = Engine:PackData("crates")
    if next(crates) == nil then
        local t = Engine.Now()
        if not asked or t - asked > 300 then
            asked = t
            if not (InCombatLockdown and InCombatLockdown()) then crates = Engine:WantPackData("crates", FP.PACK) end
        end
    end
    if next(crates) == nil then snapshot = nil; return end
    local now = FP.BagCounts()
    if snapshot then FP:Compare(snapshot, now, crates) end
    snapshot = now
end))

Engine:RegisterSlash("writs", function(rest)
    local data = Engine:WantPackData("writs", FP.PACK)
    if next(data) == nil then return Say(L["the Forever extras pack has the writ list. Install it to plan your writs."]) end
    local here
    if Engine.GetPlayerWorldPos then
        local c, x, y = Engine:GetPlayerWorldPos()
        if x then here = { c, x, y } end
    end
    local ready, buy, unopened = FP:Writs(data, here)
    local all = {}
    for _, e in ipairs(ready) do all[#all + 1] = e end
    for _, e in ipairs(buy) do all[#all + 1] = e end
    local n = tonumber((rest or ""):match("%d+"))
    if n then
        local e = all[n]
        if not (e and e.w.map) then return Say(L["no writ with a known customer at that number. Type /ag writs to see the list."]) end
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = e.w.map, x = e.w.x, y = e.w.y, note = e.w.name }, true)
        return Say((L["pointing at %s."]):format(e.w.who or e.w.name or ""))
    end
    if #all == 0 and #unopened == 0 then return Say(L["you aren't carrying any Craftsman's Writs."]) end
    if #ready > 0 then Say(L["ready to hand in, nearest first:"]) end
    for i, e in ipairs(all) do
        if i == #ready + 1 then Say(L["still to make or buy, cheapest first:"]) end
        AetherGuide.Out(("  %d. %s"):format(i, FP:WritLine(e)))
    end
    for _, u in ipairs(unopened) do AetherGuide.Out("  " .. (L["Open %s from your bags to start it."]):format(u.w.name or ("#" .. u.quest))) end
end, L["your Craftsman's Writs in the best order; /ag writs <n> points the way"])

Engine:RegisterSlash("crates", function()
    local crates = Engine:WantPackData("crates", FP.PACK)
    if next(crates) == nil then return Say(L["the Forever extras pack has the crate list. Install it to plan your crates."]) end
    Say(L["Waylaid Crates, the ones you carry first, best favor for your gold first:"])
    for i, e in ipairs(FP:Crates(crates)) do
        if i > 12 then break end
        local line = (L["%s: %d Merchant's Favor"]):format(e.c.name or ("item " .. e.label), e.favor)
        if e.cost then line = line .. (L[", filling it cost about %s (%d favor a gold)"]):format(Money(e.cost), math.floor(e.favor * 10000 / math.max(1, e.cost) + 0.5))
        else line = line .. L[", fill cost not known yet (seal one to learn it)"] end
        if e.have > 0 then line = line .. (L["; you have %d"]):format(e.have) end
        AetherGuide.Out(("  %d. %s"):format(i, line))
    end
end, L["what each Waylaid Crate pays and costs to fill, best first"])
