-- AetherGuide/Errands.lua
-- Bank and mail errands (roadmap #46). When you arrive in a capital city,
-- say what's worth banking or mailing to an alt before you head out again:
--   * trade goods (cloth, leather, herbs, ore...) that no quest on your
--     route or in your log needs
--   * items a route step marks with bank = { itemIDs } or mail = { itemIDs }
-- Only when there's something to do, once per visit. /ag errands asks any time.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Errands = {}
Engine.Errands = Errands

Engine:RegisterSetting({
    key = "errandReminders", section = "travel",
    label = "Bank and mail reminders in cities",
    tooltip = "When you arrive in a capital, list the trade goods and marked items worth banking or mailing before you leave.",
    default = true,
})

-- Capital map IDs, with where the bank is (a banker's spot from the reference data).
Errands.CITIES = {
    [1453] = { name = "Stormwind", x = 64.3, y = 80.8 },
    [1455] = { name = "Ironforge", x = 35.0, y = 58.4 },
    [1457] = { name = "Darnassus", x = 39.4, y = 42.4 },
    [1454] = { name = "Orgrimmar", x = 49.6, y = 69.1 },
    [1458] = { name = "Undercity", x = 65.9, y = 43.4 },
    [1456] = { name = "Thunder Bluff", x = 47.6, y = 58.6 },
}
Errands.TRADE_GOODS = 7 -- item class ID

local function ClassOf(item)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (get and item) then return nil end
    local _, _, _, _, _, classID = get(item)
    return classID
end

local function NameOf(item, fallback)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = get and get(item)
    return name or fallback or ("item " .. tostring(item))
end

-- Item IDs the active guide marks for the bank or the mail.
function Errands:Marked()
    local bank, mail = {}, {}
    local g = Engine:GetActiveGuide()
    for _, step in ipairs((g and g.steps) or {}) do
        for _, id in ipairs(type(step.bank) == "table" and step.bank or {}) do bank[tonumber(id) or id] = true end
        for _, id in ipairs(type(step.mail) == "table" and step.mail or {}) do mail[tonumber(id) or id] = true end
    end
    return bank, mail
end

-- { bank = { {id, name, count} }, mail = { ... } } from what's in your bags.
function Errands:List()
    local Bags = Engine.Bags
    local out = { bank = {}, mail = {} }
    if not (Bags and Bags.EachItem) then return out end
    local markedBank, markedMail = self:Marked()
    local seen = {}
    Bags:EachItem(function(_, _, info)
        local id = info.itemID
        if not id then return end
        local status = Bags.Status and Bags:Status(id)
        local where
        if markedMail[id] then where = "mail"
        elseif markedBank[id] then where = "bank"
        elseif ClassOf(info.hyperlink or id) == self.TRADE_GOODS and not (status and status.kind == "keep") then where = "bank" end
        if not where then return end
        local row = seen[id]
        if not row then
            row = { id = id, name = NameOf(info.hyperlink or id), count = 0 }
            seen[id] = row
            table.insert(out[where], row)
        end
        row.count = row.count + (info.stackCount or 1)
    end)
    for _, list in pairs(out) do table.sort(list, function(a, b) return a.name < b.name end) end
    return out
end

local function Names(list, max)
    local parts = {}
    for i = 1, math.min(max, #list) do
        local r = list[i]
        parts[#parts + 1] = r.count > 1 and ("%s x%d"):format(r.name, r.count) or r.name
    end
    if #list > max then parts[#parts + 1] = (L["%d more"]):format(#list - max) end
    return table.concat(parts, ", ")
end

-- The reminder lines for a city (or nil when there's nothing to do).
function Errands:Lines(city)
    local list = self:List()
    if #list.bank == 0 and #list.mail == 0 then return nil end
    local lines = {}
    if #list.bank > 0 then
        lines[#lines + 1] = (L["Bank: %s."]):format(Names(list.bank, 6))
    end
    if #list.mail > 0 then
        lines[#lines + 1] = (L["Mail to your alt: %s."]):format(Names(list.mail, 6))
    end
    if city then
        table.insert(lines, 1, (L["Errands in %s (/ag errands bank points the arrow at the bank):"]):format(L[city.name]))
    end
    return lines
end

local function Say(msg) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end

local lastCity
function Errands:Arrived(mapId)
    local city = self.CITIES[mapId]
    if not city then lastCity = nil; return end
    if lastCity == mapId or not Engine:GetSetting("errandReminders") then return end
    lastCity = mapId
    local lines = self:Lines(city)
    if lines then for _, l in ipairs(lines) do Say(l) end end
    return lines
end

local function MapNow() return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") end

local events = AetherGuide:EventFrame("Errands")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
events:SetScript("OnEvent", Engine:Guard("errands", function()
    -- A moment after arriving, so the bags and the map are settled.
    local run = function() Errands:Arrived(MapNow()) end
    if C_Timer and C_Timer.After then C_Timer.After(2, run) else run() end
end))

Engine:RegisterSlash("errands", function(rest)
    if (rest or ""):lower():match("bank") then
        local mid = MapNow()
        local city = Errands.CITIES[mid or 0]
        if not city then Say(L["you're not in a capital city."]); return end
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = mid, x = city.x, y = city.y, note = L["Bank"] }, true)
        Say((L["pointing at the bank in %s."]):format(L[city.name]))
        return
    end
    local lines = Errands:Lines(Errands.CITIES[MapNow() or 0])
    if not lines then Say(L["nothing to bank or mail right now."]); return end
    for _, l in ipairs(lines) do Say(l) end
end, "what's worth banking or mailing to an alt; /ag errands bank points at the bank")
