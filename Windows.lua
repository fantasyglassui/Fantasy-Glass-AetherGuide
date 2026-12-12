-- AetherGuide/Windows.lua
-- Reset one window (roadmap, 4.0): /ag reset <part> puts back just one
-- thing instead of everything (/ag reset alone still resets the tracker and
-- the minimap button together).
--   /ag reset tracker   place and size
--   /ag reset arrow     place and size
--   /ag reset minimap   the minimap button
--   /ag reset windows   every other AetherGuide window's place
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local PARTS = {
    tracker = function()
        if Engine.ResetTrackerLayout then Engine.ResetTrackerLayout() end
        return L["tracker moved back and set to its normal size."]
    end,
    arrow = function()
        if Engine.ResetArrowPosition then Engine:ResetArrowPosition() end
        if Engine.ArrowWindow and Engine.ArrowWindow.SetScale then Engine.ArrowWindow:SetScale(1) end
        return L["arrow moved back to the middle of the screen at its normal size."]
    end,
    minimap = function()
        if Engine.ResetMinimapButton then Engine.ResetMinimapButton() end
        return L["minimap button put back and shown."]
    end,
    windows = function()
        if AetherGuideDB then AetherGuideDB.panels = nil end
        return L["the other windows go back to their places the next time they open (or after /reload)."]
    end,
}

function Engine.ResetPart(part)
    local fn = PARTS[part]
    if not fn then
        return Say(L["/ag reset tracker, arrow, minimap or windows puts back just that; /ag reset alone resets the tracker and minimap button."])
    end
    Say(fn())
end
