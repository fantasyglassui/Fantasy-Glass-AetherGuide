-- AetherGuide/ArrowWindow.lua
-- The arrow, in its own small window (3.2): a ring with the arrow inside,
-- the distance under it and, if you turn it on, a Next button beside it. Drag it
-- anywhere on the screen; right-click it to lock it in place (or use the
-- settings, or /ag arrow lock). It shows and hides with the tracker.
-- UI.lua turns the arrow and writes the distance; this file only builds and
-- places the window.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local AW = {}
Engine.ArrowWindow = AW

local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local CONCEPT_ARROW = [[Interface\AddOns\AetherGuide\Art\GlassBearing]]
-- Modern Glass: the pointer's size and the distance's type (closer to the
-- design's arrow above the tracker; the tracker itself stays as it is).
AW.GLASS_ARROW, AW.GLASS_DIST = 32, 12
local DEFAULT_POINT = { "CENTER", "UIParent", "CENTER", 0, 170 }

local f = CreateFrame("Frame", "AetherGuideArrowFrame", UIParent, "BackdropTemplate")
f:SetSize(76, 94)
f:SetPoint(DEFAULT_POINT[1], UIParent, DEFAULT_POINT[3], DEFAULT_POINT[4], DEFAULT_POINT[5])
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetClampedToScreen(true)
f:SetFrameStrata("MEDIUM")
f:Hide()
AW.frame = f

-- The ring: a disc in the theme's edge color with a dark disc on top.
local edge = f:CreateTexture(nil, "BACKGROUND")
edge:SetSize(70, 70)
edge:SetPoint("TOP", 0, 0)
edge:SetTexture(CIRCLE)
AW.ring = edge
local face = f:CreateTexture(nil, "BORDER")
face:SetSize(66, 66)
face:SetPoint("CENTER", edge, "CENTER", 0, 0)
face:SetTexture(CIRCLE)
face:SetVertexColor(0.045, 0.055, 0.075, 0.98)

-- 10.0: a dark disc behind the Modern Glass arrow (which has no ring), so
-- the white pointer reads on snow and sand as well as at night; the
-- distance gets a dark backing too. tests/glass_access_test.lua checks the
-- contrast on light and dark ground.
AW.BACKING = { 0.02, 0.025, 0.04, 0.62 }
local backing = f:CreateTexture(nil, "BORDER", nil, 1)
backing:SetTexture(CIRCLE)
backing:SetVertexColor(AW.BACKING[1], AW.BACKING[2], AW.BACKING[3], AW.BACKING[4])
backing:Hide()
AW.backing = backing

local shadow = f:CreateTexture(nil, "ARTWORK")
shadow:SetSize(44, 44)
shadow:SetPoint("CENTER", edge, "CENTER", 0, -2)
shadow:SetTexture(Engine.Icons.Path("arrow"))
shadow:SetVertexColor(0, 0, 0, .85)
shadow:Hide()

local arrow = f:CreateTexture(nil, "OVERLAY")
arrow:SetSize(42, 42)
arrow:SetPoint("CENTER", edge, "CENTER", 0, 0)
arrow:SetTexture(Engine.Icons.Path("arrow"))
Engine:Tint(arrow, "SetVertexColor", "navigation", 1.0)
AW.arrow = arrow

local pill = CreateFrame("Frame", nil, f, "BackdropTemplate")
pill:SetSize(76, 20)
pill:SetPoint("TOP", edge, "BOTTOM", 0, -3)
Engine.ApplyGlassStyle(pill, 0.9)
Engine.RoundGlass(pill, "pill")
AW.pill = pill

local distBack = pill:CreateTexture(nil, "BACKGROUND", nil, 1)
distBack:SetAllPoints(pill)
distBack:SetColorTexture(AW.BACKING[1], AW.BACKING[2], AW.BACKING[3], AW.BACKING[4])
distBack:Hide()
AW.distBack = distBack

local dist = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
dist:SetPoint("CENTER", 0, 0)
dist:SetWidth(156)
dist:SetWordWrap(true)
if dist.SetNonSpaceWrap then dist:SetNonSpaceWrap(true) end
dist:SetJustifyH("CENTER")
dist:SetText("")
pill:Hide()
AW.dist = dist

local statusMark = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
statusMark:SetPoint("CENTER", edge, "CENTER")
statusMark:Hide()

function AW:ShowBearing(angle)
    if angle then
        arrow:SetRotation(angle)
        shadow:SetRotation(angle)
        arrow:Show()
        if not self.arrived then shadow:Show() end
    else
        arrow:Hide()
        shadow:Hide()
    end
end

function AW:SetNavigationState(state, detail)
    self.detail = detail
    if state == self.state then return end
    self.state = state
    local glyph = state == "blocked" and "!" or (state == "taxi" or state == "transport") and "…" or nil
    statusMark:SetText(glyph or "")
    statusMark:SetShown(glyph ~= nil)
    self:ApplyTheme()
end

function AW:SetReadout(text)
    dist:SetText(text)
    self.readout = text
    if text == "" then
        pill:Hide()
        if self.conceptSkin then f:SetSize(64, AW.GLASS_ARROW + 3) end
        return
    end
    -- Measure without the previous label's wrap width, then size the pill
    -- to the wrapped text. Short labels return to a single line.
    dist:SetWidth(0)
    local width = math.max(self.conceptSkin and 54 or 76, math.min(self.conceptSkin and 136 or 168, (dist:GetStringWidth() or 0) + 12))
    dist:SetWidth(width - 12)
    local height = math.max(self.conceptSkin and 17 or 20, math.ceil(dist:GetStringHeight() or 0) + 5)
    pill:SetSize(width, height)
    if self.conceptSkin then f:SetSize(math.max(64, width), AW.GLASS_ARROW + 3 + height) end
    pill:Show()
end

-- Arrived: within ARRIVE_YARDS the ring turns green (or the colour-blind
-- palette's "arrived" colour, Palettes.lua) and the arrow becomes a
-- check mark, so you can tell you're there without reading the distance.
AW.ARRIVE_YARDS = 10
local check = f:CreateTexture(nil, "OVERLAY")
check:SetSize(32, 32)
check:SetPoint("CENTER", edge, "CENTER", 0, 0)
check:SetTexture(Engine.Icons.Path("arrived"))
check:Hide()
AW.check = check
AW.arrived = false

function AW:SetArrived(on)
    on = on and true or false
    if on == self.arrived then return end
    self.arrived = on
    if on then
        arrow:SetAlpha(0)
        shadow:Hide()
        check:Show()
        self:ApplyTheme()
    else
        arrow:SetAlpha(1)
        if arrow:IsShown() then shadow:Show() end
        check:Hide()
        self:ApplyTheme()
    end
end

-- Next, beside the ring.
local nextBtn = Engine.CreateGlassButton(f, 48, 22, L["Next"])
Engine.RoundGlass(nextBtn, "pill", true)
nextBtn:SetPoint("LEFT", edge, "RIGHT", 6, 0)
nextBtn:SetScript("OnClick", function() Engine:NextStep() end)
Engine.StylePrimary(nextBtn)
AW.next = nextBtn

-- The step's quest item, under the ring, when the step has one: click it to
-- use the item. It's a secure button (using items is protected), so it has
-- its own top-level frame and only changes out of combat.
local itemBtn
local function ItemIcon(id)
    if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(id) end
    return GetItemIcon and GetItemIcon(id)
end
local function EnsureItemButton()
    if itemBtn then return itemBtn end
    itemBtn = CreateFrame("Button", "AetherGuideArrowItemButton", UIParent, "SecureActionButtonTemplate")
    itemBtn:SetSize(30, 30)
    itemBtn:RegisterForClicks("AnyUp", "AnyDown")
    itemBtn:SetAttribute("type", "item")
    local icon = itemBtn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    itemBtn.icon = icon
    local hl = itemBtn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.2)
    itemBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemId and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemId) end
        GameTooltip:AddLine(L["Click to use it."], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    itemBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    itemBtn:Hide()
    AW.item = itemBtn
    return itemBtn
end

-- Show itemId's button by the ring (nil hides it).
function AW:SetItem(itemId)
    if Engine:GetSetting("arrowItem") == false or not f:IsShown() then itemId = nil end
    -- The item button is secure: in combat the change waits for the fight to end (9122).
    if InCombatLockdown and Engine.Plain(InCombatLockdown()) == true then
        local revision=Engine.JourneyState and Engine.JourneyState.revision
        Engine:OutOfCombat("arrowItem",function()
            if not Engine.JourneyState or Engine.JourneyState.revision==revision then AW:SetItem(itemId)
            else AW:Sync() end
        end)
        return
    end
    local b = EnsureItemButton()
    if not itemId then b:Hide(); b.itemId = nil; b:SetAttribute("item",nil); return end
    b.itemId = itemId
    b:SetAttribute("item", "item:" .. tostring(itemId))
    b.icon:SetTexture(ItemIcon(itemId) or Engine.Icons.Path("item"))
    b:ClearAllPoints()
    -- Beside the ring, anchored to the arrow window itself: a protected button
    -- may only anchor to a frame, never to the ring texture. The ring is 70
    -- wide at the top centre of the 76-wide window, so its left edge is 3 in
    -- and its middle 35 down.
    b:SetPoint("RIGHT", f, "TOPLEFT", self.conceptSkin and -6 or -3, self.conceptSkin and -20 or -35)
    b:SetScale(f:GetEffectiveScale() / (UIParent:GetEffectiveScale() or 1))
    b:Show()
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
function AW:Locked() return AetherGuideDB and AetherGuideDB.arrowLocked == true end

function AW:ApplyTheme(cfg)
    -- The bearing may remain blocked while the player switches palettes.
    if self.state=="blocked" or self.state=="taxi" or self.state=="transport" then
        Engine:Tint(statusMark,"SetTextColor",self.state=="blocked" and "warning" or "navigation",1)
    end
    cfg = cfg or Engine.GetGlassConfig()
    local bc = cfg.borderColor or { 0.66, 0.52, 0.17, 1.0 }
    local C = Engine.ConceptA
    local concept = C and C.TrackerEnabled and C.TrackerEnabled() or false
    local changed = self.conceptSkin ~= concept
    if changed then
        self.conceptSkin = concept
        edge:SetShown(not concept)
        face:SetShown(not concept)
        local glass = AW.GLASS_ARROW
        edge:SetSize(concept and glass or 70, concept and glass or 70)
        local path = concept and CONCEPT_ARROW or Engine.Icons.Path("arrow")
        arrow:SetTexture(path)
        shadow:SetTexture(path)
        arrow:SetSize(concept and glass or 42, concept and glass or 42)
        shadow:SetSize(concept and glass + 2 or 44, concept and glass + 2 or 44)
        backing:ClearAllPoints()
        backing:SetPoint("CENTER", edge, "CENTER", 0, 0)
        backing:SetSize(glass + 12, glass + 12)
        backing:SetShown(concept)
        distBack:SetShown(concept)
        nextBtn:ClearAllPoints()
        if concept then
            nextBtn:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, -9)
        else
            nextBtn:SetPoint("LEFT", edge, "RIGHT", 6, 0)
            f:SetSize(76, 94)
        end
        self:SetReadout(self.readout or "")
    end
    if concept then
        Engine.ShowRoundGlass(pill, false)
        arrow:SetVertexColor(1, 1, 1, 1)
        if self.arrived then
            Engine:Tint(dist, "SetTextColor", "arrived", 1)
        elseif self.state == "blocked" then
            Engine:Tint(dist, "SetTextColor", "warning", 1)
        else
            dist:SetTextColor(.94, .97, 1)
        end
        dist:SetShadowColor(0, 0, 0, 1)
        dist:SetShadowOffset(1, -1)
        -- Readable on snow and sand as on grass and night: the distance gets a
        -- dark outline and the white pointer a dark shadow under it.
        local file, size = dist:GetFont()
        if file and size and not self.outlined then
            dist:SetFont(file, math.max(size, AW.GLASS_DIST), "OUTLINE")
            self.outlined = true
            self:SetReadout(self.readout or "")
        end
        shadow:SetVertexColor(0, 0, 0, .9)
        if arrow:IsShown() and not self.arrived then shadow:Show() end
        C:Paint(nextBtn, "button", true)
    else
        if self.outlined then
            if GameFontNormalSmall and dist.SetFontObject then dist:SetFontObject(GameFontNormalSmall)
            else
                local file, size = dist:GetFont()
                if file and size then dist:SetFont(file, size, "") end
            end
            self.outlined = nil
        end
        local lift = self:Locked() and 0 or 0.22
        if self.arrived then Engine:Tint(edge, "SetVertexColor", "arrived", 1)
        elseif self.state == "blocked" then Engine:Tint(edge, "SetVertexColor", "warning", 1)
        else edge:SetVertexColor(math.min(1, bc[1] + lift), math.min(1, bc[2] + lift), math.min(1, bc[3] + lift), 1) end
        Engine.ShowRoundGlass(pill, true)
        Engine.ApplyGlassStyle(pill, 0.9, bc[1], bc[2], bc[3], bc[4])
        Engine.StylePrimary(nextBtn, bc)
    end
    f:SetScale(self:EffectiveScale())
    if changed then
        if Engine.ArrowRing then Engine.ArrowRing:Refresh() end
        if Engine.Wayfinding then Engine.Wayfinding:PathTick() end
        if self.item and self.item.itemId then self:SetItem(self.item.itemId) end
    end
