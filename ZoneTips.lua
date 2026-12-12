-- AetherGuide/ZoneTips.lua
-- (roadmap, 4.5: Campaign zone mastery notes) The few things that save the
-- most time in each zone, from the route data a pack registers
-- (AetherGuide:RegisterRouteData{ zoneTips = ... }, RouteData.lua): monsters
-- that count for two quests at once, quest items that drop from monsters
-- another quest has you kill anyway, and the slowest quest to skip when
-- you're short of time. A tip shows under the step where you pick up one of
-- its quests, but only on a guide that has all of its quests, so a route that
-- leaves one out never shows it. /ag zonetips lists the tips for the zone of
-- your step.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local ZT = {}
Engine.ZoneTips = ZT

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSetting({
    key = "zoneTips", section = "quests",
    label = "Zone tips",
    tooltip = "When you pick up a quest, say how to save time with it in this zone: monsters that count for two quests, items to loot on the way, or a slow quest you can skip. /ag zonetips lists them.",
    default = true,
})

local questsOf = setmetatable({}, { __mode = "k" })   -- guide -> { [questId] = true }

-- The quests a guide has a step for. Pure (cached per guide table).
function ZT.GuideQuests(guide)
    if type(guide) ~= "table" then return {} end
    local set = questsOf[guide]
    if set then return set end
    set = {}
    for _, s in ipairs(guide.steps or {}) do
        local q = tonumber(s.questId)
        if q then set[q] = true end
    end
    questsOf[guide] = set
    return set
end

-- Whether every quest of a tip is on the guide. Pure.
function ZT.Fits(tip, quests)
    for _, q in ipairs(tip.q or {}) do
        if not quests[tonumber(q)] then return false end
    end
    return true
end

-- The tips for a quest on a guide, most time saved first.
function ZT:ForQuest(questId, guide)
    local RD = Engine.RouteData
    local list = RD and RD.tipsByQuest and RD.tipsByQuest[tonumber(questId) or 0]
    if not list then return {} end
    local quests, out = ZT.GuideQuests(guide), {}
    for _, t in ipairs(list) do
        if ZT.Fits(t, quests) then out[#out + 1] = t end
    end
    table.sort(out, function(a, b) return (tonumber(a.s) or 0) > (tonumber(b.s) or 0) end)
    return out
end

-- The tips for a zone on a guide, most time saved first.
function ZT:ForMap(mapId, guide)
    local RD = Engine.RouteData
    local quests, out = ZT.GuideQuests(guide), {}
    for _, t in ipairs(RD and RD.zoneTips or {}) do
        if tonumber(t.m) == tonumber(mapId) and ZT.Fits(t, quests) then out[#out + 1] = t end
    end
    table.sort(out, function(a, b) return (tonumber(a.s) or 0) > (tonumber(b.s) or 0) end)
    return out
end

function ZT:NoteLine(step, guide)
    if not Engine:GetSetting("zoneTips") or type(step) ~= "table" or step.action ~= "ACCEPT" then return nil end
    local tip = self:ForQuest(step.questId, guide or Engine:GetActiveGuide())[1]
    if not tip then return nil end
    return AetherGuide:ThemeText(L["|cffffcc66Zone tip:|r "]) .. tip.t
end

Engine:RegisterNoteLine("zoneTips", function(step, guide) return ZT:NoteLine(step, guide) end, 30)

Engine:RegisterSlash("zonetips", function()
    local step, _, guide = Engine:GetActiveStep()
    if not (step and guide) then return Say(L["start a route first: zone tips go with the route's quests."]) end
    local tips = ZT:ForMap(step.zoneMapId, guide)
    if #tips == 0 then return Say(L["no zone tips for this part of the route."]) end
    Say(L["zone tips here, most time saved first:"])
    for i, t in ipairs(tips) do AetherGuide.Out(("  %d. %s"):format(i, t.t)) end
end, L["the things that save the most time in the zone of your step"])
