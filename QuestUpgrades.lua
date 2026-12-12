-- AetherGuide/QuestUpgrades.lua
-- Gear upgrade alert from quests (4.5): when you pick up a quest, a line in
-- chat if one of its rewards is better than what you wear ("Quest reward
-- upgrade for your Chest: [Item] (+15%)"). Scored by the gear advisor
-- (Gear.lua), which already marks upgrades when you hover an item; this says
-- it at pickup, so you know which quests are worth it for you.
-- Item details the game hasn't loaded yet are looked at again a moment later;
-- if they still aren't there, nothing is said (no guessing).
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QU = {}
Engine.QuestUpgrades = QU

QU.RETRY = 1.5     -- seconds before looking again at items not loaded yet
QU.told = {}       -- quest id -> true: said once per session

Engine:RegisterSetting({
    key = "questUpgradeAlert", section = "gear", default = true,
    label = "Say when a quest reward is an upgrade",
    tooltip = "When you pick up a quest, say in chat if one of its rewards is better than what you're wearing.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- The game's name for a slot ("Chest"), from the item's equip location.
local function SlotName(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local equipLoc = get and select(4, get(link))
    local name = equipLoc and _G[equipLoc]
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

-- The reward links of a quest in your log: { { link, choice = true|false } }.
-- Returns nil if any link isn't loaded yet.
function QU:LogRewards(questId)
    if not (GetQuestLogIndexByID and SelectQuestLogEntry and GetQuestLogItemLink) then return {} end
    local idx = P(GetQuestLogIndexByID(questId))
    if not idx or idx <= 0 then return {} end
    local before = GetQuestLogSelection and GetQuestLogSelection()
    SelectQuestLogEntry(idx)
    local out, missing = {}, false
    for i = 1, (P(GetNumQuestLogChoices and GetNumQuestLogChoices()) or 0) do
        local link = P(GetQuestLogItemLink("choice", i))
        if link then out[#out + 1] = { link = link, choice = true } else missing = true end
    end
    for i = 1, (P(GetNumQuestLogRewards and GetNumQuestLogRewards()) or 0) do
        local link = P(GetQuestLogItemLink("reward", i))
        if link then out[#out + 1] = { link = link, choice = false } else missing = true end
    end
    if before then SelectQuestLogEntry(before) end
    if missing then return nil end
    return out
end

-- The best upgrade among the rewards: { link, choice, slot (name), gain, reqLevel, wearable }.
-- Returns nil when there's none, and false when an item isn't loaded yet.
function QU:Best(rewards)
    local G = Engine.Gear
    if rewards == nil then return false end
    if not (G and G.Compare) then return nil end
    local best
    for _, r in ipairs(rewards) do
        local ok, c = pcall(G.Compare, G, r.link)
        if ok and c and (not best or c.gain > best.gain) then
            best = { link = r.link, choice = r.choice, gain = c.gain, reqLevel = c.reqLevel,
                     wearable = c.wearable, empty = c.replaces == nil, slot = SlotName(r.link) }
        end
    end
    return best
end

-- The chat line for an upgrade. Pure on its input.
function QU.Text(b)
    local pct = math.floor((b.gain or 0) * 100 + 0.5)
    local item = b.link
    if b.choice then item = (L["%s (pick it as your reward)"]):format(item) end
    if not b.wearable then
        return (L["Quest reward upgrade at level %d: %s."]):format(b.reqLevel or 0, item)
    end
    if b.empty then
        return b.slot and (L["Quest reward for your empty %s slot: %s."]):format(b.slot, item)
            or (L["Quest reward for an empty slot: %s."]):format(item)
    end
    if b.slot then return (L["Quest reward upgrade for your %s: %s (+%d%%)."]):format(b.slot, item, pct) end
    return (L["Quest reward upgrade: %s (+%d%%)."]):format(item, pct)
end

function QU:Check(questId, retried)
    if not Engine:GetSetting("questUpgradeAlert") or not questId or self.told[questId] then return end
    if Engine.Gear and Engine.Gear.Enabled and not Engine.Gear:Enabled() then return end
    local best = self:Best(self:LogRewards(questId))
    if best == false then
        if not retried and C_Timer and C_Timer.After then
            C_Timer.After(QU.RETRY, Engine:Guard("questUpgrades", function() QU:Check(questId, true) end))
        end
        return
    end
    self.told[questId] = true
    if best then Say(QU.Text(best)) end
    return best
end

local events = AetherGuide:EventFrame("QuestUpgrades")
AetherGuide.SafeRegister(events, "QUEST_ACCEPTED")
events:SetScript("OnEvent", Engine:Guard("questUpgrades", function(_, _, a, b)
    -- Classic sends (log index, quest id); newer clients send (quest id).
    local questId = P(b) or P(a)
    if tonumber(questId) then QU:Check(tonumber(questId)) end
end))
