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
    tooltip = "Tips for escort quests, a ready check of your health, mana and nearby monsters when you open one, and a warning when the one you escort falls behind or dies (when you can see them: target them or turn on friendly nameplates).",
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
        -- 7.0 (7019): the failure recovery knows why the quest failed.
        if Engine.QuestFailure and Engine.QuestFailure.EscortDied then Engine.QuestFailure:EscortDied(a.quest) end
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

---------------------------------------------------------------------------
-- Escort start check (4.5): when an escort quest's text opens (before you
-- accept), say whether you're ready: health, mana, and hostile monsters
-- whose nameplates you can see. The game only shows nameplates close by, and
-- only when they're turned on, so "none seen" is all it can promise.
---------------------------------------------------------------------------
ES.LOW_HEALTH = 0.8
ES.LOW_MANA = 0.6

-- Part of the escort helper setting since 5.0 (escortStartCheck reads
-- escortHelper, Registry.lua MERGED_SETTINGS).

local Plain = Engine.Plain
local function Share(cur, max)
    cur, max = tonumber(Plain(cur)), tonumber(Plain(max))
    if not cur or not max or max <= 0 then return nil end
    return cur / max
end

-- Hostile, living monsters on nameplates right now.
function ES.HostileNearby()
    if not UnitExists then return 0 end
    local n = 0
    for i = 1, 40 do
        local u = "nameplate" .. i
        if Plain(UnitExists(u)) and not Plain(UnitIsPlayer and UnitIsPlayer(u))
            and Plain(UnitCanAttack and UnitCanAttack("player", u))
            and not Plain(UnitIsDead and UnitIsDead(u)) then
            n = n + 1
        end
    end
    return n
end

-- What to say before an escort: text, or nil when it isn't one.
function ES:StartCheck(qid)
    if not Engine:GetSetting("escortHelper") or not self:IsEscort(qid) then return nil end
    local issues = {}
    local hp = Share(UnitHealth and AetherGuide.Plain(UnitHealth("player")), UnitHealthMax and AetherGuide.Plain(UnitHealthMax("player")))
    if hp and hp < ES.LOW_HEALTH then issues[#issues + 1] = (L["health %d%%"]):format(math.floor(hp * 100 + 0.5)) end
    local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
    local ptype = UnitPowerType and Plain(UnitPowerType("player"))
    if ptype == manaType then
        local mp = Share(UnitPower and AetherGuide.Plain(UnitPower("player", manaType)), UnitPowerMax and AetherGuide.Plain(UnitPowerMax("player", manaType)))
        if mp and mp < ES.LOW_MANA then issues[#issues + 1] = (L["mana %d%%"]):format(math.floor(mp * 100 + 0.5)) end
    end
    local mobs = ES.HostileNearby()
    if mobs == 1 then issues[#issues + 1] = L["1 hostile monster nearby"]
    elseif mobs > 1 then issues[#issues + 1] = (L["%d hostile monsters nearby"]):format(mobs) end
    if #issues == 0 then
        return L["Escort check: you're ready (health and mana up, no hostile monsters seen nearby)."]
    end
    return (L["Escort check: %s. Rest or clear the area before you accept."]):format(table.concat(issues, ", "))
end

local events = AetherGuide:EventFrame("Escorts")
AetherGuide.SafeRegister(events, "QUEST_DETAIL")
AetherGuide.SafeRegister(events, "QUEST_ACCEPTED")
events:SetScript("OnEvent", Engine:Guard("escorts", function(_, event, a1, a2)
    if event == "QUEST_DETAIL" then
        local msg = ES:StartCheck(GetQuestID and Plain(GetQuestID()))
        if msg then G.Say(msg) end
        return
    end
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