end

Engine:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "conceptATracker" or key == "conceptAArt" or key == "accessHighContrast" then AW:ApplyTheme() end
end)

function AW:ApplyNext()
    if Engine:GetSetting("arrowNext") == true then nextBtn:Show() else nextBtn:Hide() end
end

Engine:RegisterSetting({
    key = "arrowShown", section = "map", default = true,
    label = "Show the arrow",
    tooltip = "The arrow window with the distance to the next stop. Turn it off to go by the tracker and the map alone. Arrow only keeps it shown.",
    onChange = function() AW:Sync() end,
})
Engine:RegisterSetting({
    key = "arrowNext", section = "map", default = false,
    label = "Next button beside the arrow",
    tooltip = "A Next button next to the arrow, so you can go to the next step without looking at the tracker. Off by default: Next is on the tracker's top bar.",
    onChange = function() AW:ApplyNext() end,
})
Engine:RegisterSetting({
    key = "arrowItem", section = "map", default = true,
    label = "Quest item button beside the arrow",
    tooltip = "When a step needs you to use an item, a button for it next to the arrow. Click it to use the item.",
    onChange = function() AW:Sync() end,
})
Engine:RegisterSetting({
    key = "arrowOnly", section = "map", default = false,
    label = "Arrow only",
    tooltip = "Hide the tracker and show just the arrow and the distance. /ag still shows or hides it.",
    onChange = function(on)
        local tracker = _G.AetherGuideTrackerFrame
        if tracker then
            if on then tracker:Hide()
            elseif not (AetherGuideDB and AetherGuideDB.hidden) then tracker:Show() end
        end
        AW:Sync()
    end,
})
Engine:RegisterSetting({
    key = "arrowLocked", section = "map", default = false,
    label = "Lock the arrow in place",
    tooltip = "Stops the arrow from moving when you drag it. You can also right-click the arrow to lock or unlock it.",
    onChange = function() AW:ApplyTheme() end,
})

