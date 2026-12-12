-- AetherGuide/RecipeAtlas.lua
-- Recipe collection atlas (7.0 #7047), built on the recipe collection
-- (RecipeCollection.lua) and where recipes come from (RecipeSources.lua):
-- every profession's completion side by side, and the recipes you still
-- need by region (the zone of the vendor that sells it, the zone it drops
-- in, the zone of the quest; trainers and world drops on their own lines).
-- Only the Professions pack's data and your own profession windows count.
--   /ag collection               the atlas (all professions and regions)
--   /ag collection atlas [prof]  the same, or one profession's regions
--   /ag collection <profession>  one profession's list, as before
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local RC, PD, WS = E.RecipeCollection, E.ProfData, E.Workshop
if not (RC and PD and WS) then return end

local RA = {}
E.RecipeAtlas = RA

RA.BAR = 10
RA.TRAINER = "trainer"
RA.WORLD = "world"
RA.UNKNOWN = "unknown"

-- Every profession in the data, by name. Pure.
function RA.Professions(data)
    local set, out = {}, {}
    for _, t in ipairs({ data.recipes or {}, data.recipeItems or {}, data.worldDrops or {} }) do
        for _, r in pairs(t) do
            if type(r) == "table" and type(r.profession) == "string" and not set[r.profession] then
                set[r.profession] = true
                out[#out + 1] = r.profession
            end
        end
    end
    table.sort(out)
    return out
end

-- The regions one recipe comes from: { [zone or RA.TRAINER/WORLD/UNKNOWN] = kind }.
-- Your side's sources only, when there are any. Pure on the data.
function RA.Regions(data, r, faction)
    local RS = E.RecipeSources
    local out = {}
    local items = RS and RS.ItemsFor(data, r.spell, r.item) or (r.item and { r.item } or {})
    local function Mine(side) return not faction or not side or side == "Both" or side == faction end
    for _, rid in ipairs(items) do
        for nid, list in pairs(data.recipeVendors or {}) do
            for _, x in ipairs(list) do
                local n = x == rid and data.npcs and data.npcs[nid]
                if n and n.zone and Mine(n.side) then out[n.zone] = "vendor" end
            end
        end
        local src = data.sources and data.sources[rid]
        if type(src) == "table" and src.dropZone then out[src.dropZone] = out[src.dropZone] or "drop" end
        if data.worldDrops and data.worldDrops[rid] then out[RA.WORLD] = "drop" end
    end
    for _, q in ipairs((r.spell and data.recipeQuests and data.recipeQuests[r.spell]) or {}) do
        if type(q) == "table" and q.zone and Mine(q.side) then out[q.zone] = out[q.zone] or "quest" end
    end
    if next(out) == nil then
        local trainer = r.spell and ((data.recipeTrainers and data.recipeTrainers[r.spell]) or (#items == 0 and data.recipes and data.recipes[r.spell]))
        out[trainer and RA.TRAINER or RA.UNKNOWN] = trainer and "trainer" or "item"
    end
    return out
end

-- The atlas: { profs = { { prof, known, total, now, seen } }, regions =
-- { { zone, n, kinds = { [kind] = n }, profs = { [prof] = n } } } }, the
-- region with the most recipes you still need first. known: the per-
-- profession records (RecipeCollection's Known()); skill(prof) -> number.
-- only: one profession. Pure on its inputs.
function RA.Atlas(data, known, skill, faction, only)
    local profs, byZone, zones = {}, {}, {}
    for _, prof in ipairs(RA.Professions(data)) do
        if not only or only == prof then
            local c = RC.Collection(data, prof, known[prof], skill and skill(prof), faction)
            profs[#profs + 1] = { prof = prof, known = c.known, total = c.total, now = #c.now, seen = c.seen }
            for _, r in ipairs(c.left) do
                for zone, kind in pairs(RA.Regions(data, r, faction)) do
                    local z = byZone[zone]
                    if not z then z = { zone = zone, n = 0, kinds = {}, profs = {}, recipes = {} }; byZone[zone] = z; zones[#zones + 1] = z end
                    z.n = z.n + 1
                    z.kinds[kind] = (z.kinds[kind] or 0) + 1
                    z.profs[prof] = (z.profs[prof] or 0) + 1
                    z.recipes[#z.recipes + 1] = { prof = prof, r = r }
                end
            end
        end
    end
    table.sort(zones, function(a, b)
        local sa = (a.zone == RA.TRAINER or a.zone == RA.WORLD or a.zone == RA.UNKNOWN) and 1 or 0
        local sb = (b.zone == RA.TRAINER or b.zone == RA.WORLD or b.zone == RA.UNKNOWN) and 1 or 0
        if sa ~= sb then return sa < sb end
        if a.n ~= b.n then return a.n > b.n end
        return a.zone < b.zone
    end)
    return { profs = profs, regions = zones }
end

-- "[######----]". Pure.
function RA.Bar(known, total)
    if not total or total <= 0 then return "[" .. ("-"):rep(RA.BAR) .. "]" end
    local n = math.max(0, math.min(RA.BAR, math.floor(known / total * RA.BAR + 0.5)))
    return "[" .. ("#"):rep(n) .. ("-"):rep(RA.BAR - n) .. "]"
end

function RA.ProfLine(p)
    local pct = p.total > 0 and math.floor(p.known / p.total * 100 + 0.5) or 0
    local line = ("%s %s %d/%d (%d%%)"):format(L[p.prof] or p.prof, RA.Bar(p.known, p.total), p.known, p.total, pct)
    if p.now > 0 then line = line .. ", " .. (L["%d you can learn now"]):format(p.now) end
    if not p.seen then line = line .. " " .. L["(profession window not read yet)"] end
    return line
end

function RA.ZoneName(zone)
    if zone == RA.TRAINER then return L["From trainers"] end
    if zone == RA.WORLD then return L["World drops (any zone)"] end
    if zone == RA.UNKNOWN then return L["Where from isn't in the data"] end
    return zone
end

function RA.RegionLine(z)
    local profs = {}
    for prof, n in pairs(z.profs) do profs[#profs + 1] = ("%s %d"):format(L[prof] or prof, n) end
    table.sort(profs)
    return ("%s: %d (%s)"):format(RA.ZoneName(z.zone), z.n, table.concat(profs, ", "))
end

local function Faction() return UnitFactionGroup and E.Plain(UnitFactionGroup("player")) or nil end
local function Skill(prof)
    local PP = E.ProfessionPlan
    if PP and PP.Skill then
        local ok, n = pcall(PP.Skill, PP, prof)
        if ok then return n end
    end
    return nil
end

RA.KEEP = 60   -- seconds a whole atlas is reused (search asks often)
function RA:Build(only)
    if only then return RA.Atlas(PD.data, RC.Known(), Skill, Faction(), only) end
    local now = (GetTime and GetTime()) or 0
    if self.cached and now - self.cached.at < RA.KEEP then return self.cached.atlas end
    local atlas = RA.Atlas(PD.data, RC.Known(), Skill, Faction())
    self.cached = { at = now, atlas = atlas }
    return atlas
end

local Row = WS.Row

WS:AddPage("recipeatlas", function(only, rows, open)
    Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
    if not PD:Ensure() then Row(rows, L["This needs the Professions pack's recipe data."]); return end
    only = only ~= "" and only or nil
    local atlas = RA:Build(only)
    Row(rows, L["Recipes you know, by profession:"])
    for _, p in ipairs(atlas.profs) do
        local prof = p.prof
        Row(rows, "  " .. RA.ProfLine(p), function() open("recipeatlas:" .. prof) end, L["Click for this profession's regions."])
    end
    Row(rows, L["Recipes left, by region:"])
    for _, z in ipairs(atlas.regions) do
        local zone = z.zone
        Row(rows, "  " .. RA.RegionLine(z), function() open("recipezone:" .. (only or "") .. "|" .. zone) end, L["Click for the recipes left there."])
    end
end)

WS:AddPage("recipezone", function(arg, rows, open)
    local only, zone = tostring(arg or ""):match("^(.-)|(.+)$")
    Row(rows, L["‹ Recipe atlas"], function() open("recipeatlas:" .. (only or "")) end)
    if not (zone and PD:Ensure()) then return end
    local atlas = RA:Build(only ~= "" and only or nil)
    for _, z in ipairs(atlas.regions) do
        if z.zone == zone then
            Row(rows, RA.RegionLine(z))
            table.sort(z.recipes, function(a, b)
                if a.prof ~= b.prof then return a.prof < b.prof end
                return (a.r.skill or 0) < (b.r.skill or 0)
            end)
            for _, x in ipairs(z.recipes) do Row(rows, ("  %s: %s"):format(L[x.prof] or x.prof, RC.RecipeText(x.r))) end
        end
    end
end)

WS:AddHomeRows(function(rows, open)
    Row(rows, L["Recipe atlas: every profession and region"], function() open("recipeatlas") end)
end)

-- /ag collection with no profession, or /ag collection atlas [profession].
function RA:Slash(rest)
    if not PD:Ensure() then return WS.Say(L["This needs the Professions pack's recipe data."]) end
    local arg = tostring(rest or ""):match("^%s*[Aa][Tt][Ll][Aa][Ss]%s*(.-)%s*$") or ""
    local only = arg ~= "" and RC.ProfName(PD.data, arg) or nil
    if WS:Open("recipeatlas:" .. (only or "")) then return end
    local atlas = RA:Build(only)
    WS.Say(L["Recipes you know, by profession:"])
    for _, p in ipairs(atlas.profs) do AetherGuide.Out("  " .. RA.ProfLine(p)) end
    WS.Say(L["Recipes left, by region:"])
    for i, z in ipairs(atlas.regions) do
        if i > 12 then AetherGuide.Out("  " .. (L["and %d more"]):format(#atlas.regions - 12)); break end
        AetherGuide.Out("  " .. RA.RegionLine(z))
    end
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("recipezone", {
        search = function(query, limit)
            local out = {}
            if not (PD.data and PD.data.recipes and next(PD.data.recipes)) then return out end
            for _, z in ipairs(RA:Build().regions) do
                if RA.ZoneName(z.zone):lower():find(query, 1, true) then
                    out[#out + 1] = { id = z.zone, title = (L["Recipes left in %s"]):format(RA.ZoneName(z.zone)),
                        detail = RA.RegionLine(z), command = "/ag collection atlas" }
                    if #out >= (limit or 20) then break end
                end
            end
            return out
        end,
    })
end
