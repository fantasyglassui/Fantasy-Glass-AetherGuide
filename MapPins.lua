-- AetherGuide/MapPins.lua
-- The guide's own steps on the world map. Small round marks, one colour
-- per kind of step, that keep the same size on screen however far the map
-- is zoomed: the current step is a little larger with a white ring, the
-- steps after it are dots. Only the next few steps are marked (a setting),
-- and marks that would sit on top of each other become one mark with a
-- count, which splits as the map zooms in. Step numbers are in the tooltip,
-- or beside each mark when "Step numbers on map marks" is on.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MP = { pool = {}, used = 0 }
Engine.MapPins = MP

MP.SIZE = 9            -- a step after the current one, in pixels on screen
MP.ACTIVE_SIZE = 13    -- the current step
MP.CLUSTER_SIZE = 12   -- a mark that stands for several steps
MP.CLUSTER_PX = 11     -- marks closer than this on screen become one
MP.MAX = 100           -- marks on one map, whatever the setting
MP.TOOLTIP_MAX = 8     -- steps listed in a merged mark's tooltip
MP.ART = "Interface\\AddOns\\AetherGuide\\Art\\RoundFill"
MP.OUTLINE = { 0.06, 0.05, 0.04, 0.95 }
MP.AHEAD = { ["5"] = 5, ["15"] = 15, ["40"] = 40, all = MP.MAX }

local ACTION_TINTS = Engine.Palette.actionRGB
local function P(v) return Engine.Plain(v) end

local function Redraw() if Engine.RefreshWorldMapPins then Engine:RefreshWorldMapPins() end end
Engine:RegisterSetting({
    key = "mapPinsAhead", section = "map", default = "15",
    label = L["Steps marked on the map"],
    tooltip = L["How many steps from the current one get a mark on the world map."],
    choices = { { value = "5", label = "5" }, { value = "15", label = "15" }, { value = "40", label = "40" }, { value = "all", label = L["All"] } },
    onChange = Redraw,
})
Engine:RegisterSetting({
    key = "mapPinNumbers", section = "map", default = false,
    label = L["Step numbers on map marks"],
    tooltip = L["Shows each step's number beside its mark on the world map. The number is always in the mark's tooltip."],
    onChange = Redraw,
})

function MP.Ahead()
    return MP.AHEAD[tostring(Engine:GetSetting("mapPinsAhead") or "15")] or 15
end

---------------------------------------------------------------------------
-- The overlay and the map's zoom
---------------------------------------------------------------------------
local overlayFrame = nil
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

-- Canvas units to screen pixels, and how far in the map is zoomed (0-1).
function MP.Zoom()
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    local scale, zoom = 1, 0
    if sc and sc.GetCanvasScale then scale = tonumber(P(sc:GetCanvasScale())) or 1 end
    if sc and sc.GetCanvasZoomPercent then zoom = tonumber(P(sc:GetCanvasZoomPercent())) or 0 end
    if scale <= 0 then scale = 1 end
    return scale, math.max(0, math.min(1, zoom))
end

-- The scale that keeps a mark the same size on screen as the canvas zooms
-- (growing a little when zoomed all the way in). Other map marks use it too.
function Engine.MapMarkScale()
    local scale, zoom = MP.Zoom()
    return (1 + zoom / 3) / scale, scale
end

