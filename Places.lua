-- AetherGuide/Places.lua
-- Places you haven't explored and a short note on each place (roadmap #189,
-- #190 and #148). Packs give the data: each zone's exploration areas with a
-- point inside each (AetherGuide:RegisterExplorationAreas) and a short
-- history note per zone (AetherGuide:RegisterPlaceNotes). The engine asks
-- the game which of those areas you've explored:
--   - the world map marks the areas of the zone you're looking at that you
--     haven't found yet;
--   - entering a zone for the first time on a character shows its note in
--     chat, and reads it aloud with the game's text-to-speech if you like.
-- /ag unexplored lists what's left in your zone; /ag lore shows the note again
-- (with the zone's whole story since 6.0: Lore.lua). /ag atlas (Atlas.lua)
-- shows every zone.
--
-- A pack with places says so in its .toc (## X-AetherGuide-Places: 1). Such
-- packs load on demand, so the engine loads them the first time it needs
-- the data (and only with one of these settings on).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Places = {}
Engine.Places = Places
Places.areas = {}   -- [uiMapID] = { { area, x, y, name }, ... } (x, y in 0-100)
Places.notes = {}   -- [uiMapID] = text

Engine:RegisterSetting({
    key = "mapUnexplored", section = "map",
    label = "Show unexplored areas on the map",
    tooltip = "Marks the areas of a zone you haven't discovered yet on the world map. Needs a pack with exploration data, such as Explorer and achievements.",
    default = true,
    onChange = function() Places:RefreshMap() end,
})
Engine:RegisterSetting({
    key = "placeNotes", section = "quests",
    label = "History notes for new places",
    tooltip = "The first time a character enters a zone, a short note on its story shows in chat. /ag lore shows it again.",
    default = true,
})
Engine:RegisterSetting({
    key = "narratePlaceNotes", section = "display",
    label = "Read history notes aloud",
    tooltip = "The game's text-to-speech reads each zone's history note when it shows. Uses the voice set in the game's Accessibility options.",
    default = false,
})

local function Say(msg)
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

---------------------------------------------------------------------------
-- Data from packs
---------------------------------------------------------------------------
function AetherGuide:RegisterExplorationAreas(mapId, list)
    if type(mapId) ~= "number" or type(list) ~= "table" then return false end
    local out = {}
    for _, a in ipairs(list) do
        if type(a) == "table" and tonumber(a.area) and tonumber(a.x) and tonumber(a.y) then
            out[#out + 1] = { area = tonumber(a.area), x = tonumber(a.x), y = tonumber(a.y), name = a.name }
        end
    end
    Places.areas[mapId] = out
    return true
end

function AetherGuide:RegisterPlaceNotes(t)
    if type(t) ~= "table" then return false end
    for mapId, text in pairs(t) do
        if type(mapId) == "number" and type(text) == "string" and text ~= "" then
            Places.notes[mapId] = text
        end
    end
    return true
end

-- Load the packs that carry places, once.
function Places:EnsureData()
    if self.loadTried then return end
    self.loadTried = true
    local A = C_AddOns
    if not (A and A.GetNumAddOns and A.GetAddOnInfo and A.GetAddOnMetadata and A.LoadAddOn) then return end
    for i = 1, A.GetNumAddOns() do
        local name = A.GetAddOnInfo(i)
        if name and A.GetAddOnMetadata(name, "X-AetherGuide-Places") == "1"
            and not (A.IsAddOnLoaded and A.IsAddOnLoaded(name)) then
            pcall(A.LoadAddOn, name)
        end
    end
end

---------------------------------------------------------------------------
-- What's explored
---------------------------------------------------------------------------
local function Vector(x, y)
    if CreateVector2D then return CreateVector2D(x, y) end
    return { x = x, y = y }
end

-- true / false, or nil when the game can't tell (no exploration API).
function Places:IsExplored(mapId, a)
    local api = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition
    if not api then return nil end
    local ok, ids = pcall(api, mapId, Vector(a.x / 100, a.y / 100))
    if not ok then return nil end
    if type(ids) == "table" then
        for _, id in ipairs(ids) do
            if Engine.Plain(id) == a.area then return true end
        end
    end
    return false
end

-- The areas of `mapId` not explored yet, and how many the zone has; nil
-- when there's no data for the zone or the game can't tell.
function Places:Unexplored(mapId)
    local list = mapId and self.areas[mapId]
    if not list or #list == 0 then return nil end
    local out = {}
    for _, a in ipairs(list) do
        local seen = self:IsExplored(mapId, a)
        if seen == nil then return nil end
        if not seen then out[#out + 1] = a end
    end
    return out, #list
end

---------------------------------------------------------------------------
-- World map markers
---------------------------------------------------------------------------
local pins, layer = {}, nil

local function Layer()
    if layer or not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return layer end
    local canvas = WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
    layer = CreateFrame("Frame", nil, canvas)
    layer:SetAllPoints(canvas)
    layer:SetFrameStrata("HIGH")
    layer:SetFrameLevel(canvas:GetFrameLevel() + 9)
    return layer
end

local function Pin(i, parent)
    if pins[i] then return pins[i] end
    local p = CreateFrame("Frame", nil, parent)
    p:SetSize(14, 14)
    p:EnableMouse(true)
    if Engine.RoundGlass then pcall(Engine.RoundGlass, p, "pill") end
    local dot = p:CreateTexture(nil, "ARTWORK")
    dot:SetPoint("TOPLEFT", 3, -3)
    dot:SetPoint("BOTTOMRIGHT", -3, 3)
    Engine:Tint(dot, "SetColorTexture", "marker", 0.85)
    p.dot = dot
    p:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.areaName or L["Unexplored area"], 1, 0.85, 0.4, 1, true)
        GameTooltip:AddLine(L["Not explored yet."], 0.92, 0.95, 1, true)
        if self.left then
            GameTooltip:AddLine(L["%d of %d areas in this zone left to find."]:format(self.left, self.total), 0.7, 0.78, 0.9, true)
        end
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pins[i] = p
    return p
end

function Places:HideMap()
    for _, p in ipairs(pins) do p:Hide() end
end

function Places:RefreshMap()
    self:HideMap()
    if not Engine:GetSetting("mapUnexplored") then return end
    if not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID) then return end
    self:EnsureData()
    local mapId = WorldMapFrame:GetMapID()
    local left, total = self:Unexplored(mapId)
    if not left or #left == 0 then return end
    local parent = Layer()
    if not parent then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    for i, a in ipairs(left) do
        local p = Pin(i, parent)
        p:ClearAllPoints()
        p:SetPoint("CENTER", parent, "TOPLEFT", a.x / 100 * w, -a.y / 100 * h)
        p.areaName, p.left, p.total = a.name, #left, total
        p:Show()
    end
end

if WorldMapFrame and WorldMapFrame.HookScript then
    WorldMapFrame:HookScript("OnShow", Engine:Guard("unexplored areas", function() Places:RefreshMap() end))
    WorldMapFrame:HookScript("OnHide", Engine:Guard("unexplored areas", function() Places:HideMap() end))
    if WorldMapFrame.SetMapID and hooksecurefunc then
        hooksecurefunc(WorldMapFrame, "SetMapID", Engine:Guard("unexplored areas", function() Places:RefreshMap() end))
    end
end

---------------------------------------------------------------------------
-- History notes
---------------------------------------------------------------------------
-- The zone you're in (a zone's own map, not a city district or cave level,
-- when the game says which is the zone).
function Places:CurrentZone()
    local mapId = C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player"))
    local guard = 0
    while mapId and not self.notes[mapId] and not self.areas[mapId] and guard < 4 do
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
        mapId = info and info.parentMapID ~= 0 and info.parentMapID or nil
        guard = guard + 1
    end
    return mapId
end

local function ZoneName(mapId)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    return info and info.name
end

function Places:ShowNote(mapId, speak)
    local text = mapId and self.notes[mapId]
    if not text then return false end
    local name = ZoneName(mapId)
    Say((name and ("|cffffd966" .. name .. ":|r ") or "") .. text)
    if speak and Engine.Speech and Engine.Speech.Say then
        Engine.Speech:Say(Engine.Speech.Plain(text))
    end
    return true
end

function Places:OnZone()
    if not Engine:GetSetting("placeNotes") then return end
    self:EnsureData()
    local mapId = self:CurrentZone()
    if not mapId or not self.notes[mapId] then return end
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return end
    cdb.placeNotesSeen = cdb.placeNotesSeen or {}
    if cdb.placeNotesSeen[mapId] then return end
    cdb.placeNotesSeen[mapId] = true
    self:ShowNote(mapId, Engine:GetSetting("narratePlaceNotes"))
end

local events = AetherGuide:EventFrame("Places")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("place notes", function() Places:OnZone() end))

