-- AetherGuide/CaveEntrance.lua
-- Cave entrance hints (4.0). When you go from outdoors to indoors (a cave,
-- a mine, a building), the last spot outside is the way in. When you then
-- finish a step inside, that way in is saved for the step's spot (for all
-- characters and routes). Next time you head for that step from outside,
-- the arrow points at the way in first, and the step says where it is.
-- Nothing is known for a spot until someone has done a step there.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local CE = {}
Engine.CaveEntrance = CE

CE.AT_STEP = 40      -- yards: you're at the step when it changes
CE.AT_DOOR = 15      -- yards: you've reached the way in
CE.USE_WITHIN = 400  -- yards from the step: the way in matters from here
CE.FRESH = 6         -- seconds: the last outdoor spot must be this recent

Engine:RegisterSetting({
    key = "caveEntrances", section = "travel", default = true,
    label = "Cave entrance hints",
    tooltip = "For a step inside a cave or building, point the arrow at the way in first. Learned when you go in and finish a step there.",
    onChange = function() if Engine.ResetTravelHint then Engine:ResetTravelHint() end end,
})

local outside, door -- last outdoor spot { map, x, y, world, t }; the way in you used
CE.state = function() return outside, door end

local function Indoors() return IsIndoors and AetherGuide.Plain(IsIndoors()) and true or false end

-- Called twice a second: remember the last spot outside and the way in.
function CE:Tick(now)
    now = now or G.Now()
    if Indoors() then
        if not door and outside and now - outside.t <= self.FRESH then door = outside end
        return
    end
    door = nil
    local map, x, y = G.MyMapPoint()
    local world = G.Me()
    if map and world then outside = { map = map, x = x, y = y, world = world, t = now } end
end

-- A step just changed: if you were at the old one, inside, save the way in.
function CE:Learn(step)
    if not step or not door or not Indoors() then return false end
    local yards = Engine:GetDistanceToStep(step)
    local key = G.SpotKey(step)
    if not key or not yards or yards > self.AT_STEP then return false end
    G:Learned("entrances")[key] = { map = door.map, x = door.x, y = door.y }
    return true
end

-- Learned here first, then shared or shipped (IndoorData.lua).
function CE:Saved(step)
    local key = G.SpotKey(step)
    if not key then return nil end
    local ID = Engine.IndoorData
    return G:Learned("entrances")[key] or (ID and ID:Known("entrances", key)) or nil
end

-- The way in to head for now, as { world, map, x, y }, or nil.
function CE:Target(step)
    if not Engine:GetSetting("caveEntrances") or not step or Indoors() then return nil end
    local e = self:Saved(step)
    if not e then return nil end
    local me = G.Me()
    local world = G.World(e.map, e.x, e.y)
    local toDoor, toStep = G.Yards(me, world), Engine:GetDistanceToStep(step)
    if not toDoor or not toStep or toDoor <= self.AT_DOOR or toStep > self.USE_WITHIN then return nil end
    return { world = world, map = e.map, x = e.x, y = e.y }
end

local last
Engine:RegisterCallback("STEP_CHANGED", function(_, step)
    if last and last ~= step then CE:Learn(last) end
    last = step
end)
Engine:RegisterNavigationTask("caveEntrances", 0.5, function() return Engine:GetSetting("caveEntrances") ~= false end, function() CE:Tick() end)

-- The arrow follows a travel hint's target: while the way in matters, it's the way in.
local getHint = Engine.GetTravelHint
function Engine:GetTravelHint(step)
    local pinned = self.MyPins and self.MyPins.target -- a pin you set comes first
    if not pinned and not (self.IsHardcoreProfile and self:IsHardcoreProfile()) then
        local t = CE:Target(step)
        if t then return { kind = "entrance", target = t.world, text = L["Go in at the entrance first: %.1f, %.1f."]:format(t.x * 100, t.y * 100) } end
    end
    if getHint then return getHint(self, step) end
end

Engine:RegisterNoteLine("caveEntrances", function(step)
    local t = CE:Target(step)
    if t then return L["The step is inside. The way in is at %.1f, %.1f."]:format(t.x * 100, t.y * 100) end
end, 15)
