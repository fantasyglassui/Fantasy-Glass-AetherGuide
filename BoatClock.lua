-- AetherGuide/BoatClock.lua
-- Boat timetable on the map (4.5): on the world map, a small clock sits on
-- each boat and zeppelin dock whose sailings AetherGuide has learned
-- (BoatTimes.lua), with the minutes to the next departure. Hover it for the
-- full line. Docks with nothing learned yet show nothing: there's no
-- built-in timetable.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BC = {}
Engine.BoatClock = BC

BC.CLOCK_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
BC.SIZE = 16

Engine:RegisterSetting({
    key = "boatClockMap", section = "map", default = true,
    label = "Boat times on the map",
    tooltip = "On the world map, a small clock on each boat and zeppelin dock with the time to the next departure, once AetherGuide has learned it.",
    onChange = function() if Engine.BoatClock then Engine.BoatClock:Refresh() end end,
})

-- Clocks for one map: { { dock, x, y, wait } ... }, docks at the same spot stacked. Pure apart from BoatTimes.
function BC.PinsFor(mapId, now)
    local BT, ships = Engine.BoatTimes, Engine.Travel and Engine.Travel.SHIPS
    local out = {}
    if not (BT and ships and mapId) then return out end
    for i, s in ipairs(ships) do
        for _, side in ipairs({ "a", "b" }) do
            local p = s[side]
            if p.map == mapId then
                local dock = BT:Dock(i .. side)
                local wait = dock and BT:Next(dock.key, now)
                if wait then
                    local stack = 0
                    for _, o in ipairs(out) do
                        if math.abs(o.mx - p.x) < 0.01 and math.abs(o.my - p.y) < 0.01 then stack = stack + 1 end
                    end
                    out[#out + 1] = { dock = dock, mx = p.x, my = p.y, x = p.x, y = p.y, stack = stack, wait = wait }
                end
            end
        end
    end
    return out
end

-- "5m", "under 1m". Pure.
function BC.Short(wait)
    if wait < 60 then return L["<1m"] end
    return (L["%dm"]):format(math.floor(wait / 60 + 0.5))
end

local overlay, pins = nil, {}
local function Overlay()
    if overlay then return overlay end
    if not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return nil end
    local canvas = WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
    overlay = CreateFrame("Frame", nil, canvas)
    overlay:SetAllPoints(canvas)
    if overlay.SetFrameStrata then overlay:SetFrameStrata("HIGH") end
    overlay:SetFrameLevel((canvas:GetFrameLevel() or 1) + 12)
    return overlay
end

local function Pin(i, parent)
    if pins[i] then return pins[i] end
    local p = CreateFrame("Button", nil, parent)
    p:SetSize(BC.SIZE, BC.SIZE)
    local icon = p:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(p)
    icon:SetTexture(BC.CLOCK_ICON)
    p.icon = icon
    local text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", p, "RIGHT", 2, 0)
    p.label = text
    p:SetScript("OnEnter", function(self)
        if not (self.data and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Engine.BoatTimes:Line(self.data.dock) or self.data.dock.name, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    pins[i] = p
    return p
end
BC.pins = pins

function BC:Refresh()
    for _, p in ipairs(pins) do p:Hide() end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) or Engine:GetSetting("boatClockMap") == false then return end
    local parent = Overlay()
    if not parent then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local mapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    for i, c in ipairs(BC.PinsFor(mapId)) do
        local p = Pin(i, parent)
        p.data = c
        p:ClearAllPoints()
        local ms = AetherGuide.MapMarkScale and AetherGuide.MapMarkScale() or 1
        p:SetScale(ms)
        p:SetPoint("CENTER", parent, "TOPLEFT", c.x * w / ms, -c.y * h / ms - c.stack * (BC.SIZE + 2))
        p.label:SetText(BC.Short(c.wait))
        p:Show()
    end
end

local hooked = false
function BC:Hook()
    if hooked or not (WorldMapFrame and WorldMapFrame.HookScript) then return end
    hooked = true
    WorldMapFrame:HookScript("OnShow", function() BC:Refresh() end)
    if WorldMapFrame.SetMapID and hooksecurefunc then hooksecurefunc(WorldMapFrame, "SetMapID", function() BC:Refresh() end) end
end
BC:Hook()

-- While the map is open, keep the minutes current.
Engine:RegisterNavigationTask("boatClockMap", 5, function()
    return Engine:GetSetting("boatClockMap") ~= false and WorldMapFrame ~= nil and WorldMapFrame:IsShown()
end, function() BC:Hook(); BC:Refresh() end)