-- Arrow above the tracker (Modern Glass): the arrow and the distance sit
-- just above the Glass tracker, as the design has them, and move with it.
-- Off: the arrow's own window, dragged anywhere (its lock and saved place
-- count again). GlassTracker.lua says when it docks (AW:Dock).
Engine:RegisterSetting({
    key = "glassArrowAbove", section = "map", default = true,
    label = L["Arrow above the tracker"],
    tooltip = L["With the Modern Glass tracker, the arrow and the distance sit just above it and move with it. Off: the arrow has its own window you can drag anywhere."],
    onChange = function()
        local C = Engine.ConceptA
        if C and C.DockArrow then C:DockArrow() else AW:Dock(nil) end
    end,
})

function Engine:SetArrowLocked(locked)
    self:SetSetting("arrowLocked", locked and true or false)
end

---------------------------------------------------------------------------
-- Moving it
---------------------------------------------------------------------------
local function SavePoint()
    if not AetherGuideDB then return end
    local point, _, relPoint, x, y = f:GetPoint(1)
    AetherGuideDB.arrowPoint = { point, "UIParent", relPoint, x, y }
end

-- The arrow's own size (4.0), apart from the tracker's: 50% to 200%.
function AW:Scale() return tonumber(AetherGuideDB and AetherGuideDB.arrowScale) or 1 end
function AW:SetScale(scale)
    scale = math.max(0.5, math.min(2, tonumber(scale) or 1))
    if AetherGuideDB then AetherGuideDB.arrowScale = scale ~= 1 and scale or nil end
    if f.SetScale then f:SetScale(self:EffectiveScale()) end
