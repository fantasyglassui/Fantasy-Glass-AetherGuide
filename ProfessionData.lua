-- AetherGuide/ProfessionData.lua
-- Profession helpers (roadmap, 4.0), shared part:
--   * packs hand over their profession tables with AetherGuide:RegisterProfessionData
--     (the Professions pack: reagents of its leveling recipes, where trade goods
--     come from, recipe vendors, world-drop recipes, gathering node names);
--   * what each recipe takes, learned from the game: the profession window
--     (any character's, saved account-wide) or the recipe item's tooltip;
--   * the materials line under a CRAFT step: each material, how many you have,
--     where it comes from and which of your other characters has some.
-- Nothing here is made up: no data means the line says so or isn't shown.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PD = { data = { recipes = {}, sources = {}, npcs = {}, recipeVendors = {}, recipeItems = {},
                      worldDrops = {}, itemNames = {}, nodes = {}, cooldownItems = {} }, packs = {} }
Engine.ProfData = PD

local function Plain(v) return Engine.Plain and Engine.Plain(v) or v end
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return Plain(a), Plain(b), Plain(c), Plain(d) end
end
PD.call = call
function PD.Now() return (time and time()) or (os and os.time and os.time()) or 0 end

---------------------------------------------------------------------------
-- Pack data
---------------------------------------------------------------------------
function Engine:RegisterProfessionData(t)
    if type(t) ~= "table" then return false end
    for k, v in pairs(t) do
        if type(v) == "table" and type(PD.data[k]) == "table" then
            if #v > 0 then
                for _, x in ipairs(v) do PD.data[k][#PD.data[k] + 1] = x end
            else
                for kk, vv in pairs(v) do PD.data[k][kk] = vv end
            end
        end
    end
    if t.pack then PD.packs[t.pack] = true end
    PD.nodeSet = nil
    return true
end

-- The Professions pack's data, loading the pack if it's installed (never in combat).
function PD:Ensure()
    if next(self.packs) then return true end
    if Engine.LoadAdaptivePack then pcall(Engine.LoadAdaptivePack, Engine, "AetherGuide_Professions") end
    return next(self.packs) ~= nil
end

function PD:ItemName(id)
    local name = C_Item and C_Item.GetItemNameByID and call(C_Item.GetItemNameByID, id)
    if not name and GetItemInfo then name = call(GetItemInfo, id) end
    return name or self.data.itemNames[id] or (L["item #%s"]):format(tostring(id))
end

---------------------------------------------------------------------------
-- Where a material comes from, in plain words (pure)
---------------------------------------------------------------------------
function PD.SourceText(src, npcs, faction)
    if type(src) ~= "table" then return nil end
    local parts = {}
    for _, id in ipairs(src.vendors or {}) do
        local n = npcs and npcs[id]
        if n and (not faction or n.side == "Both" or n.side == faction) then
            parts[#parts + 1] = (L["sold by %s (%s)"]):format(n.name, n.zone or "?")
            break
        end
    end
    if src.objects and #src.objects > 0 then
        parts[#parts + 1] = (L["from %s"]):format(table.concat(src.objects, ", "))
    end
    if src.drops and #src.drops > 0 then
        local who = table.concat(src.drops, ", ")
        if (src.dropCount or 0) > #src.drops then who = (L["%s and %d more"]):format(who, src.dropCount - #src.drops) end
        parts[#parts + 1] = src.dropZone and (L["drops from %s (%s)"]):format(who, src.dropZone)
            or (L["drops from %s"]):format(who)
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "; ")
end

function PD:Source(itemId)
    local f = UnitFactionGroup and UnitFactionGroup("player")
    return PD.SourceText(self.data.sources[itemId], self.data.npcs, f)
end

---------------------------------------------------------------------------
-- What a recipe takes, learned from the game
---------------------------------------------------------------------------
local function Known()
    if not AetherGuideDB then return {} end
    AetherGuideDB.profReagents = AetherGuideDB.profReagents or {}
    return AetherGuideDB.profReagents
end

-- Reagents by recipe spell id ("s<id>") and by the item it makes ("i<id>").
function PD:SaveReagents(spell, made, items)
    if type(items) ~= "table" or #items == 0 then return false end
    local copy = {}
    for _, v in ipairs(items) do
        if type(v.id) ~= "number" or type(v.count) ~= "number" then return false end
        copy[#copy + 1] = { id = v.id, count = v.count }
    end
    local k = Known()
    if spell then k["s" .. spell] = copy end
    if made then k["i" .. made] = copy end
    return true
end

-- { {id, count} } for a recipe spell or crafted item, or nil, and where it came from.
function PD:Reagents(spell, made)
    local k = Known()
    local r = (spell and k["s" .. spell]) or (made and k["i" .. made])
    if r then return r, "game" end
    local p = spell and self.data.recipes[spell]
    if p and p.reagents then
        local out = {}
        for _, v in ipairs(p.reagents) do out[#out + 1] = { id = v[1], count = v[2] } end
        return out, "pack"
    end
    return nil
end

-- Profession window: every recipe and what it takes (AdaptiveProgress reads the window).
function PD:CaptureWindow()
    local A = Engine.Adaptive
    if not (A and A.CaptureRecipes) then return 0 end
    local ok, recipes = pcall(A.CaptureRecipes, A)
    if not ok or type(recipes) ~= "table" then return 0 end
    local n = 0
    for _, r in ipairs(recipes) do
        local made
        if r.index and GetTradeSkillItemLink then
            local link = call(GetTradeSkillItemLink, r.index)
            made = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        end
        if self:SaveReagents(r.recipeID, made, r.items) then n = n + 1 end
    end
    self.lastWindow = recipes
    if Engine.FireEvent then Engine:FireEvent("PROFESSION_WINDOW_READ", recipes) end
    return n
end

-- A recipe item's tooltip lists what it takes ("Requires Arcanite Bar (12), ...").
-- Only names the pack knows are taken, so "Requires Blacksmithing (300)" isn't.
function PD.ParseRequires(lines, nameToId)
    local out = {}
    for _, line in ipairs(lines or {}) do
        if type(line) == "string" then
            local list = line:match("^" .. (L["Requires"]) .. "%s+(.+)$")
            if list then
                for part in (list .. ","):gmatch("%s*([^,]+),") do
                    local name, n = part:match("^(.-)%s*%((%d+)%)%s*$")
                    name = name or part:match("^(.-)%s*$")
                    local id = name and nameToId[name]
                    if id then out[#out + 1] = { id = id, count = tonumber(n) or 1 } end
                end
            end
        end
    end
    return out
end

local scanner
function PD:ScanRecipeItem(recipeItem)
    local info = self.data.recipeItems[recipeItem]
    if not info or not (CreateFrame and UIParent) then return nil end
    if not scanner then
        local ok, t = pcall(CreateFrame, "GameTooltip", "AetherGuideRecipeScan", UIParent, "GameTooltipTemplate")
        if not ok or not t then return nil end
        scanner = t
    end
    if not (scanner.SetOwner and scanner.SetHyperlink and scanner.NumLines) then return nil end
    scanner:SetOwner(UIParent, "ANCHOR_NONE")
    if not pcall(scanner.SetHyperlink, scanner, "item:" .. recipeItem) then return nil end
    local lines = {}
    for i = 1, call(scanner.NumLines, scanner) or 0 do
        local fs = _G["AetherGuideRecipeScanTextLeft" .. i]
        if fs and fs.GetText then lines[#lines + 1] = call(fs.GetText, fs) end
    end
    if not self.nameToId then
        self.nameToId = {}
        for id, name in pairs(self.data.itemNames) do self.nameToId[name] = id end
    end
    local items = PD.ParseRequires(lines, self.nameToId)
    if #items > 0 then self:SaveReagents(info.spell, info.makes, items); return items end
    return nil
end

---------------------------------------------------------------------------
-- The materials line under a CRAFT step
---------------------------------------------------------------------------
local function RecipeFor(made)
    for rid, r in pairs(PD.data.recipeItems) do
        if r.makes == made then return rid, r end
    end
end

function PD:MaterialLines(step)
    if not (step and step.action == "CRAFT" and step.itemId) then return nil end
    local rid, info = RecipeFor(step.itemId)
    local items = self:Reagents(info and info.spell, step.itemId)
    if not items and rid then items = self:ScanRecipeItem(rid) end
    if not items then
        return L["Open your profession window (or hover the recipe) once and the materials show here."]
    end
    local Alts = Engine.ProfAlts
    local lines = {}
    for _, v in ipairs(items) do
        local have = Alts and Alts:HaveHere(v.id)
        local line = ("%s x%d"):format(self:ItemName(v.id), v.count)
        if have then line = line .. " " .. (L["(you have %d)"]):format(have) end
        local src = self:Source(v.id)
        if src then line = line .. ": " .. src end
        local others = Alts and Alts:OthersText(v.id)
        if others then line = line .. " · " .. others end
        lines[#lines + 1] = line
    end
    return AetherGuide:ThemeText("|cffbfe4ff") .. L["Materials:"] .. "|r\n" .. table.concat(lines, "\n")
end

Engine:RegisterNoteLine("profMaterials", function(step) return PD:MaterialLines(step) end, 14)

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE" }) do
    pcall(events.RegisterEvent, events, e)
end
local pending = false
events:SetScript("OnEvent", Engine:Guard("profdata", function()
    if pending then return end
    pending = true
    local run = function() pending = false; PD:CaptureWindow() end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end))
