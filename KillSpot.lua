-- AetherGuide/KillSpot.lua
-- Best kill spot (4.0): for a step where you kill monsters (or loot items
-- from them), the spot on the step's map where most of them stand close
-- together, from the spawn points in AetherGuide's NPC data. Shown under the
-- step and on the world map; /ag killspot points the arrow there.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local KS = {}
Engine.KillSpot = KS

KS.RADIUS = 60    -- yards: spawns this close count as one group
KS.MIN_GROUP = 3  -- fewer than this together isn't worth a spot
KS.MAX_POINTS = 500

Engine:RegisterSetting({
    key = "killSpot", section = "quests", default = true,
    label = "Best kill spot",
    tooltip = "For quests where you kill monsters, mark where most of them stand close together. From spawn data: they can move, and other players may be there.",
    onChange = function() G:RefreshMap() end,
})

-- The densest group. points: { {x, y}, ... } in 0-1; w, h: the map in yards.
-- Returns { x, y, count } (the group's middle) or nil. Pure, for tests.
function KS.Densest(points, w, h, radius, minGroup)
    radius, minGroup = radius or KS.RADIUS, minGroup or KS.MIN_GROUP
    local n = math.min(#points, KS.MAX_POINTS)
    local best, bestCount
    for i = 1, n do
        local a = points[i]
        local count, sx, sy = 0, 0, 0
        for j = 1, n do
            local b = points[j]
            local dx, dy = (a[1] - b[1]) * w, (a[2] - b[2]) * h
            if dx * dx + dy * dy <= radius * radius then count = count + 1; sx = sx + b[1]; sy = sy + b[2] end
        end
        if not bestCount or count > bestCount then best, bestCount = { x = sx / count, y = sy / count, count = count }, count end
    end
    if best and best.count >= minGroup then return best end
end

-- The monsters a step's quest wants, from the guidance data.
function KS:Mobs(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not step.questId then return nil end
    local d = G:Data()
    return d and d.questMobs and d.questMobs[step.questId]
end

local cache = setmetatable({}, { __mode = "k" })
-- The spot for a step: { x, y (0-1), count, map, names } or nil.
function KS:For(step)
    if cache[step] ~= nil then return cache[step] or nil end
    local mobs = self:Mobs(step)
    local map = step and Engine:GetStepPoint(step)
    if not mobs or not map or not Engine.ReferenceWorld then return nil end
    if G.InCombat() and not Engine.ReferenceWorld.npcs then return nil end -- data can't load in combat; try later
    local w, h = G.MapYards(map)
    if not w then cache[step] = false; return nil end
    local points, names = {}, {}
    for _, id in ipairs(mobs) do
        local spawns = Engine.ReferenceWorld:NPCSpawns(id, map)
        if #spawns > 0 then
            local npc = Engine.ReferenceWorld:NPC(id)
            if npc and npc.name then names[#names + 1] = npc.name end
            for _, s in ipairs(spawns) do points[#points + 1] = { s.x / 100, s.y / 100 } end
        end
    end
    local spot = KS.Densest(points, w, h)
    if spot then spot.map, spot.names = map, names end
    cache[step] = spot or false
    return spot
end

Engine:RegisterNoteLine("killSpot", function(step)
    if not Engine:GetSetting("killSpot") or not step or step.action ~= "COMPLETE" then return nil end
    local spot = KS:For(step)
    if not spot then return nil end
    return L["Most of them: around %.1f, %.1f (%d close together)."]:format(spot.x * 100, spot.y * 100, spot.count)
end, 12)

G:RegisterMapLayer("killSpot", function(mapId)
    if not Engine:GetSetting("killSpot") then return nil end
    local step = Engine:GetActiveStep()
    local spot = step and KS:For(step)
    if not spot or spot.map ~= mapId then return nil end
    return { { x = spot.x, y = spot.y, size = 14, r = 1, g = 0.3, b = 0.25,
               tip = L["Best kill spot: %d close together"]:format(spot.count) .. (#spot.names > 0 and ("\n" .. table.concat(spot.names, ", ")) or "") } }
end)

Engine:RegisterSlash("killspot", function()
    local step = Engine:GetActiveStep()
    local spot = step and KS:For(step)
    if not spot then return G.Say(L["no kill spot for this step."]) end
    if Engine.MyPins and Engine.MyPins:PointAt(spot.map, spot.x, spot.y, L["best kill spot"]) then
        G.Say(L["the arrow points at the best kill spot. /ag pins off goes back to the step."])
    else
        G.Say(L["Most of them: around %.1f, %.1f (%d close together)."]:format(spot.x * 100, spot.y * 100, spot.count))
    end
end, L["point the arrow at the spot with the most monsters for this step"])
