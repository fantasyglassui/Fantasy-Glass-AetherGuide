-- AetherGuide/RecipeCollection.lua
-- Recipe collection (6.0 #6035) and profession milestones (#6039), from the
-- Professions pack's recipe data and your own profession window.
--   * Collection: which of a profession's recipes you know and which are
--     left, the ones you can learn now first, each with where it comes from
--     (RecipeSources.lua: trainer, vendor, quest, drop).
--     /ag collection <profession>
--   * Milestones: what opens up at 75, 150, 225 and 300: the rank to train
--     and the recipes in that band, by where they come from. Said once when
--     you reach a milestone. /ag unlocks <profession>
-- What you know is read from your profession window when you open it
-- (kept per character). Without the window, nothing is marked known.
-- 6.0 final #04: a recipe counts as known only when the game confirmed it:
-- shown in your own profession window, or learned (NEW_RECIPE_LEARNED) on
-- this character. The pack's data never marks a recipe known, and a
-- profession whose window you haven't opened says so.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain
local WS = E.Workshop
local PD = E.ProfData
if not (WS and PD) then return end

local RC = {}
E.RecipeCollection = RC

RC.MILESTONES = { 75, 150, 225, 300 }
-- The rank you train to go past each milestone (the game's rank names).
RC.RANKS = { [0] = "Apprentice", [75] = "Journeyman", [150] = "Expert", [225] = "Artisan" }
RC.SHOW = 8   -- recipes listed per group in chat

local Say = WS.Say
local Row = WS.Row

E:RegisterSetting({ key = "milestoneNotice", section = "professions", default = true,
    label = L["Say what opens up at profession milestones"],
    tooltip = L["When a profession reaches 75, 150, 225 or 300: the rank to train and how many recipes open up."] })

---------------------------------------------------------------------------
-- What you know, from your profession window
---------------------------------------------------------------------------

local function Known()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.knownRecipes) ~= "table" then AetherGuideCharDB.knownRecipes = {} end
    return AetherGuideCharDB.knownRecipes
end
RC.Known = Known

-- Keep what a profession window shows: { spells = { [id] = true }, names =
-- { [lower name] = true }, learned = { [id] = true }, at }. Recipes the game
-- said you learned are kept across window reads (a window can leave out
-- recipes whose materials haven't loaded yet). Pure on the table passed in.
function RC.Save(known, prof, recipes, now)
    if type(prof) ~= "string" or prof == "" or type(recipes) ~= "table" or #recipes == 0 then return false end
    local old = type(known[prof]) == "table" and known[prof] or nil
    local rec = { spells = {}, names = {}, at = now, n = 0, learned = old and type(old.learned) == "table" and old.learned or nil }
    for i, r in ipairs(recipes) do
        if i > 1000 then break end
        if type(r) == "table" then
            if tonumber(r.recipeID) then rec.spells[tonumber(r.recipeID)] = true end
            if type(r.name) == "string" then rec.names[r.name:lower()] = true end
            rec.n = rec.n + 1
        end
    end
    known[prof] = rec
    return true
end

-- A recipe the game says you just learned (NEW_RECIPE_LEARNED gives its
-- spell). Its profession comes from the pack's data; without the pack the
-- recipe is noted the next time you open the window. Capped. Pure on known.
RC.LEARNED_MAX = 1000
function RC.Learned(known, data, spell, now)
    spell = tonumber(spell)
    local r = spell and type(data) == "table" and type(data.recipes) == "table" and data.recipes[spell]
    local prof = type(r) == "table" and type(r.profession) == "string" and r.profession or nil
    if not prof then return nil end
    local rec = known[prof]
    if type(rec) ~= "table" then rec = { spells = {}, names = {}, n = 0, partial = true }; known[prof] = rec end
    rec.learned = type(rec.learned) == "table" and rec.learned or {}
    local n = 0
    for _ in pairs(rec.learned) do n = n + 1 end
    if not rec.learned[spell] and n >= RC.LEARNED_MAX then return nil end
    rec.learned[spell] = true
    rec.learnedAt = now
    return prof
end

E:OnGameEvent("NEW_RECIPE_LEARNED", "RecipeCollection", function(_, spell)
    if not (PD.Ensure and PD:Ensure()) then return end
    RC.Learned(Known(), PD.data, Plain(spell), E.Now())
end)

E:RegisterCallback("PROFESSION_WINDOW_READ", function(recipes)
    local A = E.Adaptive
    local prof = A and Plain(A.recipeProfession)
    if prof then RC.Save(Known(), prof, recipes, E.Now()) end
end)

---------------------------------------------------------------------------
-- Every recipe of a profession in the pack (pure)
---------------------------------------------------------------------------

-- { { spell, item, name, skill } } for a profession, by skill then name.
function RC.All(data, prof)
    local by, out = {}, {}
    local function Add(spell, item, name, skill)
        local key = spell or ("i" .. tostring(item))
        local r = by[key]
        if not r then r = { spell = spell }; by[key] = r; out[#out + 1] = r end
        r.item = r.item or item
        r.name = r.name or name
        if type(skill) == "number" and (not r.skill or skill < r.skill) then r.skill = skill end
    end
    for spell, r in pairs(data.recipes or {}) do
        if type(r) == "table" and r.profession == prof then Add(spell, nil, r.name, r.from) end
    end
    for item, r in pairs(data.recipeItems or {}) do
        if type(r) == "table" and r.profession == prof then
            local RS = E.RecipeSources
            local full = data.itemNames and data.itemNames[item]
            Add(r.spell, item, RS and RS.Bare(full) or full, r.skill)
        end
    end
    for item, r in pairs(data.worldDrops or {}) do
        if type(r) == "table" and r.profession == prof then
            local RS = E.RecipeSources
            local full = data.itemNames and data.itemNames[item]
            Add(r.spell, item, RS and RS.Bare(full) or full, r.skill)
        end
    end
    for _, r in ipairs(out) do r.skill = r.skill or 1; r.name = r.name or ("#" .. tostring(r.spell or r.item)) end
    table.sort(out, function(a, b)
        if a.skill ~= b.skill then return a.skill < b.skill end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

function RC.IsKnown(rec, r)
    if type(rec) ~= "table" then return false end
    if r.spell and rec.spells and rec.spells[r.spell] then return true end
    if r.spell and type(rec.learned) == "table" and rec.learned[r.spell] then return true end
    return type(r.name) == "string" and rec.names and rec.names[r.name:lower()] == true or false
end

-- Where a recipe comes from: the first source on your side, as { kind, text }.
function RC.SourceOf(data, r, faction)
    local RS = E.RecipeSources
    if not RS then return nil end
    local list = RS.Sources(data, r.spell, r.item, faction)
    for _, s in ipairs(list) do
        if not s.other then return s end
    end
    return list[1]
end

-- The collection: { all, known, left, canNow, kinds = { [kind] = n } } for a
-- profession at a skill. rec: what the window showed, or nil. Pure.
function RC.Collection(data, prof, rec, skill, faction)
    local all = RC.All(data, prof)
    -- seen: your profession window has been read; a record from learned
    -- recipes alone (partial) confirms those, not the rest.
    local out = { total = #all, known = 0, left = {}, now = {}, later = {}, kinds = {},
        seen = rec ~= nil and not rec.partial }
    for _, r in ipairs(all) do
        if RC.IsKnown(rec, r) then
            out.known = out.known + 1
        else
            local src = RC.SourceOf(data, r, faction)
            r.source = src
            local kind = src and src.kind or "item"
            out.kinds[kind] = (out.kinds[kind] or 0) + 1
            out.left[#out.left + 1] = r
            if skill and r.skill <= skill then out.now[#out.now + 1] = r else out.later[#out.later + 1] = r end
        end
    end
    return out
end

RC.KIND_NAMES = { trainer = L["trainer"], vendor = L["vendors"], quest = L["quests"], drop = L["drops"], item = L["other"] }
RC.KIND_ORDER = { "trainer", "vendor", "quest", "drop", "item" }

function RC.KindsText(kinds)
    local parts = {}
    for _, k in ipairs(RC.KIND_ORDER) do
        if (kinds[k] or 0) > 0 then parts[#parts + 1] = ("%s %d"):format(RC.KIND_NAMES[k], kinds[k]) end
    end
    return table.concat(parts, ", ")
end

function RC.RecipeText(r)
    local text = ("%s (%d)"):format(tostring(r.name), r.skill or 1)
    if r.source then
        local RS = E.RecipeSources
        text = text .. ": " .. (RS and RS.Text(r.source) or r.source.text)
    end
    return text
end

---------------------------------------------------------------------------
-- Milestones (pure)
---------------------------------------------------------------------------

-- What each milestone opens: { { at, rank (to train to go on), recipes,
-- known, kinds } }. A milestone's band is its skill up to the next one;
-- 300 is the recipes that need 300. Pure.
function RC.Milestones(data, prof, rec, faction)
    local all = RC.All(data, prof)
    local out = {}
    for i, m in ipairs(RC.MILESTONES) do
        local upto = RC.MILESTONES[i + 1] or 301
        local band = { at = m, upto = upto, rank = RC.RANKS[m], recipes = {}, known = 0, kinds = {} }
        for _, r in ipairs(all) do
            if r.skill >= m and r.skill < upto then
                band.recipes[#band.recipes + 1] = r
                if RC.IsKnown(rec, r) then band.known = band.known + 1 end
                local src = RC.SourceOf(data, r, faction)
                r.source = src
                local kind = src and src.kind or "item"
                band.kinds[kind] = (band.kinds[kind] or 0) + 1
            end
        end
        out[#out + 1] = band
    end
    return out
end

-- The milestone you just reached, if it's new: m or nil. Pure.
function RC.Reached(skill, said)
    local best
    for _, m in ipairs(RC.MILESTONES) do if skill and skill >= m then best = m end end
    if best and best > (said or 0) then return best end
    return nil
end

function RC.MilestoneText(prof, band)
    local text = (L["%s %d:"]):format(L[prof] or prof, band.at)
    if band.rank then text = text .. " " .. (L["train %s to go past %d."]):format(L[band.rank] or band.rank, band.at) end
    if #band.recipes > 0 then
        local where = RC.KindsText(band.kinds)
        text = text .. " " .. (L["%d recipes open up (%s)."]):format(#band.recipes, where)
    end
    return text
end

---------------------------------------------------------------------------
-- Commands and pages
---------------------------------------------------------------------------

local function Faction() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end

local function Skill(prof)
    local PP = E.ProfessionPlan
    if PP and PP.Skill then return PP:Skill(prof) end
    return nil
end

-- A profession from what you type: a name in the pack's recipes.
function RC.ProfName(data, text)
    text = tostring(text or ""):match("^%s*(.-)%s*$"):lower()
    if text == "" then return nil end
    for _, t in ipairs({ data.recipes or {}, data.recipeItems or {} }) do
        for _, r in pairs(t) do
            if type(r) == "table" and type(r.profession) == "string" and r.profession:lower():find(text, 1, true) == 1 then
                return r.profession
            end
        end
    end
    return nil
end

local function NeedProf(rest, word)
    if not PD:Ensure() then Say(L["This needs the Professions pack's recipe data."]); return nil end
    local prof = RC.ProfName(PD.data, rest)
    if not prof then Say((L["Type a profession: /ag %s tailoring"]):format(word)); return nil end
    return prof
end

E:RegisterSlash("collection", function(rest)
    -- 7.0: alone or with "atlas", every profession and region (RecipeAtlas.lua).
    local RA = E.RecipeAtlas
    if RA and (tostring(rest or ""):match("^%s*$") or tostring(rest):lower():match("^%s*atlas")) then return RA:Slash(rest) end
    local prof = NeedProf(rest, "collection")
    if not prof then return end
    if WS:Open("collection:" .. prof) then return end
    local skill = Skill(prof)
    local c = RC.Collection(PD.data, prof, Known()[prof], skill, Faction())
    Say((L["%s: you know %d of %d recipes in the data."]):format(L[prof] or prof, c.known, c.total))
    if not c.seen then AetherGuide.Out("  " .. L["Open your profession window once so the recipes you know are marked."]) end
    if #c.left == 0 then return AetherGuide.Out("  " .. L["Nothing left to collect."]) end
    AetherGuide.Out("  " .. (L["Left, by where they come from: %s."]):format(RC.KindsText(c.kinds)))
    if #c.now > 0 then
        AetherGuide.Out("  " .. (L["You can learn %d now:"]):format(#c.now))
        for i, r in ipairs(c.now) do
            if i > RC.SHOW then AetherGuide.Out("    " .. (L["and %d more"]):format(#c.now - RC.SHOW)); break end
            AetherGuide.Out("    " .. RC.RecipeText(r))
        end
    end
    if #c.later > 0 then
        AetherGuide.Out("  " .. (L["Later, at a higher skill: %d. Next: %s"]):format(#c.later, RC.RecipeText(c.later[1])))
    end
end, L["which recipes you know and which are left, with where to get them: /ag collection <profession>; alone, every profession and region"])

E:RegisterSlash("unlocks", function(rest)
    local prof = NeedProf(rest, "unlocks")
    if not prof then return end
    if WS:Open("unlocks:" .. prof) then return end
    local skill = Skill(prof)
    Say((L["%s: what opens up at each milestone"]):format(L[prof] or prof) .. (skill and (" " .. (L["(you're at %d)"]):format(skill)) or ""))
    for _, band in ipairs(RC.Milestones(PD.data, prof, Known()[prof], Faction())) do
        AetherGuide.Out("  " .. RC.MilestoneText(prof, band))
        local names = {}
        for i, r in ipairs(band.recipes) do
            if i > 4 then names[#names + 1] = (L["and %d more"]):format(#band.recipes - 4); break end
            names[#names + 1] = tostring(r.name)
        end
        if #names > 0 then AetherGuide.Out("    " .. table.concat(names, ", ")) end
    end
end, L["what you unlock at each profession milestone: /ag unlocks <profession>"])

WS:AddPage("collection", function(prof, rows, open)
    Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
    if not (prof and PD:Ensure()) then return end
    local skill = Skill(prof)
    local c = RC.Collection(PD.data, prof, Known()[prof], skill, Faction())
    Row(rows, (L["%s: you know %d of %d recipes in the data."]):format(L[prof] or prof, c.known, c.total))
    if not c.seen then Row(rows, L["Open your profession window once so the recipes you know are marked."]) end
    if #c.left > 0 then Row(rows, (L["Left, by where they come from: %s."]):format(RC.KindsText(c.kinds))) end
    if #c.now > 0 then Row(rows, (L["You can learn %d now:"]):format(#c.now)) end
    for _, r in ipairs(c.now) do Row(rows, "  " .. RC.RecipeText(r)) end
    if #c.later > 0 then Row(rows, (L["Later, at a higher skill: %d"]):format(#c.later)) end
    for _, r in ipairs(c.later) do Row(rows, "  " .. RC.RecipeText(r)) end
end)

WS:AddPage("unlocks", function(prof, rows, open)
    Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
    if not (prof and PD:Ensure()) then return end
    local rec = Known()[prof]
    for _, band in ipairs(RC.Milestones(PD.data, prof, rec, Faction())) do
        Row(rows, RC.MilestoneText(prof, band))
        for _, r in ipairs(band.recipes) do
            local mark = RC.IsKnown(rec, r) and L["(known)"] or ""
            local tip = r.source and (E.RecipeSources and E.RecipeSources.Text(r.source) or r.source.text) or nil
            Row(rows, ("    %s (%d) %s"):format(tostring(r.name), r.skill, mark), nil, tip)
        end
    end
end)

WS:AddSkillRows(function(prof, rows, open)
    if not next(PD.packs) then return end
    local c = RC.Collection(PD.data, prof, Known()[prof], Skill(prof), Faction())
    if c.total == 0 then return end
    Row(rows, (L["Recipes: you know %d of %d"]):format(c.known, c.total), function() open("collection:" .. prof) end)
    Row(rows, L["What opens up at each milestone"], function() open("unlocks:" .. prof) end)
end)

WS:AddHomeRows(function(rows, open)
    local B = E.Branches
    if not (B and B.ReadProfessions and next(PD.packs)) then return end
    local ok, list = pcall(B.ReadProfessions, B)
    if not ok or type(list) ~= "table" then return end
    local names, seen = {}, {}
    for lower in pairs(list) do
        local prof = RC.ProfName(PD.data, lower)
        if prof and not seen[prof] then seen[prof] = true; names[#names + 1] = prof end
    end
    table.sort(names)
    for _, prof in ipairs(names) do
        local c = RC.Collection(PD.data, prof, Known()[prof], Skill(prof), Faction())
        if c.total > 0 then
            Row(rows, (L["%s recipes: %d of %d"]):format(L[prof] or prof, c.known, c.total), function() open("collection:" .. prof) end)
            Row(rows, "  " .. L["What opens up at each milestone"], function() open("unlocks:" .. prof) end)
        end
    end
end)

---------------------------------------------------------------------------
-- Said once when you reach a milestone
---------------------------------------------------------------------------

local function Said()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.profMilestonesSaid) ~= "table" then AetherGuideCharDB.profMilestonesSaid = {} end
    return AetherGuideCharDB.profMilestonesSaid
end

function RC:CheckMilestones()
    if E:GetSetting("milestoneNotice") == false or not next(PD.packs) then return end
    local B = E.Branches
    if not (B and B.ReadProfessions) then return end
    local ok, list = pcall(B.ReadProfessions, B)
    if not ok or type(list) ~= "table" then return end
    local said = Said()
    for lower, skill in pairs(list) do
        local prof = RC.ProfName(PD.data, lower)
        if prof and type(skill) == "number" then
            local m = RC.Reached(skill, said[prof])
            -- The first time a profession is seen, its milestones so far aren't news.
            if said[prof] == nil then
                said[prof] = RC.Reached(skill, 0) or 0
            elseif m then
                said[prof] = m
                for _, band in ipairs(RC.Milestones(PD.data, prof, Known()[prof], Faction())) do
                    if band.at == m then
                        Say(RC.MilestoneText(prof, band) .. " " .. (L["/ag unlocks %s"]):format(prof:lower()))
                    end
                end
            end
        end
    end
end

E:OnGameEvent("SKILL_LINES_CHANGED", "RecipeCollection", function()
    if C_Timer and C_Timer.After then C_Timer.After(1, E:Guard("profession milestones", function() RC:CheckMilestones() end))
    else RC:CheckMilestones() end
end)
