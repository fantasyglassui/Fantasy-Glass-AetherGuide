-- AetherGuide/Wanderers.lua
-- Wandering NPC helper (4.0). Some quest givers walk a path. For their steps,
-- AetherGuide says so and where to wait (where their walk starts), shows the
-- path on the world map, and remembers where you found them (when you talk
-- to them), so it can say where you usually meet them. Paths come from
-- QuestieDB (AetherGuide_Guidance); the spots you meet them are learned.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local WN = {}
Engine.Wanderers = WN

WN.KEEP = 12 -- spots kept per NPC

Engine:RegisterSetting({
    key = "wanderingNpcs", section = "quests", default = true,
    label = "Walking quest givers",
    tooltip = "For quest givers who walk around, say where to wait for them and show their path on the world map.",
    onChange = function() G:RefreshMap() end,
})

local byQuest -- quest -> npc
-- The walking NPC for a step's quest: npc id, record { map, waitX, waitY, path, name, quests }.
function WN:For(step)
    if type(step) ~= "table" or not step.questId or (step.action ~= "ACCEPT" and step.action ~= "TURNIN") then return nil end
    local d = G:Data()
    if not d or not d.wanderers then return nil end
    if not byQuest then
        byQuest = {}
        for npc, w in pairs(d.wanderers) do for _, q in ipairs(w[6] or {}) do byQuest[q] = npc end end
    end
    local npc = byQuest[step.questId]
    if npc then return npc, d.wanderers[npc] end
end

-- Where you've met an NPC most: x, y (0-1 on map), times. Spots within ~2% count together.
function WN:Usual(npc, map)
    local list = G:Learned("wanderers")[npc]
    if not list then return nil end
    local best, bestN
    for _, a in ipairs(list) do
        if a[1] == map then
            local n = 0
            for _, b in ipairs(list) do
                if b[1] == map and math.abs(a[2] - b[2]) <= 0.02 and math.abs(a[3] - b[3]) <= 0.02 then n = n + 1 end
            end
            if not bestN or n > bestN then best, bestN = a, n end
        end
    end
    if best then return best[2], best[3], bestN end
end

-- You're talking to an NPC: if it walks, remember where.
function WN:Met(guid)
    local npc = G.NpcId(guid)
    local d = G:Data()
    if not npc or not d or not d.wanderers or not d.wanderers[npc] then return false end
    local map, x, y = G.MyMapPoint()
    if not map then return false end
    local learned = G:Learned("wanderers")
    learned[npc] = learned[npc] or {}
    table.insert(learned[npc], { map, x, y })
    while #learned[npc] > self.KEEP do table.remove(learned[npc], 1) end
    return true
end

Engine:RegisterNoteLine("wanderingNpcs", function(step)
    if not Engine:GetSetting("wanderingNpcs") then return nil end
    local npc, w = WN:For(step)
    if not npc then return nil end
    local name = w[5] ~= "" and w[5] or L["This quest giver"]
    local text = L["%s walks around. Wait at %.1f, %.1f, where the walk starts."]:format(name, w[2], w[3])
    local x, y, n = WN:Usual(npc, w[1])
    if x and n >= 2 then text = text .. " " .. L["You usually meet them at %.1f, %.1f."]:format(x * 100, y * 100) end
    return text
end, 16)

G:RegisterMapLayer("wanderingNpcs", function(mapId)
    if not Engine:GetSetting("wanderingNpcs") then return nil end
    local npc, w = WN:For(Engine:GetActiveStep())
    if not npc or w[1] ~= mapId then return nil end
    local out, path = {}, w[4]
    for i = 1, #path - 1, 2 do out[#out + 1] = { x = path[i] / 100, y = path[i + 1] / 100, size = 5, r = 0.6, g = 0.8, b = 1, a = 0.8 } end
    out[#out + 1] = { x = w[2] / 100, y = w[3] / 100, size = 12, r = 0.3, g = 0.7, b = 1, tip = L["Wait here for %s"]:format(w[5]) }
    return out
end)

local events = AetherGuide:EventFrame("Wanderers")
AetherGuide.SafeRegister(events, "GOSSIP_SHOW")
AetherGuide.SafeRegister(events, "QUEST_DETAIL")
AetherGuide.SafeRegister(events, "QUEST_PROGRESS")
AetherGuide.SafeRegister(events, "QUEST_GREETING")
events:SetScript("OnEvent", Engine:Guard("wanderers", function()
    if Engine:GetSetting("wanderingNpcs") and UnitGUID then WN:Met(UnitGUID("npc")) end
end))
