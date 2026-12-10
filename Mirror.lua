-- AetherGuide/Mirror.lua
-- Left-handed layout (roadmap 4.5 #84): mirrors the tracker and the arrow
-- from left to right, for players whose mouse hand and eyes favour the
-- other side.
--   * The tracker and the arrow window move to the mirrored place on the
--     screen (a tracker on the left goes to the right, and back again when
--     you switch it off).
--   * On the arrow window, the Next button moves to the left of the ring and
--     the quest item button to the right.
-- The inside of the tracker keeps its layout.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local MR = {}
Engine.Mirror = MR

function MR:On() return Engine:GetSetting("leftHanded") == true end

-- Where a frame's left edge goes when mirrored, in its own units. Pure.
function MR.MirroredLeft(left, width, screenWidth)
    return screenWidth - left - width
end

local function ScreenWidth(f)
    local w = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 0
    local ui = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    local mine = f.GetEffectiveScale and f:GetEffectiveScale() or ui
    return w * ui / mine
end

-- Move a frame to its mirrored place. Returns the saved point, or nil.
function MR.Flip(f)
    if not (f and f.GetLeft and f.GetTop) then return nil end
    local left, top, width = f:GetLeft(), f:GetTop(), f:GetWidth()
    if not (left and top and width) then return nil end
    local x = math.floor(MR.MirroredLeft(left, width, ScreenWidth(f)) + 0.5)
    local y = math.floor(top + 0.5)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    return { "TOPLEFT", "UIParent", "BOTTOMLEFT", x, y }
end

-- The arrow window's buttons on the mirrored sides (or back).
function MR:ArrowSides()
    local AW = Engine.ArrowWindow
    if not (AW and AW.next and AW.ring) then return end
    AW.next:ClearAllPoints()
    if self:On() then AW.next:SetPoint("RIGHT", AW.ring, "LEFT", -6, 0)
    else AW.next:SetPoint("LEFT", AW.ring, "RIGHT", 6, 0) end
    self:ItemSide()
end

-- The quest item button (secure: only out of combat, anchored to the window).
function MR:ItemSide()
    local AW = Engine.ArrowWindow
    local b = AW and AW.item
    if not (b and AW.frame and b:IsShown()) or (InCombatLockdown and InCombatLockdown()) then return end
    b:ClearAllPoints()
    if self:On() then b:SetPoint("LEFT", AW.frame, "TOPRIGHT", -3 + 6, -35)
    else b:SetPoint("RIGHT", AW.frame, "TOPLEFT", 3 - 6, -35) end -- where ArrowWindow.lua puts it
end

-- Whether the frames are mirrored now (saved), so setting the same value
-- again (an imported settings string, /ag undo, a slash command) doesn't
-- flip them a second time.
local function Applied() return AetherGuideDB and AetherGuideDB.leftHandedApplied == true end

function MR:Switch()
    if InCombatLockdown and InCombatLockdown() then
        self.pending = true
        return false
    end
    self.pending = nil
    if Applied() == self:On() then self:ArrowSides(); return false end
    if AetherGuideDB then AetherGuideDB.leftHandedApplied = self:On() end
    local tracker = _G.AetherGuideTrackerFrame
    local p = MR.Flip(tracker)
    if p and AetherGuideDB then AetherGuideDB.point = p end
    local AW = Engine.ArrowWindow
    local a = AW and MR.Flip(AW.frame)
    if a and AetherGuideDB then AetherGuideDB.arrowPoint = a end
    self:ArrowSides()
    return true
end

Engine:RegisterSetting({
    key = "leftHanded", section = "display", default = false,
    label = "Left-handed layout",
    tooltip = "Mirrors the tracker and the arrow: they move to the other side of the screen, and the arrow's Next and quest item buttons swap sides.",
    onChange = function() MR:Switch() end,
})

do
    local AW = Engine.ArrowWindow
    if AW and AW.SetItem then
        local setItem = AW.SetItem
        function AW:SetItem(itemId)
            setItem(self, itemId)
            MR:ItemSide()
        end
    end
end

Engine:RegisterCallback("ENGINE_READY", function()
    -- Saved data from before this was remembered: the frames match the setting.
    if AetherGuideDB and AetherGuideDB.leftHandedApplied == nil then AetherGuideDB.leftHandedApplied = MR:On() end
    if MR:On() then MR:ArrowSides() end
end)
if CreateFrame then
    local ev = AetherGuide:EventFrame("Mirror")
    AetherGuide.SafeRegister(ev, "PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", Engine:Guard("left-handed layout", function()
        if MR.pending then MR:Switch() end
    end))
end
