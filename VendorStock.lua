-- AetherGuide/VendorStock.lua
-- Vendor treasures (roadmap #124, with the Treasure and rare hunter pack).
-- Each time you talk to a vendor, items it sells in limited stock are noted
-- (how many it has, when you looked), saved per account and realm. When a
-- later visit finds more than the last one, the time between the two visits
-- is kept: "back in stock within ..." is the shortest of those, learned from
-- your own visits. Vendors' everyday prices are kept too, for the crafting
-- profit list.
--   /ag stock          limited-stock items you've seen, with their restock times
--   /ag stock <item>   one item
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local VS = {}
Engine.VendorStock = VS

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function VS:Book()
    if type(AetherGuideDB) ~= "table" then return nil end
    AetherGuideDB.vendorStock = type(AetherGuideDB.vendorStock) == "table" and AetherGuideDB.vendorStock or {}
    local realm = Engine.RealmKey()
    local b = AetherGuideDB.vendorStock[realm]
    if type(b) ~= "table" then
        b = { items = {} }
        AetherGuideDB.vendorStock[realm] = b
    end
    return b
end

-- Vendor prices (copper each) are the same on every realm.
function VS:Prices()
    if type(AetherGuideDB) ~= "table" then return {} end
    AetherGuideDB.vendorPrices = type(AetherGuideDB.vendorPrices) == "table" and AetherGuideDB.vendorPrices or {}
    return AetherGuideDB.vendorPrices
end

function VS:Price(id) return self:Prices()[tonumber(id)] end

function VS.NpcIdOf(guid)
    if type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

-- One limited item seen at a vendor. Pure on the book; t in seconds.
function VS:Seen(npc, vendor, id, name, count, t, where)
    local b = self:Book()
    if not (b and npc and id and count) then return end
    local key = npc .. ":" .. id
    local e = b.items[key]
    if not e then
        e = { npc = npc, item = id }
        b.items[key] = e
    end
    e.name, e.vendor = name or e.name, vendor or e.vendor
    if where then e.map, e.x, e.y = where.map, where.x, where.y end
    if e.n and e.t and count > e.n and t > e.t then
        local gap = t - e.t
        if not e.restock or gap < e.restock then e.restock = gap end
        e.restocks = (e.restocks or 0) + 1
    end
    if count == 0 and (not e.n or e.n > 0) then e.soldOut = t end
    e.n, e.t, e.most = count, t, math.max(e.most or 0, count)
end

local function MerchantItem(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(i)
        if type(info) == "table" then
            return Plain(info.name), Plain(info.price), Plain(info.stackCount), Plain(info.numAvailable), Plain(info.hasExtendedCost)
        end
    end
    if GetMerchantItemInfo then
        local name, _, price, qty, avail, _, _, ext = GetMerchantItemInfo(i)
        return Plain(name), Plain(price), Plain(qty), Plain(avail), Plain(ext)
    end
end

function VS:ScanMerchant()
    if not (GetMerchantNumItems and GetMerchantItemLink) then return end
    local npc = VS.NpcIdOf(UnitGUID and Plain(UnitGUID("npc")))
    local vendor = UnitName and Plain(UnitName("npc"))
    local where
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if pos and pos.x then where = { map = map, x = math.floor(pos.x * 1000 + 0.5) / 10, y = math.floor(pos.y * 1000 + 0.5) / 10 } end
    local t, prices = Engine.Now(), self:Prices()
    for i = 1, (Plain(GetMerchantNumItems()) or 0) do
        local name, price, qty, avail, ext = MerchantItem(i)
        local id = Engine.ItemIdOf(Plain(GetMerchantItemLink(i)))
        if id then
            if avail and avail >= 0 then
                if npc then self:Seen(npc, vendor, id, name, avail, t, where) end
            elseif price and price > 0 and not ext then
                prices[id] = price / math.max(1, qty or 1)
            end
        end
    end
end

-- Seen entries, newest first, optionally only one item.
function VS:List(item)
    local b = self:Book()
    local out = {}
    for _, e in pairs(b and b.items or {}) do
        if not item or e.item == item then out[#out + 1] = e end
    end
    table.sort(out, function(a, c) return (a.t or 0) > (c.t or 0) end)
    return out
end

function VS:Line(e, now)
    now = now or Engine.Now()
    local line = (L["%s at %s: %d in stock when you looked, %s ago"]):format(e.name or ("item " .. e.item), e.vendor or "?", e.n or 0, Engine.Ago(now - (e.t or now)))
    if e.restock then
        line = line .. (L["; has restocked within %s (seen %d times)"]):format(Engine.Ago(e.restock), e.restocks or 1)
    elseif (e.n or 0) == 0 then
        line = line .. L["; no restock seen yet: look again on your next visit"]
    end
    return line
end

-- Under each step of the Treasure pack's vendor guides (treasure_vendors_*:
-- a step's item is what the vendor there sells).
Engine:RegisterNoteLine("vendorStock", function(step, guide)
    local id = step and guide and type(guide.id) == "string" and guide.id:match("^treasure_vendors_") and tonumber(step.item)
    if not id then return nil end
    local e = VS:List(id)[1]
    if not e then return L["You haven't seen this vendor's stock yet: talking to it notes how many it has."] end
    return VS:Line(e)
end, 60)

local events = AetherGuide:EventFrame("VendorStock")
AetherGuide.SafeRegister(events, "MERCHANT_SHOW")
AetherGuide.SafeRegister(events, "MERCHANT_UPDATE")
events:SetScript("OnEvent", Engine:Guard("vendor stock", function() VS:ScanMerchant() end))

Engine:RegisterSlash("stock", function(rest)
    local item = Engine.ItemIdOf(rest)
    local list = VS:List(item)
    if #list == 0 then
        return Say(L["no limited-stock items seen yet. Talk to a vendor that sells some: it's noted how many it has, and when it restocks."])
    end
    Say(L["limited-stock items you've seen, last visit first:"])
    for i = 1, math.min(12, #list) do AetherGuide.Out("  " .. VS:Line(list[i])) end
end, L["limited-stock vendor items you've seen and how soon they came back"])
