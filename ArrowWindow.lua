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
local DEFAULT_POINT = { "CENTER", "UIParent", "CENTER", 0, 170 }

local f = CreateFrame("Frame", "AetherGuideArrowFrame", UIParent)
f:SetSize(76, 98)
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
face:SetSize(62, 62)
face:SetPoint("CENTER", edge, "CENTER", 0, 0)
face:SetTexture(CIRCLE)
face:SetVertexColor(0.07, 0.06, 0.045, 0.94)

local arrow = f:CreateTexture(nil, "OVERLAY")
arrow:SetSize(38, 38)
arrow:SetPoint("CENTER", edge, "CENTER", 0, 0)
arrow:SetTexture(Engine.Icons.Path("arrow"))
Engine:Tint(arrow, "SetVertexColor", "navigation", 1.0)
AW.arrow = arrow

local pill = CreateFrame("Frame", nil, f, "BackdropTemplate")
pill:SetSize(70, 18)
pill:SetPoint("TOP", edge, "BOTTOM", 0, -4)
Engine.ApplyGlassStyle(pill, 0.9)
Engine.RoundGlass(pill, "pill")
AW.pill = pill

local dist = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
dist:SetPoint("CENTER", 0, 0)
dist:SetWidth(66)
dist:SetWordWrap(false)
dist:SetJustifyH("CENTER")
dist:SetText("-- yds")
AW.dist = dist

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
        check:Show()
        Engine:Tint(edge, "SetVertexColor", "arrived", 1)
    else
        arrow:SetAlpha(1)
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
local pendingItem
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
    if InCombatLockdown and InCombatLockdown() then pendingItem = itemId or false; return end
    pendingItem = nil
    local b = EnsureItemButton()
    if not itemId then b:Hide(); b.itemId = nil; return end
    b.itemId = itemId
    b:SetAttribute("item", "item:" .. tostring(itemId))
    b.icon:SetTexture(ItemIcon(itemId) or Engine.Icons.Path("item"))
    b:ClearAllPoints()
    -- Beside the ring, anchored to the arrow window itself: a protected button
    -- may only anchor to a frame, never to the ring texture. The ring is 70
    -- wide at the top centre of the 76-wide window, so its left edge is 3 in
    -- and its middle 35 down.
    b:SetPoint("RIGHT", f, "TOPLEFT", 3 - 6, -35)
    b:SetScale(f:GetEffectiveScale() / (UIParent:GetEffectiveScale() or 1))
    b:Show()
end
do
    local ev = AetherGuide:EventFrame("ArrowWindow")
    AetherGuide.SafeRegister(ev, "PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function()
        if pendingItem ~= nil then AW:SetItem(pendingItem or nil) end
    end)
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
function AW:Locked() return AetherGuideDB and AetherGuideDB.arrowLocked == true end

-- Unlocked, the ring is a little brighter, so you can tell it will move.
function AW:ApplyTheme(cfg)
    cfg = cfg or Engine.GetGlassConfig()
    local bc = cfg.borderColor or { 0.66, 0.52, 0.17, 1.0 }
    local lift = self:Locked() and 0 or 0.22
    if self.arrived then Engine:Tint(edge, "SetVertexColor", "arrived", 1)
    else edge:SetVertexColor(math.min(1, bc[1] + lift), math.min(1, bc[2] + lift), math.min(1, bc[3] + lift), 1) end
    Engine.ApplyGlassStyle(pill, 0.9, bc[1], bc[2], bc[3], bc[4])
    Engine.StylePrimary(nextBtn, bc)
    f:SetScale(cfg.scale or 1.0)
end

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
    if f.SetScale then f:SetScale(scale) end
end

function AW:Restore()
    -- 3.6.3: Next moved to the tracker's top bar, so it leaves the arrow once
    -- for everyone (the setting brings it back).
    if AetherGuideDB and not AetherGuideDB.look363 then
        AetherGuideDB.look363 = true
        AetherGuideDB.arrowNext = false
    end
    if f.SetScale then f:SetScale(self:Scale()) end
    local p = AetherGuideDB and AetherGuideDB.arrowPoint
    if type(p) ~= "table" or #p ~= 5 then p = DEFAULT_POINT end
    f:ClearAllPoints()
    f:SetPoint(p[1], UIParent, p[3], p[4], p[5])
    self:ApplyTheme()
    self:ApplyNext()
end

function Engine:ResetArrowPosition()
    if AetherGuideDB then AetherGuideDB.arrowPoint = nil end
    AW:Restore()
end

local function Tip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Arrow"])
    GameTooltip:AddLine(AW:Locked() and L["Locked. Right-click to unlock it so you can move it."]
        or L["Drag to move it. Right-click to lock it in place."], 1, 1, 1, true)
    GameTooltip:Show()
end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

f:SetScript("OnDragStart", function(self)
    if AW:Locked() or (InCombatLockdown and InCombatLockdown()) then return end
    self:StartMoving()
end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePoint()
end)
f:SetScript("OnEnter", Tip)
f:SetScript("OnLeave", function() GameTooltip:Hide() end)
f:SetScript("OnMouseUp", function(self, button)
    if button ~= "RightButton" then return end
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
    local want = trackerOn and Engine:GetActiveGuide() ~= nil
    if Engine:GetSetting("arrowShown") == false and not self:ArrowOnly() then want = false end
    if want then f:Show() else f:Hide() end
    local step = Engine:GetActiveStep()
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
