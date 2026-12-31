-- AetherGuide/MapSecrets.lua
-- World map secrets (4.5): hidden spots a pack knows about (a grave with a
-- secret item, a key and the chest it opens, a hidden path, a spot where an
-- unexplained trigger fires) shown as pins on the world map, with the pack's
-- note on each. A pack gives them with
--   AetherGuide:RegisterMapSecrets({ [uiMapID] = { { x, y, name, note }, ... } })
-- in a file of a pack whose .toc says ## X-AetherGuide-Places: 1 (loaded on
-- demand by Places.lua the first time the map needs it).
-- /ag secrets lists the ones in your zone.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MS = {}
Engine.MapSecrets = MS
MS.spots = {}   -- [uiMapID] = { { x, y, name, note }, ... } (x, y in 0-100)

Engine:RegisterSetting({
    key = "mapSecrets", section = "map",
    label = "Show world secrets on the map",
    tooltip = "Marks hidden spots on the world map: secret items, hidden paths and the like. Needs a pack with secrets, such as Explorer and achievements.",
    default = true,
    onChange = function() MS:RefreshMap() end,
})

local function Say(msg)
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

function AetherGuide:RegisterMapSecrets(t)
    if type(t) ~= "table" then return false end
    for mapId, list in pairs(t) do
        if type(mapId) == "number" and type(list) == "table" then
            local out = {}
            for _, s in ipairs(list) do
                local x, y = type(s) == "table" and tonumber(s.x), type(s) == "table" and tonumber(s.y)
                if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 and type(s.name) == "string" then
                    out[#out + 1] = { x = x, y = y, name = s.name, note = type(s.note) == "string" and s.note or nil }
                end
            end
            MS.spots[mapId] = #out > 0 and out or nil
        end
    end
    return true
end

function MS:EnsureData()
    if Engine.Places and Engine.Places.EnsureData then Engine.Places:EnsureData() end
end

function MS:For(mapId)
    if Engine:GetSetting("mapSecrets")==false then return {} end
    return (mapId and self.spots[mapId]) or {}
end

-- The zone you're in, walking up from a cave or city district to a map with secrets.
function MS:CurrentZone()
    local mapId = C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player"))
    local guard = 0
    while mapId and not self.spots[mapId] and guard < 4 do
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
        mapId = info and info.parentMapID ~= 0 and info.parentMapID or nil
        guard = guard + 1
    end
    return mapId
end

function MS:ZoneCount()
    local n = 0
    for _ in pairs(self.spots) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- World map pins
---------------------------------------------------------------------------
local pins, layer = {}, nil

local function Layer()
    if layer or not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return layer end
    local canvas = WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
    layer = CreateFrame("Frame", nil, canvas)
    layer:SetAllPoints(canvas)
    layer:SetFrameStrata("HIGH")
    layer:SetFrameLevel(canvas:GetFrameLevel() + 10)
    return layer
end

local function Pin(i, parent)
    if pins[i] then return pins[i] end
    local p = CreateFrame("Frame", nil, parent)
    p:SetSize(16, 16)
    p:EnableMouse(true)
    if Engine.RoundGlass then pcall(Engine.RoundGlass, p, "pill") end
    local dot = p:CreateTexture(nil, "ARTWORK")
    dot:SetPoint("TOPLEFT", 4, -4)
    dot:SetPoint("BOTTOMRIGHT", -4, 4)
    Engine:Tint(dot, "SetColorTexture", "navigation", 0.95)
    p.dot = dot
    p:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.secret and self.secret.name or L["World secret"], 0.4, 0.88, 1, 1, true)
        if self.secret and self.secret.note then GameTooltip:AddLine(self.secret.note, 0.92, 0.95, 1, true) end
        GameTooltip:AddLine(L["World secret"], 0.7, 0.78, 0.9, true)
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pins[i] = p
    return p
end

function MS:HideMap()
    for _, p in ipairs(pins) do p:Hide() end
end

function MS:RefreshMap()
    self:HideMap()
    if not Engine:GetSetting("mapSecrets") then return 0 end
    if not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID) then return 0 end
    self:EnsureData()
    local list = self:For(WorldMapFrame:GetMapID())
    if #list == 0 then return 0 end
    local parent = Layer()
    if not parent then return 0 end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return 0 end
    for i, s in ipairs(list) do
        local p = Pin(i, parent)
        p:ClearAllPoints()
        local ms = AetherGuide.MapMarkScale and AetherGuide.MapMarkScale() or 1
        p:SetScale(ms)
        p:SetPoint("CENTER", parent, "TOPLEFT", s.x / 100 * w / ms, -s.y / 100 * h / ms)
        p.secret = s
        p:Show()
    end
    return #list
end

if WorldMapFrame and WorldMapFrame.HookScript then
    WorldMapFrame:HookScript("OnShow", Engine:Guard("map secrets", function() MS:RefreshMap() end))
    WorldMapFrame:HookScript("OnHide", Engine:Guard("map secrets", function() MS:HideMap() end))
    if WorldMapFrame.SetMapID and hooksecurefunc then
        hooksecurefunc(WorldMapFrame, "SetMapID", Engine:Guard("map secrets", function() MS:RefreshMap() end))
    end
end

---------------------------------------------------------------------------
-- /ag secrets
---------------------------------------------------------------------------
function MS:Lines(mapId)
    local out = {}
    for i, s in ipairs(self:For(mapId)) do
        out[#out + 1] = ("  %d. %s (%.1f, %.1f)%s"):format(i, s.name, s.x, s.y, s.note and (": " .. s.note) or "")
    end
    return out
end

Engine:RegisterSlash("secrets", function()
    MS:EnsureData()
    if MS:ZoneCount() == 0 then
        return Say(L["no world secrets known. They come with the Explorer and achievements pack."])
    end
    local lines = MS:Lines(MS:CurrentZone())
    if #lines == 0 then
        return Say((L["no world secrets known in this zone (%d zones have some: open the world map to see them)."]):format(MS:ZoneCount()))
    end
    Say(L["world secrets in this zone:"])
    for _, line in ipairs(lines) do AetherGuide.Out(line) end
end, L["list the hidden spots known in your zone (they're on the world map too)"])
