-- AetherGuide/MapPins.lua
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local mapPins = {}
local overlayFrame = nil
local servicePins = {}

local ACTION_TINTS = Engine.Palette.actionRGB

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
    Engine:Tint(inner, "SetColorTexture", "pinInterior", 0.90)

    local num = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    num:SetPoint("CENTER", 0, 0)
    pin.num = num

    pin:SetScript("OnEnter", function(self)
        if not self.stepData then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine((AetherGuide:ThemeText("|cff66d9ff%s|r")):format(L["Step %d [%s]"]:format(self.stepIdx, self.stepData.action or "STEP")))
        local note = Engine.GetStepNote and Engine:GetStepNote(self.stepData, Engine:GetActiveGuide(), self.stepIdx) or self.stepData.note
        if note then
            GameTooltip:AddLine(note, 0.92, 0.95, 1.0, true)
        end
        GameTooltip:AddLine(L["Click to jump to this step"], 0.6, 0.9, 0.7)
        if Engine.AddStepTooltip then Engine:AddStepTooltip(GameTooltip, self.stepData) end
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

local serviceLabels={vendor="V",trainer="T",flight="F",inn="I"}
local function ShowServices(parent,mid,width,height)
    if not Engine.ReferenceWorld or not Engine:GetSetting("referenceServicePins") then return end
    local side=UnitFactionGroup and UnitFactionGroup("player") or "Both"
    local list=Engine.ReferenceWorld:Services(mid,nil,side)
    -- Nearest to player first on current map; otherwise deterministic source order.
    local pm,x,y=Engine.ReferenceWorld:PlayerPoint()
    if pm==mid then table.sort(list,function(a,b)return (a[5]/100-x)^2+(a[6]/100-y)^2<(b[5]/100-x)^2+(b[6]/100-y)^2 end) end
    for i=1,math.min(#list,60) do
        local data=list[i];local pin=servicePins[i]
        if not pin then
            pin=CreateFrame("Button",nil,parent);pin:SetSize(13,13)
            local bg=pin:CreateTexture(nil,"BACKGROUND");bg:SetAllPoints();bg:SetColorTexture(.15,.38,.45,.95)
            local txt=pin:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall");txt:SetPoint("CENTER");pin.txt=txt
            pin:SetScript("OnEnter",function(self)if not self.data then return end;GameTooltip:SetOwner(self,"ANCHOR_RIGHT");GameTooltip:AddLine(self.data[2]);GameTooltip:AddLine(self.data[3]..(" %.2f, %.2f"):format(self.data[5],self.data[6]));GameTooltip:AddLine(L["Reference location; verify service and access."],1,.8,.4,true);GameTooltip:Show()end)
            pin:SetScript("OnLeave",function()GameTooltip:Hide()end);servicePins[i]=pin
        end
        pin.data=data;pin.txt:SetText(serviceLabels[data[3]] or "?");pin:ClearAllPoints();pin:SetPoint("CENTER",parent,"TOPLEFT",data[5]*width/100,-data[6]*height/100);pin:Show()
    end
end
-- Other layers on the world map (7.0: the quest objective heatmap,
-- QuestHeat.lua): def = { id, show(parent, mapId, width, height), hide() }.
-- They're drawn with the pins, under them, each time the pins are.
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
    for _,pin in ipairs(servicePins) do pin:Hide() end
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
    if not viewedMapId then return end

    local width = parent:GetWidth()
    local height = parent:GetHeight()
    if not width or width <= 0 or not height or height <= 0 then return end

    ShowServices(parent,viewedMapId,width,height)
    for _, layer in ipairs(self.mapLayers) do
        local ok, err = pcall(layer.show, parent, viewedMapId, width, height)
        if not ok then self:ReportError("map layer " .. tostring(layer.id), err) end
    end
    if not guide then return end
    local used = 0
    -- Only steps from the current one on are pinned, so start there.
    -- ShouldHideMapPin (OtherAddons.lua) leaves out pins another quest add-on already shows.
    local hide = self.ShouldHideMapPin
    for idx = math.max(1, activeIdx or 1), #guide.steps do
        local step = guide.steps[idx]
        local map, nx, ny = self:GetStepPoint(step)
        if map == viewedMapId and nx and ny and self:IsStepApplicable(step)
            and not self:IsStepSkipped(guide.id, idx) and not (hide and hide(self, step, idx, activeIdx)) then
            used = used + 1
            local pin = AcquirePin(used, parent)

            pin:ClearAllPoints()
            pin:SetPoint("CENTER", parent, "TOPLEFT", nx * width, -ny * height)
            pin.stepIdx = idx
            pin.stepData = step
            pin.num:SetText(tostring(idx))

            local tint = ACTION_TINTS[step.action] or Engine.Palette.rgb.border
            if idx == activeIdx then
                pin:SetSize(20, 20)
                Engine:Tint(pin.ring, "SetColorTexture", "white", 1.0)
            else
                pin:SetSize(15, 15)
                pin.ring:SetColorTexture(tint[1], tint[2], tint[3], 0.85)
            end
            if self.Access and self.Access.StylePin then
                local ok, err = pcall(self.Access.StylePin, self.Access, pin, idx == activeIdx)
                if not ok then self:ReportError("map pins", err) end
            end
            pin:Show()
            if used>=100 then break end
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
