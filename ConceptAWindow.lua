-- AetherGuide/ConceptAWindow.lua
-- What the Modern Glass dashboard (GlassDashboard.lua) draws through from
-- the Concept A files (ConceptA.lua has the overview): the icon atlas, the
-- route preview map, switching views and profession views, the refresh of
-- an open profession view, and moving through the controls with keys. The
-- Concept A window itself (its rail, card pool and layouts) is retired
-- (10-110).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Plain, Finite, Clamp = U.Safe, U.Plain, U.Finite, U.Clamp
local Panel, Text, Button = U.Panel, U.Text, U.Button
local P = C.Palette

local MAP_HEIGHT = 132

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



---------------------------------------------------------------------------
-- The map: the game's own map art when the client has it (at most 16
-- tiles), else a plain box. Numbered pins at the guide points; dots between
-- them in order (at most 64), never in Hardcore. Not a checked path.
---------------------------------------------------------------------------
function C:NewMap(parent)
    local w = Panel(parent, "panel")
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
-- Views
---------------------------------------------------------------------------
function C:SetTab(id)
    if E.CompanionNav and id=="atlas" then
        E.CompanionNav:Clear()
        self.tab,self.embedded,self.embedRows,self.embedTitle="atlas",nil,nil,nil
        if self.scroll then self.scroll:SetVerticalScroll(0) end
        self:Render()
        return true
    end
    for _, t in ipairs(C.TABS) do
        if t[1] == id then
            if E.CompanionNav then E.CompanionNav:Clear() end
            self.tab = id
            self.embedded, self.embedRows, self.embedTitle = nil, nil, nil
            if self.scroll then self.scroll:SetVerticalScroll(0) end
            self:Render()
            return true
        end
    end
    return false
end

function C:SetProfTab(id)
    self.profTab = id
    self.embedded, self.embedRows, self.embedTitle = nil, nil, nil
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    self:Render()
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
            if self.focusLabel~=item.label then self:ShowFocus(nil);return false end
            r.pressLabel,r.pressAction=nil,nil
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
