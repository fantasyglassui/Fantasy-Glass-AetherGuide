-- AetherGuide/TurnInBatch.lua
-- Turn-in batching (4.5): when the route hands several quests in to the same
-- quest giver one after another, the turn-in step says how many and which
-- ("Hand in 3 quests here: A, B and C."), counting only the ones in your log.
-- "The same quest giver" is the same npcId when the steps name one, otherwise
-- the same spot on the same map (quest givers standing on the same point).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local TB = {}
Engine.TurnInBatch = TB

TB.SAME_SPOT = 0.6 -- map percent: closer than this is the same quest giver
TB.MAX_NAMES = 4

Engine:RegisterSetting({
    key = "turnInBatch", section = "quests", default = true,
    label = "Count hand-ins at one quest giver",
    tooltip = "When several quests are handed in to the same quest giver, the turn-in step says how many and which.",
})

-- Same quest giver? Pure.
function TB.SamePlace(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local na, nb = tonumber(a.npcId), tonumber(b.npcId)
    if na and nb then return na == nb end
    if not (a.zoneMapId and a.zoneMapId == b.zoneMapId) then return false end
    local ax, ay, bx, by = tonumber(a.x), tonumber(a.y), tonumber(b.x), tonumber(b.y)
    if not (ax and ay and bx and by) then return false end
    return math.abs(ax - bx) <= TB.SAME_SPOT and math.abs(ay - by) <= TB.SAME_SPOT
end

-- The turn-in steps around idx at the same quest giver (steps at that spot
-- in a row; other steps there, like pickups, don't break the run).
-- Returns a list of step indexes (TURNIN only), cached per guide.
local groups = setmetatable({}, { __mode = "k" })
function TB.Group(guide, idx)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
    local steps = guide.steps
    local step = steps[idx]
    if not step or step.action ~= "TURNIN" then return nil end
    local cache = groups[guide]
    if not cache then cache = {}; groups[guide] = cache end
    if cache[idx] ~= nil then return cache[idx] or nil end
    local first, last = idx, idx
    local function fits(i)
        local s = steps[i]
        return s and (not Engine:IsStepApplicable(s) or TB.SamePlace(step, s))
    end
    while first > 1 and fits(first - 1) do first = first - 1 end
    while last < #steps and fits(last + 1) do last = last + 1 end
    local list = {}
    for i = first, last do
        local s = steps[i]
        if s.action == "TURNIN" and s.questId and Engine:IsStepApplicable(s) and TB.SamePlace(step, s) then
            list[#list + 1] = i
        end
    end
    if #list < 2 then list = false end
    for _, i in ipairs(list or { idx }) do cache[i] = list end
    return list or nil
end

local function OnQuest(q)
    return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and true or false
end

-- Quests of the group in your log: { questId, ... } (no repeats).
function TB:Pending(guide, idx)
    local list = TB.Group(guide, idx)
    if not list then return {} end
    local out, seen = {}, {}
    for _, i in ipairs(list) do
        local q = tonumber(guide.steps[i].questId)
        if q and not seen[q] and OnQuest(q) then seen[q] = true; out[#out + 1] = q end
    end
    return out
end

function TB:Line(step, guide, idx)
    if not Engine:GetSetting("turnInBatch") or not step or step.action ~= "TURNIN" then return nil end
    if not guide or guide.steps[idx] ~= step then return nil end
    local pending = self:Pending(guide, idx)
    if #pending < 2 then return nil end
    local names = {}
    for i, q in ipairs(pending) do
        if i > TB.MAX_NAMES then names[#names + 1] = (L["%d more"]):format(#pending - TB.MAX_NAMES); break end
        names[#names + 1] = Engine:QuestTitle(q) or ("#" .. q)
    end
    return AetherGuide:ThemeText("|cffb6e3a1") .. (L["Hand in %d quests here: %s."]):format(#pending, table.concat(names, ", ")) .. "|r"
end
Engine:RegisterNoteLine("turnInBatch", function(step, guide, idx) return TB:Line(step, guide, idx) end, 38)
