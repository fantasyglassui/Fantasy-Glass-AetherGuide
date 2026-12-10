-- AetherGuide/CorpseArrow.lua
-- Corpse-run arrow (4.5): after you die and release, the arrow points to
-- your body, and the step says so. Once you're alive again it goes back to
-- the step on its own. Your body's spot comes from the game (the same one
-- your minimap marks); when the game can't place it (another map, or an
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
    if not (UnitIsGhost and UnitIsGhost("player")) then return nil end
    local D = Engine.Death
    local c = D and D.CorpseWorld and D:CorpseWorld()
    if not c then return nil end
    local pCont = Engine:GetPlayerWorldPos()
    if pCont ~= nil and c.cont ~= nil and pCont ~= c.cont then return nil end
    return c
end

-- The arrow follows a travel hint's target (UI.lua); as a ghost, the hint
-- is your body. Added last, so it comes before pins and flight paths.
local getHint = Engine.GetTravelHint
function Engine:GetTravelHint(step)
    local ok, c = pcall(CA.Target, CA)
    if ok and c then
        return { kind = "corpse", target = c, text = L["Run back to your body: the arrow points to it."] }
    end
    if getHint then return getHint(self, step) end
    return nil
end
