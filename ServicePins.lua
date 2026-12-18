-- AetherGuide/ServicePins.lua
-- Vendors, trainers, flight masters and innkeepers on the world map (9.0),
-- from the reference service data (AetherGuide_Services). Small round marks,
-- one colour per kind, no letters; marks that would sit on top of each other
-- become one mark with a count, which splits as the map zooms in. Only on
-- zone maps, at most 60 marks a map, under the guide's own pins and lines.
-- A big city has more services than fit (10.0): at the map's widest view
-- you see the nearest of each kind, of what each vendor sells, of each
-- trainer profession and your own class's trainer (SP.FIT marks at most),
-- and the rest come in as you zoom in.
--
-- The setting is a choice: off (the default), only for what you search for
-- (/ag find, /ag know, the Modern Glass search box), or always (with the
-- kinds you pick). Nothing here opens the map or any Blizzard window: a
-- search says it's on your map and you open the map yourself.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = { pool = {}, used = 0 }
E.ServicePins = SP

SP.SIZE = 9          -- a mark, in pixels at map scale 1
SP.CLUSTER_SIZE = 12 -- a mark that stands for several
SP.CLUSTER_PX = 12   -- marks closer than this on screen become one (never less than a mark, so none overlap)
SP.MAX = 60          -- marks on one map
SP.FIT = 24          -- services a map shows all of; past that, the nearest of each first (10.0)
SP.TOOLTIP_MAX = 10  -- names listed in a cluster's tooltip
SP.KINDS = { "vendor", "trainer", "flight", "inn" }
SP.KIND_SETTING = { vendor = "servicePinVendors", trainer = "servicePinTrainers", flight = "servicePinFlights", inn = "servicePinInns" }
SP.KIND_LABEL = { vendor = L["Vendor"], trainer = L["Trainer"], flight = L["Flight master"], inn = L["Innkeeper"] }
-- Bright fills inside a thin dark ring: the ring stands out on light map
-- art, the fill on dark art (tests/service_pins_test.lua checks both).
SP.COLORS = {
    vendor = { 1.00, 0.69, 0.13 },  -- amber
    trainer = { 0.30, 0.78, 1.00 }, -- sky blue
    flight = { 0.97, 0.97, 0.97 },  -- white
    inn = { 1.00, 0.47, 0.75 },     -- pink
    mixed = { 0.80, 0.80, 0.80 },   -- several kinds in one mark
}
SP.OUTLINE = { 0.06, 0.05, 0.04, 0.95 }
SP.ART = "Interface\\AddOns\\AetherGuide\\Art\\RoundFill"

