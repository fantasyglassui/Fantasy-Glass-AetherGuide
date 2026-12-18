-- AetherGuide/ConceptAWindow.lua
-- Concept A: the window (ConceptA.lua has the overview). A header with the
-- art, an icon rail of eleven views, a bar of six profession views, and a
-- fixed pool of cards: paired workspaces on the home view, with one column
-- at narrow widths. One map is shared by the cards (it moves to the card that
-- shows it). Nothing here makes frames after the window is built.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Plain, Str, Finite, Clamp = U.Safe, U.Plain, U.Str, U.Finite, U.Clamp
local Panel, Text, Button, Tooltip, HideTooltip = U.Panel, U.Text, U.Button, U.Tooltip, U.HideTooltip
local Corners, FitLabel = U.Corners, U.FitLabel
local P = C.Palette

-- The window's size, rail width and card columns follow the layout
-- setting and the screen (C:ApplyLayout); these are the full-size values.
C.BASE_WIDTH, C.BASE_HEIGHT, C.BASE_RAIL = C.WIDTH, C.HEIGHT, 174
C.RAIL, C.columns = C.BASE_RAIL, 3
local GAP = 10
local MAX_CARDS, MAX_ROWS, MAX_ACTIONS = C.MAX_CARDS, C.MAX_ROWS, C.MAX_ACTIONS
local MAP_HEIGHT = 132

C.ICONS = { home = "INV_Misc_Book_09", guides = "INV_Misc_Book_11", routes = "INV_Misc_Map_01", quests = "INV_Misc_Note_01",
    director = "INV_Misc_Spyglass_02", dungeons = "INV_Sword_04", professions = "Trade_BlackSmithing",
    gold = "INV_Misc_Coin_01", collections = "Ability_Mount_RidingHorse", tools = "INV_Misc_Wrench_01", analytics = "INV_Misc_PocketWatch_01",
    settings = "INV_Misc_Gear_01" }
C.CARD_ICONS = { guide = "INV_Misc_Book_11", director = "INV_Misc_Spyglass_02", route = "INV_Misc_Map_01",
    quest = "INV_Misc_Note_01", profession = "Trade_BlackSmithing", risk = "Ability_Warrior_Revenge",
    collection = "Ability_Mount_RidingHorse", activity = "INV_Misc_PocketWatch_01", pinned = "INV_Misc_Key_03",
    materials = "INV_Misc_Bag_10", gathering = "Trade_Alchemy" }
local function IconPath(name) return "Interface\\Icons\\" .. (name or "INV_Misc_Book_09") end

-- The icon atlas: drawn icons in an 8 x 8 grid, in this order (the last
-- rows are free for more).
-- Blacksmithing shares the anvil. A key with no drawing, high contrast or
-- the art turned off gets the plain game icon instead.
C.ICON_KEYS = { "home", "guides", "routes", "quests", "director", "dungeons", "professions", "collections",
    "tools", "analytics", "settings", "risk", "star", "clock", "bag", "map",
    "Herbalism", "Alchemy", "Mining", "Skinning", "Enchanting", "Engineering", "Tailoring", "Cooking",
    "Fishing", "First Aid", "Jewelcrafting", "Inscription", "Leatherworking", "shield", "check", "search",
    "gold" }
C.ICON_INDEX = {}
for j, k in ipairs(C.ICON_KEYS) do C.ICON_INDEX[k] = j - 1 end
C.ICON_INDEX.Blacksmithing = C.ICON_INDEX.professions
-- A card's key (or icon) to its atlas drawing.
C.CARD_ICON_KEYS = { guide = "guides", director = "star", route = "map", quest = "quests", profession = "professions",
    risk = "risk", collection = "collections", activity = "clock", pinned = "check", materials = "bag", gathering = "map",
    gold = "gold", wallet = "gold", watch = "search", farming = "map", goal = "star", sell = "bag", ledger = "analytics" }

-- The atlas cell for a key: left, right, top, bottom (a little inside the
-- cell, so a neighbour never bleeds in), or nil.
function C.IconCoords(key)
    local ix = C.ICON_INDEX[key]
    if not ix then return nil end
    local x, y = ix % 8, math.floor(ix / 8)
    return (x + 0.015) / 8, (x + 0.985) / 8, (y + 0.015) / 8, (y + 0.985) / 8
end

function C:Icon(region, key, fallback)
    if not region then return end
    local l, r, t, b = C.IconCoords(key)
    if l and self:ArtOn() then
        region:SetTexture(C.ART_ICONS)
        region:SetTexCoord(l, r, t, b)
        region.conceptAIcon = key
    else
        region:SetTexture(IconPath(fallback))
        region:SetTexCoord(0, 1, 0, 1)
        region.conceptAIcon = nil
    end
end

-- Row height follows the text size (Accessibility's scale, 1 to 1.5):
-- 25 high at the usual size (23 on the home view, which holds the most
-- cards), at most 1.5 times that however large the text.
function C.RowHeightFor(scale, home)
    local base = home and 23 or 25
    return math.ceil(base * Clamp(scale, 1, 1.5))
end
local function RowHeight()
    local A = E.Access
    local scale = A and A.ScaleFor and Safe(A.ScaleFor, U.Setting("accessTextScale"), C:LargeText()) or (C:LargeText() and 1.25 or 1)
    return C.RowHeightFor(scale, C.tab == "home" and not C.embedded)
end
C.RowHeight = RowHeight

-- A rail button's label fitted beside its icon (Theme.lua's font fitting).
local function RailLabel(b)
    local f = b and b.label
    if not (f and f.GetFont) then return end
    local avail = math.max(20, (Finite(b:GetWidth()) or 120) - 42)
    local path, size, flags = f:GetFont()
    if path and Finite(size) and E.FitFontSize and f.GetStringWidth then
        local base = Finite(b.railBaseSize) or size
        b.railBaseSize = base
        f:SetFont(path, base, flags or "")
        f:SetWidth(0)
        local width = Finite(Safe(f.GetStringWidth, f))
        local want = width and Finite(Safe(E.FitFontSize, base, avail, width))
        if want then f:SetFont(path, want, flags or "") end
    end
    f:SetWidth(avail)
    f:SetWordWrap(false)
end
C.RailLabel = RailLabel

---------------------------------------------------------------------------
-- The map: the game's own map art when the client has it (at most 16
-- tiles), else a plain box. Numbered pins at the guide points; dots between
-- them in order (at most 64), never in Hardcore. Not a checked path.
---------------------------------------------------------------------------
function C:NewMap(parent)
    local w = Panel(parent, "panel")
    Corners(w)
    w:SetHeight(MAP_HEIGHT)
    w.label = Text(w, 10, "muted")
    w.label:SetPoint("TOPLEFT", 8, -6)
    w.label:SetPoint("TOPRIGHT", -8, -6)
    local area = CreateFrame("Frame", nil, w)
    area:SetPoint("TOPLEFT", 10, -22)
    area:SetPoint("BOTTOMRIGHT", -10, 8)
    w.area = area
    local fill = area:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.08, 0.10, 0.18, 1)
    w.tiles = {}
    for j = 1, C.MAX_TILES do
        local t = area:CreateTexture(nil, "BACKGROUND", nil, 1)
        t:Hide()
        w.tiles[j] = t
    end
    w.dots = {}
    for j = 1, C.MAX_DOTS do
        local d = area:CreateTexture(nil, "ARTWORK", nil, 3)
        d:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 0.9)
        d:SetSize(3, 3)
        d:Hide()
        w.dots[j] = d
    end
    w.pins = {}
    for j = 1, 5 do
        local pin = Button(area, tostring(j), nil, function(self) return C.PinTip(self) end)
        pin:SetSize(18, 18)
        C:Paint(pin, "button", true)
        -- A pin for several close points steps through them, one per click.
        pin:SetScript("OnClick", function(self)
            local list = self.group
            if type(list) == "table" and #list > 1 then
                local k = (self.cursor or 0) % #list + 1
                self.cursor = k
                self.step = list[k].step
            end
            if self.step then Safe(E.SetWaypoint, E, self.step, true) end
        end)
        pin:Hide()
        w.pins[j] = pin
    end
    return w
end