---------------------------------------------------------------------------
-- Grouping (no drawing; tested on its own)
---------------------------------------------------------------------------
-- points: { { idx, step, x, y (0-1) }, ... } in route order. w, h: the
-- map's size in canvas units; scale: canvas units to screen pixels.
-- Each group: { x, y, items = { point, ... }, active = true if it holds
-- the current step }. The first point of a group leads it.
function MP.Cluster(points, w, h, scale, activeIdx)
    local groups, limit = {}, MP.CLUSTER_PX
    local px, py = (w or 0) * (scale or 1), (h or 0) * (scale or 1)
    for _, p in ipairs(points) do
        local home
        for _, g in ipairs(groups) do
            local dx, dy = (p[3] - g.x) * px, (p[4] - g.y) * py
            if dx * dx + dy * dy < limit * limit then home = g; break end
        end
        if home then
            home.items[#home.items + 1] = p
            -- The current step's mark stays on the current step.
            if not home.active then
                local n = #home.items
                home.x, home.y = (home.x * (n - 1) + p[3]) / n, (home.y * (n - 1) + p[4]) / n
            end
        elseif #groups < MP.MAX then
            groups[#groups + 1] = { x = p[3], y = p[4], items = { p }, active = p[1] == activeIdx }
        end
    end
    return groups
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function ActionWord(step)
    local s = Engine.Access and Engine.Access.PIN_STYLES and Engine.Access.PIN_STYLES[step.action or ""]
    return s and s.word or (step.action or "STEP")
end

local function Tip(self)
    local g = self.group
    if not g then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if #g.items == 1 then
        local idx, step = g.items[1][1], g.items[1][2]
        GameTooltip:AddLine((AetherGuide:ThemeText("|cff66d9ff%s|r")):format(L["Step %d [%s]"]:format(idx, step.action or "STEP")))
        local note = Engine.GetStepNote and Engine:GetStepNote(step, Engine:GetActiveGuide(), idx) or step.note
        if note then GameTooltip:AddLine(note, 0.92, 0.95, 1.0, true) end
        GameTooltip:AddLine(L["Click to jump to this step"], 0.6, 0.9, 0.7)
        if Engine.AddStepTooltip then Engine:AddStepTooltip(GameTooltip, step) end
    else
        GameTooltip:AddLine((AetherGuide:ThemeText("|cff66d9ff%s|r")):format(L["%d steps here"]:format(#g.items)))
        for i, p in ipairs(g.items) do
            if i > MP.TOOLTIP_MAX then
                GameTooltip:AddLine(L["and %d more"]:format(#g.items - MP.TOOLTIP_MAX), 0.7, 0.7, 0.7)
                break
            end
            local note = p[2].note and (": " .. p[2].note) or ""
            GameTooltip:AddLine(("%d. %s%s"):format(p[1], ActionWord(p[2]), note), 0.92, 0.95, 1.0, true)
        end
        GameTooltip:AddLine(L["Click to jump to the first of them. Zoom in to split them."], 0.6, 0.9, 0.7, true)
    end
    GameTooltip:Show()
end

local function Acquire(i, parent)
    local pin = MP.pool[i]
    if pin then pin:SetParent(parent); return pin end
    pin = CreateFrame("Button", nil, parent)
    pin:SetSize(MP.SIZE, MP.SIZE)
    local ring = pin:CreateTexture(nil, "BACKGROUND")
    ring:SetTexture(MP.ART)
    ring:SetAllPoints()
    pin.ring = ring
    local inner = pin:CreateTexture(nil, "ARTWORK")
    inner:SetTexture(MP.ART)
    inner:SetPoint("TOPLEFT", 1.5, -1.5)
    inner:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    pin.inner = inner
    local font = (GameFontNormalSmall and GameFontNormalSmall.GetFont and GameFontNormalSmall:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    local count = pin:CreateFontString(nil, "OVERLAY")
    count:SetFont(font, 7, "")
    count:SetTextColor(0.05, 0.05, 0.05)
    count:SetPoint("CENTER", 0, 0)
    pin.count = count
    -- The step number, beside the mark (only with "Step numbers on map marks").
    local num = pin:CreateFontString(nil, "OVERLAY")
    num:SetFont(font, 9, "OUTLINE")
    num:SetPoint("LEFT", pin, "RIGHT", 2, 0)
    pin.num = num
    pin:SetScript("OnEnter", Tip)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pin:SetScript("OnClick", function(self)
        if self.stepIdx then Engine:JumpToStep(self.stepIdx) end
    end)
    MP.pool[i] = pin
    return pin
end

function MP:HideAll()
    for _, pin in ipairs(self.pool) do pin:Hide(); pin.group = nil end
    self.used = 0
end

-- The step points to mark on map mid, from the current step on.
function MP:Points(mid)
    local E = Engine
    local guide = E:GetActiveGuide()
    if not guide then return {}, nil end
    local active, activeIdx = E:GetActiveStep()
    if E.CampaignNavigation and E.CampaignNavigation:Hold(active) then return {},activeIdx end
    local hide = E.ShouldHideMapPin
    local out, ahead = {}, self.Ahead()
    local start = math.max(1, activeIdx or 1)
    if AetherGuideCharDB and AetherGuideCharDB.campaignRepair then ahead=1 end
    local counted = 0
    for idx = start, #guide.steps do
        local step = guide.steps[idx]
        if E:IsStepApplicable(step) and not E:IsStepSkipped(guide.id, idx) then
            counted = counted + 1
            if counted > ahead then break end
            local map, nx, ny = E:GetStepPoint(step)
            -- ShouldHideMapPin (OtherAddons.lua) leaves out pins another quest add-on already shows.
            if map == mid and nx and ny and not (hide and hide(E, step, idx, activeIdx)) then
                out[#out + 1] = { idx, step, nx, ny }
                if #out >= self.MAX then break end
            end
        end
    end
    return out, activeIdx
end

-- Draws the step marks for map mid on parent. Returns the number of marks.
function MP:Draw(parent, mid, width, height)
    self:HideAll()
    local points, activeIdx = self:Points(mid)
    if #points == 0 then return 0 end
    local s, scale = Engine.MapMarkScale()
    self.lastScale = scale
    local groups = self.Cluster(points, width, height, scale, activeIdx)
    local numbers = Engine:GetSetting("mapPinNumbers") == true
    local Access = Engine.Access
    for i, g in ipairs(groups) do
        local pin = Acquire(i, parent)
        local lead = g.items[1]
        local many = #g.items > 1
        local step = lead[2]
        pin.group, pin.stepIdx, pin.stepData = g, lead[1], step
        pin.markSize = g.active and self.ACTIVE_SIZE or (many and self.CLUSTER_SIZE or self.SIZE)
        pin:SetSize(pin.markSize, pin.markSize)
        pin:SetScale(s)
        pin.markScale = s
        local tint = ACTION_TINTS[step.action] or Engine.Palette.rgb.border
        pin.inner:SetVertexColor(tint[1], tint[2], tint[3], 1)
        if g.active then
            pin.ring:SetVertexColor(1, 1, 1, 1)
        else
            pin.ring:SetVertexColor(self.OUTLINE[1], self.OUTLINE[2], self.OUTLINE[3], self.OUTLINE[4])
        end
        pin.count:SetText(many and tostring(#g.items) or "")
        pin.num:SetText(many and (lead[1] .. "+") or tostring(lead[1]))
        if Access and Access.StylePin then
            local ok, err = pcall(Access.StylePin, Access, pin, g.active)
            if not ok then Engine:ReportError("map pins", err) end
        end
        if many then pin.num:SetText(lead[1] .. "+") end
        pin.num:SetShown(numbers)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", parent, "TOPLEFT", g.x * width / s, -g.y * height / s)
        pin:Show()
    end
    self.used = #groups
    return #groups
end

---------------------------------------------------------------------------
-- Other layers on the world map (7.0: the quest objective heatmap,
-- QuestHeat.lua; 9.0: vendors and trainers, ServicePins.lua):
-- def = { id, show(parent, mapId, width, height), hide() }.
-- They're drawn with the pins, under them, each time the pins are.
---------------------------------------------------------------------------
Engine.mapLayers = Engine.mapLayers or {}
function Engine:AddMapLayer(def)
    if type(def) ~= "table" or not def.id or type(def.show) ~= "function" then return false end
    for i, old in ipairs(self.mapLayers) do
        if old.id == def.id then table.remove(self.mapLayers, i); break end
    end
    self.mapLayers[#self.mapLayers + 1] = def
    return true
end

function Engine:RefreshWorldMapPins()
    for _, layer in ipairs(self.mapLayers) do
        if layer.hide then
            local ok, err = pcall(layer.hide)
            if not ok then self:ReportError("map layer " .. tostring(layer.id), err) end
        end
    end
    MP:HideAll()

    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        return
    end

    local parent = EnsureOverlay()
    if not parent then return end

    local viewedMapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not viewedMapId then return end

    local width = parent:GetWidth()
    local height = parent:GetHeight()
    if not width or width <= 0 or not height or height <= 0 then return end

    for _, layer in ipairs(self.mapLayers) do
        local ok, err = pcall(layer.show, parent, viewedMapId, width, height)
        if not ok then self:ReportError("map layer " .. tostring(layer.id), err) end
    end
    MP:Draw(parent, viewedMapId, width, height)
end

-- Zooming re-groups the marks and keeps every map mark's size on screen:
-- all the map layers are drawn again, once per real change of scale.
MP.OTHER_MAPS = { { "Places", "RefreshMap" }, { "MapSecrets", "RefreshMap" }, { "BoatClock", "Refresh" }, { "Guidance", "RefreshMap" } }
function MP:OnZoom()
    if not (WorldMapFrame and P(WorldMapFrame:IsShown()) == true) or not overlayFrame then return end
    local scale = self.Zoom()
    if self.lastScale and math.abs(scale - self.lastScale) < 0.005 then return end
    self.lastScale = scale
    Engine:RefreshWorldMapPins()
    for _, o in ipairs(self.OTHER_MAPS) do
        local mod = Engine[o[1]]
        if mod and mod[o[2]] then
            local ok, err = pcall(mod[o[2]], mod)
            if not ok then Engine:ReportError("map zoom " .. o[1], err) end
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
    if WorldMapFrame.OnCanvasScaleChanged and hooksecurefunc then
        hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() MP:OnZoom() end)
    end
end

Engine:RegisterCallback("STEP_CHANGED", function()
    Engine:RefreshWorldMapPins()
end)
