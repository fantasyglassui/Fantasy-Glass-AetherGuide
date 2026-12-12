-- AetherGuide/Settlements.lua
-- 7.0 settlement directory (7026): the towns of the world and what's in
-- them. Builds on the service data (AetherGuide_Services: vendors,
-- trainers, innkeepers and flight masters with their spots), the town
-- visit plan (TownVisit.lua) and the mailboxes and banks the add-on knows.
--
-- A town is where an innkeeper or a flight master stands, with the service
-- NPCs around them; the six capital cities are one town each. A town is
-- named after the Explorer pack's nearest named area when there is one
-- (else by its spot). Nothing is made up: a service only shows when the
-- data has it.
--   /ag directory               the town you're in (or the nearest on your map)
--   /ag directory <service>     the nearest one in town: repair, inn, flight,
--                               bank, mailbox, food, reagents, ammo, weapons,
--                               armor, mount, a class or a profession
--   /ag directory <town>        another town's services
--   /ag directory list [zone]   the towns of a zone
--   /ag directory go <n>        point the arrow at result n
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local ST = {}
E.Settlements = ST

ST.MERGE = 260       -- yards: anchors (inns, flight masters) this close are one town
ST.RADIUS = 320      -- yards: services this close to a town belong to it
ST.NAME_NEAR = 400   -- yards: a named area this close names the town
ST.INSIDE = 300      -- yards from a town's middle: you're in it
ST.REPAIR_FLAG = 16384
ST.CACHE = 256

local function WI() return E.World end

ST.CITIES = {
    [1453] = true, [1455] = true, [1457] = true, [1454] = true, [1458] = true, [1456] = true,
}

