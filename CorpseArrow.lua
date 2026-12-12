-- AetherGuide/CorpseArrow.lua
-- Corpse-run arrow (4.5): after you die and release, the arrow points to
-- your body, and the step says so. Once you're alive again it goes back to
-- the step on its own. Your body's spot comes from the game (the same one
-- your minimap marks); on a map with terrain data the arrow follows the way
-- around cliffs and water to it (6.0 final #6). When the game can't place it (another map, or an
-- instance), the arrow stays on the step and the death helper's line says
-- where to look.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CA = {}
Engine.CorpseArrow = CA

Engine:RegisterSetting({
    key = "corpseArrow", section = "safety", default = true,
    label = "Arrow to your body after dying",
    tooltip = "As a ghost, the arrow points to your body. When you're alive again it goes back to the step.",
    onChange = function() if Engine.ResetTravelHint then Engine:ResetTravelHint() end end,
})

-- Your body's world spot while you're a ghost and it's on this continent, or nil.
function CA:Target()
    if Engine:GetSetting("corpseArrow") == false then return nil end
    if not (UnitIsGhost and AetherGuide.Plain(UnitIsGhost("player"))) then return nil end
    local D = Engine.Death
    local c = D and D.CorpseWorld and D:CorpseWorld()
    if not c then return nil end
    local pCont = Engine:GetPlayerWorldPos()
    if pCont ~= nil and c.cont ~= nil and pCont ~= c.cont then return nil end
    return c
end

-- Your body's spot on the map you're on (0-1), or nil.
function CA:MapPoint()
    local P = Engine.Plain
    if not (C_Map and C_Map.GetBestMapForUnit and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return nil end
    local map = P(C_Map.GetBestMapForUnit("player"))
    if not map then return nil end
    local ok, pos = pcall(C_DeathInfo.GetCorpseMapPosition, map)
    if not ok or not pos then return nil end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    x, y = P(x), P(y)
    if type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return map, x, y
end

-- The way to your body around cliffs and water (6.0 final #6), from the
-- terrain data the add-on carries (TerrainNavigation.lua), or nil while it's
-- worked out or when there's no data for this map: then the arrow points
-- straight at the body.
function CA:TerrainHint()
    local R, N = Engine.ReferenceWorld, Engine.TerrainNavigation
    if not (R and R.Enabled and R:Enabled() and R.PlayerPoint and N and N.Hint) then return nil end
    local pm, px, py = R:PlayerPoint()
    local cm, cx, cy = self:MapPoint()
    if not pm or cm ~= pm then return nil end
    local ok, hint = pcall(N.Hint, N, pm, px, py, cx, cy)
    return ok and type(hint) == "table" and hint or nil
end

-- The arrow follows a travel hint's target (UI.lua); as a ghost, the hint
-- is your body. Added last, so it comes before pins and flight paths.
local getHint = Engine.GetTravelHint
function Engine:GetTravelHint(step)
    local ok, c = pcall(CA.Target, CA)
    if ok and c then
        local walk = CA:TerrainHint()
        if walk then
            walk.kind, walk.corpse, walk.terrain = "corpse", c, true
            walk.text = L["Run back to your body: the arrow follows the way around cliffs and water."]
            return walk
        end
        return { kind = "corpse", target = c, text = L["Run back to your body: the arrow points to it."] }
    end
    if getHint then return getHint(self, step) end
    return nil
end
