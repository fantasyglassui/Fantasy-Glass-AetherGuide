-- AetherGuide/ZoneLevels.lua
-- Zone levels on the world map (4.0). On a continent map each zone shows its
-- level range in its middle; on a zone map the range shows at the top. The
-- colour says how it suits you: red too high, orange a stretch, yellow right,
-- green easy, grey too low. Ranges come from the levels of the quests given in
-- each zone (QuestieDB, AetherGuide_Guidance); cities are left out.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local ZL = {}
Engine.ZoneLevels = ZL

Engine:RegisterSetting({
    key = "zoneLevels", section = "map", default = true,
    label = "Zone levels on the world map",
    tooltip = "Show each zone's level range on the world map, coloured for your level. Ranges come from the levels of the zone's quests.",
    onChange = function() G:RefreshMap() end,
})

local CONTINENT = 2

-- low, high for a map, or nil.
function ZL:Range(map)
    local d = G:Data()
    local r = d and d.zoneLevels and d.zoneLevels[map]
    if r then return r[1], r[2] end
end

-- Colour for a range at your level: r, g, b. Pure.
function ZL.Color(low, high, level)
    if low > level + 2 then return 1, 0.25, 0.2 end        -- too high
    if low > level then return 1, 0.55, 0.15 end           -- a stretch
    if high < level - 4 then return 0.6, 0.6, 0.6 end      -- too low
    if high < level then return 0.3, 0.9, 0.3 end          -- easy
    return 1, 0.85, 0.2                                    -- right for you
end

function ZL.Text(low, high)
    return low == high and tostring(low) or ("%d-%d"):format(low, high)
end

-- The marks for the map on show.
function ZL:Marks(mapId)
    if not Engine:GetSetting("zoneLevels") or not C_Map then return nil end
    local level = (UnitLevel and UnitLevel("player")) or 1
    local out = {}
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    if info and info.mapType == CONTINENT and C_Map.GetMapChildrenInfo and C_Map.GetMapRectOnMap then
        for _, child in ipairs(C_Map.GetMapChildrenInfo(mapId) or {}) do
            local low, high = self:Range(child.mapID)
            if low then
                local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, child.mapID, mapId)
                if ok and minX and maxX and minY and maxY then
                    local r, g, b = ZL.Color(low, high, level)
                    out[#out + 1] = { x = (minX + maxX) / 2, y = (minY + maxY) / 2, text = ZL.Text(low, high), r = r, g = g, b = b,
                                      tip = L["%s: levels %s, from its quests."]:format(child.name or "", ZL.Text(low, high)) }
                end
            end
        end
    else
        local low, high = self:Range(mapId)
        if low then
            local r, g, b = ZL.Color(low, high, level)
            out[1] = { x = 0.5, y = 0.04, text = L["Levels %s"]:format(ZL.Text(low, high)), r = r, g = g, b = b }
        end
    end
    return out
end

G:RegisterMapLayer("zoneLevels", function(mapId) return ZL:Marks(mapId) end)
