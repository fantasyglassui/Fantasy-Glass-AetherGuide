-- AetherGuide/QuestLootLeft.lua
-- Quest items left behind (4.5): the game can't show what's on corpses you
-- haven't opened, so this covers the honest part: when you close a loot
-- window with a quest item still in it (bags full, a click missed), a line
-- in chat names it so you go back for it. Items locked to someone else
-- (group loot rolls) are left out.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local QL = {}
Engine.QuestLootLeft = QL

Engine:RegisterSetting({
    key = "questLootLeft", section = "quests", default = true,
    label = "Say when quest items are left on a corpse",
    tooltip = "When you close a loot window with a quest item still in it (bags full or a missed click), a line in chat names it so you can go back for it.",
})

QL.open = nil -- slot -> name, while a loot window is open

function QL:Opened()
    self.open = {}
    if not (GetNumLootItems and GetLootSlotInfo) then return end
    for i = 1, Plain(GetNumLootItems()) or 0 do
        local _, name, _, _, _, locked, isQuestItem = GetLootSlotInfo(i)
        if Plain(isQuestItem) and not Plain(locked) then
            local link = GetLootSlotLink and Plain(GetLootSlotLink(i))
            self.open[i] = link or Plain(name) or "?"
        end
    end
end

function QL:Cleared(slot)
    if self.open then self.open[tonumber(Plain(slot)) or slot] = nil end
end

-- Loot window closed: names of quest items still in it, and the line said.
function QL:Closed()
    local left = {}
    for _, name in pairs(self.open or {}) do left[#left + 1] = name end
    self.open = nil
    table.sort(left)
    if #left == 0 or not Engine:GetSetting("questLootLeft") then return left, nil end
    local text = (L["quest loot left on that corpse: %s. Go back for it before it despawns."]):format(table.concat(left, ", "))
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText("|cffffb366") .. text .. "|r")
    return left, text
end

if CreateFrame then
    local events = AetherGuide:EventFrame("QuestLootLeft")
    AetherGuide.SafeRegister(events, "LOOT_OPENED")
    AetherGuide.SafeRegister(events, "LOOT_SLOT_CLEARED")
    AetherGuide.SafeRegister(events, "LOOT_CLOSED")
    events:SetScript("OnEvent", Engine:Guard("questLootLeft", function(_, event, a1)
        if event == "LOOT_OPENED" then QL:Opened()
        elseif event == "LOOT_SLOT_CLEARED" then QL:Cleared(a1)
        elseif event == "LOOT_CLOSED" then QL:Closed() end
    end))
end