---------------------------------------------------------------------------
-- What a service is (pure, on the data's English titles)
---------------------------------------------------------------------------
ST.CLASSES = { "warrior", "paladin", "hunter", "rogue", "priest", "shaman", "mage", "warlock", "druid" }
ST.PROFESSIONS = { "alchemy", "alchemist", "blacksmith", "enchant", "engineer", "herbalis", "leatherwork",
    "mining", "miner", "skinning", "skinner", "tailor", "cook", "chef", "fishing", "fisherman", "first aid",
    "physician", "surgeon", "riding", "weapon master" }

ST.WORDS = {
    weapons = { "weapon", "bow", "gun", "axe", "sword", "mace", "staff", "dagger", "blade" },
    armor = { "armor", "armour", "leather", "mail", "plate", "cloth", "shield", "robe", "tailor" },
    supplies = { "general", "trade supplies", "supplies", "goods", "trade goods" },
    mount = { "breeder", "riding", "mount", "kodo", "raptor", "wolf", "ram", "horse", "mechanostrider", "saber" },
    pets = { "pet", "stable" },
}

local function Has(text, list)
    for _, w in ipairs(list) do if text:find(w, 1, true) then return w end end
    return nil
end

-- The categories of one service row { id, name, kind, side, x, y, title }:
-- a set { [category] = true }. Pure apart from the NPC flags it's given.
function ST.Categories(row, flags)
    local out = {}
    local kind, title = row[3], tostring(row[7] or ""):lower()
    if kind == "inn" then out.inn = true; return out end
    if kind == "flight" then out.flight = true; return out end
    if math.floor((tonumber(flags) or 0) / ST.REPAIR_FLAG) % 2 == 1 then out.repair = true end
    if kind == "trainer" then
        local cls = Has(title, ST.CLASSES)
        if cls and title:find("trainer", 1, true) then out.class = true; out["class:" .. cls] = true
        else
            out.profession = true
            local p = Has(title, ST.PROFESSIONS)
            if p then out["prof:" .. p] = true end
        end
        return out
    end
    local TV = E.TownVisit
    if TV and TV.Sells then
        if TV.Sells(title, "food") then out.food = true end
        if TV.Sells(title, "ammo") then out.ammo = true end
        if TV.Sells(title, "reagents") then out.reagents = true end
    end
    if title:find("innkeeper", 1, true) then out.food = true end
    if Has(title, ST.WORDS.weapons) and not out.ammo then out.weapons = true end
    if Has(title, ST.WORDS.armor) then out.armor = true end
    if Has(title, ST.WORDS.supplies) then out.supplies = true end
    if Has(title, ST.WORDS.mount) then out.mount = true end
    if Has(title, ST.WORDS.pets) then out.pets = true end
    if not next(out) then out.vendor = true end
    return out
end

ST.CATEGORY_ORDER = { "inn", "flight", "bank", "mailbox", "repair", "class", "profession", "food", "supplies",
    "reagents", "ammo", "weapons", "armor", "mount", "pets", "vendor" }
ST.CATEGORY_LABEL = {
    inn = L["Innkeeper"], flight = L["Flight master"], bank = L["Bank"], mailbox = L["Mailbox"], repair = L["Repairs"],
    class = L["Class trainers"], profession = L["Profession trainers"], food = L["Food and drink"],
    supplies = L["General goods"], reagents = L["Reagents"], ammo = L["Ammo"], weapons = L["Weapons"],
    armor = L["Armor"], mount = L["Mounts"], pets = L["Pets and stables"], vendor = L["Other vendors"],
}

-- What you typed to a category key ("repair", "food", "mage", "mining"...). Pure.
ST.ASK = {
    repair = "repair", repairs = "repair", inn = "inn", innkeeper = "inn", hearth = "inn", flight = "flight",
    flights = "flight", fly = "flight", ["flight master"] = "flight", bank = "bank", mail = "mailbox",
    mailbox = "mailbox", food = "food", drink = "food", water = "food", reagent = "reagents", reagents = "reagents",
    ammo = "ammo", arrows = "ammo", bullets = "ammo", weapon = "weapons", weapons = "weapons", armor = "armor",
    armour = "armor", mount = "mount", mounts = "mount", pet = "pets", stable = "pets", general = "supplies",
    supplies = "supplies", trainer = "class", trainers = "class", class = "class", profession = "profession",
    professions = "profession", vendor = "vendor",
}
function ST.AskKey(text)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub(" trainer$", "")
    if text == "" then return nil end
    if ST.ASK[text] then return ST.ASK[text] end
    for _, c in ipairs(ST.CLASSES) do if text == c then return "class:" .. c end end
    for _, p in ipairs(ST.PROFESSIONS) do
        if text:sub(1, #p) == p or p:sub(1, #text) == text and #text >= 4 then return "prof:" .. p end
    end
    return nil
end

---------------------------------------------------------------------------
-- Building the towns of a map (pure on its input)
---------------------------------------------------------------------------
-- rows: service rows of one map; areas: { { name, x, y } } (0-100); w, h:
-- map yards; opts = { city = name, flags = function(npcId) -> flags }.
-- Returns { { key, map, x, y, name, services = { rows + cats }, side } }.
function ST.Build(map, rows, areas, w, h, opts)
    opts = opts or {}
    local function D(ax, ay, bx, by)
        local dx, dy = (ax - bx) / 100 * (w or 1000), (ay - by) / 100 * (h or w or 1000)
        return math.sqrt(dx * dx + dy * dy)
    end
    local towns = {}
    if opts.city then
        local t = { map = map, x = 50, y = 50, name = opts.city, services = {}, city = true }
        local sx, sy, n = 0, 0, 0
        for _, r in ipairs(rows or {}) do
            t.services[#t.services + 1] = r
            sx, sy, n = sx + r[5], sy + r[6], n + 1
        end
        if n > 0 then t.x, t.y = sx / n, sy / n end
        towns[1] = t
    else
        for _, r in ipairs(rows or {}) do
            if r[3] == "inn" or r[3] == "flight" then
                local joined
                for _, t in ipairs(towns) do
                    if D(t.x, t.y, r[5], r[6]) <= ST.MERGE then joined = t; break end
                end
                if joined then
                    joined.ax, joined.ay, joined.an = joined.ax + r[5], joined.ay + r[6], joined.an + 1
                    joined.x, joined.y = joined.ax / joined.an, joined.ay / joined.an
                else
                    towns[#towns + 1] = { map = map, x = r[5], y = r[6], ax = r[5], ay = r[6], an = 1, services = {} }
                end
            end
        end
        for _, r in ipairs(rows or {}) do
            local best, bd
            for _, t in ipairs(towns) do
                local d = D(t.x, t.y, r[5], r[6])
                if d <= ST.RADIUS and (not bd or d < bd) then best, bd = t, d end
            end
            if best then best.services[#best.services + 1] = r end
        end
        for _, t in ipairs(towns) do
            local bestName, bd
            for _, a in ipairs(areas or {}) do
                if type(a.name) == "string" and a.name ~= "" then
                    local d = D(t.x, t.y, a.x, a.y)
                    if d <= ST.NAME_NEAR and (not bd or d < bd) then bestName, bd = a.name, d end
                end
            end
            t.name = bestName
            t.ax, t.ay, t.an = nil, nil, nil
        end
        table.sort(towns, function(a, b) if a.x ~= b.x then return a.x < b.x end; return a.y < b.y end)
    end
    for i, t in ipairs(towns) do
        t.key = ("%d:%d"):format(map, i)
        local sides = {}
        local seenRow = {}
        local kept = {}
        for _, r in ipairs(t.services) do
            local rk = tostring(r[1]) .. ":" .. tostring(r[3])
            if not seenRow[rk] then
                seenRow[rk] = true
                local flags = opts.flags and opts.flags(r[1]) or 0
                kept[#kept + 1] = { id = r[1], name = r[2], kind = r[3], side = r[4], x = r[5], y = r[6], title = r[7],
                    cats = ST.Categories(r, flags) }
                if r[4] == "Alliance" or r[4] == "Horde" then sides[r[4]] = true end
            end
        end
        t.services = kept
        t.side = (sides.Alliance and sides.Horde) and "Both" or (sides.Alliance and "Alliance") or (sides.Horde and "Horde") or "Both"
    end
    return towns
end

-- Does a town serve your side? Pure.
function ST.Friendly(t, side)
    return not side or t.side == "Both" or t.side == side
end

function ST.Name(t)
    if t.name then return t.name end
    return (L["Town at %.0f, %.0f in %s"]):format(t.x, t.y, WI() and WI().ZoneName(t.map) or "")
end

---------------------------------------------------------------------------
-- From the data
---------------------------------------------------------------------------
local cache, order = {}, {}

local function Services()
    local R = E.ReferenceWorld
    if not R then return nil end
    if R.services then return R.services end
    if InCombatLockdown and InCombatLockdown() then return nil end
    return R.Data and R:Data("services") or nil
end

function ST:ForMap(map)
    if not map then return {} end
    if cache[map] then return cache[map] end
    local data = Services()
    if not data then return {} end
    local rows = data[map]
    if not rows or #rows == 0 then cache[map] = {}; return cache[map] end
    local P = E.Places
    if P then pcall(P.EnsureData, P) end
    local w, h = WI().MapYards(map)
    local R = E.ReferenceWorld
    local city = ST.CITIES[map] and WI().ZoneName(map) or nil
    local towns = ST.Build(map, rows, P and P.areas[map] or nil, w, h, { city = city,
        flags = function(id)
            local n = R and R.npcs and R.npcs[id]
            return n and tonumber(n.npcFlags) or 0
        end })
    cache[map] = towns
    order[#order + 1] = map
    while #order > ST.CACHE do cache[table.remove(order, 1)] = nil end
    return towns
end

function ST:Forget() cache, order = {}, {} end

-- Every town in the data (built lazily; the full list is kept while asked
-- again within a minute).
function ST:All()
    local now = (GetTime and GetTime()) or 0
    if self.all and now - self.all.at < 60 then return self.all.list end
    local data = Services()
    local list = {}
    local maps = {}
    for map in pairs(data or {}) do maps[#maps + 1] = map end
    table.sort(maps)
    for _, map in ipairs(maps) do
        local towns = cache[map]
        if not towns then
            towns = self:ForMap(map)
        end
        for _, t in ipairs(towns) do list[#list + 1] = t end
    end
    self.all = { at = now, list = list }
    return list
end

function ST:ByKey(key)
    local map = tonumber(tostring(key or ""):match("^(%d+):"))
    for _, t in ipairs(map and self:ForMap(map) or {}) do if t.key == key then return t end end
end

-- The town you're in, or the nearest on your map: town, yards, inside.
function ST:Current()
    local map, x, y = WI().Here()
    if not (map and x) then return nil end
    local w, h = WI().MapYards(map)
    local best, bd
    for _, t in ipairs(self:ForMap(map)) do
        local d = WI().Dist(x, y, t.x, t.y, w, h)
        if not bd or d < bd then best, bd = t, d end
    end
    return best, bd, best ~= nil and bd <= ST.INSIDE
end

-- Towns whose name has `text`, best first.
function ST:Find(text)
    local out = {}
    for _, t in ipairs(self:All()) do
        local s = WI().Match(ST.Name(t), text)
        if s then out[#out + 1] = { t = t, s = s } end
    end
    table.sort(out, function(a, b) if a.s ~= b.s then return a.s > b.s end; return a.t.key < b.t.key end)
    local list = {}
    for i, r in ipairs(out) do list[i] = r.t end
    return list
end

-- The bank and the mailboxes of a town: extra entries { name, x, y, cats }.
function ST:Extras(t)
    local out = {}
    local Er = E.Errands
    local city = Er and Er.CITIES and Er.CITIES[t.map]
    if city and t.city then out[#out + 1] = { name = L["Bank"], x = city.x, y = city.y, cats = { bank = true } } end
    local G = E.Guidance
    local d = G and G.Data and G:Data()
    local boxes = d and d.mailboxes and d.mailboxes[t.map]
    if boxes then
        local w, h = WI().MapYards(t.map)
        for i = 1, #boxes - 1, 2 do
            local bx, by = boxes[i], boxes[i + 1]
            if t.city or WI().Dist(t.x, t.y, bx, by, w, h) <= ST.RADIUS then
                out[#out + 1] = { name = L["Mailbox"], x = bx, y = by, cats = { mailbox = true } }
            end
        end
    end
    return out
end

-- The entries of a town for your side, by category: { [cat] = { entries } }.
function ST:Directory(t, side)
    local by = {}
    local function Add(e)
        for cat in pairs(e.cats) do
            local base = not cat:find(":", 1, true) and cat or nil
            if base then by[base] = by[base] or {}; table.insert(by[base], e) end
        end
    end
    for _, s in ipairs(t.services) do
        if s.side == "" or s.side == "Both" or not side or s.side == side then Add(s) end
    end
    for _, e in ipairs(self:Extras(t)) do Add(e) end
    return by
end

-- The entries matching a category key ("repair", "class:mage", "prof:mining"),
-- nearest to (x, y) first.
function ST:Matching(t, key, side, x, y)
    local out = {}
    local list = {}
    for _, s in ipairs(t.services) do list[#list + 1] = s end
    for _, e in ipairs(self:Extras(t)) do list[#list + 1] = e end
    local w, h = WI().MapYards(t.map)
    for _, s in ipairs(list) do
        local friendly = not s.side or s.side == "" or s.side == "Both" or not side or s.side == side
        if friendly and s.cats[key] then
            out[#out + 1] = { e = s, d = (x and y) and WI().Dist(x, y, s.x, s.y, w, h) or 0 }
        end
    end
    table.sort(out, function(a, b) if a.d ~= b.d then return a.d < b.d end; return tostring(a.e.name) < tostring(b.e.name) end)
    return out
end

-- A short summary of a town: lines. Uses your side.
function ST.SummaryLines(t)
    local by = ST:Directory(t, WI().Side())
    local bits = {}
    for _, cat in ipairs(ST.CATEGORY_ORDER) do
        if by[cat] then bits[#bits + 1] = ("%s %d"):format(ST.CATEGORY_LABEL[cat], #by[cat]) end
    end
    local lines = {}
    if #bits > 0 then lines[1] = (L["Services: %s."]):format(table.concat(bits, ", ")) end
    if t.side ~= "Both" then lines[#lines + 1] = (L["A %s town."]):format(t.side == "Horde" and L["Horde"] or L["Alliance"]) end
    local cond = ST.ConditionLines(t, WI().Side())
    if #cond > 0 then lines[#lines + 1] = (L["%d services have recorded conditions (/ag directory %s)."]):format(#cond, ST.Name(t)) end
    return lines
end

---------------------------------------------------------------------------
-- 9.0 (9226): when a service is open to you
---------------------------------------------------------------------------
-- Packs (or the data team) may record what a source documents about a
-- service NPC being there for you:
--   AetherGuide:RegisterServiceConditions({ [npcId] = { faction = "Alliance"|"Horde",
--       quest = questId (done first), phase = "text", note = "text", source = "where it's documented" } })
-- Only what is recorded is said; a phase can't be checked from here, so it
-- is shown as a condition, never as met or unmet.
ST.conditions = {}

function AetherGuide:RegisterServiceConditions(t)
    if type(t) ~= "table" then return 0 end
    local n = 0
    for id, c in pairs(t) do
        id = tonumber(id)
        if id and type(c) == "table" then
            local row = {}
            if c.faction == "Alliance" or c.faction == "Horde" then row.faction = c.faction end
            if tonumber(c.quest) and tonumber(c.quest) > 0 then row.quest = math.floor(tonumber(c.quest)) end
            if type(c.phase) == "string" and c.phase ~= "" then row.phase = c.phase:sub(1, 80) end
            if type(c.note) == "string" and c.note ~= "" then row.note = c.note:sub(1, 120) end
            if type(c.source) == "string" and c.source ~= "" then row.source = c.source:sub(1, 80) end
            if (row.faction or row.quest or row.phase) and row.source then ST.conditions[id] = row; n = n + 1 end
        end
    end
    return n
end

-- Whether a recorded condition is met: true, false, or nil when it can't be
-- told here (a phase). Returns met, { { text, met } }.
function ST.ConditionCheck(c, side, questDone)
    if not c then return true, {} end
    local parts, all = {}, true
    if c.faction then
        local met = side == nil and nil or side == c.faction
        parts[#parts + 1] = { (L["for the %s only"]):format(c.faction == "Horde" and L["Horde"] or L["Alliance"]), met }
        if met == false then all = false elseif met == nil and all then all = nil end
    end
    if c.quest then
        local met = questDone and questDone(c.quest) or false
        local okN, name = pcall(function() return E.QuestTitle and E:QuestTitle(c.quest) or nil end)
        name = okN and type(name) == "string" and name or nil
        parts[#parts + 1] = { (L["after the quest %s"]):format(name or ("#" .. c.quest)), met }
        if not met then all = false end
    end
    if c.phase then
        parts[#parts + 1] = { (L["only in phase: %s"]):format(c.phase), nil }
        if all then all = nil end
    end
    return all, parts
end

-- Lines on the services of a town that have recorded conditions.
function ST.ConditionLines(t, side)
    local lines = {}
    local done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
    for _, sv in ipairs(t and t.services or {}) do
        local c = ST.conditions[sv.id]
        if c then
            local met, parts = ST.ConditionCheck(c, side, done)
            local bits = {}
            for _, p in ipairs(parts) do
                local mark = p[2] == true and L["met"] or p[2] == false and L["not met"] or L["can't check"]
                bits[#bits + 1] = ("%s (%s)"):format(p[1], mark)
            end
            local state = met == true and L["open to you"] or met == false and L["not open to you yet"] or L["may be open to you"]
            lines[#lines + 1] = (L["%s: %s - %s. Source: %s."]):format(sv.name or "?", state, table.concat(bits, ", "), c.source)
            if c.note then lines[#lines] = lines[#lines] .. " " .. c.note end
        end
    end
    return lines
end

local function EntryText(e)
    local title = e.title and e.title ~= "" and (" <" .. e.title .. ">") or ""
    return ("%s%s (%.1f, %.1f)"):format(e.name or "?", title, e.x, e.y)
end

function ST:ShowTown(t)
    local side = WI().Side()
    local by = self:Directory(t, side)
    E:Print((L["%s, %s:"]):format(ST.Name(t), WI().ZoneName(t.map)))
    local any = false
    for _, cat in ipairs(ST.CATEGORY_ORDER) do
        local list = by[cat]
        if list then
            any = true
            local names = {}
            for i = 1, math.min(3, #list) do names[i] = EntryText(list[i]) end
            if #list > 3 then names[#names + 1] = (L["%d more"]):format(#list - 3) end
            AetherGuide.Out(("  %s: %s"):format(ST.CATEGORY_LABEL[cat], table.concat(names, "; ")))
        end
    end
    if not any then AetherGuide.Out("  " .. L["No services for your side in the data here."]) end
    if t.side ~= "Both" and side and t.side ~= side then AetherGuide.Out("  " .. L["This town isn't friendly to your side."]) end
    for _, line in ipairs(ST.ConditionLines(t, side)) do AetherGuide.Out("  " .. line) end
    AetherGuide.Out("  " .. L["/ag directory <service> finds the nearest one: repair, inn, flight, food, a class or a profession."])
end

ST.last = nil

E:RegisterSlash("directory", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:lower():match("^%s*(%S*)%s*(.-)%s*$")
    local W = WI()
    if word == "go" then
        local r = ST.last and ST.last[tonumber(arg) or 0]
        if not r then E:Print(L["No entry with that number. /ag directory <service> lists them."]); return end
        W.Point(r.map, r.x, r.y, r.name)
        E:Print((L["The arrow points at %s."]):format(r.name))
        return
    end
    if word == "list" then
        local map = arg ~= "" and E.Discovery and E.Discovery:FindZone(arg) or (E.Discovery and E.Discovery:CurrentZone()) or W.Here()
        local towns = map and ST:ForMap(map) or {}
        if #towns == 0 then E:Print(L["No towns known in that zone."]); return end
        E:Print((L["Towns in %s (/ag directory <town> for one):"]):format(W.ZoneName(map)))
        local side = W.Side()
        for _, t in ipairs(towns) do
            local mark = ST.Friendly(t, side) and "" or (" - " .. L["not friendly to you"])
            AetherGuide.Out("  " .. (L["%s (%.0f, %.0f): %d services%s"]):format(ST.Name(t), t.x, t.y, #t.services, mark))
        end
        return
    end
    local here, yards, inside = ST:Current()
    local key = ST.AskKey(rest)
    if rest:match("%S") and not key then
        local found = ST:Find(rest)
        if #found == 0 then E:Print(L["No town or service by that name. Try repair, inn, flight, food, mage or mining."]); return end
        return ST:ShowTown(found[1])
    end
    if not here then E:Print(L["No towns known on this map, or your spot can't be read here."]); return end
    if not key then
        if not inside then E:Print((L["You're not in a town. The nearest here is %s, about %d yards away."]):format(ST.Name(here), math.floor(yards / 10 + 0.5) * 10)) end
        return ST:ShowTown(here)
    end
    local _, x, y = W.Here()
    local list = ST:Matching(here, key, W.Side(), x, y)
    if #list == 0 then
        -- Not in this town: the nearest town on the map that has one.
        local best, bd
        for _, t in ipairs(ST:ForMap(here.map)) do
            local m = ST:Matching(t, key, W.Side(), x, y)
            if m[1] and (not bd or m[1].d < bd) then best, bd = m, m[1].d end
        end
        if not best then E:Print((L["None known in %s."]):format(W.ZoneName(here.map))); return end
        list = best
    end
    ST.last = {}
    E:Print(L["Nearest first (/ag directory go <n> points the way):"])
    for i = 1, math.min(5, #list) do
        local e = list[i].e
        ST.last[i] = { map = here.map, x = e.x, y = e.y, name = e.name }
        AetherGuide.Out("  " .. (L["%d. %s, about %d yards"]):format(i, EntryText(e), math.floor(list[i].d / 10 + 0.5) * 10))
    end
end, L["the settlement directory: a town's services and the nearest repair, inn, flight, trainer or vendor"])
