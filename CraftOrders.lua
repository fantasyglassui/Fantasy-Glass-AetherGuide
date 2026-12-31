-- AetherGuide/CraftOrders.lua
-- 8.1 Mastery, phase 07 (professions), fourth part: crafting for others and
-- planning big crafting jobs. Built on the workshop's trees (Workshop.lua),
-- crafting projects (CraftProjects.lua), the profession plan
-- (ProfessionPlan.lua) and your other characters' bags (ProfessionAlts.lua).
--
--   * Crafting orders (8070): requests you type in yourself ("Mira wants two
--     Silk Bags"), kept on this character (at most CO.MAX). They're listed
--     oldest first, the same item from several people is batched, and those
--     you can hand over from your bags now are marked. Materials are planned
--     together (orders whose customer brings the materials are kept apart),
--     and "project" turns the open orders into a crafting project so its
--     reservations and progress work as for any project.
--       /ag workshop orders
--       /ag workshop orders add <who> <item> [count]
--       /ag workshop orders note <n> <text>, mats <n> (they bring materials)
--       /ag workshop orders done <n>, drop <n>, project
--   * Production plan (8065): a crafting project as steps in order: mail
--     from your other characters, then what to buy or gather (with where it
--     comes from), then each craft (parts first) with how many times, the
--     recipes still to learn and the skill it should give you. Skill-ups are
--     estimated from the Professions pack's recipe ranges and labelled so.
--       /ag workshop produce [project number]
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local WS, PD, PMX = E.Workshop, E.ProfData, E.ProfMastery
if not (WS and PD and PMX) then return end

local CO = {}
E.CraftOrders = CO

CO.MAX = 40            -- orders kept (open and done)
CO.NOTE = 60           -- characters in a note
CO.WHO = 24            -- characters in a name

local Row, Say = WS.Row, WS.Say

local function Store()
    if type(AetherGuideCharDB) ~= "table" then return { list = {} } end
    local s = AetherGuideCharDB.craftOrders
    if type(s) ~= "table" then s = { list = {} }; AetherGuideCharDB.craftOrders = s end
    if type(s.list) ~= "table" then s.list = {} end
    return s
end
CO.Store = Store

local function Changed() E:FireEvent("CRAFT_ORDERS_CHANGED") end

---------------------------------------------------------------------------
-- Changing orders (pure on the store passed in)
---------------------------------------------------------------------------

local function Clean(text, max)
    text = tostring(text or ""):gsub("|", ""):gsub("[%c]", " "):match("^%s*(.-)%s*$")
    return text:sub(1, max)
end

function CO.Add(store, who, id, count, now)
    who, id, count = Clean(who, CO.WHO), tonumber(id), tonumber(count) or 1
    if who == "" or not id then return nil, L["Type who it's for and the item: /ag workshop orders add Mira Silk Bag 2"] end
    if count < 1 or count > 1000 then return nil, L["Type how many, up to 1000."] end
    if #store.list >= CO.MAX then
        -- A migrated book can exceed the normal limit. Do not discard an
        -- open order or its associated material records to admit another.
        local needed=#store.list-CO.MAX+1
        local discard={}
        for i,o in ipairs(store.list) do
            if (o.done==true or type(o.done)=="number") and not (o.supplied or o.locked or o.reservations or o.unresolved) then
                discard[#discard+1]=i
                if #discard==needed then break end
            end
        end
        if #discard<needed then return nil,(L["You have %d open orders. Finish one first."]):format(#store.list-#discard) end
        for i=#discard,1,-1 do table.remove(store.list,discard[i]) end
    end
    local o = { who = who, id = id, count = math.floor(count), added = now }
    store.list[#store.list + 1] = o
    return o
end

-- The n-th order as listed (CO.Sorted). Pure.
function CO.Get(store, n)
    return CO.Sorted(store)[tonumber(n) or 0]
end

-- Open orders first, oldest first; then finished ones. Pure.
function CO.Sorted(store)
    local out = {}
    for _, o in ipairs(store.list or {}) do if type(o) == "table" then out[#out + 1] = o end end
    table.sort(out, function(a, b)
        if (a.done ~= nil) ~= (b.done ~= nil) then return a.done == nil end
        if (a.added or 0) ~= (b.added or 0) then return (a.added or 0) < (b.added or 0) end
        return tostring(a.who) < tostring(b.who)
    end)
    return out
end

function CO.Remove(store, o)
    for i, x in ipairs(store.list) do if x == o then table.remove(store.list, i); return true end end
    return false
end

---------------------------------------------------------------------------
-- Organizing (pure but for have)
---------------------------------------------------------------------------

-- { open = { o }, batches = { { id, count, orders } } (items more than one
-- order wants, the most first), ready = { [o] = true } (you hold enough to
-- hand it over, oldest orders served first) }.
function CO.Organize(store, have)
    local out = { open = {}, batches = {}, ready = {} }
    local at = {}
    local left = {}
    for _, o in ipairs(CO.Sorted(store)) do
        if not o.done then
            out.open[#out.open + 1] = o
            local b = at[o.id]
            if not b then b = { id = o.id, count = 0, orders = {} }; at[o.id] = b; out.batches[#out.batches + 1] = b end
            b.count = b.count + o.count
            b.orders[#b.orders + 1] = o
            if left[o.id] == nil then left[o.id] = math.max(math.floor(tonumber(have(o.id)) or 0), 0) end
            if left[o.id] >= o.count then out.ready[o] = true; left[o.id] = left[o.id] - o.count end
        end
    end
    local multi = {}
    for _, b in ipairs(out.batches) do if #b.orders > 1 then multi[#multi + 1] = b end end
    table.sort(multi, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.id < b.id end)
    out.batches = multi
    return out
end

-- The materials of the open orders: { own = Workshop sum (you supply them),
-- theirs = Workshop sum (the customer brings them) }. Orders in a project
-- are planned there instead. Pure but for deps.
function CO.Plan(store, deps)
    local own, theirs = {}, {}
    for _, o in ipairs(CO.Sorted(store)) do
        if not o.done and not o.project then
            local list = o.mats and theirs or own
            list[#list + 1] = { id = o.id, count = o.count }
        end
    end
    local d = {}
    for k, v in pairs(deps or {}) do d[k] = v end
    local ownSum = WS.Sum(WS.Forest(own, d))
    -- What the customer brings isn't taken from your bags.
    d.have = function() return 0 end
    local theirSum = WS.Sum(WS.Forest(theirs, d))
    return { own = ownSum, theirs = theirSum, ownCount = #own, theirCount = #theirs }
end

-- What the open orders need from your bags: { [id] = n } (for planning
-- across your characters). Pure but for deps.
function CO.NeedsOf(store, deps)
    local plan = CO.Plan(store, deps)
    local out = {}
    for _, b in ipairs(plan.own.buy) do out[b.id] = (out[b.id] or 0) + b.count end
    for id, n in pairs(plan.own.stock) do out[id] = (out[id] or 0) + n end
    return out
end

function CO:Needs() return CO.NeedsOf(Store()) end

function CO.OrderText(o, n, ready)
    local text = (L["%d. %s: %d %s"]):format(n, o.who, o.count, WS.Name(o.id))
    local bits = {}
    if o.done then bits[#bits + 1] = L["handed over"]
    elseif ready then bits[#bits + 1] = L["ready to hand over"] end
    if o.mats then bits[#bits + 1] = L["they bring the materials"] end
    if o.project then bits[#bits + 1] = (L["in project %s"]):format(o.project) end
    if #bits > 0 then text = text .. " (" .. table.concat(bits, ", ") .. ")" end
    if o.note and o.note ~= "" then text = text .. " - " .. o.note end
    return text
end

local function SumText(sum, head)
    local bits = {}
    for _, b in ipairs(sum.buy) do bits[#bits + 1] = ("%d %s"):format(b.count, WS.Name(b.id)) end
    if #bits == 0 then return nil end
    local t = head:format(table.concat(bits, ", "))
    if sum.cost > 0 then t = t .. (L[" (about %s at your prices)"]):format(WS.Money(sum.cost)) end
    return t
end

function CO:OrderRows(rows)
    local store = Store()
    local org = CO.Organize(store, WS.Have)
    local sorted = CO.Sorted(store)
    if #sorted == 0 then
        Row(rows, L["No crafting orders. Add one: /ag workshop orders add <who> <item> [count]"])
        return
    end
    Row(rows, (L["Crafting orders: %d open"]):format(#org.open))
    for i, o in ipairs(sorted) do
        local n = i
        Row(rows, "  " .. CO.OrderText(o, n, org.ready[o]), function() WS:Open("tree:" .. o.id .. ":" .. o.count) end,
            L["Click for its recipe tree."])
    end
    for _, b in ipairs(org.batches) do
        Row(rows, (L["Make together: %d %s for %d orders."]):format(b.count, WS.Name(b.id), #b.orders))
    end
    if #org.open > 0 then
        local plan = CO.Plan(store)
        local t = SumText(plan.own, L["Still to get for your orders: %s"])
        if t then Row(rows, t .. ".") end
        t = SumText(plan.theirs, L["Ask your customers for: %s"])
        if t then Row(rows, t .. ".") end
        for _, c in ipairs(plan.own.crafts) do
            if not WS.Known(c.id) then Row(rows, "  " .. WS.UnconfirmedText(c.id)); break end
        end
        Row(rows, L["Turn the open orders into a crafting project: /ag workshop orders project"], function()
            WS:Command("orders project"); WS:Open("orders")
        end)
    end
end

-- Put every open order not yet in a project into a new project, "Orders".
function CO:ToProject()
    local CPJ = E.CraftProjects
    if not (CPJ and CPJ.Store and CPJ.New and CPJ.AddItem) then return nil, L["Crafting projects aren't available."] end
    local store = Store()
    local open = {}
    for _, o in ipairs(CO.Sorted(store)) do if not o.done and not o.project then open[#open + 1] = o end end
    if #open == 0 then return nil, L["Every open order is in a project already."] end
    local p, why = CPJ.New(CPJ.Store(), L["Orders"], E.Now())
    if not p then return nil, why end
    for _, o in ipairs(open) do
        if CPJ.AddItem(p, o.id, o.count) then o.project = p.name end
    end
    if CPJ.Changed then CPJ.Changed() end
    Changed()
    return p, (L["Project %s made from %d orders: /ag project"]):format(p.name, #open)
end

local function OrdersCommand(arg)
    local word, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local store = Store()
    if word == "add" then
        local who, what = rest:match("^(%S+)%s+(.+)$")
        if not who then return Say(L["Type who it's for and the item: /ag workshop orders add Mira Silk Bag 2"]) end
        local id, count = WS.ParseItem(what)
        if not id then return Say((L["No item called \"%s\" is known. Shift-click it or type its exact name."]):format(what)) end
        local o, why = CO.Add(store, who, id, count, E.Now())
        if not o then return Say(why) end
        Changed()
        return Say((L["Order added: %s wants %d %s."]):format(o.who, o.count, WS.Name(o.id)))
    elseif word == "done" or word == "drop" or word == "mats" or word == "note" then
        local n, text = rest:match("^(%d+)%s*(.-)$")
        local o = n and CO.Get(store, n)
        if not o then return Say(L["No order with that number: /ag workshop orders lists them."]) end
        if word == "done" then o.done = E.Now(); Say((L["Order %d marked handed over."]):format(tonumber(n)))
        elseif word == "drop" then CO.Remove(store, o); Say((L["Order %d removed."]):format(tonumber(n)))
        elseif word == "mats" then o.mats = not o.mats or nil
            Say(o.mats and L["They bring the materials for that order."] or L["You supply the materials for that order."])
        else o.note = Clean(text, CO.NOTE); Say(L["Note saved."]) end
        Changed()
        return
    elseif word == "project" then
        local _, msg = CO:ToProject()
        return Say(msg)
    elseif word == "clear" then
        local keep = {}
        for _, o in ipairs(store.list) do if not o.done then keep[#keep + 1] = o end end
        store.list = keep
        Changed()
        return Say(L["Handed-over orders cleared."])
    end
    PMX.Show("orders", function(rows) CO:OrderRows(rows) end)
end

---------------------------------------------------------------------------
-- Production plan (8065). Pure on its inputs.
---------------------------------------------------------------------------

-- Skill from making `times` of a recipe, starting at skill: the skill after
-- and the points. Pure (ProfessionPlan's points: 1 early in the range, a
-- half later, none once grey).
function CO.SkillFrom(r, skill, times)
    local PP = E.ProfessionPlan
    if not (PP and PP.Points and r and skill) then return skill, 0 end
    local s = skill
    for _ = 1, math.min(times or 0, 1000) do
        local p = PP.Points(r, math.floor(s))
        if p <= 0 then break end
        s = s + p
    end
    return s, s - skill
end

-- The steps for a project's plan: { steps = { { kind, text } }, skill =
-- { [prof] = { from, to } } }. info = { name(id), recipeFor(item) -> pack
-- recipe, skill(prof), holders(id) -> { {name, n} }, source(id), known(id) }.
function CO.Production(sum, info)
    local name = info.name or WS.Name
    local out = { steps = {}, skill = {}, order = {} }
    local function Step(kind, text) out.steps[#out.steps + 1] = { kind = kind, text = text } end
    -- Mail first: what your other characters hold of what you'd get.
    local stillBuy = {}
    for _, b in ipairs(sum.buy or {}) do
        local left = b.count
        for _, h in ipairs(info.holders and info.holders(b.id) or {}) do
            if left <= 0 then break end
            local n = math.min(left, h.n)
            Step("mail", (L["Mail %d %s from %s."]):format(n, name(b.id), h.name))
            left = left - n
        end
        if left > 0 then stillBuy[#stillBuy + 1] = { id = b.id, count = left, each = b.each } end
    end
    for _, b in ipairs(stillBuy) do
        local text = (L["Get %d %s"]):format(b.count, name(b.id))
        local src = info.source and info.source(b.id)
        if b.each then text = text .. ", " .. (L["about %s each"]):format(WS.Money(b.each)) end
        if src then text = text .. ": " .. src end
        Step("get", text .. ".")
    end
    -- Crafts, parts first, each with the skill it should give.
    local skills = {}
    for _, c in ipairs(sum.crafts or {}) do
        local r = info.recipeFor and info.recipeFor(c.id)
        local prof = c.prof or (r and r.profession)
        local text = (L["Make %s x%d"]):format(name(c.id), c.times)
        if prof then text = text .. " (" .. (L[prof] or prof) .. ")" end
        if info.known and info.known(c.id) == false then text = text .. " - " .. L["learn the recipe first"] end
        if r and prof then
            if skills[prof] == nil then skills[prof] = info.skill and info.skill(prof) or false end
            local from = skills[prof]
            if from then
                local to, gained = CO.SkillFrom(r, from, c.times)
                if gained > 0 then
                    text = text .. ": " .. (L["about %d skill"]):format(math.floor(gained + 0.5))
                    if not out.skill[prof] then out.skill[prof] = { from = from }; out.order[#out.order + 1] = prof end
                    out.skill[prof].to = to
                end
                skills[prof] = to
            end
        end
        Step("make", text .. ".")
    end
    return out
end

local function RecipeFor(item)
    for _, r in pairs(PD.data.recipes or {}) do
        if type(r) == "table" and r.makes == item then return r end
    end
    return nil
end

function CO:ProduceRows(arg, rows)
    local CPJ = E.CraftProjects
    if not (CPJ and CPJ.Store and CPJ.PlanOf) then Row(rows, L["Crafting projects aren't available."]); return end
    local n = tonumber(tostring(arg or ""):match("%d+"))
    local p
    if n then p = CPJ.Store().list[n] else p = CPJ:Current() end
    if not p then Row(rows, L["No crafting project to plan. Start one: /ag project new <name>"]); return end
    local prog, _, sum = CPJ:PlanOf(p)
    Row(rows, (L["Production plan for %s"]):format(p.name))
    if prog.done then Row(rows, L["Everything is made."]); return end
    PD:Ensure()
    local PA = E.ProfAlts
    local me
    if PA and PA.Me then me = select(2, PA:Me()) end
    local chars = type(AetherGuideDB) == "table" and AetherGuideDB.profChars or {}
    local plan = CO.Production(sum, {
        recipeFor = RecipeFor,
        skill = function(prof) return (PMX.Skill(prof)) end,
        holders = function(id) return PA and PA.Holders and PA.Holders(chars or {}, me, id) or {} end,
        source = function(id) return PD:Source(id) end,
        known = function(id) return WS.Known(id) end,
    })
    for i, s in ipairs(plan.steps) do Row(rows, ("%d. %s"):format(i, s.text)) end
    for _, prof in ipairs(plan.order) do
        local sk = plan.skill[prof]
        local label = E.ConfidenceLabel and E:ConfidenceLabel(0.4) or ""
        Row(rows, (L["%s: from %d to about %d (%s, from the recipes' skill ranges)."]):format(L[prof] or prof, sk.from,
            math.floor(sk.to + 0.5), label))
    end
    if #plan.steps == 0 then Row(rows, L["Nothing to get or make: you hold it all."]) end
end

---------------------------------------------------------------------------
-- Pages and words
---------------------------------------------------------------------------
local function Back(rows) Row(rows, L["‹ Profession workshop"], function() WS:Open("workshop") end) end

WS:AddPage("orders", function(_, rows) Back(rows); CO:OrderRows(rows) end)
WS:AddPage("produce", function(arg, rows) Back(rows); CO:ProduceRows(arg, rows) end)
WS:AddHomeRows(function(rows, open)
    local n = 0
    for _, o in ipairs(Store().list) do if not o.done then n = n + 1 end end
    Row(rows, (L["Crafting orders (%d open)"]):format(n), function() open("orders") end)
    Row(rows, L["Production plan for your crafting project"], function() open("produce:") end)
end)

WS:AddCommand("orders", OrdersCommand,
    L["crafting requests you type in: orders, orders add <who> <item> [count], done/drop/mats/note <n>, project, clear"])
WS:AddCommand("produce", function(arg)
    PMX.Show("produce:" .. arg, function(rows) CO:ProduceRows(arg, rows) end)
end, L["your crafting project as steps: mail, get, make, with the skill it gives: produce [project number]"])
