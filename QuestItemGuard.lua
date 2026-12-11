-- AetherGuide/QuestItemGuard.lua
-- Quest item protection (6.0, 6014): a warning before you sell, bank or
-- destroy an item a quest needs. Which items: the bag helper's "keep" list
-- (Bags.lua: items a later route step needs, items that start a route quest,
-- items a quest in your log asks for), plus items named in your quest log's
-- objectives.
--   * Destroy: the game asks "Delete this item?" first; while it asks, a
--     warning names the quest need (DELETE_ITEM_CONFIRM).
--   * Sell: at a merchant, one line says which of your sellable items to
--     keep; if one is sold anyway, a line says to buy it back (Buyback tab).
--   * Bank: while the bank is open, a line names any needed item that is in
--     the bank, so you take it with you.
-- Only warnings: the game's own actions are watched with hooksecurefunc and
-- events, never replaced or blocked.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QG = {}
E.QuestItemGuard = QG

QG.MAX_NAMES = 4

E:RegisterSetting({
    key = "questItemGuard", section = "gear", default = true,
    label = L["Warn before losing a quest item"],
    tooltip = L["Warn when you sell, bank or destroy an item that a quest or your route still needs. Nothing is blocked."],
})

local function Plain(v) return E.Plain(v) end
local function On() return E:GetSetting("questItemGuard") == true end
local function Warn(text)
    E:Print(E:ColorText("warning", text))
    if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(text, 1, 0.82, 0.2) end
end

---------------------------------------------------------------------------
-- What's protected
---------------------------------------------------------------------------

