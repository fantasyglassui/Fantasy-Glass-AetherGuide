-- AetherGuide/ItemQuestReminder.lua
-- Item quest reminder (4.5): when an item that starts a quest lands in your
-- bags (the game marks it: GetContainerItemQuestInfo gives its quest and says
-- it isn't started), a line in chat says so and how to read it. Once per
-- item for each character; never for a quest you've done or have.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Bags = Engine.Bags
if not Bags then return end

local IQ = {}
Engine.ItemQuestReminder = IQ

IQ.MAX_PER_SCAN = 3

Engine:RegisterSetting({
    key = "itemQuestReminder", section = "quests", default = false,
    label = "Remind me about items that start quests",
    tooltip = "When you loot an item that starts a quest, a line in chat tells you to right-click it in your bags to read the quest.",
})

local Plain = Engine.Plain

local function QuestInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemQuestInfo then
        local q = C_Container.GetContainerItemQuestInfo(bag, slot)
        if type(q) == "table" then return Plain(q.questID), Plain(q.isActive) end
    elseif GetContainerItemQuestInfo then
        local _, questID, isActive = GetContainerItemQuestInfo(bag, slot)
        return Plain(questID), Plain(isActive)
    end
end

local function Told()
    local cdb = AetherGuideCharDB
    if not cdb then return {} end
    if type(cdb.itemQuestTold) ~= "table" then cdb.itemQuestTold = {} end
    return cdb.itemQuestTold
end

-- Items in your bags that start a quest you haven't taken or done:
-- { { itemID, link, questID } }.
function IQ:Starters()
    local out, seen = {}, {}
    Bags:EachItem(function(bag, slot, info)
        local itemID = tonumber(Plain(info.itemID))
        local qid, active = QuestInfo(bag, slot)
        qid = tonumber(qid)
        if itemID and qid and qid > 0 and not active and not seen[itemID]
            and not (Engine.IsQuestDone and Engine:IsQuestDone(qid))
            and not (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid)) then
            seen[itemID] = true
            out[#out + 1] = { itemID = itemID, link = Plain(info.hyperlink), questID = qid }
        end
    end)
    return out
end

-- Tells about new ones. Returns the lines said.
function IQ:Scan()
    if not Engine:GetSetting("itemQuestReminder") then return {} end
    local told, said = Told(), {}
    for _, s in ipairs(self:Starters()) do
        if not told[s.itemID] then
            told[s.itemID] = true
            if #said < IQ.MAX_PER_SCAN then
                local name = s.link or Engine:ItemName(s.itemID)
                local text = (L["%s starts a quest. Right-click it in your bags to read it."]):format(name)
                AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text)
                said[#said + 1] = text
            end
        end
    end
    return said
end

if CreateFrame then
    local events = AetherGuide:EventFrame("ItemQuestReminder")
    AetherGuide.SafeRegister(events, "BAG_UPDATE_DELAYED")
    events:SetScript("OnEvent", Engine:Guard("itemQuestReminder", function() IQ:Scan() end))
end
