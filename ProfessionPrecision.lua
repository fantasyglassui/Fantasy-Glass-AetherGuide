-- AetherGuide/ProfessionPrecision.lua
-- 9.0 work order 20 (profession planning precision). Built on the recipe
-- trees and make-or-buy (Workshop.lua), the recipes CraftQueue.lua finds
-- (your profession windows and the Professions pack), the profession plan
-- (ProfessionPlan.lua), where recipes come from (RecipeSources.lua), the
-- recipe collection (RecipeCollection.lua), the mastery ranks
-- (ProfessionMastery.lua), crafting projects (CraftProjects.lua) and the
-- training prices you've seen (TrainingCost.lua).
--
--   * Other ways to make it (N072): every recipe that makes an item, side by
--     side at your prices, with the substitutes the data documents. One the
--     game hasn't shown you know is listed, never picked. /ag workshop branches <item>.
--   * Can you afford it (N074): the training and materials your plan to the
--     next milestone takes against the gold you hold. /ag workshop afford <profession>.
--   * Rank and skill limits (N075): which next recipes need a rank you
--     haven't trained, and recipe ranks where the data names them.
--     /ag workshop ranks <profession>.
--   * Byproducts (N076): what a craft makes besides its product, when the
--     data documents it, credited on its own line and only for what the plan
--     doesn't use itself. Under /ag makeorbuy.
--   * The order to craft in (N077): a project's crafts, parts first, with
--     materials that need each other and materials with no way to get them
--     flagged. On the project page and /ag workshop sequence.
--   * Where to verify recipes (N079): recipes you don't know yet, confirmed
--     places apart from suggestions nobody confirmed. /ag workshop sources <profession>.
--   * Before you drop a profession (N080): what unlearning it costs you.
--     AetherGuide never unlearns anything. /ag workshop unlearn <profession>.
--   * Ways to get a material, compared (N089): gathering, merchants, the
--     auction house and crafting, each with whether you can use it and how
--     sure it is. /ag workshop matrix <item>.
-- Packs may add to RegisterProfessionData: reagentSubstitutes = { [spell] =
-- { [reagent] = { { id, count } } } }, byproducts = { [product] = { { id,
-- count } } }. Nothing is guessed: no data, no line.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local WS, PD = E.Workshop, E.ProfData
if not (WS and PD and WS.AddCommand) then return end

local PX = {}
E.ProfPrecision = PX

PD.data.reagentSubstitutes = PD.data.reagentSubstitutes or {}
PD.data.byproducts = PD.data.byproducts or {}

local Row, Say = WS.Row, WS.Say
local Plain = E.Plain

local function Count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

---------------------------------------------------------------------------
-- N072 Other ways to make it. Pure.
---------------------------------------------------------------------------
-- options = { { label, r = { [id] = n }, made, valid, why } }: each way to
-- make the item. Returns rows { label, r, made, each (copper an item, nil
-- with a price missing), missing, valid, why }, valid ones first, cheapest
-- first, and the best: the cheapest valid one with every price. A way that
-- isn't valid is never the best, however cheap.
function PX.Branches(options, price)
    local rows = {}
    for _, o in ipairs(options or {}) do
        local total, missing = 0, 0
        for id, n in pairs(o.r or {}) do
            local each = price(id)
            if type(each) == "number" and each > 0 then total = total + each * n else missing = missing + 1 end
        end
        local made = math.max(1, math.floor(tonumber(o.made) or 1))
        rows[#rows + 1] = { label = o.label, r = o.r, made = made, valid = o.valid == true, why = o.why,
            missing = missing, each = missing == 0 and total / made or nil }
    end
    table.sort(rows, function(a, b)
        if a.valid ~= b.valid then return a.valid end
        if (a.each ~= nil) ~= (b.each ~= nil) then return a.each ~= nil end
        if a.each and b.each and a.each ~= b.each then return a.each < b.each end
        return tostring(a.label) < tostring(b.label)
    end)
    local best
    for _, r in ipairs(rows) do if r.valid and r.each then best = r; break end end
    return rows, best
end

