-- AetherGuide/VendorItems.lua
-- 10.0 (10-301) Which vendor sells which item. The data (AetherGuide_VendorItems,
-- written by tools/vendor_items.py from QuestieDB's Forever item data) is a
-- module that loads only when it's needed: a search (/ag find, /ag map, the
-- search box), or a buy list in the background, out of combat. Then:
--   * a search for "arrows", a reagent or an item's name finds the vendors
--     that sell it (ServicePins.lua marks them; /ag find says the nearest),
--   * the buy lists name the nearest vendor that sells each item, with its
--     spot (BuyList.lua), so a row can set a waypoint (10-304) and be put
--     under its town (10-305).
-- Vendors are those the service data places (AetherGuide_Services). Nothing
-- is made up: no prices, stock or restock times (the data has none).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local VI = { waiters = {} }
E.VendorItems = VI

VI.MODULE = "AetherGuide_VendorItems"
VI.MIN_WORD = 3      -- shorter words don't search item names
VI.MAX_ITEMS = 40    -- items one search looks at (the rest are counted)
VI.SAY = 3           -- vendors /ag find names

-- Words that name a kind of goods (the data's tag), English and plural.
VI.TAG_WORDS = {
    arrow = { "a" }, arrows = { "a" }, bullet = { "b" }, bullets = { "b" }, shot = { "b" }, shots = { "b" },
    ammo = { "a", "b" }, ammunition = { "a", "b" }, reagent = { "r" }, reagents = { "r" },
    bag = { "c" }, bags = { "c" }, quiver = { "q" }, quivers = { "q" }, pouch = { "q" },
}

local function P(v) return E.Plain(v) end
local function Fighting() return InCombatLockdown and P(InCombatLockdown()) == true end

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------

-- The data's two texts -> { name = {[item] = "name"}, tag = {[item] = "a"},
-- list = {[item] = "npc,npc,..." in base 36}, order = {item, ...} }. A
-- vendor list is read only when it's asked for (VI.SellerList): that keeps
-- the loaded data small.
function VI.Parse(items, sets)
    local shared = {}
    for line in tostring(sets or ""):gmatch("[^\n]+") do shared[#shared + 1] = line end
    local d = { name = {}, tag = {}, list = {}, order = {}, read = {} }
    for id, tag, name, list in tostring(items or ""):gmatch("([%w]+)\t(%a?)\t([^\t\n]+)\t([^\n]+)") do
        local item = tonumber(id, 36)
        local ref = list:match("^=(%w+)$")
        if ref then list = shared[tonumber(ref, 36) or 0] or "" end
        if item and list ~= "" then
            d.name[item], d.list[item] = name, list
            if tag ~= "" then d.tag[item] = tag end
            d.order[#d.order + 1] = item
        end
    end
    return d
end

-- The vendors (npc ids) that sell an item, or nil. Pure on d.
function VI.SellerList(d, item)
    item = tonumber(item)
    local done = item and d.read[item]
    if done then return done end
    local text = item and d.list[item]
    if not text then return nil end
    local out = {}
    for v in text:gmatch("[%w]+") do out[#out + 1] = tonumber(v, 36) end
    d.read[item] = out
    return out
end

-- A word's forms: "arrows" also finds "Arrow". Pure.
local function Forms(w)
    local out = { w }
    if #w > VI.MIN_WORD and w:sub(-1) == "s" then out[2] = w:sub(1, -2) end
    if #w > 4 and w:sub(-3) == "ies" then out[#out + 1] = w:sub(1, -4) .. "y" end
    return out
end

-- The items that fit the words: a goods word ("arrows", "reagents") by the
-- item's kind or its name; other words must all be in the item's name.
-- Returns the items (at most VI.MAX_ITEMS, in id order) and how many fit. Pure.
function VI.Find(d, words)
    if type(d) ~= "table" or type(words) ~= "table" then return {}, 0 end
    local tags, plain = {}, {}
    for _, w in ipairs(words) do
        w = tostring(w):lower()
        if VI.TAG_WORDS[w] then
            tags[#tags + 1] = { set = VI.TAG_WORDS[w], forms = Forms(w) }
        elseif #w >= VI.MIN_WORD then
            plain[#plain + 1] = Forms(w)
        end
    end
    if #tags == 0 and #plain == 0 then return {}, 0 end
    local out, n = {}, 0
    for _, item in ipairs(d.order) do
        local name = d.name[item]:lower()
        local ok = true
        for _, t in ipairs(tags) do
            local hit = false
            for _, k in ipairs(t.set) do if d.tag[item] == k then hit = true; break end end
            if not hit then for _, f in ipairs(t.forms) do if name:find(f, 1, true) then hit = true; break end end end
            if not hit then ok = false; break end
        end
        if ok then
            for _, forms in ipairs(plain) do
                local hit = false
                for _, f in ipairs(forms) do if name:find(f, 1, true) then hit = true; break end end
                if not hit then ok = false; break end
            end
        end
        if ok then
            n = n + 1
            if #out < VI.MAX_ITEMS then out[#out + 1] = item end
        end
    end
    return out, n
end

-- { [npc] = true } of the vendors that sell any of the items. Pure.
function VI.Sellers(d, items)
    local out = {}
    for _, item in ipairs(items or {}) do
        for _, npc in ipairs(VI.SellerList(d, item) or {}) do out[npc] = true end
    end
    return out
end

-- The nearest of spots { { map, rec } }: yardsTo(spot) -> yards from you, or
-- nil (unknown, another continent); here: your map (or nil). Same map
-- first, then by yards, then any. Returns the spot and its yards. Pure.
function VI.Nearest(spots, yardsTo, here)
    local best, bestYards, bestRank
    for _, sp in ipairs(spots or {}) do
        local yards = yardsTo and yardsTo(sp) or nil
        local rank = (here and sp.map == here) and 0 or yards and 1 or 2
        if not best or rank < bestRank or (rank == bestRank and yards and (not bestYards or yards < bestYards)) then
            best, bestYards, bestRank = sp, yards, rank
        end
    end
    return best, bestYards
end

---------------------------------------------------------------------------
-- The data
---------------------------------------------------------------------------

-- The parsed data: loaded now when `load` (a search: out of combat), else
-- only when something has loaded it already.
function VI:Data(load)
    if self.data then return self.data end
    local raw = E.VendorItemsData
    if not raw and load and not Fighting() then
        local R = E.ReferenceWorld
        if R and R.Load then pcall(R.Load, R, VI.MODULE) end
        raw = E.VendorItemsData
    end
    if type(raw) ~= "table" or type(raw.items) ~= "string" then return nil end
    self.data = VI.Parse(raw.items, raw.sets)
    -- The text isn't needed once it's read.
    raw.items, raw.sets = nil, nil
    return self.data
end

function VI:Loaded() return self.data ~= nil or E.VendorItemsData ~= nil end

-- Load the data in the background (a piece a frame, never in combat:
-- Modules.lua); each owner's ready() runs once it's there. True when the
-- data is there already.
function VI:Want(owner, ready)
    if self:Data(false) then return true end
    if owner then self.waiters[owner] = ready end
    if self.loading then return false end
    local function Done()
        self.loading = nil
        if not self:Data(false) then return end
        self:Where() -- the vendors' spots (the service data), while out of combat
        local list = self.waiters
        self.waiters = {}
        for _, fn in pairs(list) do if type(fn) == "function" then pcall(fn) end end
    end
    if E.QueueModule and E.GetModule and E:GetModule(VI.MODULE) then
        self.loading = E:QueueModule(VI.MODULE, Done) == true or nil
    end
    return false
end

local function Side()
    local f = UnitFactionGroup and P(UnitFactionGroup("player"))
    return (f == "Horde" or f == "Alliance") and f or nil
end

-- Where each vendor stands: { [npc] = { { map, rec } } } from the service data.
function VI:Where()
    if self.where then return self.where end
    local R = E.ReferenceWorld
    local services = R and (R.services or (not Fighting() and R.Data and R:Data("services")))
    if type(services) ~= "table" then return {} end
    local out = {}
    for map, list in pairs(services) do
        for _, rec in ipairs(list) do
            if rec[3] == "vendor" then
                local s = out[rec[1]]
                if not s then s = {}; out[rec[1]] = s end
                s[#s + 1] = { map = map, rec = rec }
            end
        end
    end
    self.where = out
    return out
end

-- The spots of the vendors that sell an item, on your side.
function VI:Spots(item, side)
    local d = self:Data(false)
    if not d then return {} end
    side = side or Side()
    local where, out = self:Where(), {}
    for _, npc in ipairs(VI.SellerList(d, item) or {}) do
        for _, sp in ipairs(where[npc] or {}) do
            local s = sp.rec[4]
            if not side or s == "" or s == "Both" or s == side then out[#out + 1] = sp end
        end
    end
    return out
end

-- Where you are: { map, x, y } (0-100), or nil.
local function Here()
    local R = E.ReferenceWorld
    if not (R and R.PlayerPoint) then return nil end
    local map, x, y = R:PlayerPoint()
    if map and x and y then return { map = map, x = x * 100, y = y * 100 } end
end

-- Yards from here to a spot: across maps of one continent (the game's world
-- positions), else on the same map by its size; nil when it can't be told.
local function YardsFrom(here)
    if not here then return nil end
    return function(sp)
        local QI = E.QuestIntel
        if QI and QI.Between then
            local ok, d = pcall(QI.Between, here.map, here.x, here.y, sp.map, sp.rec[5], sp.rec[6])
            if ok and tonumber(d) then return tonumber(d) end
        end
        if sp.map == here.map then
            local W = E.World
            local w, h = 1000, 1000
            if W and W.MapYards then w, h = W.MapYards(sp.map) end
            local dx, dy = (sp.rec[5] - here.x) / 100 * w, (sp.rec[6] - here.y) / 100 * (h or w)
            return math.sqrt(dx * dx + dy * dy)
        end
    end
end
VI.Here = Here

-- The nearest vendor that sells an item: { npc, name, map, x, y, title,
-- yards }, or nil (the data isn't loaded, or no vendor on your side).
-- here: { map, x, y } in 0-100 (default: where you are).
function VI:NearestSpot(item, here)
    local spots = self:Spots(item)
    if #spots == 0 then return nil end
    here = here or Here()
    local sp, yards = VI.Nearest(spots, YardsFrom(here), here and here.map)
    if not sp then return nil end
    local r = sp.rec
    return { npc = r[1], name = r[2], map = sp.map, x = r[5], y = r[6], title = r[7], yards = yards }
end

function VI:Sells(item)
    local d = self:Data(false)
    return d ~= nil and d.list[tonumber(item)] ~= nil
end

-- The vendors a search's words find, for the map marks: { [npc] = true } or nil.
function VI:SellersFor(words)
    local d = self:Data(true)
    if not d then return nil end
    local items = VI.Find(d, words)
    if #items == 0 then return nil end
    return VI.Sellers(d, items), items
end

local function ZoneName(map)
    local W = E.World
    if W and W.ZoneName then
        local ok, n = pcall(W.ZoneName, map)
        if ok and n then return n end
    end
    return "#" .. tostring(map)
end

-- "Sold by Corina Steele: Elwynn Forest (42, 66)". Pure but for the words.
function VI.SpotText(spot)
    if not spot then return nil end
    local text = (L["Sold by %s"]):format(spot.name)
    if spot.map then text = text .. ": " .. (L["%s (%.0f, %.0f)"]):format(ZoneName(spot.map), spot.x or 0, spot.y or 0) end
    return text
end

-- /ag find: the nearest vendors selling what the words name, in chat.
-- Returns true when it said something.
function VI:Say(query)
    local SP = E.ServicePins
    local q = SP and SP.Parse and SP.Parse(query)
    if not q or (q.kind and q.kind ~= "vendor") or #q.words == 0 then return false end
    local d = self:Data(true)
    if not d then return false end
    local items, n = VI.Find(d, q.words)
    if #items == 0 then return false end
    local here = Here()
    local said = 0
    for _, item in ipairs(items) do
        if said >= VI.SAY then break end
        local spot = self:NearestSpot(item, here)
        if spot then
            said = said + 1
            local line = d.name[item] .. ": " .. VI.SpotText(spot)
            if spot.yards then line = line .. ", " .. (L["%d yards away"]):format(math.floor(spot.yards + 0.5)) end
            AetherGuide.Out("  " .. line)
        end
    end
    if said > 0 and n > said then AetherGuide.Out("  " .. (L["%d more items fit."]):format(n - said)) end
    return said > 0
end
