-- AetherGuide/PartyLoot.lua
-- Party loot reminder (4.5): under a quest step, who in your group still
-- needs quest items for the same quest ("Still need quest items: Anna 3/8"),
-- and a nudge to let them loot once you have yours.
-- Counts only come from group members who chose to share them: "Share your
-- quest item counts with your group" is off until you turn it on. With it
-- on, your counts for the quest you're on go to group members who use
-- AetherGuide when they change (at most every few seconds).
--   PL:1^questId^have/need     (item objectives added up)
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine or not Engine.Comms or not Engine.Party then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms, Party = Engine.Comms, Engine.Party

local PL = {}
Engine.PartyLoot = PL

PL.DELAY = 3          -- seconds to gather changes before sending
PL.EXPIRE = 15 * 60
PL.counts = {}        -- [name] = { quest, have, need, time }

Engine:RegisterSetting({
    key = "partyLootShare", section = "party",
    label = "Share your quest item counts with your group",
    tooltip = "Send your counts of quest items for the quest you're on to group members who use AetherGuide, so they know who still needs to loot. Off until you turn it on.",
    default = false,
    onChange = function(on) if on then PL:Schedule() end end,
})
Engine:RegisterSetting({
    key = "partyLootLine", section = "party",
    label = "Show who still needs quest items",
    tooltip = "Under the step, list group members who still need quest items for the same quest (only those who share their counts).",
    default = true,
})

local function Now() return (GetTime and GetTime()) or os.time() end

-- Item objectives of a quest added up: have, need (nil when there are none).
function PL.ItemCounts(objectives)
    local have, need = 0, 0
    for _, o in ipairs(objectives or {}) do
        if o.type == "item" then
            local n = tonumber(Engine.Plain(o.numRequired)) or 0
            local h = tonumber(Engine.Plain(o.numFulfilled)) or 0
            if n > 0 then
                have, need = have + math.min(h, n), need + n
            end
        end
    end
    if need == 0 then return nil end
    return have, need
end

local function Objectives(qid)
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
    local ok, list = pcall(C_QuestLog.GetQuestObjectives, qid)
    return ok and list or nil
end

-- The quest of the step we're on, when it's an item quest: qid, have, need.
function PL:Mine()
    local step = Engine:GetActiveStep()
    local qid = step and tonumber(step.questId)
    if not qid or step.action ~= "COMPLETE" then return nil end
    if C_QuestLog and C_QuestLog.IsOnQuest and not C_QuestLog.IsOnQuest(qid) then return nil end
    local have, need = PL.ItemCounts(Objectives(qid))
    if not have then return nil end
    return qid, have, need
end

local lastText
function PL:Send()
    if not Engine:GetSetting("partyLootShare") then return false end
    local channel = Comms:GroupChannel()
    if not channel or next(Party.members) == nil then return false end
    local qid, have, need = self:Mine()
    if not qid then return false end
    local text = ("1^%d^%d/%d"):format(qid, have, need)
    if text == lastText then return false end
    lastText = text
    return Comms:Send("PL", text, channel, nil, "partyLoot")
end

local pending = false
function PL:Schedule()
    if not Engine:GetSetting("partyLootShare") or not Comms:GroupChannel() then return end
    if C_Timer and C_Timer.After then
        if pending then return end
        pending = true
        C_Timer.After(self.DELAY, Engine:Guard("party loot", function() pending = false; PL:Send() end))
    else
        self:Send()
    end
end

-- A new member: they haven't heard our counts yet.
function PL:Resend()
    lastText = nil
    self:Schedule()
end

function PL:Heard(payload, sender)
    local qid, have, need = tostring(payload):match("^1%^(%d+)%^(%d+)/(%d+)$")
    qid, have, need = tonumber(qid), tonumber(have), tonumber(need)
    if not qid or not need or need < 1 or need > 1000 or have > need then return false end
    if not Party:InGroup(sender) then return false end
    self.counts[sender] = { quest = qid, have = have, need = need, time = Now() }
    return true
end

-- Pure: the note line for quest qid. counts as above, mine = done (bool).
function PL.Line(counts, qid, iAmDone, now, expire)
    local names = {}
    for name, c in pairs(counts) do
        if c.quest == qid and c.have < c.need and (not now or now - (c.time or 0) <= (expire or PL.EXPIRE)) then
            names[#names + 1] = name
        end
    end
    if #names == 0 then return nil end
    table.sort(names)
    local parts = {}
    for i, name in ipairs(names) do parts[i] = ("%s %d/%d"):format(name, counts[name].have, counts[name].need) end
    local text = (L["Still need quest items: %s."]):format(table.concat(parts, ", "))
    if iAmDone then text = text .. " " .. L["You have yours; let them loot first."] end
    return AetherGuide:ThemeText("|cffffd966") .. text .. "|r"
end

function PL:NoteLine(step)
    if Engine:GetSetting("partyLootLine") == false or not step or step.action ~= "COMPLETE" then return nil end
    local qid = tonumber(step.questId)
    if not qid then return nil end
    for name in pairs(self.counts) do
        if not Party:InGroup(name) then self.counts[name] = nil end
    end
    local have, need = PL.ItemCounts(Objectives(qid))
    return PL.Line(self.counts, qid, have ~= nil and have >= need, Now())
end

Engine:RegisterNoteLine("partyLoot", function(step) return PL:NoteLine(step) end, 81)

Comms:Register("PL", function(payload, sender) PL:Heard(payload, sender) end)

local known = {}
Engine:RegisterCallback("PARTY_STATUS", function(name)
    if name and not known[name] then known[name] = true; PL:Resend() end
end)
Engine:RegisterCallback("STEP_CHANGED", function() PL:Schedule() end)

local f = AetherGuide:EventFrame("PartyLoot")
AetherGuide.SafeRegister(f, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(f, "GROUP_ROSTER_UPDATE")
f:SetScript("OnEvent", Engine:Guard("party loot", function(_, event)
    if event == "GROUP_ROSTER_UPDATE" then
        if not Comms:GroupChannel() then PL.counts, known, lastText = {}, {}, nil end
        return
    end
    PL:Schedule()
end))
