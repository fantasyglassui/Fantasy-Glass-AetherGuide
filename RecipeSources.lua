-- AetherGuide/RecipeSources.lua
-- Where every recipe comes from (5.0 #53). From the Professions pack's data:
-- the trainer (with the skill and cost when the pack has them), the vendors
-- that sell the recipe and where they stand, quests that give it, and the
-- monsters it drops from. A source the data can't confirm is marked so
-- (a recipe with no recipe item is most likely taught by a trainer, but
-- the pack doesn't say).
--   /ag recipe <name>      every known source of a recipe
-- LEARN_RECIPE steps get a line naming the source.
-- Packs may add recipeTrainers = { [spell] = { skill, cost (copper), npcs = { id } } }
-- and recipeQuests = { [spell] = { { id, name, zone, side } } } to RegisterProfessionData.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local PD = E.ProfData
if not PD then return end

local RS = {}
E.RecipeSources = RS
PD.data.recipeTrainers = PD.data.recipeTrainers or {}
PD.data.recipeQuests = PD.data.recipeQuests or {}

local function Lower(s) return tostring(s or ""):lower() end

-- The recipe item's name without its "Recipe: " / "Pattern: " / ... prefix.
function RS.Bare(name)
    if type(name) ~= "string" then return nil end
    return name:match("^[%a ]-:%s*(.+)$") or name
end

-- Recipes whose name matches query: { { spell, item, name } }, exact names
-- first. Pure: data is the pack data.
function RS.Find(data, query)
    query = Lower(query):match("^%s*(.-)%s*$")
    if query == "" then return {} end
    local bySpell, out = {}, {}
    local function Add(spell, item, name)
        local key = spell or ("item" .. tostring(item))
        local row = bySpell[key]
        if not row then row = { spell = spell, name = name }; bySpell[key] = row; out[#out + 1] = row end
        row.item = row.item or item
        row.name = row.name or name
    end
    for spell, r in pairs(data.recipes or {}) do
        if type(r) == "table" and r.name and Lower(r.name):find(query, 1, true) then Add(spell, nil, r.name) end
    end
    for item, r in pairs(data.recipeItems or {}) do
        local full = data.itemNames and data.itemNames[item]
        local bare = RS.Bare(full)
        if type(r) == "table" and bare and (Lower(bare):find(query, 1, true) or Lower(full):find(query, 1, true)) then
            Add(r.spell, item, bare)
        end
    end
    for _, row in ipairs(out) do
        if not row.item and row.spell then
            for item, r in pairs(data.recipeItems or {}) do
                if type(r) == "table" and r.spell == row.spell then row.item = item; break end
            end
        end
    end
    table.sort(out, function(a, b)
        local ea, eb = Lower(a.name) == query, Lower(b.name) == query
        if ea ~= eb then return ea end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

-- Recipe items that teach a spell. Pure.
function RS.ItemsFor(data, spell, item)
    local items, seen = {}, {}
    if item then items[1] = item; seen[item] = true end
    if spell then
        for id, r in pairs(data.recipeItems or {}) do
            if type(r) == "table" and r.spell == spell and not seen[id] then items[#items + 1] = id; seen[id] = true end
        end
    end
    table.sort(items)
    return items
end

local function Money(c)
    local M = E.ProfMarket
    if M and M.Money then return M.Money(c) end
    return ("%dg %ds %dc"):format(math.floor(c / 10000), math.floor(c / 100) % 100, c % 100)
end
RS.Money = Money

local function SideNote(side, faction)
    if not faction or not side or side == "Both" or side == faction then return "" end
    return " " .. (L["(%s only)"]):format(L[side] or side)
end

-- Every known source of a recipe: { { kind, text, sure } }, kind is
-- "trainer", "vendor", "quest" or "drop". sure is false when the data
-- can't confirm it. Pure: data is the pack data.
function RS.Sources(data, spell, item, faction)
    local out = {}
    local recipe = spell and data.recipes and data.recipes[spell]
    local items = RS.ItemsFor(data, spell, item)
    local info = items[1] and data.recipeItems[items[1]] or {}
    local skill = (type(info) == "table" and info.skill) or (recipe and recipe.from)
    local prof = (type(info) == "table" and info.profession) or (recipe and recipe.profession)
    local t = spell and data.recipeTrainers and data.recipeTrainers[spell]
    if type(t) == "table" then
        local parts = { (L["%s trainer"]):format(L[prof or ""] or prof or "") }
        if t.skill or skill then parts[#parts + 1] = (L["skill %d"]):format(t.skill or skill) end
        if t.cost then parts[#parts + 1] = Money(t.cost) end
        local names = {}
        for _, id in ipairs(t.npcs or {}) do
            local n = data.npcs and data.npcs[id]
            if n and (not faction or n.side == "Both" or n.side == faction) then names[#names + 1] = ("%s (%s)"):format(n.name, n.zone or "?") end
        end
        if #names > 0 then parts[#parts + 1] = table.concat(names, ", ") end
        out[#out + 1] = { kind = "trainer", text = table.concat(parts, ", "), sure = true }
    elseif recipe and #items == 0 then
        local text = (L["%s trainer"]):format(L[recipe.profession or ""] or recipe.profession or "")
        if recipe.from then text = text .. ", " .. (L["skill %d"]):format(recipe.from) end
        out[#out + 1] = { kind = "trainer", text = text, sure = false }
    end
    for _, rid in ipairs(items) do
        local vendors = {}
        for nid, list in pairs(data.recipeVendors or {}) do
            for _, x in ipairs(list) do if x == rid then vendors[#vendors + 1] = nid end end
        end
        table.sort(vendors, function(a, b)
            local na, nb = data.npcs[a] or {}, data.npcs[b] or {}
            local ma = (not faction or na.side == "Both" or na.side == faction) and 0 or 1
            local mb = (not faction or nb.side == "Both" or nb.side == faction) and 0 or 1
            if ma ~= mb then return ma < mb end
            return tostring(na.name) < tostring(nb.name)
        end)
        for _, nid in ipairs(vendors) do
            local n = data.npcs and data.npcs[nid]
            if n then
                out[#out + 1] = { kind = "vendor", sure = true, npc = nid, rid = rid,
                    other = faction and n.side ~= "Both" and n.side ~= faction or nil,
                    text = (L["sold by %s in %s at %.1f, %.1f"]):format(n.name, n.zone or "?", n.x or 0, n.y or 0) .. SideNote(n.side, faction) }
            else
                out[#out + 1] = { kind = "vendor", sure = false, text = (L["sold by vendor #%d"]):format(nid) }
            end
        end
        local w = data.worldDrops and data.worldDrops[rid]
        if type(w) == "table" then
            out[#out + 1] = { kind = "drop", sure = true,
                text = (L["drops from %d kinds of monster, level %d-%d"]):format(w.monsters or 0, w.minLevel or 0, w.maxLevel or 0) }
        end
        local src = data.sources and data.sources[rid]
        if type(src) == "table" and src.drops and #src.drops > 0 then
            local who = table.concat(src.drops, ", ")
            if (src.dropCount or 0) > #src.drops then who = (L["%s and %d more"]):format(who, src.dropCount - #src.drops) end
            out[#out + 1] = { kind = "drop", sure = true,
                text = src.dropZone and (L["drops from %s (%s)"]):format(who, src.dropZone) or (L["drops from %s"]):format(who) }
        end
    end
    local qs = (spell and data.recipeQuests and data.recipeQuests[spell]) or {}
    for _, q in ipairs(qs) do
        if type(q) == "table" then
            out[#out + 1] = { kind = "quest", sure = true, other = faction and q.side and q.side ~= "Both" and q.side ~= faction or nil,
                text = (L["quest: %s"]):format(q.name or ("#" .. tostring(q.id))) .. (q.zone and (" (" .. q.zone .. ")") or "") .. SideNote(q.side, faction) }
        end
    end
    if #items > 0 and #out == 0 then
        out[#out + 1] = { kind = "item", sure = false, text = L["a recipe item; where it comes from isn't in the data"] }
    end
    return out, { skill = skill, profession = prof, items = items }
end

-- 9.0 (N079): the verification queue. For each recipe (spells = { { spell,
-- item, name } }), its sources split in two: confirmed places to get it
-- (the data documents them; "seen" when you saw it at that merchant
-- yourself) and suggestions nobody has confirmed (a trainer guessed from
-- the data, a vendor the data has no record of, a recipe item with no known
-- source). Sources for the other side are left out. seen(npc, item) -> true
-- when you saw the merchant sell it. Returns { confirmed = { { spell, name,
-- src, seen } }, unverified = { { spell, name, src } }, none = { { spell,
-- name } } }: none are recipes with no confirmed place at all. Pure.
function RS.Verify(data, spells, faction, seen)
    local out = { confirmed = {}, unverified = {}, none = {} }
    for _, r in ipairs(spells or {}) do
        local list = RS.Sources(data, r.spell, r.item, faction)
        local any = false
        for _, src in ipairs(list) do
            if not src.other then
                local mine = src.kind == "vendor" and src.npc and src.rid and seen and seen(src.npc, src.rid) == true or false
                if src.sure then
                    any = true
                    out.confirmed[#out.confirmed + 1] = { spell = r.spell, name = r.name, src = src, seen = mine }
                else
                    out.unverified[#out.unverified + 1] = { spell = r.spell, name = r.name, src = src }
                end
            end
        end
        if not any then out.none[#out.none + 1] = { spell = r.spell, name = r.name } end
    end
    local function ByName(a, b)
        if a.seen ~= b.seen then return a.seen == true end
        return tostring(a.name) < tostring(b.name)
    end
    table.sort(out.confirmed, ByName)
    table.sort(out.unverified, ByName)
    table.sort(out.none, ByName)
    return out
end

-- A source as one line, marked when it isn't confirmed. Pure.
function RS.Text(src)
    if src.sure then return src.text end
    return src.text .. " " .. L["(not confirmed)"]
end

-- The line under a LEARN_RECIPE step: the first two sources. Pure.
function RS.StepLine(data, step, faction)
    if type(step) ~= "table" or step.action ~= "LEARN_RECIPE" then return nil end
    local spell = tonumber(step.recipeId)
    local item = step.itemId and data.recipeItems and data.recipeItems[step.itemId] and step.itemId or nil
    if not spell and not item then return nil end
    local list = RS.Sources(data, spell, item, faction)
    local mine = {}
    for _, s in ipairs(list) do
        if not s.other then mine[#mine + 1] = s end
        if #mine == 2 then break end
    end
    if #mine == 0 then return nil end
    local parts = {}
    for _, s in ipairs(mine) do parts[#parts + 1] = RS.Text(s) end
    local more = #list - #mine
    local line = (L["Recipe from: %s"]):format(table.concat(parts, "; "))
    if more > 0 then line = line .. " " .. (L["(%d more: /ag recipe)"]):format(more) end
    return line
end

local function Faction() return UnitFactionGroup and E.Plain(UnitFactionGroup("player")) or nil end

E:RegisterNoteLine("recipeSources", function(step)
    if type(step) ~= "table" or step.action ~= "LEARN_RECIPE" or not next(PD.packs) then return nil end
    return RS.StepLine(PD.data, step, Faction())
end, 15)

local function Say(text) AetherGuide.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

E:RegisterSlash("recipe", function(rest)
    local query = tostring(rest or ""):match("^%s*(.-)%s*$")
    if query == "" then Say(L["Try: /ag recipe rage potion."]); return end
    if not PD:Ensure() then Say(L["Recipe sources need the Professions pack."]); return end
    local found = RS.Find(PD.data, query)
    if #found == 0 then Say((L["No recipe called \"%s\" in the data."]):format(query)); return end
    local faction = Faction()
    for i, r in ipairs(found) do
        if i > 3 then Say((L["and %d more: type more of the name."]):format(#found - 3)); break end
        local list, meta = RS.Sources(PD.data, r.spell, r.item, faction)
        local head = r.name or "?"
        if meta.profession then head = ("%s (%s%s)"):format(head, L[meta.profession] or meta.profession,
            meta.skill and meta.skill > 1 and (" " .. meta.skill) or "") end
        Say(head)
        if #list == 0 then AetherGuide.Out("  " .. L["No source in the data."]) end
        for n, s in ipairs(list) do
            if n > 8 then AetherGuide.Out("  " .. (L["and %d more"]):format(#list - 8)); break end
            AetherGuide.Out("  " .. RS.Text(s))
        end
    end
end, L["every known source of a recipe: trainer, vendor, quest, drop (/ag recipe rage potion)"])