-- The ways to make an item from the data: your windows' recipes (known), the
-- pack's recipes that make it (valid only when the game says you know
-- them) and each documented substitute (valid only with its recipe).
-- windows = { [prof] = { [product] = { name, made, r } } }; knows(spell) ->
-- true/false/nil. Pure.
function PX.MakeOptions(id, data, windows, knows)
    local out = {}
    for prof, list in pairs(windows or {}) do
        local r = type(list) == "table" and list[id]
        if type(r) == "table" and type(r.r) == "table" and next(r.r) then
            out[#out + 1] = { label = (L["%s (your recipe)"]):format(L[prof] or prof), r = r.r, made = r.made, valid = true }
        end
    end
    local spells = {}
    for spell, p in pairs(data and data.recipes or {}) do
        if type(p) == "table" and p.makes == id and type(p.reagents) == "table" then spells[#spells + 1] = spell end
    end
    table.sort(spells)
    local mine = #out > 0
    for _, spell in ipairs(spells) do
        local p = data.recipes[spell]
        local r = {}
        for _, v in ipairs(p.reagents) do r[v[1]] = (r[v[1]] or 0) + v[2] end
        local known = knows and knows(spell)
        local valid = known == true
        local why = valid and nil or (known == false and L["you don't know this recipe"] or L["the game hasn't shown that you know it"])
        -- The window's recipe for the same item already stands for a known pack recipe.
        if not (valid and mine) then
            out[#out + 1] = { label = tostring(p.name or ("#" .. spell)), r = r, made = p.made, valid = valid, why = why, spell = spell }
        end
        for reagent, subs in pairs(data.reagentSubstitutes and data.reagentSubstitutes[spell] or {}) do
            if r[reagent] then
                for _, sub in ipairs(type(subs) == "table" and subs or {}) do
                    local alt, n = tonumber(sub[1] or sub.id), tonumber(sub[2] or sub.count)
                    if alt and n and n > 0 then
                        local r2 = {}
                        for k, v in pairs(r) do r2[k] = v end
                        r2[reagent] = nil
                        r2[alt] = (r2[alt] or 0) + n
                        out[#out + 1] = { label = (L["%s, with %s instead of %s"]):format(tostring(p.name or ("#" .. spell)), WS.Name(alt), WS.Name(reagent)),
                            r = r2, made = p.made, valid = valid, why = why, spell = spell, substitute = true }
                    end
                end
            end
        end
    end
    return out
end

local function Knows(spell)
    local A = E.Adaptive
    if not (A and A.KnowsRecipe) then return nil end
    local ok, v = pcall(A.KnowsRecipe, A, spell)
    if ok and (v == true or v == false) then return v end
    return nil
end

local function Windows()
    local CP = E.CraftProfit
    return CP and CP.Recipes and CP:Recipes() or {}
end

function PX:BranchRows(id, rows)
    Row(rows, (L["Ways to make %s:"]):format(WS.Name(id)))
    local list, best = PX.Branches(PX.MakeOptions(id, PD.data, Windows(), Knows), WS.Price)
    if #list == 0 then Row(rows, "  " .. L["No recipe in the data or your profession windows makes it."]); return end
    for _, r in ipairs(list) do
        local parts = {}
        for rid, n in pairs(r.r) do parts[#parts + 1] = ("%d %s"):format(n, WS.Name(rid)) end
        table.sort(parts)
        local text = ("  %s: %s"):format(r.label, table.concat(parts, ", "))
        if r.each then text = text .. " · " .. (L["%s each"]):format(WS.Money(r.each))
        else text = text .. " · " .. (L["%d with no price yet"]):format(r.missing) end
        if not r.valid then text = text .. " · " .. (L["not an option: %s"]):format(r.why or "?") end
        if r == best then text = text .. " · " .. L["cheapest you can use"] end
        Row(rows, text)
    end
    if not best then Row(rows, "  " .. L["None you can use has every price yet."]) end
end

---------------------------------------------------------------------------
-- N074 Can you afford it. Pure.
---------------------------------------------------------------------------
-- t = { money, training = { { what, cost } }, materials = { { id, n, each } } }:
-- a cost or each of nil is unknown. Returns { need (what's known), money,
-- short, training, materials, unknownTraining, unknownPrices, enough }:
-- enough is true when the gold covers everything, false when it doesn't
-- cover even what's known, nil when it covers what's known but some costs
-- are unknown.
function PX.Afford(t)
    t = t or {}
    local out = { money = tonumber(t.money), training = 0, materials = 0, unknownTraining = {}, unknownPrices = {} }
    for _, x in ipairs(t.training or {}) do
        local c = tonumber(x.cost)
        if c then out.training = out.training + c else out.unknownTraining[#out.unknownTraining + 1] = x.what end
    end
    for _, m in ipairs(t.materials or {}) do
        local each = tonumber(m.each)
        if each then out.materials = out.materials + each * (tonumber(m.n) or 0) else out.unknownPrices[#out.unknownPrices + 1] = m.id end
    end
    out.need = out.training + out.materials
    if out.money then
        out.short = math.max(0, out.need - out.money)
        if out.short > 0 then out.enough = false
        elseif #out.unknownTraining == 0 and #out.unknownPrices == 0 then out.enough = true end
    end
    return out
end

function PX.AffordLines(a, name)
    name = name or WS.Name
    local out = {}
    out[#out + 1] = (L["Training: %s. Materials still to buy: %s. You hold %s."]):format(WS.Money(a.training), WS.Money(a.materials),
        a.money and WS.Money(a.money) or L["unknown"])
    if a.enough == true then out[#out + 1] = L["You can afford the plan to your next milestone."]
    elseif a.enough == false then out[#out + 1] = (L["You're short by %s, before the costs nobody has seen."]):format(WS.Money(a.short))
    else out[#out + 1] = L["Your gold covers the costs you've seen; some aren't known yet."] end
    if #a.unknownTraining > 0 then out[#out + 1] = (L["No price seen for: %s."]):format(table.concat(a.unknownTraining, ", ")) end
    if #a.unknownPrices > 0 then
        local names = {}
        for i, id in ipairs(a.unknownPrices) do if i <= 4 then names[#names + 1] = name(id) end end
        if #a.unknownPrices > 4 then names[#names + 1] = (L["and %d more"]):format(#a.unknownPrices - 4) end
        out[#out + 1] = (L["%d materials have no price yet: %s."]):format(#a.unknownPrices, table.concat(names, ", "))
    end
    return out
end

-- The live inputs for a profession: class training at your next training
-- level (the prices your trainer showed), recipe training the data prices
-- for recipes the plan uses and you don't know, the next rank when the plan
-- crosses your cap (its price isn't in the data), and the materials.
function PX:AffordInputs(prof)
    local PP = E.ProfessionPlan
    if not PP then return nil end
    local skill, cap = PP:Skill(prof)
    if not skill then return nil end
    local t = { money = GetMoney and tonumber(Plain(GetMoney())) or nil, training = {}, materials = {} }
    local TC = E.TrainingCost
    local level = UnitLevel and tonumber(Plain(UnitLevel("player"))) or nil
    if TC and TC.Next and level then
        local ok, at, cost = pcall(TC.Next, TC, level)
        if ok and at and at - level <= 2 then t.training[#t.training + 1] = { what = (L["class training at level %d"]):format(at), cost = cost } end
    end
    local list, target, _, conditional = PP:ShoppingList(prof, skill, nil, nil, nil)
    if target and cap and target > cap then t.training[#t.training + 1] = { what = (L["%s rank past %d"]):format(L[prof] or prof, cap) } end
    for _, r in ipairs(conditional and conditional.recipes or {}) do
        local tr = PD.data.recipeTrainers and PD.data.recipeTrainers[r.id]
        if type(tr) == "table" and tr.cost then t.training[#t.training + 1] = { what = tostring(r.name), cost = tr.cost } end
    end
    for _, it in ipairs(list) do t.materials[#t.materials + 1] = { id = it.id, n = it.need - it.have, each = (WS.Price(it.id)) } end
    return t, target
end

---------------------------------------------------------------------------
-- N075 Rank and skill limits. Pure.
---------------------------------------------------------------------------
-- A recipe rank from the data (rank) or its name ("... (Rank 2)",
-- "... - Rank 2"): rank, base name. Pure.
function PX.RecipeRank(r)
    local name = tostring(r and r.name or "")
    local rank = tonumber(r and r.rank)
    local base, n = name:match("^(.-)%s*%(Rank (%d+)%)$")
    if not base then base, n = name:match("^(.-)%s*%-%s*Rank (%d+)$") end
    return rank or tonumber(n), base or name
end

-- recipes = { { spell, name, from, rank } }; tiers = PMX.TIERS. Returns
-- rows { spell, name, from, rank (the profession rank it needs), blocked
-- (your cap is below its skill), recipeRank, base } by skill, and the
-- recipe ranks in order: { { base, steps = { { rank, from, name } } } }.
function PX.RankPlan(recipes, skill, cap, tiers)
    local rows, bases = {}, {}
    for _, r in ipairs(recipes or {}) do
        local from = tonumber(r.from) or 1
        local need
        for _, t in ipairs(tiers or {}) do if from <= t.upto then need = t; break end end
        need = need or (tiers and tiers[#tiers])
        local rr, base = PX.RecipeRank(r)
        local row = { spell = r.spell, name = r.name, from = from, rank = need and need.rank, recipeRank = rr, base = base,
            blocked = type(cap) == "number" and from > cap or false, canNow = type(skill) == "number" and skill >= from }
        rows[#rows + 1] = row
        if rr then
            bases[base] = bases[base] or {}
            table.insert(bases[base], { rank = rr, from = from, name = r.name })
        end
    end
    table.sort(rows, function(a, b) if a.from ~= b.from then return a.from < b.from end return tostring(a.name) < tostring(b.name) end)
    local chains = {}
    for base, steps in pairs(bases) do
        if #steps > 1 then
            table.sort(steps, function(a, b) return a.rank < b.rank end)
            chains[#chains + 1] = { base = base, steps = steps }
        end
    end
    table.sort(chains, function(a, b) return a.base < b.base end)
    return rows, chains
end

---------------------------------------------------------------------------
-- N076 Byproducts. Pure.
---------------------------------------------------------------------------
-- by = { { id, n } } a craft makes besides its product; times: crafts;
-- used = { [id] = n } the plan itself takes; price(id). Returns { items =
-- { { id, n, used, sold, each, credit } }, credit, unknown }: only what the
-- plan doesn't use is worth money (what it uses is already counted, as a
-- material it doesn't have to buy).
function PX.Byproducts(by, times, used, price)
    local out = { items = {}, credit = 0, unknown = 0 }
    for _, b in ipairs(by or {}) do
        local id, n = tonumber(b[1] or b.id), tonumber(b[2] or b.count)
        if id and n and n > 0 then
            local made = n * (tonumber(times) or 1)
            local u = math.min(made, (used or {})[id] or 0)
            local sold = made - u
            local each = price and price(id)
            local it = { id = id, n = made, used = u, sold = sold, each = each }
            if sold > 0 then
                if type(each) == "number" and each > 0 then it.credit = each * sold; out.credit = out.credit + it.credit
                else out.unknown = out.unknown + 1 end
            end
            out.items[#out.items + 1] = it
        end
    end
    return out
end

function PX.ByproductLines(b, name)
    name = name or WS.Name
    local out = {}
    for _, it in ipairs(b.items) do
        local text = (L["Byproduct: %d %s"]):format(it.n, name(it.id))
        if it.used > 0 then text = text .. ", " .. (L["%d used in this plan (not counted again)"]):format(it.used) end
        if it.credit then text = text .. ", " .. (L["%s for the rest at your prices"]):format(WS.Money(it.credit))
        elseif it.sold > 0 then text = text .. ", " .. L["no price seen for the rest"] end
        out[#out + 1] = text .. "."
    end
    if b.credit > 0 then out[#out + 1] = (L["Byproducts are worth about %s on top; the make cost above doesn't count them."]):format(WS.Money(b.credit)) end
    return out
end

-- Wrap make-or-buy's lines (our own table) with the byproduct lines.
if WS.MakeOrBuyLines then
    local base = WS.MakeOrBuyLines
    function WS.MakeOrBuyLines(id, count, mob)
        local lines = base(id, count, mob)
        local by = PD.data.byproducts and PD.data.byproducts[tonumber(id)]
        if mob and type(by) == "table" then
            local times = math.ceil((tonumber(count) or 1) / math.max(1, mob.made or 1))
            for _, l in ipairs(PX.ByproductLines(PX.Byproducts(by, times, {}, WS.Price))) do lines[#lines + 1] = l end
        end
        return lines
    end
end

---------------------------------------------------------------------------
-- N077 The order to craft in. Pure.
---------------------------------------------------------------------------
-- From Workshop trees (WS.Forest): every craft once, with what it waits
-- for, in an order where each craft comes after the crafts it needs (Kahn's
-- order; ties: deepest first, then id). Crafts that need each other across
-- the trees can't be ordered and are flagged as cycles, with the recipes
-- that need themselves (WS.Sum). noSource(id) -> true flags a material to
-- get that has no price and no known source: impossible until one turns
-- up. Returns { order = { { id, times, prof, after = { ids } } }, cycles =
-- { ids }, impossible = { ids } }.
function PX.Schedule(roots, noSource)
    if roots and roots.id then roots = { roots } end
    local crafts, needs, depth, list = {}, {}, {}, {}
    local impossible, flagged = {}, {}
    local function Go(node)
        if node.mode == "make" then
            local c = crafts[node.id]
            if not c then
                c = { id = node.id, times = 0, prof = node.prof, after = {} }
                crafts[node.id] = c
                needs[node.id] = {}
                list[#list + 1] = node.id
            end
            c.times = c.times + (node.times or 0)
            depth[node.id] = math.max(depth[node.id] or 0, node.depth or 0)
            for _, ch in ipairs(node.children or {}) do
                if ch.mode == "make" and ch.id ~= node.id then needs[node.id][ch.id] = true end
                Go(ch)
            end
        elseif node.mode == "buy" and (node.short or 0) > 0 and not node.buyEach and noSource and noSource(node.id) and not flagged[node.id] then
            flagged[node.id] = true
            impossible[#impossible + 1] = node.id
        end
    end
    for _, r in ipairs(roots or {}) do Go(r) end
    local indeg, users = {}, {}
    for _, id in ipairs(list) do
        indeg[id] = 0
        users[id] = users[id] or {}
    end
    for _, id in ipairs(list) do
        for need in pairs(needs[id]) do
            indeg[id] = indeg[id] + 1
            users[need] = users[need] or {}
            table.insert(users[need], id)
            table.insert(crafts[id].after, need)
        end
        table.sort(crafts[id].after)
    end
    local ready = {}
    for _, id in ipairs(list) do if indeg[id] == 0 then ready[#ready + 1] = id end end
    local function Sort()
        table.sort(ready, function(a, b)
            if (depth[a] or 0) ~= (depth[b] or 0) then return (depth[a] or 0) > (depth[b] or 0) end
            return a < b
        end)
    end
    local out = { order = {}, cycles = {}, impossible = impossible }
    Sort()
    while #ready > 0 do
        local id = table.remove(ready, 1)
        out.order[#out.order + 1] = crafts[id]
        for _, u in ipairs(users[id] or {}) do
            indeg[u] = indeg[u] - 1
            if indeg[u] == 0 then ready[#ready + 1] = u end
        end
        Sort()
    end
    local seen = {}
    for _, id in ipairs(list) do if indeg[id] > 0 and not seen[id] then seen[id] = true; out.cycles[#out.cycles + 1] = id end end
    local sum = WS.Sum(roots)
    for _, id in ipairs(sum.cycles or {}) do if not seen[id] then seen[id] = true; out.cycles[#out.cycles + 1] = id end end
    table.sort(out.cycles)
    table.sort(out.impossible)
    return out
end

function PX.ScheduleLines(s, name)
    name = name or WS.Name
    local out = {}
    for i, c in ipairs(s.order) do
        if i > 12 then out[#out + 1] = (L["and %d more"]):format(#s.order - 12); break end
        out[#out + 1] = ("%d. %s"):format(i, (L["make %s (%d times)"]):format(name(c.id), c.times))
    end
    local function Names(ids)
        local t = {}
        for _, id in ipairs(ids) do t[#t + 1] = name(id) end
        return table.concat(t, ", ")
    end
    if #s.cycles > 0 then out[#out + 1] = (L["These need each other, so no order works: %s. Get one of them another way first."]):format(Names(s.cycles)) end
    if #s.impossible > 0 then out[#out + 1] = (L["No way to get these is known yet: %s."]):format(Names(s.impossible)) end
    return out
end

-- A material with no seen price and no source in the data.
function PX.NoSource(id)
    local src = PD.data.sources and PD.data.sources[id]
    if type(src) == "table" and ((src.vendors and #src.vendors > 0) or (src.objects and #src.objects > 0) or (src.drops and #src.drops > 0)) then return false end
    if WS.NodeFor(WS.Name(id), PD.data.nodes) then return false end
    return true
end

function PX:ScheduleFor(p)
    local CPJ = E.CraftProjects
    if not (CPJ and CPJ.PlanOf) then return nil end
    local _, roots = CPJ:PlanOf(p)
    return PX.Schedule(roots, PX.NoSource)
end

---------------------------------------------------------------------------
-- N080 Before you drop a profession. Pure.
---------------------------------------------------------------------------
-- info = { prof, skill, known, fromItems (known recipes taught by a recipe
-- item: bought or found again), spec, projects = { names }, cooldowns,
-- gathering }. Lines; nothing is ever done for you.
function PX.ResetImpact(info)
    info = info or {}
    local prof = L[info.prof or ""] or info.prof or "?"
    local out = {}
    out[#out + 1] = (L["Before you unlearn %s (AetherGuide never unlearns anything for you):"]):format(prof)
    out[#out + 1] = (L["Your skill goes: %d points. Learning it again starts at 1."]):format(tonumber(info.skill) or 0)
    if tonumber(info.known) then
        out[#out + 1] = (L["You lose the %d recipes you know in it."]):format(info.known)
        if (tonumber(info.fromItems) or 0) > 0 then
            out[#out + 1] = (L["%d of them come from recipe items: you'd have to buy or find those again."]):format(info.fromItems)
        end
    else
        out[#out + 1] = L["You lose every recipe you know in it. Open its window once so AetherGuide can count them."]
    end
    if info.spec then out[#out + 1] = (L["Your specialization (%s) goes with it."]):format(tostring(info.spec)) end
    if info.projects and #info.projects > 0 then
        out[#out + 1] = (L["Crafting projects that use it: %s."]):format(table.concat(info.projects, ", "))
    end
    if (tonumber(info.cooldowns) or 0) > 0 then out[#out + 1] = (L["%d crafts with a cooldown are in it."]):format(info.cooldowns) end
    if info.gathering then out[#out + 1] = L["It's a gathering profession: no recipes, but your skill and node levels start over."] end
    out[#out + 1] = L["To unlearn it, open your skills window yourself."]
    return out
end

function PX:ResetInfo(prof)
    local PP, RC, RS = E.ProfessionPlan, E.RecipeCollection, E.RecipeSources
    local info = { prof = prof, gathering = PD.GATHERING and PD.GATHERING[prof] or false }
    info.skill = PP and PP:Skill(prof) or nil
    local rec = RC and RC.Known and RC.Known()[prof]
    if rec and not rec.partial and RC.All then
        local known, items = 0, 0
        for _, r in ipairs(RC.All(PD.data, prof)) do
            if RC.IsKnown(rec, r) then
                known = known + 1
                if RS and RS.ItemsFor and #RS.ItemsFor(PD.data, r.spell, r.item) > 0 then items = items + 1 end
            end
        end
        info.known, info.fromItems = known, items
    end
    if PP and PP.Specs and E.IsQuestDone then
        for _, sp in ipairs(PP:Specs(prof)) do
            if sp.quest and E:IsQuestDone(sp.quest) then info.spec = sp.text end
        end
    end
    local CPJ = E.CraftProjects
    if CPJ and CPJ.Store then
        info.projects = {}
        for _, p in ipairs(CPJ.Store().list or {}) do
            if not p.done then
                for _, it in ipairs(p.items or {}) do
                    local r = WS.Recipe(it.id)
                    if r and r.prof == prof then info.projects[#info.projects + 1] = p.name; break end
                end
            end
        end
    end
    local n = 0
    for _, c in pairs(PD.data.cooldownItems or {}) do if type(c) == "table" and c.profession == prof then n = n + 1 end end
    info.cooldowns = n
    return info
end

---------------------------------------------------------------------------
-- N089 Ways to get a material, compared. Pure.
---------------------------------------------------------------------------
-- info = { gather = { nodes, can, why, notes (your gathering samples) },
-- vendor = { price, where, side }, auction = { price, age }, make = { mob,
-- known }, drop = { text } }. Rows { kind, eligible (true / false / nil when
-- unknown), why, evidence ("seen", "documented", "your notes",
-- "unconfirmed"), cost } in a fixed order: gather, vendor, auction, make, drop.
PX.EVIDENCE = { seen = L["seen by you"], documented = L["documented"], notes = L["your notes"], unconfirmed = L["not confirmed"] }
function PX.Matrix(info)
    info = info or {}
    local out = {}
    local g = info.gather
    if g and g.nodes and #g.nodes > 0 then
        out[#out + 1] = { kind = "gather", text = table.concat(g.nodes, ", "), eligible = g.can, why = g.why,
            evidence = (tonumber(g.notes) or 0) > 0 and "notes" or "documented" }
    end
    local v = info.vendor
    if v and (v.price or v.where) then
        local mine = not v.side or v.side == "Both" or v.side == info.faction
        out[#out + 1] = { kind = "vendor", text = v.where or "", eligible = mine, why = not mine and (L["%s only"]):format(L[v.side] or v.side) or nil,
            evidence = v.price and "seen" or "documented", cost = v.price }
    end
    local a = info.auction
    if a and a.price then
        out[#out + 1] = { kind = "auction", text = "", eligible = true, evidence = "seen", cost = a.price, age = a.age }
    end
    local m = info.make
    if m and m.mob then
        local why
        if m.known == false then why = L["recipe not confirmed"] end
        local eligible
        if m.known == true then eligible = true elseif m.known == false then eligible = false end
        out[#out + 1] = { kind = "make", text = m.mob.prof and (L[m.mob.prof] or m.mob.prof) or "", eligible = eligible,
            why = why, evidence = m.known == true and "seen" or "unconfirmed", cost = m.mob.make }
    end
    local d = info.drop
    if d and d.text then out[#out + 1] = { kind = "drop", text = d.text, eligible = nil, evidence = "documented" } end
    return out
end

PX.KIND_TEXT = { gather = L["Gather"], vendor = L["Merchant"], auction = L["Auction house"], make = L["Craft"], drop = L["Monster drops"] }

function PX.MatrixLines(rows)
    local out = {}
    for _, r in ipairs(rows) do
        local can = r.eligible == true and L["you can"] or (r.eligible == false and L["you can't yet"] or L["can't tell"])
        local text = ("%s: %s"):format(PX.KIND_TEXT[r.kind] or r.kind, can)
        if r.why then text = text .. " (" .. r.why .. ")" end
        if r.text and r.text ~= "" then text = text .. " · " .. r.text end
        if r.cost then text = text .. " · " .. (L["%s each"]):format(WS.Money(r.cost)) end
        text = text .. " · " .. (PX.EVIDENCE[r.evidence] or r.evidence or "?")
        out[#out + 1] = text
    end
    return out
end

function PX:MatrixInfo(id)
    local data = PD.data
    local info = { faction = UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil }
    local GS, GI = E.GatheringSupply, E.GatheringIntel
    if GS and GS.Nodes then
        local nodes = GS.Nodes(id)
        if #nodes > 0 then
            local can, why = false, nil
            local notes = 0
            for _, n in ipairs(nodes) do
                local yes, w = GI.CanGather(n, GI.MySkills(), GI.NodeSkills(), (E.Resources and E.Resources:NodeNames()) or {})
                if yes then can = true else why = why or w end
                for _, m in pairs(GI.Store()) do
                    local rec = type(m) == "table" and m.nodes and m.nodes[n]
                    if rec then notes = notes + (rec.looted or 0) end
                end
            end
            info.gather = { nodes = nodes, can = can, why = not can and why or nil, notes = notes }
        end
    end
    local src = data.sources and data.sources[id]
    local where, side
    for _, nid in ipairs(type(src) == "table" and src.vendors or {}) do
        local n = data.npcs and data.npcs[nid]
        if n then where, side = ("%s (%s)"):format(n.name, n.zone or "?"), n.side; if side == "Both" or side == info.faction then break end end
    end
    local VS = E.VendorStock
    local vp = VS and VS.Price and select(2, pcall(VS.Price, VS, id)) or nil
    if type(vp) ~= "number" then vp = nil end
    if where or vp then info.vendor = { price = vp, where = where, side = side } end
    local AP = E.AuctionPrices
    if AP and AP.Price then
        local ok, p, age = pcall(AP.Price, AP, id)
        if ok and p then info.auction = { price = p, age = age } end
    end
    local mob = WS.MakeOrBuy(id)
    if mob then info.make = { mob = mob, known = mob.confirmed } end
    if type(src) == "table" and src.drops and #src.drops > 0 then info.drop = { text = table.concat(src.drops, ", ") } end
    return info
end

---------------------------------------------------------------------------
-- Pages and words
---------------------------------------------------------------------------
local function ProfOf(arg)
    local PMX = E.ProfMastery
    return PMX and PMX.ProfFrom and PMX.ProfFrom(arg) or nil
end

local function NeedProf(rows, word)
    Row(rows, (L["Type a profession you have: /ag workshop %s tailoring"]):format(word))
end

function PX:AffordRows(arg, rows)
    local prof = ProfOf(arg)
    if not prof then return NeedProf(rows, "afford") end
    local t, target = PX:AffordInputs(prof)
    if not t then return NeedProf(rows, "afford") end
    Row(rows, target and (L["%s to %d: can you afford it?"]):format(L[prof] or prof, target) or (L["%s: can you afford it?"]):format(L[prof] or prof))
    for _, line in ipairs(PX.AffordLines(PX.Afford(t))) do Row(rows, "  " .. line) end
end

function PX:RankRows(arg, rows)
    local prof = ProfOf(arg)
    local PP, PMX = E.ProfessionPlan, E.ProfMastery
    if not (prof and PP and PMX) then return NeedProf(rows, "ranks") end
    local skill, cap = PP:Skill(prof)
    local list = {}
    for spell, r in pairs(PD.data.recipes or {}) do
        if type(r) == "table" and r.profession == prof and (not skill or (tonumber(r.to) or 0) > skill) then
            list[#list + 1] = { spell = spell, name = r.name, from = r.from, rank = r.rank }
        end
    end
    local rowsP, chains = PX.RankPlan(list, skill, cap, PMX.TIERS)
    Row(rows, (L["%s: what your rank allows next (cap %s):"]):format(L[prof] or prof, cap and tostring(cap) or L["unknown"]))
    local shown = 0
    for _, r in ipairs(rowsP) do
        if shown >= 10 then break end
        if r.blocked or not r.canNow then
            shown = shown + 1
            local text = ("  %s (%d)"):format(tostring(r.name), r.from)
            if r.blocked then text = text .. ": " .. (L["needs %s first (your cap is %d)"]):format(L[r.rank] or r.rank, cap)
            else text = text .. ": " .. (L["at skill %d"]):format(r.from) end
            Row(rows, text)
        end
    end
    if shown == 0 then Row(rows, "  " .. L["Every recipe in the data at your skill is open to you."]) end
    for _, c in ipairs(chains) do
        local parts = {}
        for _, st in ipairs(c.steps) do parts[#parts + 1] = (L["rank %d at %d"]):format(st.rank, st.from) end
        Row(rows, ("  %s: %s"):format(c.base, table.concat(parts, ", ")))
    end
    Row(rows, "  " .. L["Ranks and skills come from the Professions pack's data; your window shows what you know."])
end

function PX:SourceRows(arg, rows)
    local prof = ProfOf(arg)
    local RC, RS = E.RecipeCollection, E.RecipeSources
    if not (prof and RC and RS) then return NeedProf(rows, "sources") end
    local rec = RC.Known and RC.Known()[prof]
    local want = {}
    for _, r in ipairs(RC.All(PD.data, prof)) do
        if not RC.IsKnown(rec, r) then want[#want + 1] = r end
    end
    local stock = type(AetherGuideDB) == "table" and type(AetherGuideDB.profStock) == "table" and AetherGuideDB.profStock or {}
    local q = RS.Verify(PD.data, want, UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil,
        function(npc, rid) return stock[npc .. ":" .. rid] ~= nil end)
    Row(rows, (L["%s recipes you don't know: where to get them"]):format(L[prof] or prof))
    Row(rows, (L["Confirmed (%d):"]):format(#q.confirmed))
    for i, c in ipairs(q.confirmed) do
        if i > 10 then Row(rows, "    " .. (L["and %d more"]):format(#q.confirmed - 10)); break end
        Row(rows, ("    %s: %s%s"):format(tostring(c.name), c.src.text, c.seen and (" · " .. L["seen by you"]) or ""))
    end
    Row(rows, (L["To verify (%d): nobody has confirmed these"]):format(#q.unverified))
    for i, c in ipairs(q.unverified) do
        if i > 10 then Row(rows, "    " .. (L["and %d more"]):format(#q.unverified - 10)); break end
        Row(rows, ("    %s: %s"):format(tostring(c.name), c.src.text))
    end
    if #q.none > 0 then Row(rows, (L["%d recipes have no confirmed place at all."]):format(#q.none)) end
end

function PX:UnlearnRows(arg, rows)
    local prof = ProfOf(arg)
    if not prof then return NeedProf(rows, "unlearn") end
    local lines = PX.ResetImpact(PX:ResetInfo(prof))
    for i, line in ipairs(lines) do Row(rows, i == 1 and line or ("  " .. line)) end
end

function PX:OrderRows(rows)
    local CPJ = E.CraftProjects
    local p = CPJ and CPJ:Current()
    if not p then Row(rows, L["No crafting projects. Start one: /ag project new <name>, then /ag project add <item> [count]."]); return end
    Row(rows, (L["The order to craft %s in:"]):format(p.name))
    local s = PX:ScheduleFor(p)
    local lines = s and PX.ScheduleLines(s) or {}
    if #lines == 0 then Row(rows, "  " .. L["Nothing left to craft."]) end
    for _, line in ipairs(lines) do Row(rows, "  " .. line) end
end

local function Back(rows) Row(rows, L["‹ Profession workshop"], function() WS:Open("workshop") end) end
local function Show(page, build)
    local PMX = E.ProfMastery
    if PMX and PMX.Show then return PMX.Show(page, build) end
    local rows = {}
    build(rows)
    for i, r in ipairs(rows) do if i == 1 then Say(r.text) else AetherGuide.Out("  " .. tostring(r.text)) end end
end

WS:AddPage("afford", function(arg, rows) Back(rows); PX:AffordRows(arg, rows) end)
WS:AddPage("ranks", function(arg, rows) Back(rows); PX:RankRows(arg, rows) end)
WS:AddPage("rsources", function(arg, rows) Back(rows); PX:SourceRows(arg, rows) end)
WS:AddPage("unlearn", function(arg, rows) Back(rows); PX:UnlearnRows(arg, rows) end)
WS:AddPage("sequence", function(_, rows) Back(rows); PX:OrderRows(rows) end)
WS:AddPage("branches", function(arg, rows) Back(rows); local id = tonumber(arg); if id then PX:BranchRows(id, rows) end end)
WS:AddPage("matrix", function(arg, rows)
    Back(rows)
    local id = tonumber(arg)
    if not id then return end
    Row(rows, (L["Ways to get %s, compared:"]):format(WS.Name(id)))
    local list = PX.MatrixLines(PX.Matrix(PX:MatrixInfo(id)))
    if #list == 0 then Row(rows, "  " .. L["Nothing in the data or your prices yet."]) end
    for _, line in ipairs(list) do Row(rows, "  " .. line) end
end)

WS:AddCommand("afford", function(arg) Show("afford:" .. arg, function(rows) PX:AffordRows(arg, rows) end) end,
    L["training and materials to your next milestone against your gold: afford <profession>"])
WS:AddCommand("ranks", function(arg) Show("ranks:" .. arg, function(rows) PX:RankRows(arg, rows) end) end,
    L["recipes your rank doesn't allow yet, and recipe ranks: ranks <profession>"])
WS:AddCommand("sources", function(arg) Show("rsources:" .. arg, function(rows) PX:SourceRows(arg, rows) end) end,
    L["where to get recipes you don't know, confirmed apart from unverified: sources <profession>"])
WS:AddCommand("unlearn", function(arg) Show("unlearn:" .. arg, function(rows) PX:UnlearnRows(arg, rows) end) end,
    L["what unlearning a profession would cost you (it changes nothing): unlearn <profession>"])
WS:AddCommand("sequence", function() Show("sequence:", function(rows) PX:OrderRows(rows) end) end,
    L["the order to craft your current project in, with what can't be made"])
WS:AddCommand("branches", function(arg)
    local id = WS.ParseItem(arg)
    if not id then return Say(L["Type /ag workshop branches and an item (shift-click it)."]) end
    Show("branches:" .. id, function(rows) PX:BranchRows(id, rows) end)
end, L["every recipe that makes an item, with documented substitutes: branches <item>"])
WS:AddCommand("matrix", function(arg)
    local id = WS.ParseItem(arg)
    if not id then return Say(L["Type /ag workshop matrix and a material (shift-click it)."]) end
    Show("matrix:" .. id, function(rows)
        Row(rows, (L["Ways to get %s, compared:"]):format(WS.Name(id)))
        for _, line in ipairs(PX.MatrixLines(PX.Matrix(PX:MatrixInfo(id)))) do Row(rows, line) end
    end)
end, L["gathering, merchants, the auction house and crafting side by side, with whether you can use each: matrix <item>"])

-- The project page shows its crafting order.
local CPJ = E.CraftProjects
if CPJ and CPJ.Lines then
    local base = CPJ.Lines
    function CPJ:Lines(p)
        local lines, prog, sum = base(self, p)
        local ok, s = pcall(PX.ScheduleFor, PX, p)
        if ok and s and (#s.order > 1 or #s.cycles > 0 or #s.impossible > 0) then
            local o = PX.ScheduleLines(s)
            if #s.order > 1 then
                local names = {}
                for i, c in ipairs(s.order) do if i <= 4 then names[#names + 1] = WS.Name(c.id) end end
                lines[#lines + 1] = (L["Craft in this order: %s%s."]):format(table.concat(names, ", "), #s.order > 4 and ", ..." or "")
            end
            for i = 1, #o do if o[i]:find("^%d+%.") == nil then lines[#lines + 1] = o[i] end end
        end
        return lines, prog, sum
    end
end
