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
                      worldDrops = {}, itemNames = {}, nodes = {}, nodeSkill = {}, cooldownItems = {} }, packs = {} }
Engine.ProfData = PD

local function Plain(v) return Engine.Plain(v) end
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
-- Checking the 1-300 sequences (6.0 final #23)
---------------------------------------------------------------------------
-- Checks each profession guide's skill stages against the recipe data
-- (PD.data.recipes: from, to, profession, makes, reagents) and, when given,
-- a ledger of checked colour cut-offs: ledger[spell] = { from, to, usable
-- (orange from), yellow, green, grey, source }. Pure. Returns
-- { guides, stages, problems = { text }, unverified = { text } }:
-- problems are things that are wrong in the data (a gap, a recipe that isn't
-- in the data, a target past the trained cap, colours out of order);
-- unverified are things the data can't show (a stage with no recipe, a
-- colour cut-off nobody checked). Nothing is guessed.
PD.TOP = 300
PD.FIRST_CAP = 75
-- Skill from gathering or fishing, not from recipes: no recipe to check.
PD.GATHERING = { Mining = true, Herbalism = true, Skinning = true, Fishing = true }

local function Push(t, fmt, ...) t[#t + 1] = fmt:format(...) end

function PD.CheckSequences(guides, recipes, ledger)
    recipes, ledger = recipes or {}, ledger or {}
    local out = { guides = 0, stages = 0, problems = {}, unverified = {} }
    local list = {}
    for _, g in pairs(guides or {}) do
        if type(g) == "table" and type(g.steps) == "table" and tostring(g.title or ""):find("1%-300") then
            list[#list + 1] = g
        end
    end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)
    for _, g in ipairs(list) do
        out.guides = out.guides + 1
        local id = tostring(g.id)
        -- Learning a profession trains its first rank (cap 75).
        local skill, cap, hasCaps, learned, top = 1, PD.FIRST_CAP, false, {}, nil
        local noRecipe, noYellow = {}, 0
        for _, st in ipairs(g.steps) do if st.action == "TRAIN_RANK" then hasCaps = true end end
        for i, st in ipairs(g.steps) do
            if st.action == "TRAIN_RANK" then
                local c = tonumber(st.skillCap)
                if c and cap and c < cap then Push(out.problems, "%s step %d: trains to %d after %d", id, i, c, cap) end
                cap = c or cap
            elseif st.action == "LEARN_RECIPE" and st.recipeId then
                learned[tonumber(st.recipeId)] = true
            elseif st.action == "SKILL_TARGET" or st.action == "GATHER_LOOP" then
                local target = tonumber(st.skillTarget)
                out.stages = out.stages + 1
                if not target then
                    Push(out.problems, "%s step %d: no skill target", id, i)
                else
                    if target < skill then
                        Push(out.problems, "%s step %d: target %d is below the %d already reached", id, i, target, skill)
                    end
                    if hasCaps and (not cap or target > cap) then
                        Push(out.problems, "%s step %d: target %d is past the trained cap %s", id, i, target, tostring(cap or "none"))
                    end
                    local rid = tonumber(st.recipeId)
                    local r = rid and recipes[rid]
                    if not rid then
                        if not PD.GATHERING[st.skillName] then noRecipe[#noRecipe + 1] = ("%d-%d"):format(skill, target) end
                    elseif not r then
                        Push(out.problems, "%s step %d: recipe %d isn't in the recipe data", id, i, rid)
                    else
                        if r.profession and st.skillName and r.profession ~= st.skillName then
                            Push(out.problems, "%s step %d: recipe %d is %s, not %s", id, i, rid, tostring(r.profession), tostring(st.skillName))
                        end
                        local from, to = tonumber(r.from), tonumber(r.to)
                        if from and from > skill then
                            Push(out.problems, "%s step %d: gap: %s needs skill %d, the stage starts at %d", id, i, tostring(r.name or rid), from, skill)
                        end
                        if to and target > to then
                            Push(out.problems, "%s step %d: %s is listed to %d, the stage goes to %d", id, i, tostring(r.name or rid), to, target)
                        end
                        if (from or 1) > 1 and not learned[rid] then
                            Push(out.problems, "%s step %d: %s isn't learned in the guide before it's made", id, i, tostring(r.name or rid))
                        end
                        local c = ledger[rid]
                        local orange = c and tonumber(c.usable) or tonumber(r.orange)
                        local yellow = c and tonumber(c.yellow) or tonumber(r.yellow)
                        local green = c and tonumber(c.green) or tonumber(r.green)
                        local grey = c and tonumber(c.grey) or tonumber(r.grey)
                        if c and ((tonumber(c.from) and from and tonumber(c.from) ~= from) or (tonumber(c.to) and to and tonumber(c.to) ~= to)) then
                            Push(out.problems, "%s step %d: %s is %s-%s in the data, %s-%s in the ledger", id, i, tostring(r.name or rid),
                                tostring(from), tostring(to), tostring(c.from), tostring(c.to))
                        end
                        if not (orange or green or grey) then
                            Push(out.unverified, "%s step %d: %s has no checked colour cut-offs", id, i, tostring(r.name or rid))
                        else
                            local seq = { { "orange", orange }, { "yellow", yellow }, { "green", green }, { "grey", grey } }
                            local last
                            for _, x in ipairs(seq) do
                                if x[2] then
                                    if last and x[2] < last[2] then
                                        Push(out.problems, "%s step %d: %s: %s at %d comes before %s at %d", id, i, tostring(r.name or rid), x[1], x[2], last[1], last[2])
                                    end
                                    last = x
                                end
                            end
                            if orange and orange > skill then
                                Push(out.problems, "%s step %d: %s can't be made until %d, the stage starts at %d", id, i, tostring(r.name or rid), orange, skill)
                            end
                            if grey and target > grey then
                                Push(out.problems, "%s step %d: %s turns grey at %d, before the target %d", id, i, tostring(r.name or rid), grey, target)
                            end
                            if not yellow then noYellow = noYellow + 1 end
                        end
                    end
                    skill = math.max(skill, target)
                    top = math.max(top or 0, target)
                end
            end
        end
        if (top or 0) < PD.TOP then
            Push(out.problems, "%s: the stages end at %d, not %d", id, top or 0, PD.TOP)
        end
        if #noRecipe > 0 then
            Push(out.unverified, "%s: %d stages name no recipe, so they can't be checked (%s)", id, #noRecipe, table.concat(noRecipe, ", "))
        end
        if noYellow > 0 then
            Push(out.unverified, "%s: %d stages: where orange turns yellow isn't in the checked data", id, noYellow)
        end
    end
    return out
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
local events = AetherGuide:EventFrame("ProfessionData")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE" }) do
    AetherGuide.SafeRegister(events, e)
end
local pending = false
events:SetScript("OnEvent", Engine:Guard("profdata", function()
    if pending then return end
    pending = true
    local run = function() pending = false; PD:CaptureWindow() end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end))
