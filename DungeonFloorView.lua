local E = AetherGuide
local L = E.L
local view, canvas, heading, caption
local previous, following, currentRoute, currentIndex
local lines, markers = {}, {}
local mapWidth, mapHeight = 552, 368
local unpack = unpack or table.unpack
local colors = { main = {0.32, 0.80, 0.96}, side = {0.80, 0.64, 0.32} }

local function createWindow()
    view = CreateFrame("Frame", "AetherGuideDungeonFloorView", UIParent, "BackdropTemplate")
    view:SetSize(600, 512)
    view:SetPoint("CENTER")
    view:SetFrameStrata("DIALOG")
    view:SetClampedToScreen(true)
    view:SetMovable(true)
    view:EnableMouse(true)
    view:RegisterForDrag("LeftButton")
    view:SetScript("OnDragStart", view.StartMoving)
    view:SetScript("OnDragStop", view.StopMovingOrSizing)
    view:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14})
    view:SetBackdropColor(0.045, 0.06, 0.08, 0.98)
    CreateFrame("Button", nil, view, "UIPanelCloseButton"):SetPoint("TOPRIGHT", -2, -2)
    heading = view:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 18, -16)
    heading:SetPoint("TOPRIGHT", view, "TOPRIGHT", -40, -16)
    heading:SetJustifyH("LEFT")
    canvas = CreateFrame("Frame", nil, view)
    canvas:SetSize(mapWidth, mapHeight)
    canvas:SetPoint("CENTER", 0, 12)
    caption = view:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetPoint("BOTTOMLEFT", 18, 12)
    caption:SetPoint("BOTTOMRIGHT", -18, 12)
    caption:SetJustifyH("LEFT")
    previous = CreateFrame("Button", nil, view, "UIPanelButtonTemplate")
    following = CreateFrame("Button", nil, view, "UIPanelButtonTemplate")
    previous:SetSize(144,22)
    following:SetSize(144,22)
    previous:SetPoint("BOTTOMLEFT",18,36)
    following:SetPoint("BOTTOMRIGHT",-18,36)
    previous:SetText(L["Previous floor"])
    following:SetText(L["Next floor"])
    local function move(delta)
        local floor = currentIndex and currentRoute.floors[currentIndex+delta]
        if floor then E:OpenDungeonFloor(currentRoute,floor) end
    end
    previous:SetScript("OnClick",function() move(-1) end)
    following:SetScript("OnClick",function() move(1) end)
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideDungeonFloorView") end
end

local function getMarker(index)
    local m = markers[index]
    if m then return m end
    m = CreateFrame("Button", nil, canvas)
    m:SetSize(19, 17)
    local bg = m:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.08, 0.11, 0.95)
    m.label = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.label:SetPoint("CENTER")
    m:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label:GetText() .. ". " .. self.stop[1])
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() GameTooltip:Hide() end)
    markers[index] = m
    return m
end

function E:OpenDungeonFloor(route, floor)
    if not view then createWindow() end
    currentRoute, currentIndex = route, nil
    for i, candidate in ipairs(route.floors or {}) do
        if candidate == floor then currentIndex = i; break end
    end
    local title = route.name .. " / " .. floor.name
    if currentIndex and #route.floors > 1 then
        title = ("%s (%d/%d)"):format(title, currentIndex, #route.floors)
        previous:SetEnabled(currentIndex > 1)
        following:SetEnabled(currentIndex < #route.floors)
        previous:Show()
        following:Show()
    else
        previous:Hide()
        following:Hide()
    end
    heading:SetText(title)
    local key = L["Blue: main path. Gold: side path. Hover a number for its stop."]
    caption:SetText(route.approximate and (key .. " " .. L["Approximate route."]) or key)
    local count = 0
    for _, path in ipairs(floor.paths) do
        for i = 4, #path, 2 do
            count = count + 1
            local line = lines[count] or canvas:CreateLine(nil, "ARTWORK")
            lines[count] = line
            line:SetColorTexture(unpack(colors[path[1]] or colors.main))
            line:SetThickness(2)
            line:SetStartPoint("TOPLEFT", canvas, path[i-2]*mapWidth/1000, -path[i-1]*mapHeight/1000)
            line:SetEndPoint("TOPLEFT", canvas, path[i]*mapWidth/1000, -path[i+1]*mapHeight/1000)
            line:Show()
        end
    end
    for i = count+1, #lines do lines[i]:Hide() end
    for i, stop in ipairs(floor.stops) do
        local m = getMarker(i)
        m.stop = stop
        m.label:SetText(i)
        m:ClearAllPoints()
        m:SetPoint("CENTER", canvas, "TOPLEFT", stop[3]*mapWidth/1000, -stop[4]*mapHeight/1000)
        m:Show()
    end
    for i = #floor.stops+1, #markers do markers[i]:Hide() end
    view:Show()
    view:Raise()
end

function E:AddDungeonFloorRows(rows, guide)
    for _, route in ipairs((self.DungeonFloors or {})[guide.instanceId] or {}) do
        rows[#rows+1] = {text = route.name}
        for _, floor in ipairs(route.floors) do
            local selectedRoute, selectedFloor = route, floor
            local label = L["Open floor diagram: %s"]:format(floor.name)
            rows[#rows+1] = {text = label, onClick = function() E:OpenDungeonFloor(selectedRoute, selectedFloor) end}
        end
    end
end
