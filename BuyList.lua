-- AetherGuide/BuyList.lua
-- 9.0 What to buy, in one place. Every list of items to buy uses this:
--   * for quests (the Guides page "Items to buy", the line under a step,
--     /ag quest items, the town visit, /ag inventory vendor and trip): the
--     items the quests ask for that a vendor sells or the game says can be
--     traded. How many: the quest log when the quest is in it, else the quest
--     data's count (tools/quest_facts.py), else the guide's own note
--     ("Collect 8 x Goretusk Liver"), summed over the quests; otherwise the
--     quantity stays unknown and says so. Items that bind when picked up and
--     quest items are left out and counted.
--   * for an item -> count map (profession materials: the recipe gives the
--     count): need, have and missing, vendor or Auction House, and the items
--     that can't be bought kept apart.
-- An item is a vendor item when the quest data or the Professions pack names
-- a vendor, or you've seen a merchant's price for it; an Auction House item
-- when the game's bind type says it can be traded (none, on equip, on use).
-- Items the game hasn't loaded are asked for, and the list's owner is told
-- once when they arrive (or after BL.WAIT seconds). Auction House rows carry
-- the last price you saw, with its age. Nothing is ever bought.
-- 10.0: what you left in the bank counts (the bank as it was when you last
-- opened it: "Have 3 (2 in the bank)", and "Get 2 from the bank" when the
-- bank has the rest); vendor rows name the nearest vendor that sells the
-- item, with its spot (VendorItems.lua), so a row can set a waypoint there,
-- be put under its town and be marked "on the way" when the route ahead
-- passes it.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local BL = {}
E.BuyList = BL

BL.CAP = 30       -- rows a list keeps; the rest are counted
BL.WAIT = 3       -- seconds to wait for the game's item data before refreshing anyway
BL.TOWN_CAP = 12  -- quest items a town visit or a trip list looks at

