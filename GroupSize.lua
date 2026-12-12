-- AetherGuide/GroupSize.lua
-- How many players a quest needs: a line under group quest steps from the
-- route's groupSize field ("Group quest: meant for 3 players."). A quest
-- marked on any of its steps (pickup, objective or turn-in) shows it on all
-- of them, and the line says when you're on your own or a few short.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GroupSize = {}
Engine.GroupSize = GroupSize

Engine:RegisterSetting({
    key = "groupSizeLine", section = "party",
    label = "Show group quest size",
    tooltip = "Under group quest steps, say how many players the quest is meant for.",
    default = true,
})

-- groupSize per quest in a guide, from whichever step carries it.
local byGuide = setmetatable({}, { __mode = "k" })
local function QuestSizes(guide)
    local map = byGuide[guide]
    if map then return map end
    map = {}
    for _, s in ipairs(guide.steps or {}) do
        local q, n = tonumber(s.questId), tonumber(s.groupSize)
        if q and n and n > (map[q] or 0) then map[q] = n end
    end
    byGuide[guide] = map
    return map
end

-- The group size for a step (its own, or its quest's), or nil.
function GroupSize:For(step, guide)
    if type(step) ~= "table" then return nil end
    local n = tonumber(step.groupSize)
    if not n and guide and tonumber(step.questId) then n = QuestSizes(guide)[tonumber(step.questId)] end
    if n and n >= 2 then return math.floor(n) end
    return nil
end

-- Players in your group, yourself included.
function GroupSize:Members()
    if IsInGroup and not AetherGuide.Plain(IsInGroup()) then return 1 end
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    return math.max(1, n)
end

function GroupSize:Line(step, guide)
    if not Engine:GetSetting("groupSizeLine") then return nil end
    local size = self:For(step, guide)
    if not size then return nil end
    local line = (AetherGuide:ThemeText(L["|cffffd966Group quest:|r meant for %d players."])):format(size)
    local have = self:Members()
    if have <= 1 then
        line = line .. L[" You're on your own, so a group will make it much easier."]
    elseif have < size then
        line = line .. (L[" Your group has %d."]):format(have)
    end
    return line
end

Engine:RegisterNoteLine("groupSize", function(step, guide) return GroupSize:Line(step, guide) end, 20)
