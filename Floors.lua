-- AetherGuide/Floors.lua
-- Up and down hints (4.0). The game has a map for each floor of a building
-- or cave that has floors, and knows which is higher. When you finish a step
-- on such a floor, the floor is saved for that spot (for all characters and
-- routes). Next time, standing close to the step on another floor, the step
-- says "The step is 1 floor up" (or down, or inside, or outside).
-- Nothing is known for a spot until someone has done a step there.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local FL = {}
Engine.Floors = FL

FL.AT_STEP = 40   -- yards: you're at the step when it changes
FL.NEAR = 120     -- yards: close enough for a floor hint

Engine:RegisterSetting({
    key = "floorHints", section = "travel", default = true,
    label = "Up and down hints",
    tooltip = "Near a step on another floor, say if it's above or below you, or inside. Learned when you finish steps on floors.",
})

local function BestMap()
    return C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player")) or nil
end

local function Info(map)
    if not (map and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and type(info) == "table" and info or nil
end

-- How high a floor is in its group: index, group, or nil.
function FL.Height(map)
    if not (map and C_Map and C_Map.GetMapGroupID and C_Map.GetMapGroupMembersInfo) then return nil end
    local ok, group = pcall(C_Map.GetMapGroupID, map)
    if not ok or not group then return nil end
    local ok2, members = pcall(C_Map.GetMapGroupMembersInfo, group)
    if not ok2 or type(members) ~= "table" then return nil end
    for _, m in ipairs(members) do
        if m.mapID == map then return m.relativeHeightIndex, group end
    end
end

-- Is child inside parent (a cave or building map within a zone)?
local function Inside(child, parent)
    local info = Info(child)
    local hops = 0
    while info and hops < 4 do
        if info.parentMapID == parent then return true end
        info = Info(info.parentMapID)
        hops = hops + 1
    end
    return false
end

-- Where a step's saved floor is, seen from map `mine`: "up" or "down" with
-- how many floors, "inside" (with the floor's name), "outside", or nil.
-- Pure given the map API.
function FL.Where(stepFloor, mine)
    if not stepFloor or not mine or stepFloor == mine then return nil end
    local h1, g1 = FL.Height(stepFloor)
    local h2, g2 = FL.Height(mine)
    if h1 and h2 and g1 == g2 and h1 ~= h2 then
        return h1 > h2 and "up" or "down", math.abs(h1 - h2)
    end
    if Inside(stepFloor, mine) then
        local info = Info(stepFloor)
        return "inside", info and info.name
    end
    if Inside(mine, stepFloor) then return "outside" end
end

-- The hint for a step's saved floor, seen from map `mine`. Pure given the map API.
function FL.Hint(stepFloor, mine)
    local kind, n = FL.Where(stepFloor, mine)
    if kind == "up" then return n == 1 and L["The step is one floor up."] or L["The step is %d floors up."]:format(n) end
    if kind == "down" then return n == 1 and L["The step is one floor down."] or L["The step is %d floors down."]:format(n) end
    if kind == "inside" then return n and L["The step is inside: %s."]:format(n) or L["The step is inside or underground."] end
    if kind == "outside" then return L["The step is outside. Head back out."] end
end

-- Where the active step is from here, when it's close and its floor is
-- known: kind and count as FL.Where, or nil. The arrow shows it (ArrowHints.lua).
function FL:StepWhere(step)
    if not step then return nil end
    local floor = self:Saved(step)
    if not floor then return nil end
    local yards = Engine:GetDistanceToStep(step)
    if not yards or yards > self.NEAR then return nil end
    return FL.Where(floor, BestMap())
end

-- Saved floors: spot key -> map.
-- Learned here first, then shared or shipped (IndoorData.lua).
function FL:Saved(step)
    local key = G.SpotKey(step)
    if not key then return nil end
    local ID = Engine.IndoorData
    return G:Learned("floors")[key] or (ID and ID:Known("floors", key)) or nil
end

-- A step just changed: if you were at the old one, save the floor you're on.
function FL:Learn(step)
    if not step then return end
    local yards = Engine:GetDistanceToStep(step)
    local map = BestMap()
    local key = G.SpotKey(step)
    if not key or not map or not yards or yards > self.AT_STEP then return end
    local stepMap = Engine:GetStepPoint(step)
    if map ~= stepMap or G:Learned("floors")[key] then G:Learned("floors")[key] = map end
end

local last
Engine:RegisterCallback("STEP_CHANGED", function(_, step)
    if last and last ~= step then FL:Learn(last) end
    last = step
end)

Engine:RegisterNoteLine("floorHints", function(step)
    if not Engine:GetSetting("floorHints") or not step then return nil end
    local floor = FL:Saved(step)
    if not floor then return nil end
    local yards = Engine:GetDistanceToStep(step)
    if not yards or yards > FL.NEAR then return nil end
    return FL.Hint(floor, BestMap())
end, 14)
