local E = AetherGuide
local L = E.L
local view, canvas, heading, caption
local previous, following, currentRoute, currentIndex
local lines, markers = {}, {}
local mapWidth, mapHeight = 552, 368
local unpack = unpack or table.unpack
local colors = { main = {0.32, 0.80, 0.96}, side = {0.80, 0.64, 0.32} }
local markColors = { boss = {1, 0.82, 0}, down = {0.4, 1, 0.6}, wish = {1, 0.6, 0.1}, rare = {0.8, 0.6, 1},
    optional = {0.75, 0.75, 0.75}, quest = {1, 1, 0.4} }
local currentFloor, you

-- A small "You" marker at your spot on the open floor (hidden when you're not on it).
local function placeYou()
    if not canvas then return end
    if not you then
        you = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        you:SetText(L["You"])
        you:SetTextColor(0.4, 1, 1)
    end
    local pos
    if currentFloor and C_Map and C_Map.GetPlayerMapPosition then
        local ok, p = pcall(C_Map.GetPlayerMapPosition, currentFloor.id, "player")
        if ok then pos = p end
    end
    local x, y
    if pos and pos.GetXY then x, y = pos:GetXY() elseif type(pos) == "table" then x, y = pos.x, pos.y end
    x, y = tonumber(E.Plain(x)), tonumber(E.Plain(y))
    if x and y and x > 0 and y > 0 then
        you:ClearAllPoints()
        you:SetPoint("CENTER", canvas, "TOPLEFT", x * mapWidth, -y * mapHeight)
        you:Show()
    else
        you:Hide()
    end
end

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
        GameTooltip:SetText(self.tip or (self.label:GetText() .. ". " .. tostring(self.stop and self.stop[1] or "")))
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
    if E.DungeonAtlas then key = key .. " " .. L["Green: boss down. Gold number: a wishlist drop. Q: quest spot."] end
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
    -- The atlas (DungeonAtlas.lua) adds what's down, wishlist drops and quest spots.
    local marks = E.DungeonAtlas and E.DungeonAtlas.MarksFor and E.DungeonAtlas:MarksFor(route, floor)
    if not marks then
        marks = {}
        for i, stop in ipairs(floor.stops) do marks[i] = { label = tostring(i), name = stop[1], x = stop[3], y = stop[4] } end
    end
    for i, mark in ipairs(marks) do
        local m = getMarker(i)
        m.stop = { mark.name }
        m.label:SetText(mark.label)
        local tip = mark.label .. ". " .. tostring(mark.name)
        if mark.down then tip = tip .. " " .. L["(down)"] end
        if (mark.wish or 0) > 0 then tip = tip .. " " .. (L["(%d on your wishlist)"]):format(mark.wish) end
        m.tip = tip
        local c = markColors[(mark.down and "down") or ((mark.wish or 0) > 0 and "wish") or mark.kind] or markColors.boss
        m.label:SetTextColor(c[1], c[2], c[3])
        m:ClearAllPoints()
        m:SetPoint("CENTER", canvas, "TOPLEFT", mark.x*mapWidth/1000, -mark.y*mapHeight/1000)
        m:Show()
    end
    for i = #marks+1, #markers do markers[i]:Hide() end
    currentFloor = floor
    placeYou()
    view:Show()
    view:Raise()
end

-- Where you are on the open floor, and the floor you walk onto.
local lastMap
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("dungeonFloorYou", 1, function() return view ~= nil and view:IsShown() end, function()
        local map = C_Map and C_Map.GetBestMapForUnit and tonumber(E.Plain(C_Map.GetBestMapForUnit("player")))
        if map and map ~= lastMap and currentRoute then
            lastMap = map
            for _, f in ipairs(currentRoute.floors or {}) do
                if tonumber(f.id) == map and f ~= currentFloor then E:OpenDungeonFloor(currentRoute, f); return end
            end
        end
        placeYou()
    end)
end

function E:AddDungeonFloorRows(rows, guide)
    for _, route in ipairs((self.DungeonFloors or {})[guide.instanceId] or {}) do
        rows[#rows+1] = {text = route.approximate and (route.name .. " " .. L["(approximate route)"]) or route.name}
        for _, floor in ipairs(route.floors) do
            local selectedRoute, selectedFloor = route, floor
            local label = L["Open floor diagram: %s"]:format(floor.name)
            rows[#rows+1] = {text = label, onClick = function() E:OpenDungeonFloor(selectedRoute, selectedFloor) end}
        end
    end
    -- 9.0 (9046): floors with no drawn path say so; none is guessed.
    local DA = self.DungeonAtlas
    if DA and DA.FloorCoverage then
        for _, f in ipairs(DA.FloorCoverage(guide, (self.DungeonFloors or {})[guide.instanceId])) do
            if f.state == "unknown" then
                local info = not f.name and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(f.map)
                local name = f.name or (info and self.Plain(info.name)) or ("#" .. tostring(f.map))
                rows[#rows+1] = {text = L["%s: no path known for this floor yet"]:format(tostring(name))}
            end
        end
    end
end
