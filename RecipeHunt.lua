-- AetherGuide/RecipeHunt.lua
-- 8.1 Mastery, phase 07 (professions), third part: getting the recipes you
-- still miss. Built on the recipe collection (RecipeCollection.lua), where
-- recipes come from (RecipeSources.lua), the trip (Itinerary.lua, ordered by
-- RouteOptimizer.lua) and the shared opportunities (Ascension.lua).
--
--   * Recipe expeditions (8063): the vendors on your side that sell recipes
--     you miss for your professions (ones you can learn now first, or within
--     RH.AHEAD points with "soon"), the vendors with the most first, put on
--     your trip in one go so the trip finds the quickest order. Recipes that
--     drop in the same zones are named on the way. /ag workshop hunt
--     [profession] [soon], /ag workshop hunt add. The Adventure Director
--     offers the best vendor stops too.
--   * Limited-stock recipes (8064): off until you turn on "Note limited-stock
--     recipes". Then, at a vendor, every recipe it has only a few of is noted
--     (how many, when), at most RH.MAX_VISITS visits for each recipe and
--     RH.MAX_KEYS recipes, on this computer only. From your own visits: how
--     often it was in stock, when you last saw it, and how soon it came back
--     after selling out, labelled as an estimate. /ag workshop stock [item].
--   * Rare recipes (8067): the recipes you miss that don't come from a
--     trainer or an everyday vendor: world drops (with the monsters' levels
--     and whether they fit yours), drops from named monsters, quests, and
--     vendors you've seen with limited stock, the ones you can learn now
--     and that fit your level first. /ag workshop rare [profession].
-- Everything comes from the Professions pack's data and what you've seen.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local WS, PD, RC, PMX = E.Workshop, E.ProfData, E.RecipeCollection, E.ProfMastery
if not (WS and PD and RC and PMX) then return end

local RH = {}
E.RecipeHunt = RH

RH.AHEAD = 25          -- "soon": recipes within this many points of your skill
RH.STOPS = 6           -- vendor stops an expedition adds at most
RH.MAX_VISITS = 20     -- visits kept per limited-stock recipe
RH.MAX_KEYS = 150      -- limited-stock recipes kept
RH.SAME_VISIT = 300    -- seconds: looking again this soon is the same visit
RH.SURE_VISITS = 5     -- visits before availability is called an estimate
RH.KEEP = 60           -- seconds the missing-recipe list is reused
RH.LEVEL_OVER = 5      -- a world drop fits up to this many levels above its monsters
RH.SHOW = 12

local Row = WS.Row

E:RegisterSetting({ key = "recipeStockWatch", section = "professions", default = false,
    label = L["Note limited-stock recipes"],
    tooltip = L["At a vendor, note the recipes it has only a few of, so AetherGuide learns how often they're there. Kept on this computer, a few visits per recipe."] })

---------------------------------------------------------------------------
-- What you miss (cached a moment; the window or a new recipe clears it)
---------------------------------------------------------------------------