local function P(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local function Redraw() if E.RefreshWorldMapPins then E:RefreshWorldMapPins() end end
E:RegisterSetting({
    key = "servicePins", section = "map", default = "off",
    label = L["Vendors and trainers on the map"],
    tooltip = L["Small marks on zone maps for vendors, trainers, flight masters and innkeepers. Only when I search: what you look for with /ag find, /ag know, /ag map or the search box shows until you close the map."],
    choices = { { value = "off", label = L["Off"] }, { value = "search", label = L["Only when I search"] }, { value = "always", label = L["Always"] } },
    onChange = function(v) if v ~= "search" then SP:Clear(true) end; Redraw() end,
})
for _, kind in ipairs(SP.KINDS) do
    local labels = { vendor = L["Map marks: vendors"], trainer = L["Map marks: trainers"], flight = L["Map marks: flight masters"], inn = L["Map marks: innkeepers"] }
    E:RegisterSetting({
        key = SP.KIND_SETTING[kind], section = "map", default = true,
        label = labels[kind],
        tooltip = L["Which kinds show when vendors and trainers on the map is set to Always. A search shows what you asked for."],
        onChange = Redraw,
    })
end

function SP.Mode()
    local v = E:GetSetting("servicePins")
    if v == "search" or v == "always" then return v end
    return "off"
end

---------------------------------------------------------------------------
-- What a search asks for
---------------------------------------------------------------------------
-- Words that name a kind (English, and the game language's).
local KIND_WORDS = {
    trainer = "trainer", trainers = "trainer", train = "trainer", training = "trainer",
    vendor = "vendor", vendors = "vendor", merchant = "vendor", merchants = "vendor", shop = "vendor", shops = "vendor", seller = "vendor",
    flight = "flight", flights = "flight", flightmaster = "flight", gryphon = "flight", hippogryph = "flight",
    inn = "inn", inns = "inn", innkeeper = "inn", innkeepers = "inn",
}
local FILLER = { master = true, masters = true, path = true, the = true, a = true, ["for"] = true, near = true, nearest = true, me = true, find = true, where = true, is = true }
-- What a vendor sells, as the titles in the data say it.
local GOODS = {
    ammo = { "bowyer", "gunsmith", "arrow", "bullet", "gun" }, arrows = { "bowyer", "arrow", "bow" }, bullets = { "gunsmith", "gun", "bullet" },
    food = { "food", "baker", "butcher", "innkeeper", "cook", "bread", "cheese", "fruit", "mushroom", "fungus" },
    drink = { "drink", "bartender", "barmaid", "innkeeper", "wine", "ale" }, water = { "drink", "bartender", "barmaid", "innkeeper" },
    reagents = { "reagent" }, reagent = { "reagent" }, poison = { "poison" }, poisons = { "poison" },
    repair = { "armorer", "weaponsmith", "blacksmith", "weapon", "armor" }, repairs = { "armorer", "weaponsmith", "blacksmith", "weapon", "armor" },
    bags = { "bag", "tradesman", "trade supplies", "general" }, bag = { "bag", "tradesman", "trade supplies", "general" },
}
local function Lower(s) return tostring(s or ""):lower() end
-- A word, and its stem for profession names ("tailoring" finds "Tailor",
-- "herbalism" finds "Herbalist", "alchemy" finds "Alchemist").
local function Forms(w)
    local out = { w }
    if #w >= 6 then
        local stem = w:match("^(.-)ing$") or w:match("^(.-)ism$") or w:match("^(.-)ist$") or w:match("^(.-)y$")
        if stem and #stem >= 4 then out[#out + 1] = stem end
    end
    return out
end

-- query -> { kind = "trainer" or nil, words = { ... }, text = "..." } or nil.
function SP.Parse(query)
    local text = Lower(query):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local local_kinds = {}
    for _, kind in ipairs(SP.KINDS) do
        local word = Lower(SP.KIND_LABEL[kind])
        if word ~= "" then local_kinds[word] = kind end
    end
    local q = { text = text, words = {} }
    local rest = text
    for phrase, kind in pairs(local_kinds) do
        if phrase:find(" ", 1, true) then
            local s, e = rest:find(phrase, 1, true)
            if s then q.kind = q.kind or kind; rest = rest:sub(1, s - 1) .. " " .. rest:sub(e + 1) end
        end
    end
    for w in rest:gmatch("%S+") do
        local kind = KIND_WORDS[w] or local_kinds[w]
        if kind then q.kind = q.kind or kind
        elseif not FILLER[w] then q.words[#q.words + 1] = w end
    end
    if rest:find("wind rider", 1, true) then q.kind = "flight" end
    return q
end

-- Does one service record fit the search?
function SP.Matches(q, s)
    if not q then return false end
    if q.kind and s[3] ~= q.kind then return false end
    if not q.kind and #q.words == 0 then return false end
    -- 10.0: a vendor that sells an item the words name (VendorItems.lua).
    if q.sellers and s[3] == "vendor" and q.sellers[s[1]] then return true end
    local hay = Lower(s[2]) .. " " .. Lower(s[7])
    for _, w in ipairs(q.words) do
        local found = false
        for _, f in ipairs(Forms(w)) do if hay:find(f, 1, true) then found = true; break end end
        if not found and GOODS[w] then
            for _, g in ipairs(GOODS[w]) do if hay:find(g, 1, true) then found = true; break end end
        end
        if not found then return false end
    end
    return true
end

---------------------------------------------------------------------------
-- The services on a map
---------------------------------------------------------------------------
local function Faction() return P(UnitFactionGroup and UnitFactionGroup("player")) or "Both" end

-- Zone maps only: no marks on a continent or the world.
function SP.IsZoneMap(mid)
    if not mid then return false end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mid)
    local t = info and tonumber(P(info.mapType))
    if t and t <= 2 then return false end -- cosmic 0, world 1, continent 2
    return true
end

-- The same NPC listed twice in one spot (an innkeeper is a vendor too)
-- shows once, as the more useful kind.
local RANK = { inn = 4, flight = 3, trainer = 2, vendor = 1 }
local function Dedupe(list)
    local out, at = {}, {}
    for _, s in ipairs(list) do
        local key = tostring(s[1]) .. "@" .. tostring(s[5]) .. "," .. tostring(s[6])
        local i = at[key]
        if not i then out[#out + 1] = s; at[key] = #out
        elseif (RANK[s[3]] or 0) > (RANK[out[i][3]] or 0) then out[i] = s end
    end
    return out
end

-- The services to show on map mid now: { record, ... }, the nearest to you
-- first when you're on that map.
function SP:List(mid)
    local mode = self.Mode()
    if mode == "off" or not self.IsZoneMap(mid) then return {} end
    if mode == "search" and not self.search then return {} end
    local R = E.ReferenceWorld
    if not (R and R.Services) then return {} end
    local out = {}
    for _, s in ipairs(R:Services(mid, nil, Faction())) do
        if mode == "search" then
            if self.Matches(self.search, s) then out[#out + 1] = s end
        elseif E:GetSetting(self.KIND_SETTING[s[3]] or "") ~= false and self.KIND_SETTING[s[3]] then
            out[#out + 1] = s
        end
    end
    out = Dedupe(out)
    local pm, x, y
    if R.PlayerPoint then pm, x, y = R:PlayerPoint() end
    if pm == mid and x and y then
        local d = {}
        for _, s in ipairs(out) do d[s] = (s[5] / 100 - x) ^ 2 + (s[6] / 100 - y) ^ 2 end
        table.sort(out, function(a, b) return d[a] < d[b] end)
    end
    return out
end

---------------------------------------------------------------------------
-- Which marks fit (10.0): the nearest of each kind first
---------------------------------------------------------------------------
local RANK_WORDS = { journeyman = true, expert = true, artisan = true, master = true, apprentice = true, grand = true }
SP.CLASSES = { warrior = true, paladin = true, hunter = true, rogue = true, priest = true, shaman = true, mage = true, warlock = true, druid = true }
-- Trainers that teach a class's spells under another title.
local CLASS_OF = { portal = "mage", pet = "hunter" }

-- What a vendor sells, for picking the nearest of each (words in the
-- data's titles).
SP.VENDOR_GOODS = {
    { "repair", { "armorer", "weaponsmith", "blacksmith", "weapon", "armor", "shield", "mail", "plate" } },
    { "food", { "food", "baker", "butcher", "cook", "bread", "cheese", "fruit", "mushroom", "fungus", "drink", "bartender", "barmaid", "wine", "ale", "brew", "fish" } },
    { "reagent", { "reagent" } },
    { "ammo", { "bowyer", "gunsmith", "arrow", "bullet", "gun", "bow" } },
    { "poison", { "poison" } },
    { "supplies", { "general", "trade", "tradesman", "bag", "supplies", "goods" } },
}

-- What a service counts as when picking the nearest of each: its kind; for
-- a vendor what it sells; for a trainer what it teaches ("Expert
-- Alchemist" and "Journeyman Alchemist" are both "alchemist"). Returns the
-- key and, for a class trainer, the class. Pure.
function SP.Category(s)
    local kind = tostring(s[3] or "")
    if kind == "vendor" then
        local title = Lower(s[7])
        for _, g in ipairs(SP.VENDOR_GOODS) do
            for _, w in ipairs(g[2]) do if title:find(w, 1, true) then return "vendor:" .. g[1] end end
        end
        return "vendor"
    end
    if kind ~= "trainer" then return kind end
    local words = {}
    for w in Lower(s[7]):gmatch("[%a']+") do if w ~= "trainer" then words[#words + 1] = w end end
    while #words > 1 and RANK_WORDS[words[1]] do table.remove(words, 1) end
    local last = words[#words]
    if not last then return "trainer:" end
    if last == "master" or last == "crafter" then last = table.concat(words, " ") end
    last = CLASS_OF[last] or last
    return "trainer:" .. last, SP.CLASSES[last] and last or nil
end

-- list (nearest first) -> the services to show at a zoom (0-1), and how
-- many wait for a closer one. A map whose services fit (SP.FIT) shows them
-- all. Otherwise: at the widest view the nearest of each kind, of what
-- each vendor sells and of each trainer profession (and your own class's
-- trainer; other classes' can't train you), up to SP.FIT; zooming in adds
-- the rest in order (other classes' trainers last), up to SP.MAX zoomed all
-- the way in. The list's order is kept. Pure.
function SP.Pick(list, zoom, class)
    if #list <= SP.FIT then return list, 0 end
    zoom = math.max(0, math.min(1, tonumber(zoom) or 0))
    class = class and Lower(class) or nil
    local take, seen, n, other = {}, {}, 0, {}
    for i, s in ipairs(list) do
        local key, cls = SP.Category(s)
        if cls and class and cls ~= class then other[i] = true
        elseif not seen[key] and n < SP.FIT then seen[key] = true; take[i] = true; n = n + 1 end
    end
    local budget = n + math.floor((SP.MAX - n) * zoom + 0.5)
    for pass = 1, 2 do
        for i in ipairs(list) do
            if n >= budget then break end
            if not take[i] and (pass == 2 or not other[i]) then take[i] = true; n = n + 1 end
        end
    end
    local out = {}
    for i, s in ipairs(list) do if take[i] then out[#out + 1] = s end end
    return out, #list - #out
end

local function PlayerClass()
    if not UnitClass then return nil end
    local _, token = UnitClass("player")
    token = P(token)
    return type(token) == "string" and token:lower() or nil
end

-- Groups of services closer than SP.CLUSTER_PX on screen to a group's
-- middle. w, h: the map's size in canvas units; scale: canvas units to
-- screen pixels. Each group: { x, y (0-100, the middle of its services),
-- items = { record, ... } }. At most SP.MAX groups; the order of list is kept.
function SP.Cluster(list, w, h, scale)
    local groups, limit = {}, SP.CLUSTER_PX
    local px = (w or 0) * (scale or 1) / 100
    local py = (h or 0) * (scale or 1) / 100
    for _, s in ipairs(list) do
        local x, y = tonumber(s[5]) or 0, tonumber(s[6]) or 0
        local home
        for _, g in ipairs(groups) do
            local dx, dy = (x - g.x) * px, (y - g.y) * py
            if dx * dx + dy * dy < limit * limit then home = g; break end
        end
        if home then
            local n = #home.items
            home.items[n + 1] = s
            home.x, home.y = (home.x * n + x) / (n + 1), (home.y * n + y) / (n + 1)
        elseif #groups < SP.MAX then groups[#groups + 1] = { x = x, y = y, items = { s } } end
    end
    return groups
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function Canvas()
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    return sc and (sc.Child or sc), sc
end

-- Canvas units to screen pixels, and how far in the map is zoomed (0-1).
function SP.Zoom()
    local _, sc = Canvas()
    local scale, zoom = 1, 0
    if sc and sc.GetCanvasScale then scale = tonumber(P(sc:GetCanvasScale())) or 1 end
    if sc and sc.GetCanvasZoomPercent then zoom = tonumber(P(sc:GetCanvasZoomPercent())) or 0 end
    if scale <= 0 then scale = 1 end
    return scale, math.max(0, math.min(1, zoom))
end

-- The layer the marks sit on: above the map, under the route lines (+9),
-- the guide's pins and the waypoint (+10 and up).
function SP:Layer()
    if self.layer then return self.layer end
    local canvas = Canvas()
    if not canvas then return nil end
    local f = CreateFrame("Frame", "AetherGuideServicePins", canvas)
    f:SetAllPoints(canvas)
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 0) + 4)
    self.layer = f
    return f
end

local function KindOf(g)
    local kind = g.items[1][3]
    for _, s in ipairs(g.items) do if s[3] ~= kind then return "mixed" end end
    return kind
end

local function Coords(s) return (" %.1f, %.1f"):format(tonumber(s[5]) or 0, tonumber(s[6]) or 0) end
-- "Trainer: Mining Trainer", or just "Vendor" when the data has no title.
function SP.What(s)
    local kind = SP.KIND_LABEL[s[3]] or tostring(s[3])
    local title = tostring(s[7] or "")
    if title == "" or Lower(title) == Lower(kind) then return kind end
    return kind .. ": " .. title
end

local function Tip(self)
    local g = self.group
    if not g then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if #g.items == 1 then
        local s = g.items[1]
        local c = SP.COLORS[s[3]] or SP.COLORS.mixed
        GameTooltip:AddLine(tostring(s[2]), c[1], c[2], c[3])
        GameTooltip:AddLine(SP.What(s), 0.92, 0.92, 0.92)
        GameTooltip:AddLine(Coords(s):sub(2), 0.7, 0.7, 0.7)
    else
        GameTooltip:AddLine((L["%d services here"]):format(#g.items), 1, 0.82, 0)
        for i, s in ipairs(g.items) do
            if i > SP.TOOLTIP_MAX then
                GameTooltip:AddLine((L["and %d more"]):format(#g.items - SP.TOOLTIP_MAX), 0.7, 0.7, 0.7)
                break
            end
            local c = SP.COLORS[s[3]] or SP.COLORS.mixed
            GameTooltip:AddDoubleLine(tostring(s[2]), SP.What(s), c[1], c[2], c[3], 0.85, 0.85, 0.85)
        end
        GameTooltip:AddLine(L["Zoom in to split them."], 0.7, 0.7, 0.7)
    end
    if (SP.waiting or 0) > 0 then
        GameTooltip:AddLine((L["%d more marks show as you zoom in."]):format(SP.waiting), 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine(L["Reference location; verify service and access."], 1, 0.8, 0.4, true)
    GameTooltip:Show()
end

local function Acquire(i, layer)
    local pin = SP.pool[i]
    if pin then return pin end
    pin = CreateFrame("Button", nil, layer)
    pin:SetSize(SP.SIZE, SP.SIZE)
    local ring = pin:CreateTexture(nil, "BACKGROUND")
    ring:SetTexture(SP.ART)
    ring:SetAllPoints()
    ring:SetVertexColor(SP.OUTLINE[1], SP.OUTLINE[2], SP.OUTLINE[3], SP.OUTLINE[4])
    pin.ring = ring
    local fill = pin:CreateTexture(nil, "ARTWORK")
    fill:SetTexture(SP.ART)
    fill:SetPoint("TOPLEFT", 1.5, -1.5)
    fill:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    pin.fill = fill
    local count = pin:CreateFontString(nil, "OVERLAY")
    local font = (GameFontNormalSmall and GameFontNormalSmall.GetFont and GameFontNormalSmall:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    count:SetFont(font, 7, "")
    count:SetTextColor(0.05, 0.05, 0.05)
    count:SetPoint("CENTER", 0, 0)
    pin.count = count
    pin:SetScript("OnEnter", Tip)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    SP.pool[i] = pin
    return pin
end

function SP:HideAll()
    for _, pin in ipairs(self.pool) do pin:Hide(); pin.group = nil end
    self.used, self.waiting = 0, 0
    if self.chip then self.chip:Hide() end
end

-- Draws the marks for map mid on the world map (shown or not, the marks
-- wait on their layer). Returns the number of marks.
function SP:Draw(mid)
    self:HideAll()
    if not mid then return 0 end
    local list = self:List(mid)
    if self.search and self.Mode() == "search" and WorldMapFrame and P(WorldMapFrame:IsShown()) == true then
        self.searchSeen = true
        self:ShowChip()
    end
    if #list == 0 then return 0 end
    local layer = self:Layer()
    if not layer then return 0 end
    local w, h = layer:GetWidth(), layer:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return 0 end
    local scale, zoom = self.Zoom()
    local shown, waiting = self.Pick(list, zoom, PlayerClass())
    self.waiting = waiting
    local groups = self.Cluster(shown, w, h, scale)
    -- A mark keeps its size on screen as the map zooms, growing a little
    -- when zoomed all the way in; the canvas scales it, so undo that.
    local s = (1 + zoom / 3) / scale
    for i, g in ipairs(groups) do
        local pin = Acquire(i, layer)
        local kind = KindOf(g)
        local c = self.COLORS[kind] or self.COLORS.mixed
        local many = #g.items > 1
        local size = many and self.CLUSTER_SIZE or self.SIZE
        pin.group, pin.kind = g, kind
        pin:SetSize(size, size)
        pin:SetScale(s)
        pin.markScale = s
        pin.fill:SetVertexColor(c[1], c[2], c[3], 1)
        pin.count:SetText(many and tostring(#g.items) or "")
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", layer, "TOPLEFT", g.x * w / 100 / s, -g.y * h / 100 / s)
        pin:Show()
    end
    self.used = #groups
    return #groups
end

-- The world map's own refresh draws the marks with the other layers.
if E.AddMapLayer then
    E:AddMapLayer({ id = "servicePins",
        show = function(_, mid) SP:Draw(mid) end,
        hide = function() SP:HideAll() end })
end

---------------------------------------------------------------------------
-- Searches
---------------------------------------------------------------------------
local function ZoneName(mid)
    local info = mid and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mid)
    return info and P(info.name) or nil
end

-- The map a search counts on: the one you're on, or the one open.
local function SearchMap()
    local R = E.ReferenceWorld
    local mid = R and R.PlayerPoint and R:PlayerPoint()
    if not mid and WorldMapFrame and P(WorldMapFrame:IsShown()) == true and WorldMapFrame.GetMapID then
        mid = P(WorldMapFrame:GetMapID())
    end
    return mid
end

-- A search from /ag find, /ag know or the search box. Only with "Only when
-- I search": the services that match show on the map until it's closed or
-- cleared. A search that names a kind ("trainer", "innkeeper") and finds
-- nothing says so; other searches that find no service leave the map alone.
-- Returns the number found on your zone's map.
function SP:FromSearch(query)
    if self.Mode() ~= "search" then return 0 end
    local q = self.Parse(query)
    if not q then return 0 end
    -- The vendors that sell what the words name ("arrows", "Simple Wood").
    local VI = E.VendorItems
    if VI and #q.words > 0 and (not q.kind or q.kind == "vendor") then
        local ok, sellers = pcall(VI.SellersFor, VI, q.words)
        if ok and sellers then q.sellers = sellers end
    end
    local mid = SearchMap()
    local R = E.ReferenceWorld
    local found = 0
    if mid and R and R.Services and self.IsZoneMap(mid) then
        local seen = {}
        for _, s in ipairs(R:Services(mid, nil, Faction())) do
            local key = tostring(s[1]) .. "@" .. tostring(s[5]) .. "," .. tostring(s[6])
            if not seen[key] and self.Matches(q, s) then seen[key] = true; found = found + 1 end
        end
    end
    local zone = ZoneName(mid) or L["this zone"]
    if found == 0 then
        if q.kind then
            self:Clear(true)
            E:Print((L["No %s on the map of %s."]):format(q.text, zone))
        end
        return 0
    end
    self.search, self.searchSeen = q, false
    E:Print((L["Shown on your map: %d for \"%s\" in %s. Open the map to see them; /ag map clear hides them."]):format(found, q.text, zone))
    if WorldMapFrame and P(WorldMapFrame:IsShown()) == true then Redraw() end
    return found
end

-- Clear: the search's marks go. quiet: no chat line.
function SP:Clear(quiet)
    local had = self.search ~= nil
    self.search, self.searchSeen = nil, false
    if self.chip then self.chip:Hide() end
    if had then
        if not quiet then E:Print(L["Search marks cleared from the map."]) end
        if WorldMapFrame and P(WorldMapFrame:IsShown()) == true then Redraw() end
    end
    return had
end

-- On the open map while a search shows: what it's for, and Clear.
function SP:ShowChip()
    local _, sc = Canvas()
    if not sc then return end
    local chip = self.chip
    if not chip then
        chip = CreateFrame("Button", "AetherGuideServiceSearchChip", sc, "BackdropTemplate")
        chip:SetHeight(20)
        chip:SetPoint("TOP", sc, "TOP", 0, -6)
        chip:SetFrameStrata("HIGH")
        chip:SetFrameLevel((sc.GetFrameLevel and sc:GetFrameLevel() or 0) + 30)
        local bg = chip:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.06, 0.85)
        local text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", 8, 0)
        chip.text = text
        chip:SetScript("OnClick", function() SP:Clear() end)
        chip:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(L["Click to clear the search marks."], 1, 1, 1)
            GameTooltip:Show()
        end)
        chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.chip = chip
    end
    chip.text:SetText((L["Map marks for \"%s\": click to clear"]):format(self.search and self.search.text or ""))
    local tw = chip.text.GetStringWidth and chip.text:GetStringWidth()
    tw = tonumber(P(tw)) or 0
    chip:SetWidth(math.max(120, tw + 16))
    chip:Show()
end

---------------------------------------------------------------------------
-- The world map: zooming re-groups the marks; closing it ends a search.
---------------------------------------------------------------------------
local function Viewed() return WorldMapFrame and WorldMapFrame.GetMapID and P(WorldMapFrame:GetMapID()) end
function SP:OnZoom()
    if self.Mode() == "off" or not (WorldMapFrame and P(WorldMapFrame:IsShown()) == true) then return end
    local scale = self.Zoom()
    if self.lastScale and math.abs(scale - self.lastScale) < 0.001 then return end
    self.lastScale = scale
    self:Draw(Viewed())
end
function SP:OnMapHidden()
    self.lastScale = nil
    if self.search and self.searchSeen then self:Clear(true) end
    if self.chip then self.chip:Hide() end
end
if WorldMapFrame then
    if WorldMapFrame.HookScript then WorldMapFrame:HookScript("OnHide", function() SP:OnMapHidden() end) end
    if WorldMapFrame.OnCanvasScaleChanged and hooksecurefunc then
        hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() SP:OnZoom() end)
    end
end

---------------------------------------------------------------------------
-- /ag map <words>: the same as a search, for the map only. /ag map clear.
---------------------------------------------------------------------------
E:RegisterSlash("map", function(rest)
    local text = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local low = text:lower()
    if low == "clear" then
        if not SP:Clear() then E:Print(L["No search marks on the map."]) end
        return
    end
    if SP.Mode() ~= "search" then
        E:Print(L["Set vendors and trainers on the map to Only when I search first (map settings)."])
        return
    end
    if text == "" then E:Print(L["Type /ag map and a trainer, vendor, flight master, innkeeper or name."]); return end
    SP:FromSearch(text)
end, L["vendors and trainers you name on the map (/ag map mining trainer, /ag map clear)"])
