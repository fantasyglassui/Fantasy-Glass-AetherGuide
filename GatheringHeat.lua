-- AetherGuide/GatheringHeat.lua
-- Gathering heat maps (roadmap, 4.0): every herb and ore node you gather is
-- noted where you stood (account-wide, in squares of 2% of the map), so the
-- world map can mark where nodes turn up most, from your own gathering:
-- small round dots (10.0) that keep their size on screen at any zoom,
-- bigger and brighter where nodes turned up more often.
-- /ag nodes lists the busiest spots in the zone you're in; the map shading
-- is a setting. Node names come from the Professions pack when it's loaded;
-- the game's own Mining and Herb Gathering casts count either way.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local PD = Engine.ProfData
if not PD then return end
local call = PD.call

local GH = {}
Engine.GatheringHeat = GH

GH.CELL = 2          -- percent of the map per square
GH.MAX_SQUARES = 400 -- per map, to keep the saved file small

Engine:RegisterSetting({
    key = "gatherHeatMap", section = "professions", default = true,
    label = "Gathering heat map",
    tooltip = "Small dots on the world map where you've gathered herbs and ore most often.",
})

local function Store()
    if not AetherGuideDB then return {} end
    AetherGuideDB.gatherHeat = AetherGuideDB.gatherHeat or {}
    return AetherGuideDB.gatherHeat
end

function GH.Cell(x, y)
    local c = GH.CELL
    return math.floor(x * 100 / c) .. ":" .. math.floor(y * 100 / c)
end

-- Note one gather: store[map][cell] = { n = count, k = { [node] = count } }.
function GH.Add(store, map, x, y, node)
    if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return false end
    if x < 0 or x > 1 or y < 0 or y > 1 then return false end
    store[map] = store[map] or {}
    local m, key = store[map], GH.Cell(x, y)
    if not m[key] then
        local n = 0
        for _ in pairs(m) do n = n + 1 end
        if n >= GH.MAX_SQUARES then return false end
        m[key] = { n = 0, k = {} }
    end
    m[key].n = m[key].n + 1
    if node then m[key].k[node] = (m[key].k[node] or 0) + 1 end
    return true
end