-- Every recipe you miss in your professions: { { prof, r, skill } }. only: one profession.
function RH.MissingOf(data, profs, known, skillOf, faction)
    local out = {}
    for _, prof in ipairs(profs) do
        local skill = skillOf(prof)
        local c = RC.Collection(data, prof, known[prof], skill, faction)
        for _, r in ipairs(c.left) do out[#out + 1] = { prof = prof, r = r, skill = skill } end
    end
    return out
end

local cache
function RH:Missing(only)
    local now = (GetTime and GetTime()) or 0
    if not only and cache and now - cache.at < RH.KEEP then return cache.list end
    local profs = only and { only } or PMX.Mine()
    local list = RH.MissingOf(PD.data, profs, RC.Known(), function(p) return (PMX.Skill(p)) end, PMX.Faction())
    if not only then cache = { at = now, list = list } end
    return list
end
E:RegisterCallback("PROFESSION_WINDOW_READ", function() cache = nil end)
E:OnGameEvent("NEW_RECIPE_LEARNED", "RecipeHunt", function() cache = nil end)

---------------------------------------------------------------------------
-- Recipe expeditions (8063). Pure on the data.
---------------------------------------------------------------------------

-- Vendors by the recipe items they sell: { [item] = { npc } }. Pure.
function RH.VendorsByItem(data)
    local out = {}
    for nid, list in pairs(data.recipeVendors or {}) do
        for _, item in ipairs(list) do
            out[item] = out[item] or {}
            out[item][#out[item] + 1] = nid
        end
    end
    return out
end

-- Vendor stops for missing recipes: { { npc, n, recipes = { {prof, r} } } },
-- the vendor with the most recipes first. ahead: recipes up to skill + ahead
-- (0 = learnable now). Your side's vendors only, with a known place. Pure.
function RH.VendorStops(data, missing, faction, ahead)
    local RS = E.RecipeSources
    local byItem = RH.VendorsByItem(data)
    local stops, at = {}, {}
    for _, m in ipairs(missing) do
        local r = m.r
        if m.skill and (r.skill or 1) <= m.skill + (ahead or 0) then
            local items = RS and RS.ItemsFor(data, r.spell, r.item) or { r.item }
            local done = {}
            for _, item in ipairs(items) do
                for _, nid in ipairs(byItem[item] or {}) do
                    local n = data.npcs and data.npcs[nid]
                    if n and n.map and n.x and n.y and (not faction or not n.side or n.side == "Both" or n.side == faction) and not done[nid] then
                        done[nid] = true
                        local s = at[nid]
                        if not s then s = { npc = nid, n = n, recipes = {} }; at[nid] = s; stops[#stops + 1] = s end
                        s.recipes[#s.recipes + 1] = m
                    end
                end
            end
        end
    end
    table.sort(stops, function(a, b)
        if #a.recipes ~= #b.recipes then return #a.recipes > #b.recipes end
        return tostring(a.n.name) < tostring(b.n.name)
    end)
    -- A recipe sold by several vendors counts once: the first (biggest) stop keeps it.
    local taken, out = {}, {}
    for _, s in ipairs(stops) do
        local keep = {}
        for _, m in ipairs(s.recipes) do
            local key = tostring(m.r.spell or m.r.item)
            if not taken[key] then taken[key] = true; keep[#keep + 1] = m end
        end
        if #keep > 0 then s.recipes = keep; out[#out + 1] = s end
    end
    table.sort(out, function(a, b)
        if #a.recipes ~= #b.recipes then return #a.recipes > #b.recipes end
        return tostring(a.n.name) < tostring(b.n.name)
    end)
    return out
end

-- Missing recipes that drop in a zone: { {prof, r, who} }. Pure.
function RH.DropsIn(data, missing, zone)
    local RS = E.RecipeSources
    local out = {}
    for _, m in ipairs(missing) do
        for _, item in ipairs(RS and RS.ItemsFor(data, m.r.spell, m.r.item) or {}) do
            local src = data.sources and data.sources[item]
            if type(src) == "table" and src.dropZone == zone and src.drops and #src.drops > 0 then
                out[#out + 1] = { prof = m.prof, r = m.r, who = src.drops[1] }
                break
            end
        end
    end
    return out
end

function RH.RecipeNames(list, max)
    local names = {}
    for i, m in ipairs(list) do
        if i > (max or 3) then names[#names + 1] = (L["%d more"]):format(#list - (max or 3)); break end
        names[#names + 1] = tostring(m.r.name)
    end
    return table.concat(names, ", ")
end

-- The trip stops for an expedition: { {name, map, x, y, zone} }. Pure.
function RH.TripStops(stops, room)
    local out = {}
    for i, s in ipairs(stops) do
        if i > math.min(room or RH.STOPS, RH.STOPS) then break end
        out[#out + 1] = { name = (L["Recipes at %s: %s"]):format(tostring(s.n.name), RH.RecipeNames(s.recipes, 2)),
            map = s.n.map, x = s.n.x, y = s.n.y, zone = s.n.zone, recipeVendor = s.npc }
    end
    return out
end

local function HuntArgs(arg)
    arg = tostring(arg or ""):lower()
    local soon = arg:find("soon", 1, true) ~= nil
    local add = arg:match("^%s*add") ~= nil
    local rest = arg:gsub("soon", ""):gsub("^%s*add", ""):match("^%s*(.-)%s*$")
    return PMX.ProfFrom(rest ~= "" and rest or nil), soon, add, rest
end

function RH:Plan(only, soon)
    local missing = self:Missing(only)
    return RH.VendorStops(PD.data, missing, PMX.Faction(), soon and RH.AHEAD or 0), missing
end

function RH:AddToTrip(only, soon)
    local IT = E.Itinerary
    if not (IT and IT.AddStops and IT.Trip) then return 0 end
    local stops = self:Plan(only, soon)
    local have = {}
    for _, s in ipairs(IT.Trip().stops) do if s.recipeVendor then have[s.recipeVendor] = true end end
    local fresh = {}
    for _, s in ipairs(stops) do if not have[s.npc] then fresh[#fresh + 1] = s end end
    local room = IT.MAX and (IT.MAX - #IT.Trip().stops) or RH.STOPS
    if room <= 0 then return 0, #fresh end
    return IT:AddStops(RH.TripStops(fresh, room)), #fresh
end

function RH:HuntRows(arg, rows)
    local only, soon, add, rest = HuntArgs(arg)
    if rest ~= "" and not only then Row(rows, (L["Type a profession you have: /ag workshop hunt %s"]):format("tailoring")); return end
    if #PMX.Mine() == 0 and not only then Row(rows, L["None of your professions is in the pack's data yet."]); return end
    if add then
        local n = self:AddToTrip(only, soon)
        if n > 0 then
            Row(rows, (L["Added %d recipe vendors to your trip. /ag trip go starts it."]):format(n))
        elseif #(self:Plan(only, soon)) > 0 then
            Row(rows, L["Your trip is full or has these vendors already: /ag trip"])
        end
    end
    local stops, missing = self:Plan(only, soon)
    if #stops == 0 then
        Row(rows, soon and L["No vendor on your side sells a recipe you miss within reach of your skill."]
            or L["No vendor on your side sells a recipe you can learn now. Try /ag workshop hunt soon."])
        return
    end
    Row(rows, soon and L["Recipe vendors for recipes you can learn now or soon:"] or L["Recipe vendors for recipes you can learn now:"])
    for i, s in ipairs(stops) do
        if i > RH.SHOW then Row(rows, (L["and %d more"]):format(#stops - RH.SHOW)); break end
        local line = ("%s (%s): %s"):format(tostring(s.n.name), tostring(s.n.zone or "?"), RH.RecipeNames(s.recipes, 4))
        local tip = {}
        for _, m in ipairs(s.recipes) do
            local t = RC.RecipeText(m.r)
            local intel = RH:IntelFor(s.npc, m.r)
            if intel then t = t .. " - " .. RH.IntelText(intel) end
            tip[#tip + 1] = ("%s: %s"):format(L[m.prof] or m.prof, t)
        end
        for _, d in ipairs(RH.DropsIn(PD.data, missing, s.n.zone)) do
            tip[#tip + 1] = (L["Also in this zone: %s drops from %s"]):format(tostring(d.r.name), tostring(d.who))
        end
        Row(rows, "  " .. line, nil, table.concat(tip, "\n"))
    end
    if not add then
        local word = "hunt add" .. (only and (" " .. only:lower()) or "") .. (soon and " soon" or "")
        Row(rows, (L["Put them on your trip: /ag workshop %s"]):format(word), function() WS:Command(word); WS:Open("recipehunt:" .. (arg or "")) end)
    end
end

---------------------------------------------------------------------------
-- Limited-stock recipes (8064)
---------------------------------------------------------------------------

local function Book(create)
    if type(AetherGuideDB) ~= "table" then return nil end
    if type(AetherGuideDB.recipeStock) ~= "table" then
        if not create then return nil end
        AetherGuideDB.recipeStock = {}
    end
    return AetherGuideDB.recipeStock
end
RH.Book = Book

-- Note one look at a limited-stock recipe. Pure on the book. Returns the entry.
function RH.Note(book, npc, vendor, item, n, now, where)
    npc, item, n = tonumber(npc), tonumber(item), tonumber(n)
    if not (book and npc and item and n and n >= 0) then return nil end
    local key = npc .. ":" .. item
    local e = book[key]
    if type(e) ~= "table" then
        local count, oldest, oldestKey = 0, nil, nil
        for k, v in pairs(book) do
            count = count + 1
            local at = type(v) == "table" and tonumber(v.at) or 0
            if not oldest or at < oldest then oldest, oldestKey = at, k end
        end
        if count >= RH.MAX_KEYS and oldestKey then book[oldestKey] = nil end
        e = { npc = npc, item = item, visits = {} }
        book[key] = e
    end
    e.vendor = vendor or e.vendor
    if where then e.map, e.x, e.y = where.map, where.x, where.y end
    e.visits = type(e.visits) == "table" and e.visits or {}
    local last = e.visits[#e.visits]
    if last and now - (last.t or 0) < RH.SAME_VISIT then
        last.n = n
    else
        e.visits[#e.visits + 1] = { t = now, n = n }
        while #e.visits > RH.MAX_VISITS do table.remove(e.visits, 1) end
    end
    e.at = now
    return e
end

-- What your visits show: { visits, inStock, share, lastIn, lastLook, back
-- (shortest time from a sold-out look to the next in-stock one), confidence }. Pure.
function RH.Intel(e)
    if type(e) ~= "table" or type(e.visits) ~= "table" or #e.visits == 0 then return nil end
    local out = { visits = #e.visits, inStock = 0, item = e.item, vendor = e.vendor, npc = e.npc }
    local outAt
    for _, v in ipairs(e.visits) do
        if (v.n or 0) > 0 then
            out.inStock = out.inStock + 1
            out.lastIn = v.t
            if outAt and v.t > outAt then
                local gap = v.t - outAt
                if not out.back or gap < out.back then out.back = gap end
            end
            outAt = nil
        elseif not outAt then
            outAt = v.t
        end
        out.lastLook, out.lastN = v.t, v.n
    end
    out.share = out.inStock / out.visits
    -- Your own visits are never more than an estimate; a few are less.
    out.confidence = out.visits >= RH.SURE_VISITS and 0.5 or 0.25
    return out
end

function RH.IntelText(i, now)
    now = now or E.Now()
    local parts = { (L["in stock on %d of your %d visits"]):format(i.inStock, i.visits) }
    if i.lastN and i.lastN == 0 then parts[#parts + 1] = (L["sold out when you looked %s ago"]):format(E.Ago(now - (i.lastLook or now)))
    elseif i.lastIn then parts[#parts + 1] = (L["%d there %s ago"]):format(i.lastN or 0, E.Ago(now - i.lastIn)) end
    if i.back then parts[#parts + 1] = (L["came back within %s"]):format(E.Ago(i.back)) end
    local label = E.ConfidenceLabel and E:ConfidenceLabel(i.confidence) or ""
    return table.concat(parts, ", ") .. (label ~= "" and (" (" .. label .. ")") or "")
end

-- What your visits show for a vendor and recipe (any of its items), or nil.
function RH:IntelFor(npc, r)
    local book = Book(false)
    if not book then return nil end
    local RS = E.RecipeSources
    for _, item in ipairs(RS and RS.ItemsFor(PD.data, r.spell, r.item) or { r.item }) do
        local e = book[tostring(npc) .. ":" .. tostring(item)]
        if e then return RH.Intel(e) end
    end
    return nil
end

-- Limited-stock entries for an item (any vendor), newest look first. Pure on the book.
function RH.EntriesFor(book, item)
    local out = {}
    for _, e in pairs(book or {}) do
        if type(e) == "table" and (not item or e.item == item) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

-- Whether an item is a recipe the pack knows. Pure.
function RH.IsRecipe(data, item)
    return (data.recipeItems and data.recipeItems[item]) ~= nil or (data.worldDrops and data.worldDrops[item]) ~= nil
end

-- Read the open merchant: { { item, n } } of its limited-stock recipes.
-- read(i) -> name, price, qty, available; link(i) -> item link. Pure but for those.
function RH.ReadMerchant(count, read, link, data)
    local out = {}
    for i = 1, math.min(tonumber(count) or 0, 200) do
        local id = E.ItemIdOf and E.ItemIdOf(link(i))
        local avail = select(4, read(i))
        avail = tonumber(avail)
        if id and avail and avail >= 0 and RH.IsRecipe(data, id) then out[#out + 1] = { item = id, n = avail } end
    end
    return out
end

local function MerchantRead(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(i)
        if type(info) == "table" then return E.Plain(info.name), E.Plain(info.price), E.Plain(info.stackCount), E.Plain(info.numAvailable) end
    end
    if GetMerchantItemInfo then
        local name, _, price, qty, avail = GetMerchantItemInfo(i)
        return E.Plain(name), E.Plain(price), E.Plain(qty), E.Plain(avail)
    end
end

function RH:Watch()
    if E:GetSetting("recipeStockWatch") ~= true or not next(PD.packs) then return 0 end
    if not (GetMerchantNumItems and GetMerchantItemLink) then return 0 end
    local VS = E.VendorStock
    local npc = VS and VS.NpcIdOf and VS.NpcIdOf(UnitGUID and E.Plain(UnitGUID("npc")))
    if not npc then return 0 end
    local vendor = UnitName and E.Plain(UnitName("npc"))
    local seen = RH.ReadMerchant(E.Plain(GetMerchantNumItems()), MerchantRead, function(i) return E.Plain(GetMerchantItemLink(i)) end, PD.data)
    if #seen == 0 then return 0 end
    local book, now = Book(true), E.Now()
    for _, s in ipairs(seen) do RH.Note(book, npc, vendor, s.item, s.n, now) end
    return #seen
end

E:OnGameEvent("MERCHANT_SHOW", "RecipeHunt", function() RH:Watch() end)

E:RegisterSettingAction({ id = "recipeStockClear", section = "professions", label = L["Forget limited-stock recipes"],
    tooltip = L["Forget every limited-stock recipe you've noted at vendors."], button = L["Forget"],
    run = function() if type(AetherGuideDB) == "table" then AetherGuideDB.recipeStock = nil end; WS.Say(L["Limited-stock recipes forgotten."]) end })

function RH:StockRows(arg, rows)
    local item = E.ItemIdOf and E.ItemIdOf(arg) or nil
    if not item and tostring(arg or ""):match("%S") then
        local RS = E.RecipeSources
        local hit = RS and RS.Find(PD.data, arg)[1]
        item = hit and hit.item or nil
    end
    local list = RH.EntriesFor(Book(false), item)
    if E:GetSetting("recipeStockWatch") ~= true then
        Row(rows, L["Noting limited-stock recipes is off. Turn on \"Note limited-stock recipes\" in Settings, Professions."])
    end
    if #list == 0 then Row(rows, L["No limited-stock recipes noted yet."]); return end
    Row(rows, L["Limited-stock recipes you've seen, from your own visits:"])
    for i, e in ipairs(list) do
        if i > RH.SHOW then Row(rows, (L["and %d more"]):format(#list - RH.SHOW)); break end
        local intel = RH.Intel(e)
        if intel then
            Row(rows, ("  %s, %s: %s"):format(WS.Name(e.item), tostring(e.vendor or "?"), RH.IntelText(intel)))
        end
    end
end

---------------------------------------------------------------------------
-- Rare recipes (8067). Pure on the data.
---------------------------------------------------------------------------

-- The rare sources of missing recipes: { { prof, r, kind, text, now, fits, score } },
-- best first. level: yours; intel(item) -> RH.Intel of a vendor with limited
-- stock you've seen, or nil. Recipes only from trainers or everyday vendors
-- aren't listed. Pure but for intel.
function RH.Rare(data, missing, faction, level, intel)
    local RS = E.RecipeSources
    local out = {}
    for _, m in ipairs(missing) do
        local r = m.r
        local now = m.skill ~= nil and (r.skill or 1) <= m.skill
        local items = RS and RS.ItemsFor(data, r.spell, r.item) or { r.item }
        local function Add(kind, text, fits, extra)
            local score = (now and 4 or 0) + (fits and 2 or 0) + (extra or 0)
            out[#out + 1] = { prof = m.prof, r = r, kind = kind, text = text, now = now, fits = fits, score = score }
        end
        for _, item in ipairs(items) do
            local w = data.worldDrops and data.worldDrops[item]
            if type(w) == "table" then
                local fits = level and w.minLevel and w.maxLevel and level >= w.minLevel and level <= w.maxLevel + RH.LEVEL_OVER or false
                Add("world", (L["drops from %d kinds of monster, level %d-%d"]):format(w.monsters or 0, w.minLevel or 0, w.maxLevel or 0)
                    .. (fits and (" " .. L["(fits your level)"]) or ""), fits)
            end
            local src = data.sources and data.sources[item]
            if type(src) == "table" and src.drops and #src.drops > 0 then
                local who = table.concat(src.drops, ", ")
                if (src.dropCount or 0) > #src.drops then who = (L["%s and %d more"]):format(who, src.dropCount - #src.drops) end
                Add("drop", src.dropZone and (L["drops from %s (%s)"]):format(who, src.dropZone) or (L["drops from %s"]):format(who), false, 1)
            end
            local i = intel and intel(item)
            if i then Add("stock", (L["limited stock at %s: %s"]):format(tostring(i.vendor or "?"), RH.IntelText(i)), true, i.share or 0) end
        end
        for _, q in ipairs((r.spell and data.recipeQuests and data.recipeQuests[r.spell]) or {}) do
            if type(q) == "table" and (not faction or not q.side or q.side == "Both" or q.side == faction) then
                Add("quest", (L["quest: %s"]):format(tostring(q.name or ("#" .. tostring(q.id)))) .. (q.zone and (" (" .. q.zone .. ")") or ""), true, 1)
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if (a.r.skill or 0) ~= (b.r.skill or 0) then return (a.r.skill or 0) < (b.r.skill or 0) end
        return tostring(a.r.name) < tostring(b.r.name)
    end)
    return out
end

local function IntelOfItem(item)
    local e = RH.EntriesFor(Book(false), item)[1]
    return e and RH.Intel(e) or nil
end

function RH:RareRows(arg, rows)
    local only = PMX.ProfFrom(arg)
    if tostring(arg or ""):match("%S") and not only then Row(rows, L["Type a profession you have: /ag workshop rare tailoring"]); return end
    local list = RH.Rare(PD.data, self:Missing(only), PMX.Faction(), PMX.Level(), IntelOfItem)
    if #list == 0 then Row(rows, L["No rare recipe sources for the recipes you miss in the data."]); return end
    Row(rows, L["Rare recipes you miss, the ones you can learn now and that fit your level first:"])
    for i, x in ipairs(list) do
        if i > RH.SHOW then Row(rows, (L["and %d more"]):format(#list - RH.SHOW)); break end
        local head = ("%s: %s (%d)"):format(L[x.prof] or x.prof, tostring(x.r.name), x.r.skill or 1)
        if not x.now then head = head .. " " .. L["(later)"] end
        Row(rows, "  " .. head .. ": " .. x.text)
    end
end

---------------------------------------------------------------------------
-- Opportunities: the Adventure Director ranks them with everything else
---------------------------------------------------------------------------
if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("recipeHunt", function()
        if not next(PD.packs) then return {} end
        local out = {}
        local stops = RH:Plan(nil, false)
        for i, s in ipairs(stops) do
            if i > 3 then break end
            out[#out + 1] = { id = "recipeHunt:" .. s.npc, kind = "profession",
                title = (L["Buy recipes at %s (%s)"]):format(tostring(s.n.name), tostring(s.n.zone or "?")),
                why = (L["%d recipes you can learn now: %s"]):format(#s.recipes, RH.RecipeNames(s.recipes, 3)),
                reward = math.min(0.3 + 0.1 * #s.recipes, 0.8), relevance = 0.6, verified = true,
                command = "/ag workshop hunt" }
        end
        return out
    end)
    E:RegisterOpportunitySource("rareRecipes", function()
        if not next(PD.packs) then return {} end
        local out = {}
        for _, x in ipairs(RH.Rare(PD.data, RH:Missing(), PMX.Faction(), PMX.Level(), IntelOfItem)) do
            if #out >= 2 then break end
            if x.now and x.fits then
                out[#out + 1] = { id = "rareRecipe:" .. tostring(x.r.spell or x.r.item) .. ":" .. x.kind, kind = "collection",
                    title = (L["Rare recipe: %s"]):format(tostring(x.r.name)), why = x.text,
                    reward = 0.5, relevance = 0.5, difficulty = 2, verified = x.kind ~= "stock",
                    command = "/ag workshop rare " .. x.prof:lower() }
            end
        end
        return out
    end)
end

---------------------------------------------------------------------------
-- Pages and words
---------------------------------------------------------------------------
local function Back(rows) Row(rows, L["‹ Profession workshop"], function() WS:Open("workshop") end) end
local function Gate(rows)
    if PD:Ensure() then return true end
    Row(rows, L["This needs the Professions pack's recipe data."])
    return false
end

WS:AddPage("recipehunt", function(arg, rows) Back(rows); if Gate(rows) then RH:HuntRows(arg, rows) end end)
WS:AddPage("rarerecipes", function(arg, rows) Back(rows); if Gate(rows) then RH:RareRows(arg, rows) end end)
WS:AddPage("recipestock", function(arg, rows) Back(rows); RH:StockRows(arg, rows) end)
WS:AddHomeRows(function(rows, open)
    Row(rows, L["Recipe expedition: vendors with recipes you miss"], function() open("recipehunt:") end)
    Row(rows, L["Rare recipes you miss and where they come from"], function() open("rarerecipes:") end)
    Row(rows, L["Limited-stock recipes you've seen"], function() open("recipestock:") end)
end)

WS:AddCommand("hunt", function(arg)
    if PMX.NeedPack() then return end
    -- Adding changes the trip: do it once, then show the list.
    local _, _, add = HuntArgs(arg)
    if add then
        local rows = {}
        RH:HuntRows(arg, rows)
        for i, r in ipairs(rows) do if i == 1 then WS.Say(r.text) else AetherGuide.Out("  " .. tostring(r.text)) end end
        return
    end
    PMX.Show("recipehunt:" .. arg, function(rows) RH:HuntRows(arg, rows) end)
end, L["vendors that sell recipes you miss, to put on your trip: hunt [profession] [soon], hunt add"])
WS:AddCommand("rare", function(arg)
    if PMX.NeedPack() then return end
    PMX.Show("rarerecipes:" .. arg, function(rows) RH:RareRows(arg, rows) end)
end, L["rare recipes you miss and their documented sources: rare [profession]"])
WS:AddCommand("stock", function(arg)
    PMX.Show("recipestock:" .. arg, function(rows) RH:StockRows(arg, rows) end)
end, L["limited-stock recipes you've seen at vendors: stock [recipe]"])
