-- AetherGuide/Guidance.lua
-- Shared bits for the in-play guidance features (4.0): the guidance data
-- (AetherGuide_Guidance, built from QuestieDB by tools/guidance_data.py and
-- loaded the first time it's needed), what the add-on has learned in game
-- (saved per account in AetherGuideDB.guidance), distances on a map, compass
-- words, money text and a world map layer the features can draw marks on.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local G = {}
Engine.Guidance = G

-- The data module. nil until it can load (not in combat).
function G:Data()
    local d = Engine.GuidanceData
    if d and d.zoneLevels then return d end
    if Engine.ReferenceWorld then Engine.ReferenceWorld:Load("AetherGuide_Guidance") end
    d = Engine.GuidanceData
    return d and d.zoneLevels and d or nil
end

-- What's been learned in game, by kind (account wide: every character helps).
function G:Learned(kind)
    if not AetherGuideDB then return {} end
    AetherGuideDB.guidance = AetherGuideDB.guidance or {}
    local t = AetherGuideDB.guidance[kind]
    if type(t) ~= "table" then t = {}; AetherGuideDB.guidance[kind] = t end
    return t
end

function G.Now() return GetTime and GetTime() or 0 end
-- Seconds on the realm's clock: the same for every character, kept between sessions.
function G.ServerTime()
    local t = GetServerTime and GetServerTime()
    if type(t) ~= "number" then t = time and time() or 0 end
    return t
end

function G.Say(msg)
    if print then print(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end
end

-- A point on a map (0-1) in world yards: { cont, x, y } or nil.
function G.World(mapId, nx, ny)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and mapId and nx and ny) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapId, CreateVector2D and CreateVector2D(nx, ny) or { x = nx, y = ny })
    if not ok or not cont or not pos then return nil end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return { cont = cont, x = x, y = y }
end

-- Yards between two world points, or nil on different continents.
function G.Yards(a, b)
    if not a or not b or a.cont ~= b.cont then return nil end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- Where you are: world point and map point.
function G.Me()
    local cont, x, y = Engine:GetPlayerWorldPos()
    if cont == nil or x == nil then return nil end
    return { cont = cont, x = x, y = y }
end
function G.MyMapPoint()
    if Engine.ReferenceWorld then return Engine.ReferenceWorld:PlayerPoint() end
end

-- How many yards one map width and height are (for distances inside a map).
local sizes = {}
function G.MapYards(mapId)
    if sizes[mapId] then return sizes[mapId][1], sizes[mapId][2] end
    local a, b = G.World(mapId, 0, 0), G.World(mapId, 1, 1)
    if not a or not b then return nil end
    -- World x runs north-south and y east-west, so a map's width is the y span.
    local w, h = math.abs(b.y - a.y), math.abs(b.x - a.x)
    if w <= 0 then w = h end
    if h <= 0 then h = w end
    if w <= 0 then return nil end
    sizes[mapId] = { w, h }
    return sizes[mapId][1], sizes[mapId][2]
end

-- Compass word from map point a to map point b (map y grows southwards).
function G.Compass(ax, ay, bx, by)
    local DIRS = { L["east"], L["south-east"], L["south"], L["south-west"], L["west"], L["north-west"], L["north"], L["north-east"] }
    local dx, dy = bx - ax, by - ay
    if dx == 0 and dy == 0 then return nil end
    local angle = math.atan2(dy, dx) -- 0 = east, pi/2 = south
    local i = math.floor((angle / (2 * math.pi) * 8) + 0.5) % 8
    return DIRS[i + 1]
end

-- "1g 20s 5c".
function G.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- "4 min", "45 sec".
function G.Duration(seconds)
    seconds = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
    if seconds < 90 then return L["%d sec"]:format(seconds) end
    return L["%d min"]:format(math.floor(seconds / 60 + 0.5))
end

-- The NPC id in a creature's GUID ("Creature-0-1-2-3-npcId-spawn").
function G.NpcId(guid)
    guid = Engine.Plain(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

-- Where a step is, as a key that's the same in every route ("1429:48.9:41.6").
function G.SpotKey(step)
    local map, nx, ny = Engine:GetStepPoint(step)
    if not map then return nil end
    return ("%d:%.1f:%.1f"):format(map, nx * 100, ny * 100)
end

function G.InCombat() return InCombatLockdown and InCombatLockdown() or false end

---------------------------------------------------------------------------
-- A world map layer. Features register a function that gives marks for the
-- map on show: { x, y (0-1), text, r, g, b, tip, size }. Plain textures and
-- text on our own frame over the map canvas: nothing secure.
---------------------------------------------------------------------------
G.layers = {}
function G:RegisterMapLayer(id, fn) self.layers[#self.layers + 1] = { id = id, fn = fn } end

local overlay, marks = nil, {}
local function Overlay()
    if overlay or not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return overlay end
    local canvas = WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
    overlay = CreateFrame("Frame", nil, canvas)
    overlay:SetAllPoints(canvas)
    overlay:SetFrameStrata("HIGH")
    overlay:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 8)
    return overlay
end

local function Mark(i, parent)
    local m = marks[i]
    if m then return m end
    m = CreateFrame("Frame", nil, parent)
    m:SetSize(8, 8)
    m.dot = m:CreateTexture(nil, "OVERLAY")
    m.dot:SetAllPoints()
    m.dot:SetTexture("Interface\\Buttons\\WHITE8x8")
    m.text = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.text:SetPoint("CENTER", 0, 0)
    m:EnableMouse(true)
    m:SetScript("OnEnter", function(self)
        if not self.tip or not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    marks[i] = m
    return m
end

function G:RefreshMap()
    for _, m in ipairs(marks) do m:Hide() end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
    local parent = Overlay()
    local mapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not parent or not mapId then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local n = 0
    for _, layer in ipairs(self.layers) do
        local ok, list = pcall(layer.fn, mapId)
        if not ok then Engine:ReportError("map " .. layer.id, list)
        elseif type(list) == "table" then
            for _, p in ipairs(list) do
                if n >= 400 then break end
                n = n + 1
                local m = Mark(n, parent)
                local size = p.size or 8
                m:ClearAllPoints()
                m:SetPoint("CENTER", parent, "TOPLEFT", p.x * w, -p.y * h)
                m.tip = p.tip
                if p.text then
                    m:SetSize(120, 16)
                    m.dot:Hide()
                    m.text:SetText(p.text)
                    m.text:SetTextColor(p.r or 1, p.g or 1, p.b or 1)
                    m.text:Show()
                    m:EnableMouse(p.tip ~= nil)
                else
                    m:SetSize(size, size)
                    m.text:Hide()
                    m.dot:SetVertexColor(p.r or 1, p.g or 1, p.b or 1, p.a or 0.9)
                    m.dot:Show()
                    m:EnableMouse(p.tip ~= nil)
                end
                m:Show()
            end
        end
    end
end

local hooked = false
local function HookMap()
    if hooked or not WorldMapFrame then return end
    hooked = true
    WorldMapFrame:HookScript("OnShow", function() G:RefreshMap() end)
    if hooksecurefunc and WorldMapFrame.SetMapID then
        hooksecurefunc(WorldMapFrame, "SetMapID", function() G:RefreshMap() end)
    end
end
HookMap()
Engine:RegisterCallback("ENGINE_READY", HookMap)
Engine:RegisterCallback("STEP_CHANGED", function() G:RefreshMap() end)