end

-- 10.0: Small, Normal or Large, for the docked arrow and its own window
-- alike; on top of /ag arrow scale.
AW.SIZES = { small = 0.8, normal = 1, large = 1.3 }
function AW:SizeFactor()
    return AW.SIZES[Engine:GetSetting("arrowSize") or "normal"] or 1
end
function AW:EffectiveScale() return self:Scale() * self:SizeFactor() end
Engine:RegisterSetting({
    key = "arrowSize", section = "map", default = "normal",
    label = L["Arrow size"],
    tooltip = L["Small, normal or large: the arrow and its distance, above the tracker or in their own window."],
    choices = { { value = "small", label = L["Small"] }, { value = "normal", label = L["Normal"] }, { value = "large", label = L["Large"] } },
    onChange = function()
        if f.SetScale then f:SetScale(AW:EffectiveScale()) end
        AW:Place()
        if AW.item and AW.item.itemId then AW:SetItem(AW.item.itemId) end
    end,
})

function AW:Restore()
    -- 3.6.3: Next moved to the tracker's top bar, so it leaves the arrow once
    -- for everyone (the setting brings it back).
    if AetherGuideDB and not AetherGuideDB.look363 then
        AetherGuideDB.look363 = true
        AetherGuideDB.arrowNext = false
    end
    if f.SetScale then f:SetScale(self:EffectiveScale()) end
    self:Place()
    self:ApplyTheme()
    self:ApplyNext()
