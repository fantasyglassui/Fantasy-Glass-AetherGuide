-- AetherGuide/OtherAddons.lua
-- Works alongside other map add-ons:
--   * TomTom: the step in focus (or, with smart travel, the flight master or
--     dock for the first leg) becomes a TomTom waypoint, using TomTom's
--     public AddWaypoint / RemoveWaypoint. Only our own waypoint is ever
--     removed.
--   * Questie: AetherGuide never touches Questie's markers. With "Fewer map
--     pins with Questie" on, our world map leaves out pins for upcoming quest
--     pickups, objectives and turn-ins (Questie already marks those) and
--     keeps the step in focus and the travel, flight, hearth and trainer pins.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local OA = {}
Engine.OtherAddons = OA

local function Loaded(name)
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not isLoaded then return false end
    local ok, loaded = pcall(isLoaded, name)
    return ok and loaded and true or false
end

function OA:HasTomTom()
    return type(TomTom) == "table" and type(TomTom.AddWaypoint) == "function"
        and type(TomTom.RemoveWaypoint) == "function"
end

function OA:HasQuestie()
    return Loaded("Questie") or type(QuestieLoader) == "table"
end

---------------------------------------------------------------------------
-- TomTom
---------------------------------------------------------------------------
local waypoint, waypointKey -- the waypoint we added, and where it points

function OA:ClearTomTom()
    if waypoint and self:HasTomTom() then
        pcall(TomTom.RemoveWaypoint, TomTom, waypoint)
    end
    waypoint, waypointKey = nil, nil
end

-- Where TomTom should point for a step: map, x, y (0-1) and a title.
function OA:TargetFor(step)
    if not step then return nil end
    local title = (Engine.DescribeStep and Engine:DescribeStep(step)) or step.note or L["Next step"]
    if Engine.GetTravelHint then
        local ok, hint = pcall(Engine.GetTravelHint, Engine, step)
        if ok and hint and hint.blocked then return nil end
        local t = ok and hint and hint.target
        if t and C_Map and C_Map.GetMapPosFromWorldPos then
            local vec = CreateVector2D and CreateVector2D(t.x, t.y) or { x = t.x, y = t.y }
            local ok2, mapId, pos = pcall(C_Map.GetMapPosFromWorldPos, t.cont, vec)
            if ok2 and mapId and pos then
                local x, y = pos.x, pos.y
                if pos.GetXY then x, y = pos:GetXY() end
                if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                    return mapId, x, y, hint.text or title
                end
            end
        end
    end
    if (Engine:IsHardcoreProfile() and Engine.HardcoreTravel) or (Engine.ReferenceWorld and Engine.ReferenceWorld:Enabled()) then return nil end
    local mapId, x, y = Engine:GetStepPoint(step)
    if not mapId then return nil end
    return mapId, x, y, title
end

function OA:UpdateTomTom()
    if not Engine:GetSetting("tomtomWaypoint") or not self:HasTomTom() then
        self:ClearTomTom()
        return
    end
    local mapId, x, y, title = self:TargetFor((Engine:GetActiveStep()))
    if not mapId then
        self:ClearTomTom()
        return
    end
    local key = ("%d:%.4f:%.4f"):format(mapId, x, y)
    if key == waypointKey then return end
    self:ClearTomTom()
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, mapId, x, y, {
        title = "AetherGuide: " .. tostring(title),
        from = "AetherGuide",
        persistent = false,
        minimap = true,
        world = true,
        crazy = true,
    })
    if ok and uid then
        waypoint, waypointKey = uid, key
    end
end

Engine:RegisterSetting({
    key = "tomtomWaypoint", section = "map",
    label = "Send steps to TomTom",
    tooltip = "If TomTom is installed, point its arrow at the step in focus (or the flight master or boat on the way).",
    default = true,
    onChange = function() OA:UpdateTomTom() end,
})

---------------------------------------------------------------------------
-- Questie
---------------------------------------------------------------------------
local QUEST_ACTIONS = { ACCEPT = true, COMPLETE = true, TURNIN = true }

-- Called by MapPins.lua for each pin: true leaves that pin out.
function Engine:ShouldHideMapPin(step, idx, activeIdx)
    if idx == activeIdx or type(step) ~= "table" then return false end
    if not QUEST_ACTIONS[step.action] or not step.questId then return false end
    if not self:GetSetting("questieFewerPins") then return false end
    return OA:HasQuestie()
end

Engine:RegisterSetting({
    key = "questieFewerPins", section = "map",
    label = "Fewer map pins with Questie",
    tooltip = "If Questie is installed, leave quest pickups, objectives and turn-ins off AetherGuide's world map pins (Questie shows those) and keep only the step in focus and travel stops.",
    default = true,
    onChange = function() if Engine.RefreshWorldMapPins then Engine:RefreshWorldMapPins() end end,
})

---------------------------------------------------------------------------
-- When to update
---------------------------------------------------------------------------
local ticker
Engine:RegisterCallback("ENGINE_READY", function()
    OA:UpdateTomTom()
    -- Smart travel's first leg changes as you go (fly, then walk), so look
    -- again now and then while TomTom is around.
    if OA:HasTomTom() and not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(3, Engine:Guard("tomtom", function() OA:UpdateTomTom() end))
    end
end)
Engine:RegisterCallback("STEP_CHANGED", function() OA:UpdateTomTom() end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() OA:ClearTomTom() end)

Engine:RegisterNavigationTask("hardcoreTomTom",0.5,nil,function() if Engine:IsHardcoreProfile() then OA:UpdateTomTom() end end)
