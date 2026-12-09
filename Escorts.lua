-- AetherGuide/Escorts.lua
-- Escort helper (4.0). Escort quests (from QuestieDB's quest text, in
-- AetherGuide_Guidance) get tips under their steps. When you take one, the
-- NPC who gave it is remembered; while you do the quest, if you can see them
-- (as your target, mouse-over or a friendly nameplate) and they fall behind
-- or die, AetherGuide says so. If you can't see them at all, it can't tell.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local ES = {}
Engine.Escorts = ES

ES.AGAIN = 12 -- seconds between "wait for them" warnings

Engine:RegisterSetting({
    key = "escortHelper", section = "quests", default = true,
    label = "Escort helper",
    tooltip = "Tips for escort quests, and a warning when the one you escort falls behind or dies (when you can see them: target them or turn on friendly nameplates).",
})

function ES:IsEscort(qid)
    local d = G:Data()
    return qid and d and d.escorts and d.escorts[qid] == true or false
end

-- The escort you're on: { quest, guid, name } (this session).
ES.active = nil

-- Taking a quest from an NPC: remember them if it's an escort.
function ES:Accepted(qid, guid, name)
    if not self:IsEscort(qid) then return false end
    self.active = { quest = qid, guid = Engine.Plain(guid), name = Engine.Plain(name) }
    return true
end

local UNITS = { "target", "mouseover", "focus" }
local function Find(guid)
    if not (guid and UnitGUID) then return nil end
    for _, u in ipairs(UNITS) do if Engine.Plain(UnitGUID(u)) == guid then return u end end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if Engine.Plain(UnitGUID(u)) == guid then return u end
    end
end

-- What to say now about the escort, or nil. Checked every second.
local lastWarn = -math.huge
function ES:Check(now)
    now = now or G.Now()
    local a = self.active
    if not a then return nil end
    if C_QuestLog and C_QuestLog.IsOnQuest and not C_QuestLog.IsOnQuest(a.quest) then self.active = nil; return nil end
    local unit = Find(a.guid)
    if not unit then return nil end
    local name = a.name or L["the one you escort"]
    if UnitIsDead and Engine.Plain(UnitIsDead(unit)) then
        self.active = nil
        return L["%s died. Abandon the quest and take it again to retry."]:format(name)
    end
    if G.InCombat() or not CheckInteractDistance then return nil end
    local ok, close = pcall(CheckInteractDistance, unit, 4)
    if ok and close == false and now - lastWarn >= self.AGAIN then
        lastWarn = now
        return L["Wait for %s: they're falling behind."]:format(name)
    end
end

Engine:RegisterNoteLine("escortHelper", function(step)
    if not Engine:GetSetting("escortHelper") or not step or not ES:IsEscort(step.questId) then return nil end
    if step.action == "ACCEPT" then
        return L["Escort quest: it may start a moment after you take it. Stay with them and don't run ahead."]
    elseif step.action == "COMPLETE" then
        return L["Escort: walk with them and fight what attacks them. If they die, abandon the quest and take it again."]
    end
end, 11)

local events = CreateFrame("Frame")
AetherGuide.SafeRegister(events, "QUEST_ACCEPTED")
events:SetScript("OnEvent", Engine:Guard("escorts", function(_, _, a1, a2)
    if not Engine:GetSetting("escortHelper") then return end
    -- (index, questID) on older clients, (questID) on newer ones.
    local qid = (a2 ~= nil and tonumber(a2)) or tonumber(a1)
    ES:Accepted(qid, UnitGUID and UnitGUID("npc"), UnitName and UnitName("npc"))
end))
Engine:RegisterNavigationTask("escorts", 1, function() return ES.active ~= nil end, function()
    local msg = ES:Check()
    if msg then
        G.Say(msg)
        if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
            pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, ChatTypeInfo.RAID_WARNING)
        end
    end
end)