-- Unfinished item objectives in your quest log: { { text (lowercase), quest } }.
function QG.LogObjectives()
    local out = {}
    local Tidy = E.QuestLogTidy
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives and Tidy and Tidy.LogQuests) then return out end
    for _, e in ipairs(Tidy:LogQuests()) do
        for _, obj in ipairs(C_QuestLog.GetQuestObjectives(e.questID) or {}) do
            local text = Plain(obj.text)
            if obj.type == "item" and type(text) == "string" and text ~= "" then
                out[#out + 1] = { text = text:lower(), quest = e.title or E:QuestTitle(e.questID) }
            end
        end
    end
    return out
end

-- Why an item must be kept, or nil. status = the bag helper's word on it
-- ({ kind, why } or nil); name = its name; objectives = QG.LogObjectives().
-- Pure.
function QG.Why(status, name, objectives)
    if type(status) == "table" and status.kind == "keep" then return status.why end
    if type(name) == "string" and name ~= "" then
        local low = name:lower()
        for _, o in ipairs(objectives or {}) do
            if o.text:find(low, 1, true) then return (L["%s needs it"]):format(o.quest or L["a quest in your log"]) end
        end
    end
    return nil
end

local function ItemName(item)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = get and get(item)
    return Plain(name)
end

function QG:Protected(itemID, objectives)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    local B = E.Bags
    local status = B and B.Status and B:Status(itemID)
    return QG.Why(status, ItemName(itemID), objectives or QG.LogObjectives())
end

---------------------------------------------------------------------------
-- Destroying
---------------------------------------------------------------------------
-- The item on the cursor: id, link.
local function CursorItem()
    if not GetCursorInfo then return nil end
    local kind, id, link = GetCursorInfo()
    if Plain(kind) ~= "item" then return nil end
    return tonumber(Plain(id)), Plain(link)
end

function QG:OnDelete(name)
    if not On() then return nil end
    local id, link = CursorItem()
    local why
    if id then why = self:Protected(id)
    else why = QG.Why(nil, Plain(name), QG.LogObjectives()) end
    if not why then return nil end
    local text = (L["Careful: %s is a quest item (%s). Once destroyed, it's gone."]):format(link or Plain(name) or L["this item"], why)
    Warn(text)
    return text
end
E:OnGameEvent("DELETE_ITEM_CONFIRM", "QuestItemGuard", function(_, name) QG:OnDelete(name) end)

---------------------------------------------------------------------------
-- Selling
---------------------------------------------------------------------------
local merchantOpen, bankOpen = false, false
QG.toldBank = {}

local function SellPrice(item)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return 0 end
    return tonumber(Plain(select(11, get(item)))) or 0
end

local function SlotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then return tonumber(Plain(info.itemID)), Plain(info.hyperlink), Plain(info.hasNoValue) end
        return nil
    end
    if GetContainerItemInfo then
        local tex, _, _, _, _, _, link, _, noValue, itemID = GetContainerItemInfo(bag, slot)
        if tex then return tonumber(Plain(itemID)), Plain(link), Plain(noValue) end
    end
end

-- Needed items you could sell here: { { id, link, why } }.
function QG:Sellable()
    local out, seen = {}, {}
    local B = E.Bags
    if not (B and B.EachItem) then return out end
    local objectives = QG.LogObjectives()
    B:EachItem(function(_, _, info)
        local id = tonumber(Plain(info.itemID))
        if id and not seen[id] and not Plain(info.hasNoValue) and SellPrice(id) > 0 then
            seen[id] = true
            local why = self:Protected(id, objectives)
            if why then out[#out + 1] = { id = id, link = Plain(info.hyperlink), why = why } end
        end
    end)
    return out
end

local function Names(list)
    local names = {}
    for i, e in ipairs(list) do
        if i > QG.MAX_NAMES then names[#names + 1] = (L["%d more"]):format(#list - QG.MAX_NAMES); break end
        names[#names + 1] = e.link or E:ItemName(e.id)
    end
    return table.concat(names, ", ")
end

function QG:OnMerchant()
    if not On() then return nil end
    local list = self:Sellable()
    if #list == 0 then return nil end
    local text = (L["Don't sell these, quests need them: %s."]):format(Names(list))
    E:Print(E:ColorText("warning", text))
    return text
end

-- After a right-click on a bag item: at a merchant it was sold, at the bank
-- it moved. Called by the hook below; the item is still in the slot.
function QG:OnUse(bag, slot)
    if not On() or not (merchantOpen or bankOpen) then return nil end
    local id, link, noValue = SlotInfo(bag, slot)
    if not id then return nil end
    if merchantOpen and (noValue or SellPrice(id) <= 0) then return nil end -- the merchant won't take it
    local why = self:Protected(id)
    if not why then return nil end
    local text
    if merchantOpen then
        text = (L["You sold %s, and %s. Buy it back on the merchant's Buyback tab."]):format(link or E:ItemName(id), why)
    elseif bag and bag >= 0 and bag <= (NUM_BAG_SLOTS or 4) then
        text = (L["%s went to your bank, and %s. Take it with you."]):format(link or E:ItemName(id), why)
        self.toldBank[id] = true
    end
    if text then Warn(text) end
    return text
end

E:OnGameEvent("MERCHANT_SHOW", "QuestItemGuard", function() merchantOpen = true; QG:OnMerchant() end)
E:OnGameEvent("MERCHANT_CLOSED", "QuestItemGuard", function() merchantOpen = false end)

if hooksecurefunc then
    local hook = E:Guard("quest item guard", function(bag, slot) QG:OnUse(tonumber(bag), tonumber(slot)) end)
    if C_Container and type(C_Container.UseContainerItem) == "function" then
        hooksecurefunc(C_Container, "UseContainerItem", hook)
    elseif type(UseContainerItem) == "function" then
        hooksecurefunc("UseContainerItem", hook)
    end
end

---------------------------------------------------------------------------
-- The bank
---------------------------------------------------------------------------
local function BankBags()
    local out = { BANK_CONTAINER or -1 }
    local first = (NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do out[#out + 1] = b end
    return out
end

local function NumSlots(bag)
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    return f and tonumber(Plain(f(bag))) or 0
end

-- Needed items in the bank: { { id, link, why } }.
function QG:InBank()
    local out, seen = {}, {}
    local objectives = QG.LogObjectives()
    for _, bag in ipairs(BankBags()) do
        for slot = 1, NumSlots(bag) do
            local id, link = SlotInfo(bag, slot)
            if id and not seen[id] then
                seen[id] = true
                local why = self:Protected(id, objectives)
                if why then out[#out + 1] = { id = id, link = link, why = why } end
            end
        end
    end
    return out
end

function QG:CheckBank()
    if not On() or not bankOpen then return nil end
    local fresh = {}
    for _, e in ipairs(self:InBank()) do
        if not self.toldBank[e.id] then self.toldBank[e.id] = true; fresh[#fresh + 1] = e end
    end
    if #fresh == 0 then return nil end
    local text = (L["In your bank, and a quest needs it: %s. Take it with you."]):format(Names(fresh))
    E:Print(E:ColorText("warning", text))
    return text
end

E:OnGameEvent("BANKFRAME_OPENED", "QuestItemGuard", function()
    bankOpen = true
    QG.toldBank = {}
    QG:CheckBank()
end)
E:OnGameEvent("BANKFRAME_CLOSED", "QuestItemGuard", function() bankOpen = false end)
E:OnGameEvent("PLAYERBANKSLOTS_CHANGED", "QuestItemGuard", function() if bankOpen then QG:CheckBank() end end)

-- For tests.
function QG:SetOpen(merchant, bank) merchantOpen, bankOpen = merchant and true or false, bank and true or false end
