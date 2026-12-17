-- AetherGuide/ProfessionPlan.lua
-- 5.0 phase 6: professions, from the recipes the Professions pack hands over
-- (ProfessionData.lua: each leveling recipe's skill range, what it makes and
-- takes), the prices you've seen (ProfessionMarket.lua) and your bags.
--
--   * What to make next (#52): at your skill, the recipes that still give
--     points, the ones you can make from your bags first, then the cheapest
--     a point. It follows your skill and bags as they change. /ag nextcraft.
--   * A cheaper swap (#54): under a profession step, when another recipe at
--     your skill gives the same points for clearly less at the prices you've
--     seen, a line names it.
--   * Farm what you need (#56): materials you're short of that you can
--     gather link to the Professions pack's gathering routes for them.
--   * Specializations (#57): /ag specs <profession> lists the choices the
--     pack's specialization guides have, with the level and quest each needs.
--   * Professions that work together (#58): /ag pairs <profession> says
--     which gathering professions bring the materials its recipes take.
--   * One shopping list (#59): /ag shoplist adds up what the next recipes
--     to your next skill milestone take, with what you hold taken off.
--   * Profession progress (#60): /ag profession <name>: skill, the next
--     milestone and rank to train, and what to make next.
-- Nothing here is made up: with no pack data or no prices, it says so.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local PP = {}
E.ProfessionPlan = PP

PP.RANKS = { 75, 150, 225, 300 }
PP.SWAP_SHARE = 0.7        -- the other recipe costs at most this share a point

local Plain = E.Plain

local function Have(id)
    if not GetItemCount then return 0 end
    return tonumber(Plain(GetItemCount(id, true))) or 0
end
PP.Have = Have

local function Recipes()
    local PD = E.ProfData
    return PD and PD.data and PD.data.recipes or {}
end

local function ItemName(id)
    local PD = E.ProfData
    return (PD and PD.ItemName and PD:ItemName(id)) or ("#" .. tostring(id))
end

-- Your skill and cap in a profession, or nil.
function PP:Skill(prof)
    local B = E.Branches
    if not (B and B.GetProfessionSkill) then return nil end
    return B:GetProfessionSkill(prof), B.GetProfessionCap and B:GetProfessionCap(prof)
end

---------------------------------------------------------------------------
-- What to make next (52) and cheaper swaps (54)
---------------------------------------------------------------------------

-- Points a craft gives at this skill: 1 in the first half of its range, a
-- half after (yellow, then green); none once it's grey. Pure.
function PP.Points(r, skill)
    if type(r.from) ~= "number" or type(r.to) ~= "number" or type(skill) ~= "number" or skill < r.from or skill >= r.to then return 0 end
    return skill < r.from + (r.to - r.from) / 2 and 1 or 0.5
end

-- How many you can make from what you hold. Pure but for have.
function PP.CanMake(r, have)
    local n
    for _, it in ipairs(r.reagents or {}) do
        local can = math.floor((have(it[1]) or 0) / math.max(1, it[2]))
        n = n and math.min(n, can) or can
    end
    return n or 0
end

-- A craft's cost at seen prices, or nil.
function PP.Cost(r, price)
    local total = 0
    for _, it in ipairs(r.reagents or {}) do
        local p = price(it[1])
        if not p then return nil end
        total = total + p * it[2]
    end
    return total
end

local function MarketPrice(id)
    local PM = E.ProfMarket
    return PM and PM.Price and PM:Price(id) or nil
end

-- The recipes that give points at this skill, best first:
-- { { id, r, points, can, cost, perPoint } }.
function PP:Options(prof, skill, have, price, recipes, ownership)
    local live = recipes == nil
    have, price, recipes = have or Have, price or MarketPrice, recipes or Recipes()
    if live and not ownership and E.Adaptive and E.Adaptive.KnowsRecipe then
        ownership = function(id)
            local ok, known = pcall(E.Adaptive.KnowsRecipe, E.Adaptive, id)
            return ok and known == true
        end
    end
    local out = {}
    for id, r in pairs(recipes) do
        if type(r) == "table" and r.profession == prof then
            local pts = PP.Points(r, skill)
            if pts > 0 then
                local cost = PP.Cost(r, price)
                -- true or false when the game can tell; nil when it can't.
                local learned
                if ownership then learned = ownership(id) == true end
                out[#out + 1] = { id = id, r = r, points = pts, can = PP.CanMake(r, have), cost = cost, learned = learned,
                    perPoint = cost and cost / pts or nil }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.learned ~= b.learned then return a.learned == true end
        if (a.can > 0) ~= (b.can > 0) then return a.can > 0 end
        if a.points ~= b.points then return a.points > b.points end
        if (a.perPoint ~= nil) ~= (b.perPoint ~= nil) then return a.perPoint ~= nil end
        if a.perPoint and b.perPoint and a.perPoint ~= b.perPoint then return a.perPoint < b.perPoint end
        if tostring(a.r.name) == tostring(b.r.name) then return tostring(a.id) < tostring(b.id) end
        return tostring(a.r.name) < tostring(b.r.name)
    end)
    return out
end

local function Money(c)
    local PM = E.ProfMarket
    if PM and PM.Money then return PM.Money(c) end
    return tostring(math.floor(c + 0.5)) .. "c"
end

function PP:NextLine(prof, skill)
    local o = self:Options(prof, skill)[1]
    if not o then return nil end
    local text = (L["Make next: %s."]):format(tostring(o.r.name))
    if o.learned == false then text = text .. " " .. L["(Check you know this recipe.)"] end
    if o.can > 0 then text = text .. " " .. (L["You can make %d now."]):format(o.can) end
    return text, o
end

-- A cheaper recipe than the step's own for the same points, or nil.
function PP:Swap(prof, skill, recipeName, opts)
    opts = opts or self:Options(prof, skill)
    local mine
    for _, o in ipairs(opts) do if o.r.name == recipeName then mine = o end end
    if not (mine and mine.perPoint) then return nil end
    local best
    for _, o in ipairs(opts) do
        if o ~= mine and o.learned ~= false and o.perPoint and o.points >= mine.points and o.perPoint <= mine.perPoint * self.SWAP_SHARE
            and (not best or o.perPoint < best.perPoint) then best = o end
    end
    return best, mine
end

-- The recipe a profession step makes, from its note ("Make Linen Bandage ...").
function PP.StepRecipe(step)
    local n = type(step) == "table" and type(step.note) == "string" and step.note or ""
    return n:match("^Make (.-) from %d+ until") or n:match("^Make (.-) until") or n:match("^Make (.-)%.")
end

E:RegisterSetting({ key = "professionPlan", section = "professions", default = true,
    label = L["Profession help under the steps"],
    tooltip = L["Under a profession step: what to make next at your skill and a cheaper recipe for the same points, from the prices you've seen."] })

E:RegisterNoteLine("professionPlan", function(step)
    if E:GetSetting("professionPlan") == false or type(step) ~= "table" or step.action ~= "SKILL_TARGET" then return nil end
    local prof = step.skillName
    local skill = prof and PP:Skill(prof)
    if not skill then return nil end
    local opts = PP:Options(prof, skill)
    local swap, mine = PP:Swap(prof, skill, PP.StepRecipe(step), opts)
    if swap then
        return (L["Cheaper for the same points: %s (%s a point, against %s)."]):format(tostring(swap.r.name),
            Money(swap.perPoint), Money(mine.perPoint))
    end
    return nil
end, 72)

---------------------------------------------------------------------------
-- Farm what you need (56)
---------------------------------------------------------------------------

local routeIndex
-- Gathering route guides that gather a material, by name: { guide, ... }.
function PP:RoutesFor(itemName)
    if type(itemName) ~= "string" then return {} end
    if not routeIndex then
        routeIndex = {}
        for _, g in pairs(E.GetAllGuides and E:GetAllGuides() or {}) do
            if type(g.id) == "string" and g.id:find("^professions_route_") then routeIndex[#routeIndex + 1] = g end
        end
    end
    local key = itemName:gsub(" Ore$", ""):gsub(" Bar$", "")
    local out = {}
    for _, g in ipairs(routeIndex) do
        local hit = false
        for _, s in ipairs(g.steps or {}) do
            if type(s.note) == "string" and s.note:find(key, 1, true) then hit = true; break end
        end
        if hit then out[#out + 1] = g end
    end
    return out
end
E:RegisterCallback("GUIDES_CHANGED", function() routeIndex = nil end)

---------------------------------------------------------------------------
-- One shopping list (59) and progress (60)
---------------------------------------------------------------------------

function PP.NextMilestone(skill)
    for _, m in ipairs(PP.RANKS) do if skill < m then return m end end
    return nil
end

-- What the next recipes to the next milestone take, less what you hold:
-- { { id, need, have } }, sorted by name. Pure but for have and recipes.
-- goal (7.0 #7063): a skill to plan to instead of the next milestone.
-- Returns list, target, complete, conditional. complete is true only when
-- the recipes the plan uses reach the target and you know every one of them
-- (9.0 F05). A plan that leans on a recipe you don't know, or that the game
-- can't tell you know, is never complete: conditional is then
-- { recipes = { { id, name }, ... }, reaches = true/false } (learn those and
-- the list holds). ownership(id) -> true/false/nil: who knows which recipe;
-- by default the game's answer when recipes is nil. With recipes given and
-- no ownership, those recipes count as known (the caller's own set).
function PP:ShoppingList(prof, skill, have, recipes, cap, goal, ownership)
    have = have or Have
    local target = PP.NextMilestone(skill)
    if tonumber(goal) and goal > skill then target = math.min(goal, 300) end
    if not target then return {}, nil, true end
    if type(cap) == "number" then target = math.min(target, cap) end
    if target <= skill then return {}, target, false end
    -- Filter once instead of scanning unrelated professions on every craft.
    local candidates, known = {}, {}
    local live = recipes == nil
    for id,r in pairs(recipes or Recipes()) do
        if type(r)=="table" and r.profession==prof then
            candidates[id]=r
            if ownership then
                local ok,v=pcall(ownership,id)
                if ok and (v==true or v==false) then known[id]=v end
            elseif live and E.Adaptive and E.Adaptive.KnowsRecipe then
                local ok,v=pcall(E.Adaptive.KnowsRecipe,E.Adaptive,id)
                if ok and (v==true or v==false) then known[id]=v end
            elseif not live then
                known[id]=true -- the caller's own recipes
            end
        end
    end
    local need, s, guard = {}, skill, 0
    local unsure, unsureSeen = {}, {}
    while s < target and guard < 600 do
        guard = guard + 1
        local o = self:Options(prof, s, function() return 0 end, function() return nil end, candidates, function(id) return known[id] end)[1]
        if not o then break end
        if known[o.id] ~= true and not unsureSeen[o.id] then
            unsureSeen[o.id] = true
            unsure[#unsure + 1] = { id = o.id, name = o.r.name }
        end
        local crafts = 1
        for _, it in ipairs(o.r.reagents or {}) do need[it[1]] = (need[it[1]] or 0) + it[2] * crafts end
        s = s + crafts * o.points
    end
    local out = {}
    for id, n in pairs(need) do
        local h = have(id) or 0
        if h < n then out[#out + 1] = { id = id, need = n, have = h } end
    end
    table.sort(out, function(a, b) return ItemName(a.id) < ItemName(b.id) end)
    if #unsure > 0 then
        return out, target, false, { recipes = unsure, reaches = s >= target }
    end
    return out, target, s >= target, nil
end

---------------------------------------------------------------------------
-- 9.0 (N073): skill-ups are a chance, not a promise
---------------------------------------------------------------------------
PP.RANGE_Z = 1.28          -- the range covers about eight crafts in ten (one side)

-- The chance a craft gives a point at this skill, and whether it comes from
-- checked colour cut-offs. With the cut-offs (yellow, grey) the game's rule:
-- sure below yellow, then falling to none at grey. Without them, the plan's
-- own rough rule (PP.Points), said to be rough. Pure.
function PP.Chance(r, skill)
    if type(r) ~= "table" or type(skill) ~= "number" then return 0, false end
    local yellow, grey = tonumber(r.yellow), tonumber(r.grey)
    if yellow and grey and grey > yellow then
        if skill >= grey then return 0, true end
        if skill < yellow then return 1, true end
        return (grey - skill) / (grey - yellow), true
    end
    return PP.Points(r, skill), false
end

-- Crafts for k points at chance p each: the fewest (every craft gives one),
-- the expected count and a high count (about eight in ten runs take no
-- more). Pure.
function PP.CraftsRange(k, p)
    k, p = tonumber(k) or 0, tonumber(p) or 0
    if k <= 0 then return 0, 0, 0 end
    if p <= 0 then return nil end
    if p >= 1 then return k, k, k end
    local mean = k / p
    local sd = math.sqrt(k * (1 - p)) / p
    return k, mean, math.ceil(mean + PP.RANGE_Z * sd)
end

-- The materials to the target as a range: { { id, low, high, have } } and
-- whether every chance came from checked cut-offs. Uses the same recipes as
-- PP:ShoppingList (the best at each skill), one point at a time. Pure but
-- for have and recipes; ownership as in PP:ShoppingList.
function PP:ShoppingRange(prof, skill, have, recipes, cap, goal, ownership)
    have = have or Have
    local target = PP.NextMilestone(skill)
    if tonumber(goal) and goal > skill then target = math.min(goal, 300) end
    if not target then return {}, nil, true end
    if type(cap) == "number" then target = math.min(target, cap) end
    if target <= skill then return {}, target, true end
    local candidates = {}
    for id, r in pairs(recipes or Recipes()) do
        if type(r) == "table" and r.profession == prof then candidates[id] = r end
    end
    local per, order, checked = {}, {}, true
    for s = skill, target - 1 do
        local o = self:Options(prof, s, function() return 0 end, function() return nil end, candidates, ownership)[1]
        if not o then break end
        local p, sure = PP.Chance(o.r, s)
        if p <= 0 then break end
        if not sure then checked = false end
        local x = per[o.id]
        if not x then x = { r = o.r, k = 0, mean = 0, var = 0 }; per[o.id] = x; order[#order + 1] = o.id end
        x.k, x.mean, x.var = x.k + 1, x.mean + 1 / p, x.var + (1 - p) / (p * p)
    end
    local low, high = {}, {}
    for _, id in ipairs(order) do
        local x = per[id]
        local lo, hi = x.k, math.ceil(x.mean + PP.RANGE_Z * math.sqrt(x.var))
        for _, it in ipairs(x.r.reagents or {}) do
            low[it[1]] = (low[it[1]] or 0) + it[2] * lo
            high[it[1]] = (high[it[1]] or 0) + it[2] * hi
        end
    end
    local out = {}
    for id, hi in pairs(high) do
        local h = have(id) or 0
        if h < hi then out[#out + 1] = { id = id, low = math.max(0, low[id] - h), high = hi - h, have = h } end
    end
    table.sort(out, function(a, b) return ItemName(a.id) < ItemName(b.id) end)
    return out, target, checked
end

local function ProfName(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if rest == "" then return nil end
    local lower = rest:lower()
    for _, r in pairs(Recipes()) do
        if type(r) == "table" and type(r.profession) == "string" and r.profession:lower():find(lower, 1, true) == 1 then
            return r.profession
        end
    end
    return rest:sub(1, 1):upper() .. rest:sub(2):lower()
end

local function NeedPack()
    if next(Recipes()) then return false end
    E:Print(L["This needs the Professions pack's recipe data."])
    return true
end

E:RegisterSlash("nextcraft", function(rest)
    if NeedPack() then return end
    local prof = ProfName(rest)
    local skill, cap
    if prof then skill, cap = PP:Skill(prof) end
    if not skill then E:Print(L["Type a profession you have: /ag nextcraft tailoring"]); return end
    if cap and skill >= cap then E:Print(L["You're at your training cap. Train the next rank first."]); return end
    local opts = PP:Options(prof, skill)
    if #opts == 0 then E:Print((L["No recipe in the pack gives %s points at %d."]):format(prof, skill)); return end
    E:Print((L["%s at %d: what to make next."]):format(prof, skill))
    for i = 1, math.min(3, #opts) do
        local o = opts[i]
        local bits = { tostring(o.r.name) }
        if o.learned == false then bits[#bits + 1] = L["not known yet?"] end
        if o.can > 0 then bits[#bits + 1] = (L["you can make %d"]):format(o.can) end
        if o.perPoint then bits[#bits + 1] = (L["%s a point"]):format(Money(o.perPoint)) end
        E:Print("  " .. table.concat(bits, ", "))
    end
end, L["what to make next at your profession skill"])

E:RegisterSlash("shoplist", function(rest)
    -- /ag shoplist zone: the zone's shopping list (ZoneShop.lua).
    if E.ZoneShop and E.ZoneShop.Slash(rest) then return end
    if NeedPack() then return end
    local prof = ProfName(rest)
    local skill, cap
    if prof then skill, cap = PP:Skill(prof) end
    if not skill then E:Print(L["Type a profession you have: /ag shoplist tailoring"]); return end
    if cap and skill >= cap then E:Print(L["You're at your training cap. Train the next rank first."]); return end
    local list, target, complete, conditional = PP:ShoppingList(prof, skill, nil, nil, cap)
    if not target then E:Print((L["%s is at the top: nothing to buy."]):format(prof)); return end
    if conditional then
        local names = {}
        for i, r in ipairs(conditional.recipes) do if i <= 3 then names[#names + 1] = tostring(r.name) end end
        if #names > 0 then
            E:Print((L["This list counts on recipes you may not know yet: %s. Learn them first."]):format(table.concat(names, ", ")))
        else
            E:Print(L["This list counts on recipes the game can't tell you know."])
        end
        if not conditional.reaches then E:Print(L["This list stops early: your training cap or the recipes you know run out first."]) end
    elseif not complete then E:Print(L["This list stops early: your training cap or the recipes you know run out first."]) end
    if #list == 0 and not complete and not conditional then return end
    if #list == 0 then
        if conditional then E:Print((L["You hold the materials to take %s to %d, once you know the recipes."]):format(prof, target)); return end
        E:Print((L["You hold everything to take %s to %d."]):format(prof, target)); return
    end
    E:Print((L["To take %s to %d:"]):format(prof, target))
    -- 9.0 (N073): skill-ups are a chance, so each material is a range.
    local range, _, checked = PP:ShoppingRange(prof, skill, nil, nil, cap)
    local rangeOf = {}
    for _, it in ipairs(range) do rangeOf[it.id] = it end
    -- 9.0: where to buy each one (BuyList.lua): a vendor, or the Auction
    -- House with the last price you saw; nothing when it can't be bought.
    local BL, placeOf = E.BuyList, {}
    if BL then
        local entries = {}
        for _, it in ipairs(list) do entries[#entries + 1] = { item = it.id, need = it.need, have = it.have } end
        local ok, buy = pcall(BL.FromCounts, entries, BL.ItemLook(), 200)
        if ok and type(buy) == "table" then
            for _, kind in ipairs({ "vendor", "auction" }) do
                for _, r in ipairs(buy[kind]) do placeOf[r.item] = BL.PlaceText(r) end
            end
        end
    end
    for _, it in ipairs(list) do
        local name = ItemName(it.id)
        local rg = rangeOf[it.id]
        local line
        if rg and rg.high > rg.low then
            line = (L["%s: %d to %d more (you have %d)"]):format(name, rg.low, rg.high, it.have)
        else
            line = (L["%s: %d more (you have %d)"]):format(name, it.need - it.have, it.have)
        end
        local routes = PP:RoutesFor(name)
        if routes[1] then line = line .. " - " .. (L["gather: %s"]):format(tostring(routes[1].title)) end
        if placeOf[it.id] then line = line .. " \194\183 " .. placeOf[it.id] end
        E:Print("  " .. line)
    end
    E:Print("  " .. (checked and L["Skill-ups are a chance: the high count covers about eight runs in ten."]
        or L["Skill-ups are a chance: the high count covers about eight runs in ten. Some recipes have no checked colour cut-offs, so the range is rough."]))
end, L["everything the next recipes take to your next milestone, less what you hold"])

E:RegisterSlash("profession", function(rest)
    if NeedPack() then return end
    local prof = ProfName(rest)
    local skill, cap
    if prof then skill, cap = PP:Skill(prof) end
    if not skill then E:Print(L["Type a profession you have: /ag profession mining"]); return end
    local target = PP.NextMilestone(skill)
    E:Print((L["%s: %d of %d."]):format(prof, skill, cap or skill))
    if cap and skill >= cap - 5 and cap < 300 then E:Print("  " .. (L["Train the next rank: your cap is %d."]):format(cap)) end
    if target then E:Print("  " .. (L["Next milestone: %d (%d to go)."]):format(target, target - skill)) end
    local line = PP:NextLine(prof, skill)
    if line then E:Print("  " .. line) end
    local list = PP:ShoppingList(prof, skill, nil, nil, cap)
    if #list > 0 then E:Print("  " .. (L["%d materials to get: /ag shoplist %s"]):format(#list, prof:lower())) end
end, L["your skill, next milestone and what to make next"])

---------------------------------------------------------------------------
-- Specializations (57) and professions that work together (58)
---------------------------------------------------------------------------

-- The specialization guides' choices for a profession: { { text, level, quest } }.
function PP:Specs(prof)
    local out = {}
    for _, g in pairs(E.GetAllGuides and E:GetAllGuides() or {}) do
        if g.category == "Specializations" and type(g.title) == "string" and g.title:find(prof, 1, true) == 1 then
            for _, c in ipairs(g.choices or {}) do
                for _, o in ipairs(c.options or {}) do
                    local level, quest
                    for _, s in ipairs(g.steps or {}) do
                        if s.choice == o.id and s.action == "ACCEPT" and not quest then
                            quest, level = s.questId, s.minLevel
                        end
                    end
                    out[#out + 1] = { text = o.text, level = level, quest = quest, guide = g }
                end
            end
            break
        end
    end
    return out
end

E:RegisterSlash("specs", function(rest)
    local prof = ProfName(rest)
    if not prof then E:Print(L["Type a profession: /ag specs blacksmithing"]); return end
    local list = PP:Specs(prof)
    if #list == 0 then E:Print((L["No specialization guide for %s (it needs the Professions pack)."]):format(prof)); return end
    E:Print((L["%s specializations (you can only have one):"]):format(prof))
    for _, s in ipairs(list) do
        local q = s.quest and (E.QuestTitle and E:QuestTitle(s.quest)) or nil
        local line = tostring(s.text)
        if s.level then line = line .. " - " .. (L["level %d"]):format(s.level) end
        if q then line = line .. ", " .. (L["starts with %s"]):format(q) end
        E:Print("  " .. line)
    end
    E:Print("  " .. (L["The guide: %s."]):format(tostring(list[1].guide.title)))
end, L["a profession's specializations: what each needs"])

-- Which gathering professions bring the materials a profession's recipes take:
-- { [gatherProf] = count of its materials }. Gathered items are named by the
-- pack's node list (herbs by name, ore by "<metal> Vein" / "<metal> Deposit").
function PP:Pairs(prof)
    local PD = E.ProfData
    local nodes = {}
    for _, n in ipairs(PD and PD.data and PD.data.nodes or {}) do nodes[n] = true end
    local counts = {}
    for _, r in pairs(Recipes()) do
        if type(r) == "table" and r.profession == prof then
            for _, it in ipairs(r.reagents or {}) do
                local name = ItemName(it[1])
                local metal = name:match("^(.-) Ore$") or name:match("^(.-) Bar$")
                local kind
                if metal and (nodes[metal .. " Vein"] or nodes[metal .. " Deposit"]) then kind = "Mining"
                elseif nodes[name] then kind = "Herbalism"
                elseif name:find("Leather", 1, true) or name:find("Hide", 1, true) or name:find("Scale", 1, true) then kind = "Skinning" end
                if kind then counts[kind] = (counts[kind] or 0) + 1 end
            end
        end
    end
    return counts
end

E:RegisterSlash("pairs", function(rest)
    if NeedPack() then return end
    local prof = ProfName(rest)
    if not prof then E:Print(L["Type a profession: /ag pairs leatherworking"]); return end
    local counts = PP:Pairs(prof)
    local order = {}
    for k, n in pairs(counts) do order[#order + 1] = { k = k, n = n } end
    table.sort(order, function(a, b) return a.n > b.n end)
    if #order == 0 then E:Print((L["%s's recipes don't take gathered materials much: pick any partner."]):format(prof)); return end
    local bits = {}
    for _, o in ipairs(order) do bits[#bits + 1] = (L["%s (%d recipe materials)"]):format(L[o.k] or o.k, o.n) end
    E:Print((L["Goes well with %s for %s."]):format(table.concat(bits, ", "), prof))
end, L["which gathering profession brings what a profession takes"])
