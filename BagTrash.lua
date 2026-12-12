-- AetherGuide/BagTrash.lua
-- Vendor trash alert (4.5): when your bags are nearly full (the bag helper's
-- "nearly full" mark, 3 free slots unless you set another), a line in chat
-- names the cheapest grey items you carry, so you know what to drop to make
-- room. Said once each time your bags fill up; /ag trash lists them any time.
-- Prices are the game's vendor prices; nothing is deleted for you.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BT = {}
Engine.BagTrash = BT

BT.SHOW = 3        -- greys named at most
BT.told = false    -- said it for this fill-up

Engine:RegisterSetting({
    key = "vendorTrashAlert", section = "gear", default = true,
    label = "Name grey items to drop when bags are full",
    tooltip = "When your bags are nearly full, name the cheapest grey items you carry, so you know what to drop.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c) return Engine.MoneyTrend and Engine.MoneyTrend.Format(c) or (tostring(c) .. "c") end

local function SellPrice(item)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not (get and item) then return 0 end
    local info = { get(item) }
    return tonumber(P(info[11])) or 0
end

-- Grey items, cheapest stack first: { { link, value, count } }.
function BT:Greys()
    local B = Engine.Bags
    local out = {}
    if not (B and B.EachItem) then return out end
    B:EachItem(function(_, _, info)
        if P(info.quality) == 0 and not P(info.isLocked) then
            local link = P(info.hyperlink) or P(info.itemID)
            local count = P(info.stackCount) or 1
            local value = P(info.hasNoValue) and 0 or SellPrice(link) * count
            out[#out + 1] = { link = link, value = value, count = count }
        end
    end)
    return BT.Cheapest(out)
end

-- Sort by value, cheapest first. Pure.
function BT.Cheapest(list)
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value < b.value end
        return tostring(a.link) < tostring(b.link)
    end)
    return list
end

-- The line naming the cheapest greys, or nil. Pure on its input.
function BT.Text(greys, free)
    if #greys == 0 then return nil end
    local parts = {}
    for i = 1, math.min(BT.SHOW, #greys) do
        local g = greys[i]
        parts[#parts + 1] = ("%s (%s)"):format(tostring(g.link), Money(g.value))
    end
    local head = free == 0 and L["Your bags are full."] or (L["Only %d free bag slots."]):format(free)
    return head .. " " .. L["Cheapest grey items to drop: "] .. table.concat(parts, ", ") .. "."
end

function BT:Check()
    local B = Engine.Bags
    if not (B and B.FreeSlots and B.WarnAt) then return nil end
    if not Engine:GetSetting("vendorTrashAlert") or Engine:GetSetting("bagHelper") == false then return nil end
    local free = B:FreeSlots()
    if not free then return nil end
    if free > B:WarnAt() then BT.told = false return nil end
    if BT.told or MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown() then return nil end
    local text = BT.Text(self:Greys(), free)
    if text then
        BT.told = true
        Say(text)
    end
    return text
end

Engine:RegisterSlash("trash", function()
    local B = Engine.Bags
    local text = BT.Text(BT:Greys(), B and B:FreeSlots() or 0)
    Say(text or L["no grey items in your bags."])
end, L["the cheapest grey items in your bags, to drop when they're full"])

local events = AetherGuide:EventFrame("BagTrash")
AetherGuide.SafeRegister(events, "BAG_UPDATE_DELAYED")
local pending = false
events:SetScript("OnEvent", Engine:Guard("bagTrash", function()
    if pending then return end
    pending = true
    local function Run() pending = false; BT:Check() end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, Engine:Guard("bagTrash", Run)) else Run() end
end))