end

-- Its place: above the docked tracker, else where you left it. The docked
-- place is worked out and set against the screen (never anchored to the
-- tracker, so the quest item button beside the arrow stays free of the
-- tracker's frames), and only out of combat: the tracker can't move in a
-- fight, so the arrow is already where it belongs.
AW.DOCK_GAP = 6
function AW:Place()
    if InCombatLockdown and Engine.Plain(InCombatLockdown()) == true then
        Engine:OutOfCombat("arrowPlace", function() AW:Place() end)
        return
    end
    local dock = self.dock
    local left, top, width = dock and dock:GetLeft(), dock and dock:GetTop(), dock and dock:GetWidth()
    if dock and left and top and width then
        local ds = dock:GetEffectiveScale() or 1
        local fs = f:GetEffectiveScale() or 1
        local x = (left + width / 2) * ds / fs
        local y = top * ds / fs + self.DOCK_GAP
        f:ClearAllPoints()
        f:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x, y)
        self.dockedAt = { x, y }
        return
    end
    self.dockedAt = nil
    local p = AetherGuideDB and AetherGuideDB.arrowPoint
    if type(p) ~= "table" or #p ~= 5 then p = DEFAULT_POINT end
    f:ClearAllPoints()
    f:SetPoint(p[1], UIParent, p[3], p[4], p[5])
end

-- Dock the arrow above target (a frame), or nil for its own window.
function AW:Dock(target)
    if self.dock == target and (target == nil) == (self.dockedAt == nil) then
        if target then self:Place() end
        return
    end
    self.dock = target
    self:Place()
end
function AW:Docked() return self.dock ~= nil end

function Engine:ResetArrowPosition()
    if AetherGuideDB then AetherGuideDB.arrowPoint = nil end
    AW:Restore()
end

