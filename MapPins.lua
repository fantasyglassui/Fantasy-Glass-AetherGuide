-- AetherGuide/MapPins.lua
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local mapPins = {}
local overlayFrame = nil

local ACTION_TINTS = {
    ACCEPT   = { 0.40, 1.00, 0.60 },
    COMPLETE = { 1.00, 0.85, 0.40 },
    TURNIN   = { 0.40, 0.85, 1.00 },
    TRAVEL   = { 0.75, 0.78, 1.00 },
    FLY      = { 0.75, 0.78, 1.00 },
    HEARTH   = { 0.85, 0.70, 1.00 },
    TRAIN    = { 1.00, 0.62, 0.40 },
    GRIND    = { 1.00, 0.48, 0.48 },
    BUY      = { 1.00, 0.88, 0.54 },
}

local function EnsureOverlay()
    if overlayFrame or not WorldMapFrame or not WorldMapFrame.ScrollContainer then
        return overlayFrame
    end
    local canvas = WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
    overlayFrame = CreateFrame("Frame", "AetherGuideWorldMapOverlay", canvas)
    overlayFrame:SetAllPoints(canvas)
    overlayFrame:SetFrameStrata("HIGH")
    overlayFrame:SetFrameLevel(canvas:GetFrameLevel() + 10)
    return overlayFrame
end

local function AcquirePin(index, parent)
    if mapPins[index] then
        mapPins[index]:SetParent(parent)
        return mapPins[index]
    end

    local pin = CreateFrame("Button", nil, parent)
    pin:SetSize(16, 16)

    local ring = pin:CreateTexture(nil, "BACKGROUND")
    ring:SetAllPoints()
    ring:SetTexture("Interface\\Buttons\\WHITE8x8")
    pin.ring = ring

    local inner = pin:CreateTexture(nil, "ARTWORK")
    inner:SetPoint("TOPLEFT", 2, -2)
    inner:SetPoint("BOTTOMRIGHT", -2, 2)
    inner:SetColorTexture(0.05, 0.08, 0.14, 0.90)

    local num = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    num:SetPoint("CENTER", 0, 0)
    pin.num = num

    pin:SetScript("OnEnter", function(self)
        if not self.stepData then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(("|cff66d9ff%s|r"):format(L["Step %d [%s]"]:format(self.stepIdx, self.stepData.action or "STEP")))
        local note = Engine.GetStepNote and Engine:GetStepNote(self.stepData, Engine:GetActiveGuide(), self.stepIdx) or self.stepData.note
        if note then
            GameTooltip:AddLine(note, 0.92, 0.95, 1.0, true)
        end
        GameTooltip:AddLine(L["Click to jump to this step"], 0.6, 0.9, 0.7)
        GameTooltip:Show()
    end)

    pin:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    pin:SetScript("OnClick", function(self)
        if self.stepIdx then
            Engine:JumpToStep(self.stepIdx)
        end
    end)

    mapPins[index] = pin
    return pin
end

function Engine:RefreshWorldMapPins()
    for _, pin in ipairs(mapPins) do
        pin:Hide()
    end

    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        return
    end

    local parent = EnsureOverlay()
    if not parent then return end

    local guide = self:GetActiveGuide()
    local _, activeIdx = self:GetActiveStep()
    local viewedMapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not guide or not viewedMapId then return end

    local width = parent:GetWidth()
    local height = parent:GetHeight()
    if not width or width <= 0 or not height or height <= 0 then return end

    local used = 0
    -- Only steps from the current one on are pinned, so start there.
    -- ShouldHideMapPin (OtherAddons.lua) leaves out pins another quest add-on already shows.
    local hide = self.ShouldHideMapPin
    for idx = math.max(1, activeIdx or 1), #guide.steps do
        local step = guide.steps[idx]
        -- Only your steps (not other classes' or paths'), not skipped, with a
        -- spot on this map.
        local map, nx, ny = self:GetStepPoint(step)
        if map == viewedMapId and self:IsStepApplicable(step) and not self:IsStepSkipped(guide.id, idx)
            and not (hide and hide(self, step, idx, activeIdx)) then
            used = used + 1
            local pin = AcquirePin(used, parent)

            pin:ClearAllPoints()
            pin:SetPoint("CENTER", parent, "TOPLEFT", nx * width, -ny * height)
            pin.stepIdx = idx
            pin.stepData = step
            pin.num:SetText(tostring(idx))

            local tint = ACTION_TINTS[step.action] or { 0.45, 0.82, 1.0 }
            if idx == activeIdx then
                pin:SetSize(20, 20)
                pin.ring:SetColorTexture(1.0, 1.0, 1.0, 1.0)
            else
                pin:SetSize(15, 15)
                pin.ring:SetColorTexture(tint[1], tint[2], tint[3], 0.85)
            end
            pin:Show()
        end
    end
end

if WorldMapFrame then
    WorldMapFrame:HookScript("OnShow", function()
        Engine:RefreshWorldMapPins()
    end)
    if WorldMapFrame.SetMapID then
        hooksecurefunc(WorldMapFrame, "SetMapID", function()
            Engine:RefreshWorldMapPins()
        end)
    end
end

Engine:RegisterCallback("STEP_CHANGED", function()
    Engine:RefreshWorldMapPins()
end)
