-- AetherGuide/GroupFinder.lua
-- Finding a group (roadmap #70). When the current step needs a group (a
-- step with group = N, or groupSize, or an elite quest), the tracker note
-- offers a ready-made message, and /ag lfg puts it in your chat box for the
-- group-finding channel. It is never sent for you: you press Enter.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GF = {}
Engine.GroupFinder = GF

Engine:RegisterSetting({
    key = "groupFinderHint", section = "quests",
    label = "Group-finding message for group steps",
    tooltip = "On steps that need a group, show /ag lfg, which puts a ready-made message in your chat box (you send it yourself).",
    default = true,
})

GF.CHANNELS = { "LookingForGroup", "LFG", "World" }

-- How many players the step wants (nil when it's a solo step).
function GF:Size(step)
    if type(step) ~= "table" then return nil end
    local n = tonumber(step.group) or tonumber(step.groupSize)
    if n and n > 1 then return math.min(n, 5) end
    if step.group == true or step.elite == true then return 3 end
    return nil
end

local function QuestTitle(step)
    if step.questTitle or step.quest then return step.questTitle or step.quest end
    local id = tonumber(step.questId)
    if id and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local t = C_QuestLog.GetTitleForQuestID(id)
        if t then return t end
    end
    return nil
end

-- "LFM Hogger (Elwynn Forest), need 2, level 11"
function GF:Message(step)
    local size = self:Size(step)
    if not size then return nil end
    local title = QuestTitle(step) or (Engine.DescribeStep and Engine:DescribeStep(step)) or L["a group quest"]
    local zone = step.zone or (GetRealZoneText and GetRealZoneText())
    local inGroup = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    local need = math.max(1, size - math.max(1, inGroup))
    local level = UnitLevel and UnitLevel("player") or nil
    local msg = (L["LFM %s"]):format(title)
    if zone and zone ~= "" then msg = msg .. " (" .. zone .. ")" end
    msg = msg .. (L[", need %d"]):format(need)
    if level then msg = msg .. (L[", level %d"]):format(level) end
    return msg
end

-- The chat prefix for the first group channel you're in, else none.
function GF:ChannelPrefix()
    if not GetChannelName then return "" end
    for _, name in ipairs(self.CHANNELS) do
        local id = GetChannelName(name)
        if type(id) == "number" and id > 0 then return "/" .. id .. " " end
    end
    return ""
end

-- Puts the message in the chat box. Returns the text, or nil.
function GF:Open(step)
    local msg = self:Message(step or Engine:GetActiveStep())
    if not msg then return nil end
    local text = self:ChannelPrefix() .. msg
    if ChatFrame_OpenChat then ChatFrame_OpenChat(text) end
    return text
end

Engine:RegisterNoteLine("groupFinder", function(step)
    if not Engine:GetSetting("groupFinderHint") then return nil end
    local size = GF:Size(step)
    if not size then return nil end
    return AetherGuide:ThemeText((L["|cff8899aaGroup step (%d players): /ag lfg writes a message for the group channel.|r"]):format(size))
end, 85)

Engine:RegisterSlash("lfg", function()
    if not GF:Open() then
        print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["this step doesn't need a group."])
    end
end, "put a group-finding message for this step in your chat box (you send it)")