local function Plain(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------

-- "vendor", "auction", "bound" or nil (the game hasn't said yet). Pure.
-- record: the quest data's item record (record[4]: vendors); bind: the
-- game's bind type (0 none, 1 on pickup, 2 on equip, 3 on use, 4 quest
-- item); vendor: true when another source says a vendor sells it.
function BL.Kind(record, bind, vendor)
    if vendor or (type(record) == "table" and type(record[4]) == "table" and record[4][1]) then return "vendor" end
    bind = tonumber(bind)
    if bind == 0 or bind == 2 or bind == 3 then return "auction" end
    if bind ~= nil then return "bound" end
end

-- The count a guide note gives: "Collect 8 × Goretusk Liver." Pure.
-- Lua 5.1's locale-aware lower() can rewrite individual UTF-8 bytes,
-- including the first byte of the multiplication sign.
local function fold(s)
    return (s:gsub("[A-Z]",function(c) return string.char(c:byte()+32) end))
end
function BL.NoteCount(note, name)
    if type(note) ~= "string" or type(name) ~= "string" or name == "" then return nil end
    local low = fold(note)
    local pat = "(%d+) \195\151 " .. fold(name):gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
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
function BL.QuestItemNeed(item, names, log, facts, notes)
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
            n = BL.NoteCount(note, name)
            if n and n > 0 then return n, "note" end
        end
    end
end

-- The items a quest needs: objectives and items it needs besides. Pure.
local function NeededItems(f)
    local out, seen = {}, {}
    for _, list in ipairs({ f and f.i or {}, f and f.n or {} }) do
        for _, i in ipairs(list) do if not seen[i] then seen[i] = true; out[#out + 1] = i end end
    end
    return out
end

local function NewList()
    return { vendor = {}, auction = {}, other = {}, more = 0, enough = 0, bound = 0, waiting = {}, quests = 0 }
end

-- One item's row, or nil when it can't be bought (counted) or the game
-- hasn't said yet (asked for). keep: rows that can't be bought are
-- returned too, with kind "bound" or "waiting" (profession lists show them).
local function Classify(out, item, look, step, keep)
    local bind, loaded = look.bind(item)
    local rec = look.item and look.item(item)
    local kind = BL.Kind(rec, bind, look.vendor and look.vendor(item))
    if kind ~= "vendor" and kind ~= "auction" then
        if kind == "bound" or loaded ~= false then
            kind = "bound"
            out.bound = out.bound + 1
        else
            kind = "waiting"
            out.waiting[#out.waiting + 1] = item
            if look.request then look.request(item) end
        end
        if not keep then return nil, kind end
    end
    return { item = item, name = look.itemName(item), kind = kind, step = step, quests = {}, need = 0,
        unknown = false, vendors = type(rec) == "table" and type(rec[4]) == "table" and rec[4] or nil }
end

-- Have, missing, the cap and the order; sources and prices for the rows kept.
-- have: in your bags; bank: in your bank (look.bank, optional); missing:
-- what neither holds; fromBank: what to take out of the bank.
local function Finish(out, rows, look, cap)
    local keep = {}
    for _, row in ipairs(rows) do
        row.have = tonumber(row.have) or tonumber(look.count(row.item)) or 0
        row.bank = math.max(0, look.bank and tonumber(look.bank(row.item)) or 0)
        if row.need > 0 then
            row.missing = math.max(0, row.need - row.have - row.bank)
            row.fromBank = math.max(0, math.min(row.bank, row.need - row.have))
        end
        if not row.unknown and row.missing == 0 and (row.fromBank or 0) == 0 then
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
        local list
        if row.kind == "vendor" or row.kind == "auction" then
            if row.kind == "vendor" and look.spot then row.spot = look.spot(row.item) end
            row.source = row.spot and BL.SpotText(row.spot) or (look.source and look.source(row.item, row.kind)) or nil
            if row.kind == "auction" and look.price then row.price, row.days = look.price(row.item) end
            list = out[row.kind]
        else
            list = out.other
        end
        list[#list + 1] = row
    end
    return out
end

-- The guide's notes for one quest (counts like "Collect 8 x Goretusk Liver").
local function QuestNotes(guide, q)
    local type, tonumber = type, tonumber
    local out = {}
    for _, s in ipairs(type(guide) == "table" and type(guide.steps) == "table" and guide.steps or {}) do
        if type(s) == "table" and tonumber(s.questId) == q and type(s.note) == "string" and s.note:find("\195\151", 1, true) then
            out[#out + 1] = s.note
        end
    end
    return out
end

-- The list for quests, first needed first. quests = { { q, step } };
-- notes[q] = { guide notes }; look = { facts(q), item(id) -> record,
-- itemName(id), gameName(id), bind(id) -> bind, loaded, request(id),
-- count(id), log(q), source(id, kind) -> text, price(id) -> copper, days,
-- vendor(id) -> true (optional) }. Returns { vendor = rows, auction = rows,
-- more, enough, bound, waiting = { ids }, quests }; a row is { item, name,
-- kind, step, quests, need, unknown, have, missing, source, price, days,
-- vendors, bank, fromBank, spot }; look.bank(id) and look.spot(id) -> {
-- npc, name, map, x, y } are optional. Pure on look.
function BL.FromQuests(quests, look, cap, notes, noteGuide)
    cap = cap or BL.CAP
    notes = notes or {}
    local out = NewList()
    local rows, byItem, skipped = {}, {}, {}
    for _, e in ipairs(quests or {}) do
        local q = e.q
        out.quests = out.quests + 1
        local facts = look.facts(q)
        local log
        for _, item in ipairs(NeededItems(facts)) do
            local row = byItem[item]
            if not row and not skipped[item] then
                local why
                row, why = Classify(out, item, look, e.step or 0)
                if row then
                    byItem[item] = row
                    rows[#rows + 1] = row
                else
                    skipped[item] = why
                end
            end
            if row then
                log = log or look.log(q)
                local names = { row.name }
                local game = look.gameName and look.gameName(item)
                if game and game ~= row.name then names[2] = game end
                -- Only an item that survived classification can use a note.
                -- At most one guide scan per quest in this request.
                if noteGuide and not notes[q] then notes[q] = QuestNotes(noteGuide, q) end
                local n = BL.QuestItemNeed(item, names, log, facts, notes[q])
                row.quests[#row.quests + 1] = q
                if n then row.need = row.need + n else row.unknown = true end
            end
        end
    end
    return Finish(out, rows, look, cap)
end

-- The list for a guide, from its saved step to its end: the quests handed
-- in there (not done, applicable, not skipped), each counted from its first
-- step at or after start. look as in BL.FromQuests, plus done(q) and
-- applicable(step, index). stop (optional): only the quests handed in up
-- to that step (the zone you're in: ZoneShop.lua). Pure on look.
function BL.FromGuide(guide, start, look, cap, stop)
    local steps = guide and guide.steps or {}
    start = math.max(1, math.floor(tonumber(start) or 1))
    stop = math.min(#steps, math.floor(tonumber(stop) or #steps))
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
    local quests, seen = {}, {}
    for i = start, stop do
        local step = steps[i]
        local q = type(step) == "table" and step.action == "TURNIN" and tonumber(step.questId)
        if q and not seen[q] and look.applicable(step, i) and not look.done(q) then
            seen[q] = true
            quests[#quests + 1] = { q = q, step = first[q] or i }
        end
    end
    return BL.FromQuests(quests, look, cap, notes)
end

-- The list for an item -> count map (profession materials). entries =
-- { { item, need, have (optional: else look.count), why } } in the order to
-- show. Items that can't be bought go to out.other (kind "bound", or
-- "waiting" while the game hasn't said). Pure on look.
function BL.FromCounts(entries, look, cap)
    cap = cap or BL.CAP
    local out = NewList()
    local rows, byItem = {}, {}
    for k, e in ipairs(entries or {}) do
        local item = tonumber(e.item or e.id)
        local need = math.max(0, math.floor(tonumber(e.need) or 0))
        if item then
            local row = byItem[item]
            if not row then
                row = Classify(out, item, look, k, true)
                row.have = e.have
                row.why = e.why
                byItem[item] = row
                rows[#rows + 1] = row
            end
            if need > 0 then row.need = row.need + need else row.unknown = true end
        end
    end
    return Finish(out, rows, look, cap)
end

---------------------------------------------------------------------------
-- Words (one row's quantity, place and the short line)
---------------------------------------------------------------------------
local function Money(copper)
    local AP = E.AuctionPrices
    return AP and AP.Money and AP.Money(copper) or (tostring(math.floor(copper)) .. "c")
end
BL.Money = Money

-- "Need 8", "Missing 5", "Get 2 from the bank", "Need 4 or more" or
-- "Quantity unknown".
function BL.QuantityText(row)
    if row.need > 0 and not row.unknown then
        if row.missing == 0 and (row.fromBank or 0) > 0 then return (L["Get %d from the bank"]):format(row.fromBank) end
        return ((row.have or 0) + (row.bank or 0)) > 0 and (L["Missing %d"]):format(row.missing or row.need) or (L["Need %d"]):format(row.need)
    elseif row.need > 0 then
        return (L["Need %d or more"]):format(row.need)
    end
    return L["Quantity unknown"]
end

-- "Have 3 (2 in the bank)" when the bank holds some, else nil.
function BL.HaveText(row)
    local bank = tonumber(row and row.bank) or 0
    if bank <= 0 then return nil end
    return (L["Have %d (%d in the bank)"]):format((tonumber(row.have) or 0) + bank, bank)
end

-- "Sold by Corina Steele: Elwynn Forest (42, 66)" for a vendor's spot.
function BL.SpotText(spot)
    local VI = E.VendorItems
    if VI and VI.SpotText then return VI.SpotText(spot) end
    return spot and spot.name or nil
end

-- Where to buy it: the vendor, or the Auction House with the last price seen.
function BL.PlaceText(row)
    if row.kind == "auction" then
        if row.price and (row.days or 0) > 0 then
            return (L["Auction House, last seen at %s each %d days ago"]):format(Money(row.price), row.days)
        elseif row.price then
            return (L["Auction House, last seen at %s each today"]):format(Money(row.price))
        end
        return L["Auction House"]
    elseif row.kind == "vendor" then
        return row.source or L["Vendor listed"]
    elseif row.kind == "bound" then
        return L["Can't be bought: gather, make or loot it"]
    elseif row.kind == "waiting" then
        return L["Checking with the game"]
    end
    return row.source or ""
end

-- How many are still to buy: missing, or need when unknown, or nil.
function BL.ToBuy(row)
    if row.need > 0 then return row.missing or row.need end
    return nil
end

-- "Buy 8 Goretusk Liver (Auction House)", for a short line.
function BL.Short(row)
    if row.missing == 0 and (row.fromBank or 0) > 0 and not row.unknown then
        return (L["Get %d %s from the bank"]):format(row.fromBank, row.name)
    end
    local where = row.kind == "auction" and L["Auction House"] or L["vendor"]
    local n = BL.ToBuy(row)
    if n and n > 0 then return (L["Buy %d %s (%s)"]):format(n, row.name, where) end
    return (L["Buy %s (%s)"]):format(row.name, where)
end

-- A list's own count lines: more, enough, bound, waiting.
function BL.CountLines(list)
    local lines = {}
    if not list then return lines end
    if list.more > 0 then lines[#lines + 1] = (L["%d more items further on aren't listed."]):format(list.more) end
    if list.enough > 0 then lines[#lines + 1] = (L["%d items you already carry enough of aren't listed."]):format(list.enough) end
    if list.bound > 0 and #list.other == 0 then
        lines[#lines + 1] = (L["%d items drop only or bind to you, so they can't be bought and aren't listed."]):format(list.bound)
    end
    if #list.waiting > 0 then lines[#lines + 1] = (L["Checking %d items with the game; the list updates once it answers."]):format(#list.waiting) end
    return lines
end

---------------------------------------------------------------------------
-- From the game
---------------------------------------------------------------------------

-- The game's bind type of an item, and whether the game has the item's data
-- yet (false: ask for it and look again).
function BL.ItemBind(item)
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    if not info then return nil, true end
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bind = pcall(info, item)
    if not ok then return nil, true end
    if Plain(name) == nil then return nil, false end
    return tonumber(Plain(bind)), true
end

local function BagCount(item)
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    if not f then return 0 end
    local ok, n = pcall(f, item)
    return ok and tonumber(Plain(n)) or 0
end
BL.BagCount = BagCount

-- What the bank held of an item when you last opened it (ProfessionAlts.lua
-- notes each character's bank then), or 0.
function BL.BankCount(item)
    local db = AetherGuideDB
    local P = E.Packs
    local key = type(db) == "table" and type(db.profChars) == "table" and P and P.CharacterKey and P.CharacterKey()
    local c = key and db.profChars[key]
    local bank = type(c) == "table" and type(c.bank) == "table" and c.bank or nil
    return bank and tonumber(bank[tonumber(item)]) or 0
end

local function GameName(id)
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    local ok, name = pcall(info or function() end, id)
    name = ok and Plain(name)
    return type(name) == "string" and name or nil
end

local function Request(id)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

local function AuctionPrice(item)
    local AP = E.AuctionPrices
    if not (AP and AP.Price) then return nil end
    local ok, copper, days = pcall(AP.Price, AP, item, AP.MyHouse())
    if ok and tonumber(copper) then return tonumber(copper), tonumber(days) end
end
BL.AuctionPrice = AuctionPrice

-- The quest data's vendor for an item, in words.
local places
local function QuestVendorText(item)
    local QM = E.QuestMastery
    if not (QM and QM.Sources and QM.Look and QM.Item and QM.Item(item)) then return nil end
    places = places or QM.Look()
    places.item = QM.Item
    for _, place in ipairs(QM.Sources(item, places)) do
        if place.kind == "vendor" then return QM.SourceText(place) end
    end
end

-- The Professions pack's vendors for an item (your side's first).
local function PackVendors(item)
    local PD = E.ProfData
    local src = PD and PD.data and PD.data.sources and PD.data.sources[item]
    return type(src) == "table" and type(src.vendors) == "table" and src.vendors[1] and src or nil
end

local function SeenAtMerchant(item)
    local VS = E.VendorStock
    if not (VS and VS.Price) then return nil end
    local ok, p = pcall(VS.Price, VS, item)
    return ok and tonumber(p) and tonumber(p) > 0 and tonumber(p) or nil
end

local function VendorData()
    local VI = E.VendorItems
    return VI and VI.Data and VI:Data(false) and VI or nil
end

-- Whether any source says a vendor sells it (besides the quest data).
function BL.VendorSells(item)
    local VI = VendorData()
    return (VI and VI:Sells(item)) or PackVendors(item) ~= nil or SeenAtMerchant(item) ~= nil
end

-- The nearest vendor that sells it, with its spot: the vendor data when
-- it's loaded, else the quest data's vendor that has a spot. Or nil.
function BL.VendorSpot(item)
    local VI = VendorData()
    if VI then
        local ok, spot = pcall(VI.NearestSpot, VI, item)
        if ok and spot then return spot end
    end
    local QM = E.QuestMastery
    if QM and QM.Sources and QM.Look and QM.Item and QM.Item(item) then
        places = places or QM.Look()
        places.item = QM.Item
        local ok, list = pcall(QM.Sources, item, places)
        for _, p in ipairs(ok and list or {}) do
            if p.kind == "vendor" and p.map and p.x then return { npc = p.id, name = p.name, map = p.map, x = p.x, y = p.y } end
        end
    end
end

-- Set a waypoint at a vendor's spot (out of combat). True when it could.
function BL.GoTo(spot)
    if type(spot) ~= "table" or not (spot.map and spot.x and spot.y) then return false end
    if InCombatLockdown and Plain(InCombatLockdown()) == true then
        E.Out(L["Not in a fight. Try again after it."])
        return false
    end
    E:SetWaypoint({ action = "TRAVEL", zoneMapId = spot.map, x = spot.x, y = spot.y, note = spot.name }, true)
    E.Out((L["Waypoint set: %s."]):format(spot.name or ""))
    return true
end

---------------------------------------------------------------------------
-- 10.0 (10-305): vendor rows by town, and "on the way"
---------------------------------------------------------------------------
BL.ON_WAY_YARDS = 150  -- a vendor this close to the route ahead is on the way
BL.ROUTE_STEPS = 40    -- steps ahead the route is followed for that

-- Yards from point p to the segment a-b, on a map w by h yards (0-100). Pure.
local function SegmentYards(p, a, b, w, h)
    local px, py = p.x / 100 * w, p.y / 100 * h
    local ax, ay = a.x / 100 * w, a.y / 100 * h
    local bx, by = b.x / 100 * w, b.y / 100 * h
    local dx, dy = bx - ax, by - ay
    local len = dx * dx + dy * dy
    local t = len > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / len)) or 0
    local cx, cy = ax + t * dx - px, ay + t * dy - py
    return math.sqrt(cx * cx + cy * cy)
end
BL.SegmentYards = SegmentYards

-- Does the route (points { map, x, y } in order) pass within
-- BL.ON_WAY_YARDS of the spot? Legs between two points on the spot's map
-- count, and lone points there. yardsOf(map) -> w, h. Pure.
function BL.OnTheWay(spot, points, yardsOf)
    if type(spot) ~= "table" or not (spot.map and spot.x and spot.y) then return false end
    local w, h = yardsOf(spot.map)
    w, h = tonumber(w) or 1000, tonumber(h) or tonumber(w) or 1000
    local prev
    for _, p in ipairs(points or {}) do
        if p.map == spot.map then
            local a = (prev and prev.map == p.map) and prev or p
            if SegmentYards(spot, a, p, w, h) <= BL.ON_WAY_YARDS then return true end
        end
        prev = p
    end
    return false
end

-- The route ahead: where you stand, then the spots of the next steps. Pure
-- on steps and here ({ map, x, y } in 0-100, or nil).
function BL.RoutePoints(steps, from, here, n)
    local out = {}
    if here and here.map then out[1] = here end
    from = tonumber(from) or 1
    for i = from, math.min(#(steps or {}), from + (n or BL.ROUTE_STEPS) - 1) do
        local s = steps[i]
        local m, x, y = type(s) == "table" and tonumber(s.zoneMapId), type(s) == "table" and tonumber(s.x), type(s) == "table" and tonumber(s.y)
        if m and x and y then out[#out + 1] = { map = m, x = x, y = y } end
    end
    return out
end

-- The town a vendor stands in (Settlements.lua), or nil.
function BL.TownOf(spot)
    local ST = E.Settlements
    if not (ST and ST.ForMap and type(spot) == "table" and spot.map) then return nil end
    local ok, towns = pcall(ST.ForMap, ST, spot.map)
    for _, t in ipairs(ok and towns or {}) do
        for _, sv in ipairs(t.services or {}) do
            if sv.id == spot.npc then return ST.Name(t) end
        end
    end
end

local function MapYards(map)
    local W = E.World
    if W and W.MapYards then return W.MapYards(map) end
    return 1000, 1000
end

-- Put each vendor row of a list under its town and mark the ones the
-- route ahead passes. guide, idx: the guide and the step you're on.
function BL.MarkRoute(list, guide, idx)
    if type(list) ~= "table" then return list end
    local here
    local W = E.World
    if W and W.Here then
        local ok, m, x, y = pcall(W.Here)
        if ok and m and x then here = { map = m, x = x, y = y } end
    end
    local points = BL.RoutePoints(type(guide) == "table" and guide.steps or {}, idx, here)
    for _, row in ipairs(list.vendor or {}) do
        if row.spot then
            row.town = row.town or BL.TownOf(row.spot)
            row.onWay = BL.OnTheWay(row.spot, points, MapYards)
        end
    end
    return list
end

-- Load the vendor data in the background for a list; ready() rebuilds it.
function BL.WantVendorData(owner, ready)
    local VI = E.VendorItems
    if not (VI and VI.Want) then return true end
    return VI:Want(owner, ready)
end

function BL.VendorText(item)
    local spot = VendorData() and BL.VendorSpot(item)
    if spot then return BL.SpotText(spot) end
    local text = QuestVendorText(item)
    if text then return text end
    local src = PackVendors(item)
    local PD = E.ProfData
    if src and PD and PD.SourceText then
        local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
        local ok, t = pcall(PD.SourceText, { vendors = src.vendors }, PD.data.npcs, f)
        if ok and type(t) == "string" then
            local seen = SeenAtMerchant(item)
            return seen and (t .. ", " .. (L["%s each"]):format(Money(seen))) or t
        end
    end
    local seen = SeenAtMerchant(item)
    if seen then return (L["Seen at a merchant for %s each"]):format(Money(seen)) end
end

-- The look for quest lists in the game. data: the quest facts; applicable
-- (step, index) for a guide's steps.
function BL.QuestLook(data, applicable)
    local QM = E.QuestMastery
    return {
        facts = function(q) return data.questFacts[q] end,
        item = QM.Item, itemName = QM.ItemName, bind = BL.ItemBind, count = BagCount,
        vendor = BL.VendorSells, bank = BL.BankCount, spot = BL.VendorSpot,
        gameName = GameName, request = Request,
        log = QM.LogObjectives, done = QM.Done,
        applicable = applicable or function() return true end,
        source = function(item, kind) if kind == "vendor" then return BL.VendorText(item) end end,
        price = AuctionPrice,
    }
end

function BL.GuideLook(guide, data)
    return BL.QuestLook(data, function(step, i) return E:IsStepApplicable(step) and not E:IsStepSkipped(guide.id, i) end)
end

-- The look for item -> count lists (profession materials) in the game.
function BL.ItemLook()
    local QM = E.QuestMastery
    local PD = E.ProfData
    return {
        item = function(id) return QM and QM.Item and QM.Item(id) or nil end,
        itemName = function(id)
            if PD and PD.ItemName then return PD:ItemName(id) end
            return E:ItemName(id)
        end,
        vendor = BL.VendorSells, bind = BL.ItemBind, count = BagCount, request = Request,
        bank = BL.BankCount, spot = BL.VendorSpot,
        source = function(item, kind) if kind == "vendor" then return BL.VendorText(item) end end,
        price = AuctionPrice,
    }
end

-- Where to buy each of a list of materials: { [item] = row } for the ones a
-- vendor or the Auction House has (rows as BL.FromCounts gives them; items
-- that can't be bought are left out). entries as in BL.FromCounts; owner
-- and ready: the list to build again when items the game hadn't loaded
-- arrive (optional).
function BL.Places(entries, owner, key, ready)
    local out = {}
    local ok, list = pcall(BL.FromCounts, entries, BL.ItemLook(), 500)
    if not (ok and type(list) == "table") then return out end
    for _, kind in ipairs({ "vendor", "auction" }) do
        for _, r in ipairs(list[kind]) do out[r.item] = r end
    end
    if owner then BL:Wait(owner, list.waiting, key, ready) end
    return out
end

-- The quests ahead in the guide you follow, from the step you're on.
function BL.Ahead(cap)
    local QM = E.QuestMastery
    local data = QM and QM.Data and QM.Data()
    if not data then return nil end
    local _, idx, guide = E:GetActiveStep()
    if not (guide and idx and type(guide.steps) == "table") then return nil end
    local list = BL.FromGuide(guide, idx, BL.GuideLook(guide, data), cap)
    BL:Wait("ahead", list.waiting, tostring(guide.id) .. ":" .. tostring(idx), function()
        if E.RedrawTracker and not (InCombatLockdown and InCombatLockdown()) then pcall(E.RedrawTracker) end
    end)
    return list
end

---------------------------------------------------------------------------
-- The line under a step: what its quest asks for that you can buy and lack
-- ("Buy 8 Goretusk Liver (Auction House)"), at most BL.LINE_ITEMS of them.
---------------------------------------------------------------------------
BL.LINE_ITEMS = 2
BL.LINE_KEEP = 2      -- seconds a line is kept (the tracker asks often)

E:RegisterSetting({
    key = "questBuyLine", section = "quests", default = true,
    label = L["What to buy for this quest"],
    tooltip = L["Under a quest's steps, say which items it asks for you can buy and how many you still need, from a vendor or the Auction House. It only advises: nothing is bought for you."],
})

-- The line for a step's quest from a list (BL.FromQuests). Pure.
function BL.LineText(list)
    if not list then return nil end
    local rows = {}
    for _, r in ipairs(list.vendor) do rows[#rows + 1] = r end
    for _, r in ipairs(list.auction) do rows[#rows + 1] = r end
    if #rows == 0 then return nil end
    table.sort(rows, function(a, b) return a.item < b.item end)
    local parts = {}
    for k, r in ipairs(rows) do
        if k > BL.LINE_ITEMS then
            parts[#parts] = (L["%s and %d more"]):format(parts[#parts], #rows - BL.LINE_ITEMS + 1)
            break
        end
        parts[#parts + 1] = BL.Short(r)
    end
    return table.concat(parts, "; ")
end

local lineCache = {}
local lineGuide = setmetatable({}, { __mode = "kv" })
function BL:StepLine(step, guide, idx)
    if E:GetSetting("questBuyLine") == false then return nil end
    local q = type(step) == "table" and tonumber(step.questId)
    if not q then return nil end
    local QM = E.QuestMastery
    local data = QM and QM.Data and QM.Data()
    if not (data and data.questFacts and data.questFacts[q]) then return nil end
    if QM.Done(q) then return nil end
    local now = GetTime and GetTime() or 0
    local c = lineCache[q]
    if c and lineGuide[c] == guide and c.revision == E.registryRevision and now >= c.at and now - c.at < BL.LINE_KEEP then return c.text end
    local list = BL.FromQuests({ { q = q, step = 1 } }, BL.QuestLook(data), BL.LINE_ITEMS + 8, nil, guide)
    BL:Wait("line", list.waiting, tostring(q), function()
        lineCache[q] = nil
        if E.RedrawTracker and not (InCombatLockdown and InCombatLockdown()) then pcall(E.RedrawTracker) end
    end)
    local text = BL.LineText(list)
    local entry = { at = now, text = text, revision = E.registryRevision }
    lineGuide[entry] = guide
    E.BoundedSet(lineCache, q, entry, 32)
    return text
end

E:RegisterNoteLine("questBuy", function(step, guide, idx) return BL:StepLine(step, guide, idx) end, 46)
E:OnGameEvent("BAG_UPDATE_DELAYED", "BuyListLine", function() lineCache = {} end)

---------------------------------------------------------------------------
-- Items the game hadn't loaded: each owner's list is built again once, when
-- they have arrived (or after BL.WAIT seconds), never more than once per key.
---------------------------------------------------------------------------
BL.waits = {}

local function AnyPending()
    for _, w in pairs(BL.waits) do if not w.refreshed then return true end end
    return false
end

function BL.Ready(owner)
    local w = BL.waits[owner]
    if not w or w.refreshed then return end
    w.refreshed = true
    if not AnyPending() then
        E:OffGameEvent("GET_ITEM_INFO_RECEIVED", "BuyList")
        E:OffGameEvent("ITEM_DATA_LOAD_RESULT", "BuyList")
    end
    if type(w.ready) == "function" then pcall(w.ready) end
end

function BL.ItemArrived(_, id)
    id = tonumber(Plain(id))
    local done = {}
    for owner, w in pairs(BL.waits) do
        if not w.refreshed then
            if id then w.pending[id] = nil end
            if next(w.pending) == nil then done[#done + 1] = owner end
        end
    end
    for _, owner in ipairs(done) do BL.Ready(owner) end
end

-- Wait for ids on behalf of owner; ready() runs once when they're there.
-- Returns true when it waits.
function BL:Wait(owner, ids, key, ready)
    local w = self.waits[owner]
    if w and w.key == key and w.refreshed then return false end
    if #ids == 0 then return false end
    if not (w and w.key == key) then
        w = { key = key, pending = {} }
        self.waits[owner] = w
    end
    w.ready = ready
    for _, id in ipairs(ids) do w.pending[id] = true end
    E:OnGameEvent("GET_ITEM_INFO_RECEIVED", "BuyList", BL.ItemArrived)
    E:OnGameEvent("ITEM_DATA_LOAD_RESULT", "BuyList", BL.ItemArrived)
    if not w.timer and C_Timer and C_Timer.After then
        w.timer = true
        C_Timer.After(self.WAIT, function() if BL.waits[owner] == w then BL.Ready(owner) end end)
    end
    return true
end

---------------------------------------------------------------------------
-- The Guides page "Items to buy" (ConceptAGuides.lua) and the names it had
---------------------------------------------------------------------------
local QM = E.QuestMastery
if QM then
    QM.BUY_CAP, QM.BUY_WAIT = BL.CAP, BL.WAIT
    function QM.BuyKind(record, bind) return BL.Kind(record, bind) end
    QM.ItemBind, QM.NoteCount, QM.QuestItemNeed = BL.ItemBind, BL.NoteCount, BL.QuestItemNeed
    QM.BuyList, QM.BuyLook, QM.ItemArrived = BL.FromGuide, BL.GuideLook, BL.ItemArrived
    function QM.BuyReady() BL.Ready("guide") end
    function QM:WaitForItems(ids, key)
        return BL:Wait("guide", ids, key, function()
            if type(QM.OnBuyListReady) == "function" then pcall(QM.OnBuyListReady) end
        end)
    end
    function QM:GuidePurchaseRows(guide, start)
        if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
        local data = self.Data(true)
        if not data then return nil end
        local list = BL.FromGuide(guide, start, BL.GuideLook(guide, data))
        self:WaitForItems(list.waiting, tostring(guide.id) .. ":" .. tostring(start))
        pcall(BL.MarkRoute, list, guide, start)
        BL.WantVendorData("guide", function()
            if type(QM.OnBuyListReady) == "function" then pcall(QM.OnBuyListReady) end
        end)
        return list
    end
end