Engine:RegisterSlash("lore", function(rest)
    -- The world lore encyclopedia (Lore.lua, 6.0) tells the zone's whole story.
    if Engine.Lore and Engine.Lore.Command then return Engine.Lore:Command(rest) end
    Places:EnsureData()
    if not Places:ShowNote(Places:CurrentZone(), Engine:GetSetting("narratePlaceNotes")) then
        Say(L["no history note for this place. Notes come with the Explorer and achievements pack."])
    end
end, L["the story of the zone you're in: its history, story chains and your quests (/ag lore all, chains, read)"])

Engine:RegisterSlash("unexplored", function()
    Places:EnsureData()
    local mapId = Places:CurrentZone()
    local left, total = Places:Unexplored(mapId)
    if not left then
        Say(L["no exploration data for this zone, or this game client can't tell what you've explored."])
    elseif #left == 0 then
        Say(L["you've explored every area of this zone."])
    else
        local names = {}
        for i, a in ipairs(left) do names[i] = a.name or tostring(a.area) end
        Say(L["%d of %d areas left to explore here: %s."]:format(#left, total, table.concat(names, ", ")))
        if Engine.Atlas then Say(L["/ag atlas next points the way round them; /ag atlas shows every zone."]) end
    end
end, "list the areas of your zone you haven't explored yet")