local function Tip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Arrow"])
    if AW.detail and AW.detail ~= "" then GameTooltip:AddLine(AW.detail, 1, 1, 1, true) end
    if AW.conceptSkin and Engine.Wayfinding and Engine:GetSetting("pathConfidence") ~= false then
        local fraction = Engine.ArrowRing and Engine.ArrowRing.fraction
        if fraction then GameTooltip:AddLine(("%d%%"):format(math.floor(fraction * 100 + .5)), .76, .85, .94) end
        local confidence = Engine.Wayfinding:ConfidenceShort()
        if confidence then GameTooltip:AddLine(confidence, .76, .8, .9, true) end
    end
    if AW:Docked() then
        GameTooltip:AddLine(L["It sits above the tracker and moves with it. Turn off Arrow above the tracker to move it on its own."], 1, 1, 1, true)
    else
        GameTooltip:AddLine(AW:Locked() and L["Locked. Right-click to unlock it so you can move it."]
            or L["Drag to move it. Right-click to lock it in place."], 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

f:SetScript("OnDragStart", function(self)
    if AW:Docked() or AW:Locked() or (InCombatLockdown and InCombatLockdown()) then return end
    self:StartMoving()
    AW.dragging = true
end)
f:SetScript("OnDragStop", function(self)
    if not AW.dragging then return end
    AW.dragging = nil
    self:StopMovingOrSizing()
    SavePoint()
end)
f:SetScript("OnEnter", Tip)
f:SetScript("OnLeave", function() GameTooltip:Hide() end)
f:SetScript("OnMouseUp", function(self, button)
    if button ~= "RightButton" then return end
    if AW:Docked() then
        Say(L["the arrow sits above the tracker: drag the tracker to move both, or turn off Arrow above the tracker."])
        return
    end
    Engine:SetArrowLocked(not AW:Locked())
    Say(AW:Locked() and L["arrow locked."] or L["arrow unlocked: drag it where you want it."])
    if GameTooltip:IsOwned(self) then Tip(self) end
end)

---------------------------------------------------------------------------
-- Showing it: with the tracker, when there's a guide.
---------------------------------------------------------------------------
-- Arrow only (4.0): the tracker stays hidden and the arrow window shows on
-- its own, with just the arrow and the distance.
function AW:ArrowOnly() return Engine:GetSetting("arrowOnly") == true end

function AW:Sync()
    local tracker = _G.AetherGuideTrackerFrame
    local trackerOn = tracker and tracker:IsShown()
    if self:ArrowOnly() then trackerOn = not (AetherGuideDB and AetherGuideDB.hidden) end
    local step = Engine:GetActiveStep()
    local want = trackerOn and step ~= nil
    if Engine:GetSetting("arrowShown") == false and not self:ArrowOnly() then want = false end
    if want then f:Show() else f:Hide() end
    local util = step and Engine:GetStepUtilityInfo(step)
    self:SetItem(want and not self:ArrowOnly() and util and util.kind == "ITEM" and util.itemId or nil)
    if self:ArrowOnly() then nextBtn:Hide() else self:ApplyNext() end
end

Engine:RegisterSlash("arrow", function(rest)
    local word = (rest or ""):lower():match("^%s*(%S*)")
    if word == "lock" then Engine:SetArrowLocked(true); Say(L["arrow locked."])
    elseif word == "unlock" then Engine:SetArrowLocked(false); Say(L["arrow unlocked: drag it where you want it."])
    elseif word == "reset" then Engine:ResetArrowPosition(); Say(L["arrow moved back to the middle of the screen."])
    elseif word == "scale" then
        local pct = tonumber((rest or ""):match("(%d+)"))
        if not pct then
            Say((L["the arrow is at %d%%. /ag arrow scale <50-200> changes it."]):format(math.floor(AW:Scale() * 100 + 0.5)))
        else
            AW:SetScale(pct / 100)
            Say((L["arrow size set to %d%%."]):format(math.floor(AW:Scale() * 100 + 0.5)))
        end
    else Say(L["/ag arrow lock, /ag arrow unlock, or /ag arrow reset to put it back in the middle."]) end
end, "lock the arrow, unlock it to move it, or put it back in the middle (lock, unlock, reset)")