-- A pin's tooltip: its step, or all the steps it stands for.
function C.PinTip(pin)
    local list = pin and pin.group
    if type(list) == "table" and #list > 1 then
        local out = { L["Points close together. Click to go through them."] }
        for _, r in ipairs(list) do out[#out + 1] = r.number .. ". " .. C.Describe(r.step) end
        return table.concat(out, "\n")
    end
    return pin and pin.step and C.Describe(pin.step) or nil
end

-- The map's art tiles: { textures, cols, rows, width, height, tileW, tileH } or nil.
function C.MapArt(mapID, maxTiles)
    if not (mapID and C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) then return nil end
    local layers = Safe(C_Map.GetMapArtLayers, mapID)
    local layer = type(layers) == "table" and layers[1]
    if type(layer) ~= "table" then return nil end
    local lw, lh = Finite(layer.layerWidth), Finite(layer.layerHeight)
    local tw, th = Finite(layer.tileWidth), Finite(layer.tileHeight)
    if not (lw and lh and tw and th and lw > 0 and lh > 0 and tw > 0 and th > 0) then return nil end
    local cols, rows = math.ceil(lw / tw), math.ceil(lh / th)
    if cols * rows > (maxTiles or C.MAX_TILES) then return nil end
    local textures = Safe(C_Map.GetMapArtLayerTextures, mapID, 1)
    if type(textures) ~= "table" or #textures < cols * rows then return nil end
    for j = 1, cols * rows do
        local t = Plain(textures[j])
        if type(t) ~= "number" and type(t) ~= "string" then return nil end
    end
    return { textures = textures, cols = cols, rows = rows, width = lw, height = lh, tileW = tw, tileH = th }
end

-- The lines between points, in map space: the guide's own next points in
-- order (the route lines' wider chain only when asked for with
-- nativeSegments). None in Hardcore.
function C.RouteSegments(data, pts)
    if C:Hardcore() then return {} end
    local RL = E.RouteLines
    local segs
    if data and data.nativeSegments == true and data.mapID and RL and RL.MapSegments then
        segs = Safe(RL.MapSegments, RL, data.mapID)
    end
    -- 10.0: a focused map (Today) draws the way from you to the
    -- destination: the route's next points when the travel planner has them
    -- (data.path), else a straight line from you, as the arrow points.
    if (type(segs) ~= "table" or #segs == 0) and data and data.focused and pts[1] then
        local path = type(data.path) == "table" and #data.path >= 2 and data.path or nil
        if not path and type(data.player) == "table" then path = { data.player, pts[1] } end
        if path then
            segs = {}
            for j = 1, #path - 1 do
                local a, b = path[j], path[j + 1]
                segs[#segs + 1] = { a.x, a.y, b.x, b.y }
            end
            return segs
        end
    end
    if type(segs) ~= "table" or #segs == 0 then
        segs = {}
        for j = 1, math.min(#pts - 1, 4) do
            local a, b = pts[j], pts[j + 1]
            -- Never draw a direct connector across a skipped branch, missing
            -- position or transport. Unindexed specialty maps retain their own order.
            local adjacent = (a.index == nil and b.index == nil)
                or (type(a.index)=="number" and b.index==a.index+1)
            local action = a.step and a.step.action
            if adjacent and action~="FLY" and action~="HEARTH" then
                segs[#segs + 1] = { a.x, a.y, b.x, b.y }
            end
        end
    end
    return segs
end

local function In01(v) return v and v >= 0 and v <= 1 end

-- Where the map art goes in a box aw x ah: zoomed in on the guide points
-- (up to 2.2 times the size that fills the box) when they all still fit,
-- else the whole zone. Returns x0, y0, width, height, scale. Pure.
function C.MapViewport(lw, lh, aw, ah, pts)
    local fit = math.min(aw / lw, ah / lh)
    local scale = fit
    local minx, miny, maxx, maxy, n = 1, 1, 0, 0, 0
    for _, r in ipairs(pts or {}) do
        local x, y = type(r) == "table" and Finite(r.x), type(r) == "table" and Finite(r.y)
        if In01(x) and In01(y) then
            minx, miny, maxx, maxy = math.min(minx, x), math.min(miny, y), math.max(maxx, x), math.max(maxy, y)
            n = n + 1
        end
    end
    local cx, cy = 0.5, 0.5
    if n > 0 then
        cx, cy = (minx + maxx) / 2, (miny + maxy) / 2
        local spanx, spany = math.max(0.2, maxx - minx) * lw, math.max(0.2, maxy - miny) * lh
        local possible = math.min(math.max(1, aw - 24) / spanx, math.max(1, ah - 24) / spany)
        scale = math.max(fit, math.min(math.max(aw / lw, ah / lh) * 2.2, possible))
    end
    local mw, mh = lw * scale, lh * scale
    local x0 = mw <= aw and (aw - mw) / 2 or -Clamp(cx * mw - aw / 2, 0, mw - aw)
    local y0 = mh <= ah and (ah - mh) / 2 or -Clamp(cy * mh - ah / 2, 0, mh - ah)
    -- A point that would fall off the edge: back to the whole zone.
    for _, r in ipairs(pts or {}) do
        local x, y = type(r) == "table" and Finite(r.x), type(r) == "table" and Finite(r.y)
        if In01(x) and In01(y) and (x0 + x * mw < 0 or x0 + x * mw > aw or y0 + y * mh < 0 or y0 + y * mh > ah) then
            scale = fit
            mw, mh = lw * scale, lh * scale
            x0, y0 = (aw - mw) / 2, (ah - mh) / 2
            break
        end
    end
    return x0, y0, mw, mh, scale
end

-- The first five points as pins; points closer than 26 pixels share one.
function C.MapGroups(pts, x0, y0, mw, mh, aw, ah)
    local groups = {}
    for j = 1, math.min(#pts, 5) do
        local r = pts[j]
        local rx, ry = type(r) == "table" and Finite(r.x), type(r) == "table" and Finite(r.y)
        if In01(rx) and In01(ry) then
            -- Kept inside the box, so a pin on the map's edge stays whole and clickable.
            local x = Clamp(x0 + rx * mw, 13, math.max(13, aw - 13))
            local y = Clamp(y0 + ry * mh, 13, math.max(13, ah - 13))
            local found
            for _, g in ipairs(groups) do
                if (g.x - x) ^ 2 + (g.y - y) ^ 2 < 26 ^ 2 then found = g; break end
            end
            if not found then
                found = { x = x, y = y, points = {} }
                groups[#groups + 1] = found
            end
            found.points[#found.points + 1] = { step = r.step, number = j }
        end
    end
    return groups
end

-- aw, ah: the drawing area's size when the caller knows it (a card being
-- laid out has no measured size yet).
function C:DrawRoute(w, data, aw, ah)
    Corners(w)
    if type(data) ~= "table" then data = nil end
    local pts = data and type(data.points) == "table" and data.points or {}
    local player = data and data.player
    local viewport = player and pts[1] and { pts[1], player } or pts
    if player and pts[1] and type(data.path) == "table" then
        for _, p in ipairs(data.path) do viewport[#viewport + 1] = p end
    end
    aw, ah = Finite(aw) or Finite(w.area:GetWidth()), Finite(ah) or Finite(w.area:GetHeight())
    if not aw or aw < 20 then aw = 220 end
    if not ah or ah < 20 then ah = 60 end
    local x0, y0, mw, mh = 0, 0, aw, ah
    -- The map's picture is decoration too: not with high contrast.
    local art = not self:Contrast() and C.MapArt(data and data.mapID, #w.tiles)
    if art then
        local scale
        x0, y0, mw, mh, scale = C.MapViewport(art.width, art.height, aw, ah, viewport)
        for j, tile in ipairs(w.tiles) do
            local shown = false
            if j <= art.cols * art.rows then
                local col, row = (j - 1) % art.cols, math.floor((j - 1) / art.cols)
                local tw = math.min(art.tileW, art.width - col * art.tileW)
                local th = math.min(art.tileH, art.height - row * art.tileH)
                local left, top = x0 + col * art.tileW * scale, y0 + row * art.tileH * scale
                -- Each tile cut to the box: only the part inside is drawn.
                local l, t = math.max(0, left), math.max(0, top)
                local r, b = math.min(aw, left + tw * scale), math.min(ah, top + th * scale)
                if r > l and b > t then
                    tile:ClearAllPoints()
                    tile:SetPoint("TOPLEFT", w.area, "TOPLEFT", l, -t)
                    tile:SetSize(r - l, b - t)
                    -- Only a new picture is set again (the same tile keeps its texture).
                    local tex = Plain(art.textures[j])
                    if tile.conceptATile ~= tex then tile:SetTexture(tex); tile.conceptATile = tex end
                    local full = art.tileW * scale
                    local fullH = art.tileH * scale
                    tile:SetTexCoord(Clamp((l - left) / full, 0, 1), Clamp((r - left) / full, 0, 1),
                        Clamp((t - top) / fullH, 0, 1), Clamp((b - top) / fullH, 0, 1))
                    shown = true
                end
            end
            tile:SetShown(shown)
        end
    else
        for _, tile in ipairs(w.tiles) do tile:Hide() end
        -- The plain box keeps the pins off its edges.
        x0, y0, mw, mh = 9, 9, aw - 18, ah - 18
    end
    local name = data and data.name or L["Reference locations"]
    if #pts == 0 then
        w.label:SetText(name .. "  ·  " .. L["No guide points to show."])
    elseif data.focused then
        local legend = player and (L["You"] .. " / " .. L["Destination"]) or L["Destination"]
        w.label:SetText(name .. "  ·  " .. legend)
    elseif art then
        w.label:SetText(name .. "  ·  " .. L["Guide points only"])
    else
        w.label:SetText(name .. "  ·  " .. L["No map art"] .. "  ·  " .. L["Guide points only"])
    end
    local n = 0
    local segs = C.RouteSegments(data, pts)
    -- The dots spread out on a long line so the pool reaches its end.
    local length = 0
    for j = 1, math.min(#segs, 16) do
        local v = segs[j]
        if type(v) == "table" and Finite(v[1]) and Finite(v[2]) and Finite(v[3]) and Finite(v[4]) then
            length = length + math.sqrt(((v[3] - v[1]) * mw) ^ 2 + ((v[4] - v[2]) * mh) ^ 2)
        end
    end
    local spacing = math.max(9, length / math.max(1, #w.dots))
    for j = 1, math.min(#segs, 16) do
        local v = segs[j]
        local a, b, c, d
        if type(v) == "table" then a, b, c, d = Finite(v[1]), Finite(v[2]), Finite(v[3]), Finite(v[4]) end
        if In01(a) and In01(b) and In01(c) and In01(d) then
            local dx, dy = (c - a) * mw, (d - b) * mh
            local count = math.min(12, math.floor(math.sqrt(dx * dx + dy * dy) / spacing))
            for k = 1, count do
                if n >= #w.dots then break end
                n = n + 1
                local t = k / (count + 1)
                local dot = w.dots[n]
                local dx2, dy2 = x0 + (a + (c - a) * t) * mw, y0 + (b + (d - b) * t) * mh
                dot:ClearAllPoints()
                dot:SetPoint("CENTER", w.area, "TOPLEFT", dx2, -dy2)
                -- A zoomed map can put a dot outside the box: not drawn then.
                dot:SetShown(dx2 >= 0 and dx2 <= aw and dy2 >= 0 and dy2 <= ah)
            end
        end
    end
    for j = n + 1, #w.dots do w.dots[j]:Hide() end
    local groups = C.MapGroups(pts, x0, y0, mw, mh, aw, ah)
    for j, pin in ipairs(w.pins) do
        local g = groups[j]
        pin:ClearAllPoints()
        pin.group = g and g.points or nil
        pin.cursor = 0
        pin.step = g and g.points[1].step or nil
        if g then
            local many = #g.points > 1
            pin:SetSize(many and 28 or 22, 22)
            pin:SetPoint("CENTER", w.area, "TOPLEFT", g.x, -g.y)
            pin:SetText(data and data.focused and "!" or (many and (#g.points .. "x") or tostring(g.points[1].number)))
            pin:Show()
        else
            pin:Hide()
        end
    end
    -- Modern Glass: the focused map says which mark is which, on the map.
    local function Tag(key, text, anchor, dy)
        local t = w[key]
        if not t then
            t = w.area:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            t:SetShadowColor(0, 0, 0, 1)
            t:SetShadowOffset(1, -1)
            w[key] = t
        end
        t:SetText(text)
        t:ClearAllPoints()
        t:SetPoint("BOTTOM", anchor, "TOP", 0, dy)
        t:Show()
    end
    local focusedPin = data and data.focused and w.pins[1] and w.pins[1]:IsShown() and w.pins[1]
    if focusedPin then Tag("destTag", L["Destination"], focusedPin, 2) elseif w.destTag then w.destTag:Hide() end
    if player then
        if not w.playerMark then
            w.playerMark = w.area:CreateTexture(nil, "OVERLAY")
            w.playerMark:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassTimeline")
            w.playerMark:SetTexCoord(.25, .5, 0, 1)
            w.playerMark:SetSize(15, 15)
        end
        local x, y = x0 + player.x * mw, y0 + player.y * mh
        w.playerMark:ClearAllPoints()
        w.playerMark:SetPoint("CENTER", w.area, "TOPLEFT", Clamp(x, 7, aw - 7), -Clamp(y, 7, ah - 7))
        w.playerMark:Show()
        Tag("youTag", L["You"], w.playerMark, 2)
    elseif w.playerMark then
        w.playerMark:Hide()
    end
    if not player and w.youTag then w.youTag:Hide() end
end

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------
local function RunSelf(self)
    if self.run then Safe(self.run) end
end

local function NewCard(parent)
    local f = Panel(parent, "panel")
    Corners(f)
    -- Decoration only (hidden with high contrast): the header art behind the
    -- title and the ornament on the top edge.
    f.headerArt = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.headerArt:SetPoint("TOPLEFT", 4, -3)
    f.headerArt:SetPoint("TOPRIGHT", -4, -3)
    f.headerArt:SetHeight(29)
    f.headerArt:SetTexture(C.ART_HEADER)
    f.headerArt:SetAlpha(0.45)
    f.headerRule = f:CreateTexture(nil, "ARTWORK")
    f.headerRule:SetPoint("TOPLEFT", 10, -32)
    f.headerRule:SetPoint("TOPRIGHT", -10, -32)
    f.headerRule:SetHeight(1)
    f.titleGlow = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    f.titleGlow:SetPoint("TOPLEFT", 2, -2)
    f.titleGlow:SetPoint("TOPRIGHT", -2, -2)
    f.titleGlow:SetHeight(30)
    f.titleGlow:SetTexture(C.ART_GLOW)
    f.titleGlow:SetAlpha(0.70)
    -- The ornament sits on the top edge: on the guide card, and on every
    -- card while you customize the dashboard.
    f.ornament = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.ornament:SetSize(104, 13)
    f.ornament:SetPoint("TOP", f, "TOP", 0, 0)
    f.ornament:SetTexture(C.ART_ORNAMENT)
    f.ornament:SetAlpha(0.85)
    -- The profession picture behind the profession card (decoration).
    f.professionArt = f:CreateTexture(nil, "BACKGROUND", nil, -2)
    f.professionArt:SetTexture(C.ART_PROFESSION)
    f.professionArt:Hide()
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(21, 21)
    f.icon:SetPoint("TOPLEFT", 10, -6)
    f.head = Text(f, 15, "gold", "GameFontNormal")
    f.head:SetPoint("TOPLEFT", 36, -9)
    f.head:SetPoint("TOPRIGHT", -60, -9)
    f.toggle = Button(f, "-", function() if f.key then C:ToggleCard(f.key) end end)
    f.toggle:SetSize(22, 20)
    f.toggle:SetPoint("TOPRIGHT", -8, -6)
    f.up = Button(f, "^", function() if f.key then C:MoveCard(f.key, -1) end end)
    f.up:SetSize(22, 20)
    f.up:SetPoint("RIGHT", f.toggle, "LEFT", -3, 0)
    -- Also a handle: drag it onto another home card to put this one there.
    f.up:RegisterForDrag("LeftButton")
    f.up:SetScript("OnDragStart", function()
        if C.tab == "home" and not C.embedded and f.key and not U.Fighting() then C.dragKey = f.key end
    end)
    f.up:SetScript("OnDragStop", function() C:DropCardAtCursor() end)
    f.up:SetScript("OnEnter", function(self) Tooltip(self, L["Move this card up. Drag it onto another card to put it there."]) end)
    -- The fold and move buttons show while you customize the dashboard (a
    -- folded card keeps its unfold button).
    f.up:SetScript("OnLeave", HideTooltip)
    f.toggle:SetScript("OnEnter", function(self) Tooltip(self, L["Fold or unfold this card"]) end)
    f.toggle:SetScript("OnLeave", HideTooltip)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(P.gold[1], P.gold[2], P.gold[3], 0.28)
    line:SetPoint("TOPLEFT", 10, -30)
    line:SetPoint("TOPRIGHT", -10, -30)
    line:SetHeight(1)
    f.rows = {}
    for j = 1, MAX_ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(30)
        r.label = Text(r, 13, "text")
        r.label:SetPoint("LEFT", 2, 0)
        r.label:SetPoint("RIGHT", -2, 0)
        r.label:SetWordWrap(true)
        if r.label.SetMaxLines then r.label:SetMaxLines(2) end
        -- A row that does something shows an arrow on its right.
        r.mark = r:CreateTexture(nil, "ARTWORK")
        r.mark:SetSize(12, 12)
        r.mark:SetPoint("RIGHT", -2, 0)
        r.mark:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        r.mark:Hide()
        r.highlight = r:CreateTexture(nil, "HIGHLIGHT")
        r.highlight:SetAllPoints()
        r.highlight:SetColorTexture(P.violet[1], P.violet[2], P.violet[3], 0.25)
        r:SetScript("OnClick", RunSelf)
        -- The whole text, for a row too long for the card.
        -- Only when it says more than the row shows.
        r:SetScript("OnEnter", function(self)
            if self.tip ~= self.label:GetText() or U.Truncated(self.label) then Tooltip(self, self.tip) end
        end)
        r:SetScript("OnLeave", HideTooltip)
        f.rows[j] = r
    end
    f.actions = {}
    for j = 1, MAX_ACTIONS do
        local b = Button(f, "", nil)
        b:SetScript("OnClick", RunSelf)
        f.actions[j] = b
    end
    f.track = f:CreateTexture(nil, "ARTWORK")
    f.track:SetHeight(7)
    f.track:SetColorTexture(0.05, 0.06, 0.12, 1)
    f.fill = f:CreateTexture(nil, "OVERLAY")
    f.fill:SetHeight(7)
    f.fill:SetTexture(C.ART_PROGRESS)
    -- A decorative picture beside the current guide (not a map of it).
    f.guideThumb = f:CreateTexture(nil, "ARTWORK")
    f.guideThumb:SetTexture(C.ART_GUIDE)
    f.guideThumb:SetTexCoord(0.02, 0.98, 0.02, 0.98)
    f.guideThumb:Hide()
    f.guideThumbHit = CreateFrame("Frame", nil, f)
    f.guideThumbHit:SetAllPoints(f.guideThumb)
    f.guideThumbHit:EnableMouse(true)
    f.guideThumbHit:SetScript("OnEnter", function(self) Tooltip(self, L["A decorative picture, not a map of the guide."]) end)
    f.guideThumbHit:SetScript("OnLeave", HideTooltip)
    f.guideThumbHit:Hide()
    f.fill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1)
    f.pct = Text(f, 10, "muted")
    f.pct:SetJustifyH("RIGHT")
    C.RoleRegions(f)
    return f
end

-- The regions the roles add to a card's rows, and the collection rings:
-- made once with the card.
function C.RoleRegions(f)
    for _, r in ipairs(f.rows) do
        r.plate = r:CreateTexture(nil, "BACKGROUND", nil, 0)
        r.plate:SetAllPoints()
        r.plate:Hide()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20)
        r.icon:SetPoint("TOPLEFT", 4, -3)
        r.icon:Hide()
        r.medallion = r:CreateTexture(nil, "ARTWORK")
        r.medallion:SetTexture(C.ART_RINGS)
        r.medallion:SetTexCoord(0, 0.125, 0, 0.25)
        r.medallion:SetSize(23, 23)
        r.medallion:SetPoint("TOPLEFT", 2, -2)
        r.medallion:Hide()
        r.number = Text(r, 11, "gold")
        r.number:SetPoint("CENTER", r.medallion, "CENTER")
        r.number:SetJustifyH("CENTER")
        r.number:Hide()
        r.value = Text(r, 11, "gold")
        r.value:SetWordWrap(false)
        r.value:SetJustifyH("RIGHT")
        r.value:Hide()
        r.sub = Text(r, 11, "muted")
        r.sub:SetWordWrap(true)
        r.sub:Hide()
        r.rule = r:CreateTexture(nil, "ARTWORK")
        r.rule:SetColorTexture(0.32, 0.38, 0.55, 0.27)
        r.rule:SetPoint("BOTTOMLEFT", 3, 0)
        r.rule:SetPoint("BOTTOMRIGHT", -3, 0)
        r.rule:SetHeight(1)
        r.rule:Hide()
        r.meter = r:CreateTexture(nil, "ARTWORK")
        r.meter:SetHeight(5)
        r.meter:SetColorTexture(0.04, 0.06, 0.12, 0.98)
        r.meter:Hide()
        r.meterFill = r:CreateTexture(nil, "OVERLAY")
        r.meterFill:SetHeight(5)
        r.meterFill:SetPoint("LEFT", r.meter, "LEFT")
        r.meterFill:Hide()
    end
    f.rings = {}
    for j = 1, 3 do
        local m = CreateFrame("Frame", nil, f)
        m:SetSize(90, 92)
        m.ring = m:CreateTexture(nil, "ARTWORK")
        m.ring:SetSize(62, 62)
        m.ring:SetPoint("TOP", 0, 0)
        m.ring:SetTexture(C.ART_RINGS)
        m.percent = Text(m, 12, "text")
        m.percent:SetJustifyH("CENTER")
        m.percent:SetPoint("CENTER", m.ring, "CENTER")
        m.name = Text(m, 12, "gold")
        m.name:SetJustifyH("CENTER")
        m.name:SetPoint("TOP", m.ring, "BOTTOM", 0, -2)
        m.count = Text(m, 10, "muted")
        m.count:SetJustifyH("CENTER")
        m.count:SetPoint("TOP", m.name, "BOTTOM", 0, -1)
        m:Hide()
        f.rings[j] = m
    end
end

-- The ring cell for a share: 21 drawings, 8 across, the lighter arc grown
-- clockwise. Pure.
function C.RingCoords(share)
    local i = math.floor(Clamp(share, 0, 1) * 20 + 0.5)
    local x, y = i % 8, math.floor(i / 8)
    return x / 8, (x + 1) / 8, y / 4, (y + 1) / 4
end

local function SetTex(region, path)
    if region.conceptAPath ~= path then region:SetTexture(path); region.conceptAPath = path end
end

local function DrawRings(f, d, spec)
    local count = spec.metricCount or 0
    local art = C:ArtOn()
    for i, m in ipairs(f.rings) do
        local v = i <= count and d.metrics[i] or nil
        local total, done = v and Finite(v.total), v and Finite(v.done)
        if total and done and total > 0 then
            local share = Clamp(done / total, 0, 1)
            local cell = (spec.w - 24) / count
            local side = math.max(16, math.min(spec.ringH - 28, 62, cell - 8))
            m:ClearAllPoints()
            m:SetPoint("TOPLEFT", f, "TOPLEFT", 12 + (i - 1) * cell, -spec.ringY)
            m:SetSize(cell, spec.ringH)
            m.ring:SetSize(side, side)
            m.ring:SetTexCoord(C.RingCoords(share))
            m.ring:SetShown(art)
            m.percent:SetText(("%d%%"):format(math.floor(share * 100 + 0.5)))
            m.name:SetText(Str(v.label))
            m.count:SetText(done .. " / " .. total)
            m.name:SetWidth(cell - 4)
            m.count:SetWidth(cell - 4)
            m:Show()
        else
            m:Hide()
        end
    end
end

local function ClearRow(r)
    r.run, r.tip = nil, nil
    r:Hide()
    for _, k in ipairs({ "plate", "icon", "medallion", "number", "value", "sub", "rule", "meter", "meterFill" }) do r[k]:Hide() end
    r.mark:Hide()
end

-- One card drawn in its role: e is its place from C:PresentationPlan.
local function RenderPresentation(f, d, e)
    local spec = e.measure
    local w, h, role = e.w, e.h, spec.role
    local art, contrast = C:ArtOn(), C:Contrast()
    local white = { 1, 1, 1 }
    C:Paint(f, "panel")
    f:SetSize(w, h)
    f.key = d.key
    f.presentationRole = role
    f.headerArt:SetShown(art and not C.modernGlass)
    f.titleGlow:SetShown(art and not C.modernGlass and C.tab == "home")
    f.headerRule:SetColorTexture(P.gold[1], P.gold[2], P.gold[3], 0.32)
    if contrast then f.headerRule:SetColorTexture(1, 1, 1, 0.65) end
    local editing = C.editMode == true
    -- The danger card never folds; the fold and move buttons show while
    -- you customize (a folded card keeps its unfold button).
    local canFold = d.key ~= nil and not d.critical and not C.embedded and (editing or d.collapsed == true)
    local canMove = C.tab == "home" and d.key ~= nil and not C.embedded and editing
    f.head:ClearAllPoints()
    f.head:SetPoint("TOPLEFT", 36, -9)
    f.head:SetPoint("TOPRIGHT", canMove and -60 or (canFold and -36 or -12), -9)
    f.ornament:SetShown(art and not C.modernGlass and (editing or role == "guidehero" or role == "professionhero" or role == "wallet"))
    Corners(f)
    f.head:SetText(d.title or "")
    f.head:SetWordWrap(false)
    if f.head.SetMaxLines then f.head:SetMaxLines(1) end
    local hc = contrast and white or (d.critical and P.danger or P.gold)
    f.head:SetTextColor(hc[1], hc[2], hc[3])
    C:Icon(f.icon, d.iconKey or C.CARD_ICON_KEYS[d.icon or d.key] or C.tab, C.CARD_ICONS[d.icon or d.key] or C.ICONS[C.tab])
    f.toggle:SetShown(canFold)
    f.toggle:SetText(d.collapsed and "+" or "-")
    f.up:SetShown(canMove)
    -- The banner picture (profession, gold, world) behind the rows.
    local banner = spec.banner and art and not d.collapsed
    f.professionArt:SetShown(banner and true or false)
    if banner then
        SetTex(f.professionArt, spec.banner)
        f.professionArt:ClearAllPoints()
        f.professionArt:SetPoint("TOPRIGHT", -5, -31)
        f.professionArt:SetSize(math.min(w * 0.6, 360), math.max(40, math.min(160, h - 40)))
        f.professionArt:SetAlpha(0.22)
        if d.glassHero then
            f.professionArt:ClearAllPoints()
            f.professionArt:SetPoint("TOPRIGHT", -1, -1)
            f.professionArt:SetPoint("BOTTOMLEFT", math.floor(w * 0.36), 1)
            f.professionArt:SetAlpha(0.43)
        end
    end
    -- The picture beside a guide (decoration, not a map of it).
    local pic = spec.art ~= nil and not d.collapsed
    f.guideThumb:SetShown(pic)
    f.guideThumbHit:SetShown(pic)
    if pic then
        SetTex(f.guideThumb, spec.art)
        f.guideThumb:ClearAllPoints()
        f.guideThumb:SetPoint("TOPLEFT", 12, -spec.top)
        f.guideThumb:SetSize(spec.artW, spec.artH)
    end
    local color = contrast and white or P.text
    for j, r in ipairs(f.rows) do
        local m = spec.rows[j]
        if m then
            r.run, r.tip = m.run, m.tip
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", m.x, -m.y)
            r:SetSize(m.w, m.h)
            r:SetHeight(m.h)
            r.plate:SetShown(art and not C.modernGlass and (m.structured or m.selected))
            SetTex(r.plate, role == "goalgrid" and C.ART_GOAL_TILE
                or ((m.selected or (role == "recommend" and j == 1 and m.run ~= nil)) and C.ART_SELECTED or C.ART_ROW))
            r.plate:SetAlpha(m.selected and 1 or 0.7)
            if C.modernGlass and m.selected then
                r.plate:SetColorTexture(P.violet[1], P.violet[2], P.violet[3], 0.55)
                r.plate.conceptAPath = nil
                r.plate:Show()
            end
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", m.left, -m.pad)
            r.label:SetWidth(math.max(35, m.w - m.left - m.right))
            if r.label.SetMaxLines then r.label:SetMaxLines(m.maxLines) end
            if E.Access and E.Access.SetBaseSize then E.Access:SetBaseSize(r.label, m.size) end
            r.label:SetText(m.label)
            local lc = (m.size >= 16 and not contrast) and P.gold or color
            r.label:SetTextColor(lc[1], lc[2], lc[3])
            local valueColor = contrast and white or P[m.tone or "gold"] or P.gold
            r.value:SetTextColor(valueColor[1], valueColor[2], valueColor[3])
            r.value:ClearAllPoints()
            r.value:SetPoint("TOPRIGHT", m.run and -20 or -4, -m.pad)
            r.value:SetWidth(m.valueW or 1)
            r.value:SetText(m.value)
            r.value:SetShown(m.valueW ~= nil)
            r.sub:ClearAllPoints()
            r.sub:SetPoint("TOPLEFT", m.left, -(m.pad + m.textH + 2))
            r.sub:SetWidth(math.max(35, m.w - m.left - m.right))
            r.sub:SetText(m.subtitle)
            r.sub:SetShown(m.subtitle ~= "" and m.subH > 0)
            -- An icon, or the step's number on a medallion.
            r.icon:SetShown(m.icon ~= nil and m.number == nil)
            if m.icon and m.number == nil then C:Icon(r.icon, m.icon, C.PROFESSION_ICONS and C.PROFESSION_ICONS[m.icon] or C.ICONS[C.tab]) end
            r.number:SetText(m.number and tostring(m.number) or "")
            r.number:SetShown(m.number ~= nil)
            r.medallion:SetShown(art and m.number ~= nil)
            r.rule:SetShown(not m.structured and j < #spec.rows)
            if m.progress then
                local bw = math.max(1, m.w - m.left - m.right)
                r.meter:ClearAllPoints()
                r.meter:SetPoint("BOTTOMLEFT", m.left, 3)
                r.meter:SetWidth(bw)
                r.meterFill:SetWidth(math.max(1, bw * Clamp(m.progress, 0, 1)))
                if contrast then r.meterFill:SetColorTexture(1, 1, 1, 1) elseif C.modernGlass then r.meterFill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1) else SetTex(r.meterFill, C.ART_PROGRESS) end
                r.meter:Show()
                r.meterFill:SetShown(m.progress > 0)
            else
                r.meter:Hide()
                r.meterFill:Hide()
            end
            r.mark:SetShown(m.run ~= nil)
            r:EnableMouse(m.run ~= nil or m.tip ~= "")
            r:Show()
        else
            ClearRow(r)
        end
    end
    DrawRings(f, d, spec)
    local count, cols, aRows = spec.actionCount, spec.actionCols or 1, spec.actionRows or 0
    for j, b in ipairs(f.actions) do
        local a = j <= count and d.actions[j] or nil
        b.run = a and a.run or nil
        b:SetText(a and a.label or "")
        b:ClearAllPoints()
        if a then
            local bw = math.floor((w - 24 - (cols - 1) * 6) / cols)
            if count == 1 and w > 330 then bw = math.min(bw, 240) end
            b:SetSize(bw, 25)
            b:SetPoint("BOTTOMLEFT", 12 + ((j - 1) % cols) * (bw + 6), 9 + (aRows - 1 - math.floor((j - 1) / cols)) * 29)
            C:Paint(b, "button", j == 1)
            FitLabel(b)
        end
        b:SetShown(a ~= nil)
    end
    if d.map and spec.mapY then
        local map = C.dashboardMap
        map:SetParent(f)
        map:ClearAllPoints()
        map:SetPoint("TOPLEFT", f, "TOPLEFT", spec.mapX or 10, -spec.mapY)
        if spec.mapW then
            map:SetWidth(spec.mapW)
        else
            map:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -spec.mapY)
            map:SetWidth(w - 20)
        end
        map:SetHeight(spec.mapH)
        C:Paint(map, "panel")
        -- The drawing area is 20 narrower and 30 shorter than the map panel.
        C:DrawRoute(map, d.map, (spec.mapW or (w - 20)) - 20, spec.mapH - 30)
        map:Show()
        C.mapOwner = f
    end
    local share = Finite(d.progress)
    local bar = spec.progressY ~= nil and share ~= nil and not d.collapsed
    if bar then
        share = Clamp(share, 0, 1)
        f.track:ClearAllPoints()
        f.track:SetPoint("TOPLEFT", 12, -spec.progressY)
        f.track:SetPoint("TOPRIGHT", -58, -spec.progressY)
        f.track:SetHeight(spec.progressH or 9)
        f.pct:ClearAllPoints()
        f.pct:SetPoint("LEFT", f.track, "RIGHT", 5, 0)
        f.pct:SetWidth(38)
        f.pct:SetText(("%d%%"):format(math.floor(share * 100 + 0.5)))
        f.fill:ClearAllPoints()
        f.fill:SetPoint("TOPLEFT", f.track, "TOPLEFT", 0, 0)
        f.fill:SetHeight(spec.progressH or 9)
        f.fill:SetWidth(math.max(1, (w - 70) * share))
        if contrast then f.fill:SetColorTexture(1, 1, 1, 1) elseif C.modernGlass then f.fill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1) else SetTex(f.fill, C.ART_PROGRESS) end
    end
    f.track:SetShown(bar)
    f.pct:SetShown(bar)
    f.fill:SetShown(bar and share > 0)
    f:Show()
end
C.RenderPresentation = RenderPresentation


---------------------------------------------------------------------------
-- Layout: size, rail and columns from the layout setting and the screen
---------------------------------------------------------------------------
-- (screen width, screen height, preset) -> width, height, rail, columns. Pure.
function C.LayoutMetrics(w, h, preset)
    w = math.max(320, Finite(w) or C.BASE_WIDTH + 40)
    h = math.max(240, Finite(h) or C.BASE_HEIGHT + 40)
    local width = math.min(C.BASE_WIDTH, math.max(760, w - 24))
    local height = math.min(C.BASE_HEIGHT, math.max(600, h - 24))
    if preset == "compact" then
        width, height = math.min(width, 920), math.min(height, 640)
    elseif preset == "wide" then
        width = math.min(1480, math.max(760, w - 24))
        height = math.min(820, math.max(600, h - 24))
    end
    local narrow = width < 980
    return width, height, narrow and 142 or C.BASE_RAIL, narrow and 2 or 3
end

-- Size the window and lay out the rail and profession bar for it.
function C:ApplyLayout()
    if not self.frame then return end
    local sw = GetScreenWidth and Finite(Safe(GetScreenWidth))
    local sh = GetScreenHeight and Finite(Safe(GetScreenHeight))
    local w, h, rail, cols = C.LayoutMetrics(sw, sh, U.Setting("conceptALayoutPreset"))
    if self.modernGlass then rail = 0 end
    C.WIDTH, C.HEIGHT, C.RAIL, self.columns = w, h, rail, cols
    self.frame:SetSize(w, h)
    self.rail:SetWidth(rail)
    self.child:SetWidth(w - rail - 50)
    self.subbar:ClearAllPoints()
    self.workspaceHeader:ClearAllPoints()
    local headerY = self.modernGlass and -104 or -68
    self.workspaceHeader:SetPoint("TOPLEFT", rail + 18, headerY)
    self.workspaceHeader:SetPoint("TOPRIGHT", -32, headerY)
    self.subbar:SetPoint("TOPLEFT", rail + 18, -132)
    self.subbar:SetPoint("TOPRIGHT", -8, -132)
    local tabH = math.min(36, math.floor((h - 120) / #C.TABS) - 5)
    for j, t in ipairs(C.TABS) do
        local b = self.tabs[t[1]]
        b:SetSize(rail - 16, tabH)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 8, -8 - (j - 1) * (tabH + 5))
        RailLabel(b)
    end
    if self.modernGlass then
        self.rail:ClearAllPoints()
        self.rail:SetPoint("TOPLEFT", 8, -64)
        self.rail:SetPoint("TOPRIGHT", -8, -64)
        self.rail:SetHeight(34)
        for j, id in ipairs({ "home", "guides", "tools" }) do
            local b = self.tabs[id]
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 6 + (j - 1) * 122, -2)
            b:SetSize(116, 30)
            RailLabel(b)
        end
    end
    self.railArt:ClearAllPoints()
    self.railArt:SetPoint("TOPLEFT", 8, -(14 + #C.TABS * (tabH + 5)))
    self.railArt:SetPoint("BOTTOMRIGHT", -8, 8)
    local pw = math.floor((w - rail - 44 - 5 * 5) / #C.PROF_TABS)
    for j, t in ipairs(C.PROF_TABS) do
        local b = self.profButtons[t[1]]
        b:SetSize(pw, 28)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 8 + (j - 1) * (pw + 5), -6)
        FitLabel(b)
    end
    self.search:SetWidth(math.max(110, math.min(252, w - 710)))
    self.editorInput:SetWidth(math.min(260, math.max(140, w - 500)))
    self.heading:SetWidth(math.max(90, w - rail - 82))
    self.pageSubtitle:SetWidth(math.max(90, w - rail - 82))
end

-- A dragged home card let go: it goes where the card under the cursor is.
function C:DropCardAtCursor()
    local key = self.dragKey
    self.dragKey = nil
    if not key or U.Fighting() or not GetCursorPosition then return false end
    local x, y = Safe(GetCursorPosition)
    x, y = Finite(x), Finite(y)
    if not (x and y) then return false end
    for _, w in ipairs(self.widgets) do
        if w.key and w:IsShown() then
            local scale = Finite(Safe(w.GetEffectiveScale, w))
            local l, r = Finite(Safe(w.GetLeft, w)), Finite(Safe(w.GetRight, w))
            local b, t = Finite(Safe(w.GetBottom, w)), Finite(Safe(w.GetTop, w))
            if scale and scale > 0 and l and r and b and t then
                local cx, cy = x / scale, y / scale
                if cx >= l and cx <= r and cy >= b and cy <= t then return self:MoveCardTo(key, w.key) end
            end
        end
    end
    return false
end

-- The widths of one row of cards. On the home view the route preview gets
-- half as much room again as its neighbours and collections a third
-- (wherever you moved them); a card can ask for its own share (weight); a
-- short last row keeps the full column width.
C.WIDE_CARDS = { route = 1.5, collection = 1.3 }
function C.RowWidths(cards, first, last, cols, width, weighted)
    local out, total = {}, 0
    local weights = {}
    for k = 1, cols do
        local c = cards[first + k - 1]
        weights[k] = (c and Finite(c.weight)) or (weighted and c and C.WIDE_CARDS[c.key]) or 1
        total = total + weights[k]
    end
    local room = width - (cols - 1) * GAP
    for j = first, last do out[#out + 1] = math.floor(room * weights[j - first + 1] / total) end
    return out
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
function C:SetTab(id)
    for _, t in ipairs(C.TABS) do
        if t[1] == id then
            self.tab = id
            self.embedded, self.embedRows, self.embedTitle = nil, nil, nil
            if self.scroll then self.scroll:SetVerticalScroll(0) end
            self:Render()
            return true
        end
    end
    return false
end

-- Customize on and off. Nothing is saved by it: the fold and move buttons
-- it shows save the layout as before.
function C:ToggleCustomize()
    self.editMode = not self.editMode
    self:Render(true)
    return self.editMode
end

function C:SetProfTab(id)
    self.profTab = id
    self.embedded, self.embedRows, self.embedTitle = nil, nil, nil
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    self:Render()
end

local function SavePosition(f)
    if not AetherGuideDB then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    local point, _, relPoint, x, y = f:GetPoint(1)
    local sw, sh = GetScreenWidth and Safe(GetScreenWidth), GetScreenHeight and Safe(GetScreenHeight)
    AetherGuideDB.panels.conceptA = C.SafePosition({ point, relPoint or point, x, y }, sw, sh)
end

local function RestorePosition(f)
    -- A damaged saved place (unknown anchor, nan or huge offsets) is dropped
    -- and the window starts in the middle.
    local db = AetherGuideDB
    if type(db) == "table" and type(db.panels) == "table" and db.panels.conceptA ~= nil then
        local sw, sh = GetScreenWidth and Safe(GetScreenWidth), GetScreenHeight and Safe(GetScreenHeight)
        db.panels.conceptA = C.SafePosition(db.panels.conceptA, sw, sh)
    end
    local Panels = E.Panels
    if Panels and Panels.RestorePosition then
        Panels.RestorePosition(f, "conceptA", { "CENTER", UIParent, "CENTER", 0, 0 })
    else
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

function C:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "AetherGuideConceptADashboard", UIParent, "BackdropTemplate")
    self.frame = f
    f.conceptAOwned = true
    f:SetSize(C.WIDTH, C.HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    E.ApplyGlassStyle(f, 0.96)
    E.RoundGlass(f, 12)
    self:Paint(f, "root")
    f:Hide()
    RestorePosition(f)

    local head = Panel(f, "panel")
    self.head = head
    head:SetPoint("TOPLEFT", 8, -8)
    head:SetPoint("TOPRIGHT", -8, -8)
    head:SetHeight(52)
    head:EnableMouse(true)
    head:RegisterForDrag("LeftButton")
    head:SetScript("OnDragStart", function()
        if not (AetherGuideDB and AetherGuideDB.locked) and not U.Fighting() then f:StartMoving() end
    end)
    head:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        SavePosition(f)
    end)
    -- Decoration only: hidden with high contrast.
    local headArt = head:CreateTexture(nil, "BACKGROUND", nil, 1)
    headArt:SetPoint("TOPLEFT", 5, -3)
    headArt:SetPoint("BOTTOMRIGHT", -5, 3)
    headArt:SetTexture(C.ART_HEAD)
    headArt:SetAlpha(0.96)
    self.headerArt = headArt
    -- The crest (decoration; the plain icon when art is off).
    local mark = head:CreateTexture(nil, "ARTWORK")
    mark:SetSize(42, 42)
    mark:SetPoint("LEFT", 8, 0)
    self.brandMark = mark
    local glow = head:CreateTexture(nil, "BACKGROUND", nil, 2)
    glow:SetSize(260, 32)
    glow:SetPoint("LEFT", mark, "RIGHT", -6, 0)
    glow:SetTexture(C.ART_GLOW)
    self.titleGlow = glow
    local title = Text(head, 19, "gold", "GameFontNormalLarge")
    title:SetPoint("LEFT", mark, "RIGHT", 10, 0)
    title:SetText(L["AetherGuide dashboard"])
    local workspace = Panel(f, "panel")
    self.workspaceHeader = workspace
    workspace:SetPoint("TOPLEFT", C.RAIL + 18, -68)
    workspace:SetPoint("TOPRIGHT", -32, -68)
    workspace:SetHeight(58)
    local accent = workspace:CreateTexture(nil, "ARTWORK")
    accent:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1)
    accent:SetPoint("TOPLEFT", 0, -5)
    accent:SetPoint("BOTTOMLEFT", 0, 5)
    accent:SetWidth(3)
    self.workspaceAccent = accent
    self.heading = Text(workspace, 17, "gold")
    self.heading:SetPoint("TOPLEFT", 12, -5)
    self.heading:SetWordWrap(false)
    self.pageSubtitle = Text(workspace, 11, "muted")
    self.pageSubtitle:SetPoint("BOTTOMLEFT", 12, 5)
    self.pageSubtitle:SetWordWrap(false)
    -- For measuring text (the card layout); never shown.
    self.measureText = Text(head, 13, "text")
    self.measureText:SetWordWrap(true)
    self.measureText:Hide()

    local close = Button(head, "x", function() C:Hide() end)
    close:SetSize(30, 28)
    close:SetPoint("RIGHT", -10, 0)
    self.closeButton = close
    local help = Button(head, "?", function() C:OpenHelp() end)
    help:SetSize(30, 28)
    help:SetPoint("RIGHT", close, "LEFT", -6, 0)
    self.helpButton = help
    local settings = Button(head, L["Settings"], function() C:SetTab("settings") end)
    settings:SetSize(84, 28)
    settings:SetPoint("RIGHT", help, "LEFT", -6, 0)
    self.settingsButton = settings
    local searchBtn = Button(head, L["Search"], function() C:Search() end)
    searchBtn:SetSize(78, 28)
    searchBtn:SetPoint("RIGHT", settings, "LEFT", -8, 0)
    self.searchButton = searchBtn
    local search = CreateFrame("EditBox", nil, head, "InputBoxTemplate")
    self.search = search
    title:SetPoint("RIGHT", search, "LEFT", -12, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    search:SetAutoFocus(false)
    search:SetMaxLetters(80)
    search:SetSize(252, 28)
    search:SetPoint("RIGHT", searchBtn, "LEFT", -8, 0)
    search:SetScript("OnEnterPressed", function() search:ClearFocus(); C:Search() end)
    search:SetScript("OnEscapePressed", function() search:ClearFocus() end)
    search:SetScript("OnTabPressed", function() C:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1) end)
    -- A magnifier and a grey hint while the box is empty and not being typed in.
    if search.SetTextInsets then search:SetTextInsets(25, 6, 0, 0) end
    local glass = search:CreateTexture(nil, "ARTWORK")
    glass:SetPoint("LEFT", 6, 0)
    glass:SetSize(15, 15)
    self.searchIcon = glass
    self:Icon(glass, "search", "INV_Misc_Spyglass_03")
    local hint = Text(search, 12, "muted")
    hint:SetPoint("LEFT", 25, 0)
    hint:SetPoint("RIGHT", -6, 0)
    hint:SetText(L["Search guides, quests, items"])
    self.searchHint = hint
    local function Hint()
        local typed = Str(search:GetText()) ~= ""
        local focused = search.HasFocus and Safe(search.HasFocus, search) == true
        hint:SetShown(not typed and not focused)
    end
    C.SearchHint = Hint
    search:HookScript("OnTextChanged", Hint)
    search:HookScript("OnEditFocusGained", Hint)
    search:HookScript("OnEditFocusLost", Hint)
    Hint()

    local rail = Panel(f, "panel")
    self.rail = rail
    rail:SetPoint("TOPLEFT", 8, -68)
    rail:SetPoint("BOTTOMLEFT", 8, 32)
    rail:SetWidth(C.RAIL)
    for j, t in ipairs(C.TABS) do
        local id = t[1]
        local b = Button(rail, t[2], function() C:SetTab(id) end)
        b:SetSize(C.RAIL - 16, 36)
        b:SetPoint("TOPLEFT", 8, -8 - (j - 1) * 41)
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetSize(22, 22)
        icon:SetPoint("LEFT", 7, 0)
        self:Icon(icon, id, C.ICONS[id])
        b.icon = icon
        if b.label then
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", 33, 0)
            b.label:SetPoint("RIGHT", -6, 0)
            b.label:SetJustifyH("LEFT")
        end
        -- A quiet line under the views you're not on.
        local rule = b:CreateTexture(nil, "ARTWORK")
        rule:SetPoint("BOTTOMLEFT", 7, 0)
        rule:SetPoint("BOTTOMRIGHT", -7, 0)
        rule:SetHeight(1)
        rule:SetColorTexture(0.36, 0.41, 0.62, 0.25)
        b.navRule = rule
        local active = b:CreateTexture(nil, "OVERLAY")
        active:SetPoint("TOPLEFT", 0, -3)
        active:SetPoint("BOTTOMLEFT", 0, 3)
        active:SetWidth(3)
        active:Hide()
        b.activeRail = active
        self.tabs[id] = b
    end
    local art = rail:CreateTexture(nil, "ARTWORK")
    art:SetPoint("TOPLEFT", 8, -465)
    art:SetPoint("BOTTOMRIGHT", -8, 8)
    art:SetTexture(C.ART_RAIL)
    art:SetAlpha(0.9)
    self.railArt = art

    local bar = Panel(f, "panel")
    self.subbar = bar
    bar:SetPoint("TOPLEFT", C.RAIL + 18, -132)
    bar:SetPoint("TOPRIGHT", -8, -132)
    bar:SetHeight(40)
    self.profButtons = {}
    for j, t in ipairs(C.PROF_TABS) do
        local id = t[1]
        local b = Button(bar, t[2], function() C:SetProfTab(id) end)
        b:SetSize(151, 28)
        b:SetPoint("TOPLEFT", 8 + (j - 1) * 160, -6)
        self.profButtons[id] = b
    end

    local scroll = CreateFrame("ScrollFrame", "AetherGuideConceptAScroll", f, "UIPanelScrollFrameTemplate")
    self.scroll = scroll
    scroll:SetPoint("TOPLEFT", C.RAIL + 18, -132)
    scroll:SetPoint("BOTTOMRIGHT", -32, 38)
    scroll:EnableMouseWheel(true)
    -- A tooltip doesn't stay behind when its card scrolls away.
    scroll:HookScript("OnVerticalScroll", HideTooltip)
    local child = CreateFrame("Frame", nil, scroll)
    self.child = child
    child:SetSize(C.WIDTH - C.RAIL - 50, C.HEIGHT - 170)
    scroll:SetScrollChild(child)
    for j = 1, MAX_CARDS do
        self.widgets[j] = NewCard(child)
        self.widgets[j]:Hide()
    end
    self.dashboardMap = self:NewMap(child)
    self.dashboardMap:Hide()

    self.status = Text(f, 11, "muted")
    self.status:SetPoint("BOTTOMLEFT", 12, 10)
    self.status:SetPoint("BOTTOMRIGHT", -120, 10)
    local refresh = Button(f, L["Refresh"], function() C.embedRows = nil; C.cardCache = nil; C:Render() end)
    refresh:SetSize(90, 22)
    refresh:SetPoint("BOTTOMRIGHT", -10, 8)
    self.refreshButton = refresh
    -- Customize: shows the fold and move buttons on the cards; Done hides them.
    local customize = Button(f, L["Customize"], function() C:ToggleCustomize() end,
        L["Fold, move or drag the dashboard cards. Done hides those buttons again."])
    customize:SetSize(116, 22)
    customize:SetPoint("RIGHT", refresh, "LEFT", -8, 0)
    self.customizeButton = customize
    -- The Trading desk's item id box: only on that page.
    local itemBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    self.marketInput = itemBox
    itemBox:SetSize(110, 22)
    itemBox:SetPoint("BOTTOMRIGHT", -242, 8)
    itemBox:SetAutoFocus(false)
    if itemBox.SetNumeric then itemBox:SetNumeric(true) end
    itemBox:SetMaxLetters(10)
    itemBox:SetScript("OnEnterPressed", function() itemBox:ClearFocus(); C:AddMarketItem() end)
    itemBox:SetScript("OnEscapePressed", function() itemBox:ClearFocus() end)
    itemBox:Hide()
    local itemLabel = Text(f, 11, "gold")
    itemLabel:SetPoint("RIGHT", itemBox, "LEFT", -6, 0)
    itemLabel:SetText(L["Item id"])
    itemLabel:Hide()
    self.marketLabel = itemLabel
    local add = Button(f, L["Add to watchlist"], function() C:AddMarketItem() end)
    add:SetSize(132, 22)
    add:SetPoint("BOTTOMRIGHT", -106, 8)
    add:Hide()
    self.marketAdd = add
    -- The route editor's value box (ConceptAEditor.lua).
    local valueBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    self.editorInput = valueBox
    valueBox:SetSize(260, 22)
    valueBox:SetPoint("BOTTOMRIGHT", -232, 8)
    valueBox:SetAutoFocus(false)
    valueBox:SetMaxLetters(500)
    valueBox:SetScript("OnEnterPressed", function() valueBox:ClearFocus(); C:SubmitInput() end)
    valueBox:SetScript("OnEscapePressed", function() valueBox:ClearFocus() end)
    valueBox:Hide()
    local apply = Button(f, L["Apply"], function() C:SubmitInput() end)
    apply:SetSize(116, 22)
    apply:SetPoint("BOTTOMRIGHT", -106, 8)
    apply:Hide()
    self.editorApply = apply
    -- The opening fade (only with the motion setting): the game's own
    -- animation, a fraction of a second, no polling of ours.
    if f.CreateAnimationGroup then
        local ag = Safe(f.CreateAnimationGroup, f)
        local a = ag and ag.CreateAnimation and Safe(ag.CreateAnimation, ag, "Alpha")
        if a and pcall(function() a:SetFromAlpha(0.84); a:SetToAlpha(1); a:SetDuration(0.12); a:SetSmoothing("OUT") end) then
            self.appear = ag
        end
    end

    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "AetherGuideConceptADashboard") end
    -- Keys (9261): Tab and Shift-Tab, Enter or Space, Escape. Other keys
    -- go on to the game; in combat all of them do.
    f:SetScript("OnKeyDown", function(self, key)
        local used = C:Key(key)
        if self.SetPropagateKeyboardInput and not U.Fighting() then self:SetPropagateKeyboardInput(not used) end
    end)
    f:SetScript("OnHide", function()
        HideTooltip()
        search:ClearFocus()
        itemBox:ClearFocus()
        valueBox:ClearFocus()
        if C.appear then C.appear:Stop() end
        C.dragKey = nil
        f:StopMovingOrSizing()
        C.embedRows, C.cardCache = nil, nil
        C:ShowFocus(nil)
    end)
    -- With the other windows, for /ag reset check, layout and undo (Windows.lua).
    local Panels = E.Panels
    if Panels then
        Panels.made = Panels.made or {}
        Panels.made[#Panels.made + 1] = { key = "conceptA", title = L["AetherGuide dashboard"], frame = f,
            point = { "CENTER", UIParent, "CENTER", 0, 0 } }
    end
end

-- Search: the Knowledge Center's results for the words, or its front page,
-- inside the window.
function C:Search()
    local q = self.search and Str(self.search:GetText()) or ""
    if q:match("%S") and self.OpenUnifiedSearch then return self:OpenUnifiedSearch(q) end
    if q:match("%S") then return self:OpenEmbedded("know:" .. q, L["Search"]) end
    return self:OpenEmbedded("knowledge", L["Knowledge Center"])
end

local function Draw(self, reuse)
    HideTooltip()
    local name = L["Dashboard"]
    for _, t in ipairs(C.TABS) do if t[1] == self.tab then name = t[2] end end
    self.heading:SetText(self.embedded and (self.embedTitle or (C.EMBED_TITLES and C.EMBED_TITLES[self.embedded]) or name) or name)
    self.pageSubtitle:SetText(self.embedded and name or (C.PAGE_SUBTITLES[self.tab] or ""))
    local contrast = self:Contrast()
    self.headerArt:SetShown(not self.singleTracker and self:ArtOn())
    local brand = self:ArtOn() and C.ART_CREST or "Interface\\AddOns\\AetherGuide\\Art\\AetherGuideIcon"
    if self.brandTexture ~= brand then self.brandTexture = brand; self.brandMark:SetTexture(brand) end
    self.titleGlow:SetShown(not self.modernGlass and self:ArtOn())
    self.railArt:SetShown(not self.modernGlass and self:ArtOn())
    for _, f in ipairs({ self.frame, self.head, self.rail, self.subbar }) do Corners(f) end
    self:Paint(self.frame, "root")
    self:Paint(self.head, "panel")
    self:Paint(self.rail, "panel")
    self:Paint(self.subbar, "panel")
    self:Paint(self.workspaceHeader, "panel")
    self.workspaceAccent:SetColorTexture(contrast and 1 or P.glow[1], contrast and 1 or P.glow[2], contrast and 1 or P.glow[3], 1)
    self.heading:SetTextColor(contrast and 1 or P.gold[1], contrast and 1 or P.gold[2], contrast and 1 or P.gold[3])
    self.pageSubtitle:SetTextColor(contrast and 1 or P.muted[1], contrast and 1 or P.muted[2], contrast and 1 or P.muted[3])
    for _, t in ipairs(C.TABS) do
        local id = t[1]
        local b, on = self.tabs[id], id == self.tab
        if self.modernGlass then
            b:SetShown(id == "home" or id == "guides" or id == "tools")
            if id == "tools" and self.tab ~= "home" and self.tab ~= "guides" then on = true end
        end
        self:PaintNavigation(b, on)
        b.activeRail:SetColorTexture(contrast and 1 or P.glow[1], contrast and 1 or P.glow[2], contrast and 1 or P.glow[3], 1)
        b.activeRail:SetShown(on)
        self:Icon(b.icon, t[1], C.ICONS[t[1]])
        -- With high contrast the view you're on is marked in words too.
        b:SetText((contrast and on) and ("> " .. t[2]) or t[2])
        RailLabel(b)
    end
    local prof = self.tab == "professions"
    self.workspaceHeader:SetHeight(self.tab == "home" and not self.embedded and 58 or 42)
    self.subbar:ClearAllPoints()
    local subTop = self.modernGlass and -152 or -116
    self.subbar:SetPoint("TOPLEFT", C.RAIL + 18, subTop)
    self.subbar:SetPoint("TOPRIGHT", -8, subTop)
    self.subbar:SetShown(prof)
    for id, b in pairs(self.profButtons) do self:Paint(b, "button", id == self.profTab) end
    self:Icon(self.searchIcon, "search", "INV_Misc_Spyglass_03")
    -- The hint says what the box looks for on this view.
    self.searchHint:SetText(L["Search guides, zones, or quests"])
    if C.SearchHint then C.SearchHint() end
    -- Customize is for the cards of a view, not for a page inside the window.
    self.customizeButton:SetShown(not self.embedded and not (self.modernGlass and self.tab == "home"))
    self.customizeButton:SetText(self.editMode and L["Done"] or L["Customize"])
    self:Paint(self.customizeButton, "button", self.editMode == true)
    FitLabel(self.customizeButton)
    self.scroll:ClearAllPoints()
    self.scroll:SetPoint("TOPLEFT", C.RAIL + 18, -self:ContentTop())
    self.scroll:SetPoint("BOTTOMRIGHT", -32, 38)

    local market = self.embedded == "@market" and C.AddMarketItem ~= nil
    self.marketInput:SetShown(market)
    self.marketLabel:SetShown(market)
    self.marketAdd:SetShown(market)
    if not market then self.marketInput:ClearFocus() end
    -- The route editor's value box: only while a value is being changed.
    local editing = self.embedded == "@editfield" and self.FieldValue ~= nil and self:FieldValue() ~= nil
    -- A page that takes typed text (ConceptAFactory.lua) uses the same box.
    local page = C.INPUT_PAGES and C.INPUT_PAGES[self.embedded]
    self.editorInput:SetShown(editing or page ~= nil)
    self.editorApply:SetShown(editing or page ~= nil)
    self.editorApply:SetText(page and page.label or L["Apply"])
    if page then
        if self.inputShownFor ~= self.embedded then
            self.editorInput:SetText(page.initial and page.initial() or "")
            self.inputShownFor = self.embedded
        end
        self.editShown = nil
    elseif editing then
        self.inputShownFor = nil
        local shown = self.editShown
        if not (shown and shown[1] == self.editField and shown[2] == self.editWork and shown[3] == self.editIndex) then
            self.editorInput:SetText(self:FieldValue())
            self.editShown = { self.editField, self.editWork, self.editIndex }
        end
    else
        self.editorInput:ClearFocus()
        self.editShown, self.inputShownFor = nil, nil
    end
    editing = editing or page ~= nil
    self.status:ClearAllPoints()
    self.status:SetPoint("BOTTOMLEFT", 12, 10)
    self.status:SetPoint("BOTTOMRIGHT", editing and -520 or (market and -450 or (self.embedded and -120 or -240)), 10)
    self.mapOwner = nil
    self.dashboardMap:Hide()
    local raw
    if self.embedded then raw = self:EmbeddedCards()
    elseif reuse and self.cardCache then raw = self.cardCache
    else raw = self:Cards() end
    self.cardCache = (not self.embedded) and raw or nil
    local cards = self:Arrange(raw)
    self.shownCards = cards
    -- Each card in its role, placed for this view (ConceptARoles.lua).
    cards = self:ComposeView(cards)
    self.shownCards = cards
    local width = C.WIDTH - C.RAIL - 50
    local viewport = C:ViewportHeight()
    local plan, y, fits, tight = self:PresentationPlan(cards, width, self.columns or 3, viewport)
    self.presentationPlan, self.planFits, self.planTight = plan, fits, tight
    local count = math.min(#cards, MAX_CARDS)
    for j = 1, count do
        local e, w = plan[j], self.widgets[j]
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", self.child, "TOPLEFT", e.x, -e.y)
        RenderPresentation(w, cards[j], e)
    end
    -- Unused cards let go of what they pointed at (no stale clicks or tooltips).
    for j = count + 1, MAX_CARDS do
        local w = self.widgets[j]
        w:Hide()
        w.key = nil
        for _, r in ipairs(w.rows) do r.run, r.tip = nil, nil end
        for _, b in ipairs(w.actions) do b.run = nil end
    end
    -- As tall as the cards: the scroll bar takes over when they don't fit.
    self.child:SetHeight(math.max(y, viewport))
    if self.scroll.UpdateScrollChildRect then self.scroll:UpdateScrollChildRect() end
    local range = Finite(self.scroll:GetVerticalScrollRange()) or 0
    self.scroll:SetVerticalScroll(math.min(Finite(self.scroll:GetVerticalScroll()) or 0, range))
    if self.embedded and (self.pageStatus or self.editStatus) then self:Notify(self.pageStatus or self.editStatus)
    elseif self.editMode then self:Notify(L["Customize: fold, move or drag the cards. Done when you're finished."])
    else self:Notify(L["AetherGuide"] .. "  ·  " .. name) end
end

-- The visible height of the cards' area (the profession bar takes 48).
function C:ContentTop()
    local offset = self.modernGlass and 36 or 0
    if self.tab == "home" and not self.embedded then return 132 + offset end
    return (self.tab == "professions" and 164 or 116) + offset
end

function C:ViewportHeight()
    return math.max(1, C.HEIGHT - self:ContentTop() - 38)
end

-- reuse: draw the cards read last time (a fold or a move needs no new data).
function C:Render(reuse)
    if not self.frame or self.rendering then return end
    self.rendering = true
    local ok, err = pcall(Draw, self, reuse)
    self.rendering = false
    if not ok then
        -- Nothing half drawn stays: the cards go and the next draw reads afresh.
        self.cardCache, self.embedRows = nil, nil
        for _, w in ipairs(self.widgets) do w:Hide() end
        if self.dashboardMap then self.dashboardMap:Hide() end
        if self.editorInput then self.editorInput:Hide(); self.editorApply:Hide(); self.editorInput:ClearFocus() end
        if self.marketInput then self.marketInput:Hide(); self.marketAdd:Hide(); self.marketLabel:Hide(); self.marketInput:ClearFocus() end
        U.Report("render", err)
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
    end
end

-- Refresh visible recipe and material views when their source data changes.
local liveProfessionPages = { ["@recipes"] = true, ["@materials"] = true, ["@recipeshopping"] = true }
local function ProfessionViewOpen()
    if not C:IsShown() or C.tab ~= "professions" then return false end
    if C.embedded then return liveProfessionPages[C.embedded] end
    return C.profTab ~= "custom"
end

local professionRefresh, professionDeferred
local function QueueProfessionRefresh()
    if not ProfessionViewOpen() or professionRefresh then return end
    if U.Fighting() then professionDeferred = true; return end
    local function refresh()
        professionRefresh = nil
        if not ProfessionViewOpen() then return end
        if U.Fighting() then professionDeferred = true; return end
        C.cardCache, C.embedRows = nil, nil
        C:Render()
    end
    if C_Timer and C_Timer.After then
        professionRefresh = true
        C_Timer.After(.15, refresh)
    else
        refresh()
    end
end

if E.OnGameEvent then
    for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
        "TRADE_SKILL_CLOSE", "CRAFT_SHOW", "CRAFT_UPDATE", "CRAFT_CLOSE", "NEW_RECIPE_LEARNED",
        "SKILL_LINES_CHANGED", "BAG_UPDATE_DELAYED" }) do
        E:OnGameEvent(event, "ConceptAProfessions", QueueProfessionRefresh)
    end
    E:OnGameEvent("PLAYER_REGEN_ENABLED", "ConceptAProfessions", function()
        if not professionDeferred then return end
        professionDeferred = nil
        QueueProfessionRefresh()
    end)
end

function C:Show()
    local D = E.Dashboard
    if D and D.IsShown and D:IsShown() then D:Hide() end
    self:Build()
    self:Fit()
    self.frame:Show()
    if self.frame.EnableKeyboard then self.frame:EnableKeyboard(true) end
    if self.frame.SetPropagateKeyboardInput and not U.Fighting() then self.frame:SetPropagateKeyboardInput(true) end
    self.cardCache = nil
    self:Render()
    if self.appear and self:MotionOn() then
        self.appear:Stop()
        self.appear:Play()
    end
    return true
end

function C:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
    return true
end

---------------------------------------------------------------------------
-- Keys (9261): Tab and Shift-Tab move through the controls in order (the
-- search box and header buttons, the rail, the profession bar, each card's
-- buttons and rows, Refresh); a bright frame shows which one; Enter or
-- Space uses it; Escape closes the window.
---------------------------------------------------------------------------
local function Shown(r) return r ~= nil and r.IsShown ~= nil and r:IsShown() == true end

function C:FocusList()
    local out = {}
    if not self:IsShown() then return out end
    local function Add(r, label, edit)
        if Shown(r) then out[#out + 1] = { region = r, label = label, edit = edit } end
    end
    Add(self.search, L["Search"], true)
    Add(self.searchButton, L["Search"]); Add(self.settingsButton, L["Settings"])
    Add(self.helpButton, L["Help"]); Add(self.closeButton, L["Close"])
    for _, t in ipairs(C.TABS) do Add(self.tabs[t[1]], t[2]) end
    if Shown(self.subbar) then
        for _, t in ipairs(C.PROF_TABS) do Add(self.profButtons[t[1]], t[2]) end
    end
    for _, w in ipairs(self.widgets) do
        if Shown(w) then
            Add(w.up, L["Move this card up"]); Add(w.toggle, L["Fold or unfold this card"])
            for _, r in ipairs(w.rows) do if r.run then Add(r, r.label:GetText()) end end
            for _, b in ipairs(w.actions) do Add(b, b:GetText()) end
        end
    end
    Add(self.editorInput, L["Apply"], true)
    Add(self.editorApply, L["Apply"])
    Add(self.marketInput, L["Item id"], true)
    Add(self.marketAdd, L["Add to watchlist"])
    Add(self.refreshButton, L["Refresh"])
    return out
end

function C:ShowFocus(item)
    if not self.frame then return end
    local ring = self.focusRing
    if not ring then
        if not item then return end
        ring = CreateFrame("Frame", nil, self.frame, "BackdropTemplate")
        if ring.SetBackdrop then ring:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 }) end
        ring:SetFrameStrata("TOOLTIP")
        ring:EnableMouse(false)
        self.focusRing = ring
    end
    if not item then
        ring:Hide()
        self.focusRegion = nil
        return
    end
    local c = self:Contrast() and { 1, 1, 0 } or P.gold
    if ring.SetBackdropBorderColor then ring:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", item.region, "TOPLEFT", -3, 3)
    ring:SetPoint("BOTTOMRIGHT", item.region, "BOTTOMRIGHT", 3, -3)
    ring:Show()
    self.focusRegion = item.region
    local enter = item.region.GetScript and item.region:GetScript("OnEnter")
    if enter then pcall(enter, item.region) end
    if item.edit and item.region.SetFocus then item.region:SetFocus() end
end

function C:FocusMove(delta)
    local list = self:FocusList()
    if #list == 0 then self:ShowFocus(nil); return nil end
    local at = 0
    for i, item in ipairs(list) do if item.region == self.focusRegion then at = i end end
    local i
    if at == 0 then i = (delta or 1) >= 0 and 1 or #list
    else i = (at - 1 + (delta or 1)) % #list + 1 end
    local was = self.focusRegion
    if was and was.ClearFocus and was ~= list[i].region then was:ClearFocus() end
    self:ShowFocus(list[i])
    return list[i]
end

function C:FocusActivate()
    local r = self.focusRegion
    if not Shown(r) then return false end
    for _, item in ipairs(self:FocusList()) do
        if item.region == r then
            if item.edit then r:SetFocus(); return true end
            local click = r.GetScript and r:GetScript("OnClick")
            if click then
                local ok, err = pcall(click, r, "LeftButton")
                if not ok then U.Report("key", err) end
            end
            -- The control may have gone (the view changed): keep the frame on what's there.
            if not Shown(r) or not self:IsShown() then self:ShowFocus(nil) end
            return true
        end
    end
    return false
end

function C:Key(key)
    key = tostring(key or "")
    if U.Fighting() then return false end
    if key == "ESCAPE" then self:Hide(); return true end
    if key == "TAB" then
        self:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
        return true
    end
    if (key == "ENTER" or key == "SPACE") and self.focusRegion then return self:FocusActivate() end
    return false
end