-- How sure a square is (5.0 #62): seen once is a guess, a few times likely,
-- many times sure. Pure.
GH.SURE_AT, GH.LIKELY_AT = 5, 2
function GH.Sureness(n)
    n = tonumber(n) or 0
    if n >= GH.SURE_AT then return "sure" end
    if n >= GH.LIKELY_AT then return "likely" end
    return "once"
end
GH.SURE_TEXT = { sure = L["seen often"], likely = L["seen a few times"], once = L["seen once"] }

-- Busiest squares of a map: { {cell, n, x, y, top} } (x, y in percent, middle of the square).
function GH.Top(store, map, count)
    local out = {}
    for key, v in pairs(store[map] or {}) do
        local cx, cy = key:match("^(%d+):(%d+)$")
        local top, best = nil, 0
        for k, n in pairs(v.k or {}) do if n > best or (n == best and k < (top or k)) then top, best = k, n end end
        out[#out + 1] = { cell = key, n = v.n, x = (tonumber(cx) + 0.5) * GH.CELL, y = (tonumber(cy) + 0.5) * GH.CELL, top = top }
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.cell < b.cell end)
    while count and #out > count do table.remove(out) end
    return out
end

---------------------------------------------------------------------------
-- Noticing a gather
---------------------------------------------------------------------------
local function IsNode(name)
    if type(name) ~= "string" or name == "" then return false end
    if not PD.nodeSet then
        PD.nodeSet = {}
        for _, n in ipairs(PD.data.nodes or {}) do PD.nodeSet[n] = true end
    end
    return PD.nodeSet[name] == true
end

local function GatherSpell(spellId)
    if not GetSpellInfo then return false end
    local name = call(GetSpellInfo, spellId)
    if not name then return false end
    GH.spellNames = GH.spellNames or {}
    if not GH.spellNames.done then
        for _, id in ipairs({ 2575, 2366 }) do -- Mining, Herb Gathering
            local n = call(GetSpellInfo, id)
            if n then GH.spellNames[n] = true end
        end
        GH.spellNames.done = true
    end
    return GH.spellNames[name] == true
end

GH.pending = {}
function GH:Sent(target, guid, spellId)
    if IsNode(target) or GatherSpell(spellId) then
        self.pending[guid or "last"] = (type(target) == "string" and target ~= "") and target or true
    end
end

function GH:Done(guid)
    local target = self.pending[guid or "last"]
    self.pending[guid or "last"] = nil
    if target == nil then return false end
    local map, x, y
    if Engine.MyPins and Engine.MyPins.Here then map, x, y = Engine.MyPins:Here() end
    return GH.Add(Store(), map, x, y, type(target) == "string" and target ~= "" and target or nil)
end

---------------------------------------------------------------------------
-- The map
---------------------------------------------------------------------------
local overlay, squares, marks = nil, {}, {}
GH.dots = squares
function GH:Draw()
    for _, s in ipairs(squares) do s:Hide() end
    for _, m in ipairs(marks) do m:Hide() end
    if not (Engine:GetSetting("gatherHeatMap") and WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then return end
    local map = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local canvas = WorldMapFrame.ScrollContainer and (WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer)
    if not (map and canvas) then return end
    if not overlay then
        overlay = CreateFrame("Frame", "AetherGuideGatherHeat", canvas)
        overlay:SetAllPoints(canvas)
        overlay:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 5)
    end
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w <= 0 then return end
    local top = GH.Top(Store(), map, 150)
    local most = top[1] and top[1].n or 1
    -- Canvas units per screen pixel, so a dot is the same size at any zoom.
    local scale = 1
    if Engine.MapPins and Engine.MapPins.Zoom then scale = Engine.MapPins.Zoom() end
    GH.lastScale = scale
    for i, v in ipairs(top) do
        local s = squares[i]
        if not s then
            s = overlay:CreateTexture(nil, "ARTWORK")
            squares[i] = s
        end
        local share = v.n / most
        s:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\RoundFill")
        -- Spots seen once are fainter and grey: a guess, not a spot.
        if GH.Sureness(v.n) == "once" then s:SetVertexColor(0.6, 0.6, 0.6, 0.5)
        else s:SetVertexColor(1, 0.55, 0.1, 0.55 + 0.4 * share) end
        local px = GH.Sureness(v.n) == "once" and 4 or math.floor(5 + 3 * share + 0.5)
        s.dotSize = px
        s:SetSize(px / scale, px / scale)
        s:ClearAllPoints()
        s:SetPoint("CENTER", overlay, "TOPLEFT", v.x * w / 100, -v.y * h / 100)
        s:Show()
        -- Words beside colours (Accessibility.lua): + to +++ for how busy,
        -- ? for a square seen once, so the shading isn't the only sign.
        local A = Engine.Access
        if A and A.Marks and A:Marks() and i <= 40 and overlay.CreateFontString then
            local m = marks[i]
            if not m then
                m = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                if A.StyleText then A:StyleText(m) end
                marks[i] = m
            end
            m:SetText(GH.Sureness(v.n) == "once" and "?" or A.HeatMark(v.n, most))
            m:ClearAllPoints()
            m:SetPoint("CENTER", s, "CENTER", 0, 0)
            m:Show()
        end
    end
end

local refresh = Engine.RefreshWorldMapPins
if refresh then
    function Engine:RefreshWorldMapPins(...)
        refresh(self, ...)
        pcall(GH.Draw, GH)
    end
end

Engine:RegisterSlash("nodes", function()
    local say = function(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    local map = Engine.MyPins and Engine.MyPins.Here and Engine.MyPins:Here()
    if not map then return say(L["couldn't tell where you are."]) end
    local top = GH.Top(Store(), map, 8)
    if #top == 0 then return say(L["no herbs or ore gathered in this zone yet. Every node you gather is noted."]) end
    say(L["where you've gathered most in this zone:"])
    for _, v in ipairs(top) do
        AetherGuide.Out(("  %.0f, %.0f: %d (%s), %s"):format(v.x, v.y, v.n, v.top or "?", GH.SURE_TEXT[GH.Sureness(v.n)]))
    end
end, L["where you've gathered herbs and ore most in this zone (the world map shades it too)"])

local events = AetherGuide:EventFrame("GatheringHeat")
AetherGuide.SafeRegisterUnit(events, "UNIT_SPELLCAST_SENT", "player")
AetherGuide.SafeRegisterUnit(events, "UNIT_SPELLCAST_SUCCEEDED", "player")
AetherGuide.SafeRegisterUnit(events, "UNIT_SPELLCAST_FAILED", "player")
AetherGuide.SafeRegisterUnit(events, "UNIT_SPELLCAST_INTERRUPTED", "player")
events:SetScript("OnEvent", Engine:Guard("gatherheat", function(_, event, unit, a, b, c)
    if unit ~= "player" then return end
    local P = Engine.Plain or function(v) return v end
    if event == "UNIT_SPELLCAST_SENT" then
        GH:Sent(P(a), P(b), P(c))       -- target, castGUID, spellID
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        GH:Done(P(a))                   -- castGUID
    else
        GH.pending[P(a) or "last"] = nil
    end
end))

-- The heat map as a table (9266): the busiest squares where you are, with
-- how often and how sure. /ag see chart gathering.
if Engine.Access and Engine.Access.RegisterChart then
    Engine.Access:RegisterChart("gathering", { label = "Gathering heat map", data = function()
        local map = Engine.MyPins and Engine.MyPins.Here and Engine.MyPins:Here()
        if not map then return nil, nil, L["couldn't tell where you are."] end
        local rows = {}
        for _, v in ipairs(GH.Top(Store(), map, 10)) do
            rows[#rows + 1] = { ("%.0f, %.0f"):format(v.x, v.y), tostring(v.n), v.top or "?", GH.SURE_TEXT[GH.Sureness(v.n)] }
        end
        return { { label = L["Spot"] }, { label = L["Times"], right = true }, { label = L["Most often"] }, { label = L["How sure"] } }, rows,
            #rows == 0 and L["no herbs or ore gathered in this zone yet. Every node you gather is noted."] or nil
    end })
end
