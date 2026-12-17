-- AetherGuide/Workshop.lua
-- Profession workshop (6.0 phase 05), the shared part:
--   * Recipe trees (6033): what a recipe needs, down to the raw materials,
--     with what you hold, what to make and what to buy. In the activity
--     center a click opens or closes a part; /ag tree <item> [count].
--   * Make or buy (6038): what one costs to make from your own scanned
--     prices against what it costs to buy. /ag makeorbuy <item> [count], and
--     a line under a craft step when buying is clearly cheaper.
--   * Ways to get a material (6040): side by side, what you hold, your other
--     characters, the auction house, merchants, making it, and where it
--     drops or grows. /ag ways <item>.
-- Recipes come from CraftQueue (your profession windows and the Professions
-- pack); prices only from your auction scans and the merchants you've seen.
-- An item with no price is counted, never guessed.
-- The other workshop files add pages here: WS:AddPage(prefix, fn) and rows
-- on a profession's page in the activity center: WS:AddSkillRows(fn).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local WS = {}
E.Workshop = WS

WS.DEPTH = 6           -- parts of parts: never deeper than this
WS.BUY_SHARE = 0.9     -- the step line says "buy it" when buying costs at most this share
WS.MAX_NODES = 400     -- a tree never grows past this many parts

local function Say(text) AetherGuide.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
WS.Say = Say

function WS.Money(c)
    c = math.floor((tonumber(c) or 0) + 0.5)
    if E.Alts and E.Alts.FormatMoney then return E.Alts.FormatMoney(c) end
    return tostring(c) .. "c"
end

function WS.Name(id)
    local PD = E.ProfData
    if PD and PD.ItemName then return PD:ItemName(id) end
    return E:ItemName(id)
end

local function Have(id)
    if not GetItemCount then return 0 end
    return tonumber(Plain(GetItemCount(id, true))) or 0
end
WS.Have = Have

---------------------------------------------------------------------------
-- Prices you've seen
---------------------------------------------------------------------------

-- The cheapest price you've seen for one: copper, "auction" or "vendor", and
-- how many days old an auction price is. nil when you've seen none.
function WS.Price(id)
    id = tonumber(id)
    if not id then return nil end
    local best, kind, age
    local function Take(p, k, a)
        if type(p) == "number" and p == p and p > 0 and p < 1e12 and (not best or p < best) then best, kind, age = p, k, a end
    end
    local AP = E.AuctionPrices
    if AP and AP.Price then
        local ok, p, days = pcall(AP.Price, AP, id)
        if ok then Take(p, "auction", days) end
    end
    local VS = E.VendorStock
    if VS and VS.Price then
        local ok, p = pcall(VS.Price, VS, id)
        if ok then Take(p, "vendor") end
    end
    local PM = E.ProfMarket
    if PM and PM.Price then
        local ok, p, k = pcall(PM.Price, PM, id)
        if ok then Take(p, k == "vendor" and "vendor" or "auction") end
    end
    return best, kind, age
end

-- How to make an item: { made, r = { [id] = n }, prof, confirmed } or nil.
-- confirmed is true only when a profession window (yours or an alt's) has
-- shown the recipe; a recipe only from the Professions pack's data has
-- confirmed = false and is never counted as known (6.0 final #04).
function WS.Recipe(id)
    local CQ = E.CraftQueue
    if not (CQ and CQ.Recipe) then return nil end
    local ok, r = pcall(CQ.Recipe, CQ, id)
    if ok and type(r) == "table" and type(r.r) == "table" then return r end
    return nil
end

-- Whether a recipe that makes the item is confirmed from the game: true,
-- false (only the pack's data has it) or nil (no recipe at all).
function WS.Known(id, recipe)
    local r = (recipe or WS.Recipe)(id)
    if not r then return nil end
    return r.confirmed ~= false
end

-- 9.0 (N071): crafts for `need` when one craft makes `made` for sure and
-- up to `madeMax`: the crafts (counted on the sure output), what's left
-- over for sure and the most that may be left over. Pure.
function WS.Batches(need, made, madeMax)
    need = math.max(0, math.floor(tonumber(need) or 0))
    made = math.max(1, math.floor(tonumber(made) or 1))
    local times = math.ceil(need / made)
    local surplus = times * made - need
    local most = tonumber(madeMax) and madeMax > made and times * math.floor(madeMax) - need or nil
    return times, surplus, most
end

local function Deps(deps)
    deps = deps or {}
    return { recipe = deps.recipe or WS.Recipe, price = deps.price or WS.Price, have = deps.have or Have,
        force = deps.force or {} }
end

---------------------------------------------------------------------------
-- Recipe trees (pure but for deps)
---------------------------------------------------------------------------

-- Trees for a list of things to make, { { id, count } }, sharing what you
-- hold. Each node: { id, need, have (taken from your stock), spare (taken
-- from what an earlier craft in the plan makes beyond its need), short
-- (still to make or get), times (crafts), made, prof, children, buyEach,
-- makeCost, cost, mode = "have" | "make" | "buy", path }. What you hold of
-- the things themselves (the roots) is shown but not taken off: you asked
-- to make them. A craft that makes more than one (made > 1) keeps the rest
-- as spare for later parts; a spare isn't something you hold, so WS.Sum
-- doesn't count it in stock. A recipe that needs itself, or needs
-- something made from it, is got there instead of made again.
-- deps = { recipe(id), price(id), have(id), force = { [path] = "buy" | "make" } }.
function WS.Forest(list, deps)
    deps = Deps(deps)
    local stock, spare, nodes = {}, {}, 0
    local function Stock(i)
        if stock[i] == nil then
            local ok, n = pcall(deps.have, i)
            stock[i] = ok and type(n) == "number" and n == n and n >= 0 and n < 1e9 and math.floor(n) or 0
        end
        return stock[i]
    end
    local function Copy()
        local c, d = {}, {}
        for k, v in pairs(stock) do c[k] = v end
        for k, v in pairs(spare) do d[k] = v end
        return { c, d }
    end
    local function Node(i, n, depth, seen, path)
        nodes = nodes + 1
        local node = { id = i, need = n, depth = depth, path = path, have = 0, spare = 0 }
        if depth > 0 then
            -- An earlier craft's spare first, then your bags.
            local extra = math.min(spare[i] or 0, n)
            if extra > 0 then spare[i] = spare[i] - extra; node.spare = extra; n = n - extra end
            local take = math.min(Stock(i), n)
            stock[i] = Stock(i) - take
            node.have = take
            n = n - take
        else
            node.held = Stock(i)
        end
        node.short = n
        local okP, each = pcall(deps.price, i)
        node.buyEach = okP and type(each) == "number" and each > 0 and each or nil
        node.buyCost = node.buyEach and node.buyEach * n or nil
        if n <= 0 then node.mode, node.cost = "have", 0; return node end
        local r = depth < WS.DEPTH and nodes < WS.MAX_NODES and not seen[i] and deps.recipe(i)
        -- 9.0 (9047): a recipe that comes round to itself, or a tree cut at its
        -- depth or size limit, is got as it is, and the plan says so.
        if not r then
            if seen[i] then node.cycle = deps.recipe(i) ~= nil or nil
            elseif depth >= WS.DEPTH or nodes >= WS.MAX_NODES then node.cut = deps.recipe(i) ~= nil or nil end
        end
        local before
        if r then
            local made = tonumber(r.made) or 1
            if made < 1 then made = 1 end
            before = Copy()
            node.times, node.surplus, node.surplusMax = WS.Batches(n, made, r.madeMax)
            node.made, node.madeMax, node.prof = made, r.madeMax, r.prof
            node.unconfirmed = r.confirmed == false or nil
            node.madeUnknown = r.madeKnown == false or nil
            node.children = {}
            seen[i] = true
            local ids = {}
            for rid in pairs(r.r) do if tonumber(rid) then ids[#ids + 1] = rid end end
            table.sort(ids)
            local total = 0
            for _, rid in ipairs(ids) do
                local amount = tonumber(r.r[rid]) or 0
                if amount > 0 then
                    local child = Node(rid, amount * node.times, depth + 1, seen, path .. "/" .. rid)
                    node.children[#node.children + 1] = child
                    if total and child.cost then total = total + child.cost else total = nil end
                end
            end
            seen[i] = nil
            node.makeCost = total
        end
        -- What you asked to make is made; its parts are made or bought, whichever costs less.
        local force = deps.force[path] or (depth == 0 and "make" or nil)
        if r and force ~= "buy" and (force == "make" or not node.buyCost or (node.makeCost and node.makeCost <= node.buyCost)) then
            node.mode, node.cost = "make", node.makeCost
            -- What's made beyond the need is kept for later parts.
            local left = node.times * node.made - n
            if left > 0 then spare[i] = (spare[i] or 0) + left end
        else
            node.mode, node.cost = "buy", node.buyCost
            if before then stock, spare = before[1], before[2] end
        end
        return node
    end
    local roots = {}
    for _, t in ipairs(list or {}) do
        local id, count = tonumber(t.id or t[1]), tonumber(t.count or t[2]) or 1
        if id and count and count >= 1 and count <= 100000 and nodes < WS.MAX_NODES then
            roots[#roots + 1] = Node(id, math.floor(count), 0, {}, tostring(id))
        end
    end
    return roots
end

function WS.Tree(id, count, deps)
    return WS.Forest({ { id = id, count = count or 1 } }, deps)[1]
end

-- Walk a tree (or a list of trees), parents before children.
function WS.Walk(roots, fn)
    if roots and roots.id then roots = { roots } end
    local function Go(node)
        fn(node)
        if node.mode == "make" then
            for _, c in ipairs(node.children or {}) do Go(c) end
        end
    end
    for _, r in ipairs(roots or {}) do Go(r) end
end

-- What a plan comes to: { crafts = { {id, times, made, prof} } (parts first),
-- buy = { {id, count, each} }, cost, unknown, stock = { [id] = n taken from
-- what you hold } }. Pure.
function WS.Sum(roots)
    if roots and roots.id then roots = { roots } end
    local out = { crafts = {}, buy = {}, cost = 0, unknown = 0, stock = {}, cycles = {}, unconfirmed = {}, cut = {},
        surplus = {}, madeUnknown = {} }
    local surplusAt = {}
    local craftAt, buyAt, flagged = {}, {}, {}
    local function Flag(list, id)
        local k = tostring(list) .. id
        if not flagged[k] then flagged[k] = true; list[#list + 1] = id end
    end
    local function Go(node)
        if node.have and node.have > 0 then out.stock[node.id] = (out.stock[node.id] or 0) + node.have end
        if node.cycle and node.short > 0 then Flag(out.cycles, node.id) end
        if node.cut and node.short > 0 then Flag(out.cut, node.id) end
        if node.mode == "make" and node.unconfirmed then Flag(out.unconfirmed, node.id) end
        if node.mode == "make" and node.madeUnknown then Flag(out.madeUnknown, node.id) end
        -- 9.0 (N071): what the crafts make beyond the need, sure and at most.
        if node.mode == "make" and ((node.surplus or 0) > 0 or (node.surplusMax or 0) > 0) then
            local x = surplusAt[node.id]
            if not x then x = { id = node.id, n = 0 }; surplusAt[node.id] = x; out.surplus[#out.surplus + 1] = x end
            x.n = x.n + (node.surplus or 0)
            x.max = (x.max or 0) + (node.surplusMax or node.surplus or 0)
        end
        if node.mode == "make" then
            for _, c in ipairs(node.children or {}) do Go(c) end
            local c = craftAt[node.id]
            if not c then
                c = { id = node.id, times = 0, made = node.made, prof = node.prof, unconfirmed = node.unconfirmed }
                craftAt[node.id] = c
                out.crafts[#out.crafts + 1] = c
            end
            c.times = c.times + node.times
        elseif node.mode == "buy" and node.short > 0 then
            local b = buyAt[node.id]
            if not b then
                b = { id = node.id, count = 0, each = node.buyEach }
                buyAt[node.id] = b
                out.buy[#out.buy + 1] = b
            end
            b.count = b.count + node.short
        end
    end
    for _, r in ipairs(roots or {}) do Go(r) end
    for _, b in ipairs(out.buy) do
        if b.each then out.cost = out.cost + b.each * b.count else out.unknown = out.unknown + 1 end
    end
    -- Complete only when every craft is one you know, nothing comes round to
    -- itself or was cut off, and every bought thing has a price.
    out.complete = out.unknown == 0 and #out.cycles == 0 and #out.unconfirmed == 0 and #out.cut == 0
    return out
end

-- 9.0 (9047): why a plan isn't complete, as lines. Pure but for names.
function WS.PlanWarnings(sum, name)
    name = name or WS.Name
    local out = {}
    local function Names(ids)
        local t = {}
        for i, id in ipairs(ids) do if i <= 3 then t[#t + 1] = name(id) end end
        return table.concat(t, ", ") .. (#ids > 3 and (" " .. (L["and %d more"]):format(#ids - 3)) or "")
    end
    if #(sum.unconfirmed or {}) > 0 then out[#out + 1] = (L["Only if you know the recipe: %s. The game hasn't shown it to you."]):format(Names(sum.unconfirmed)) end
    if #(sum.cycles or {}) > 0 then out[#out + 1] = (L["Recipes that need what they make: %s. Get one first."]):format(Names(sum.cycles)) end
    if #(sum.cut or {}) > 0 then out[#out + 1] = (L["The recipe tree stops at %s: it goes too deep to follow."]):format(Names(sum.cut)) end
    if #(sum.madeUnknown or {}) > 0 then out[#out + 1] = (L["How many one craft makes isn't confirmed for %s: counted as one each."]):format(Names(sum.madeUnknown)) end
    for _, x in ipairs(sum.surplus or {}) do
        if x.max and x.max > x.n then out[#out + 1] = (L["Left over: %d to %d %s."]):format(x.n, x.max, name(x.id))
        elseif x.n > 0 then out[#out + 1] = (L["Left over: %d %s."]):format(x.n, name(x.id)) end
    end
    return out
end

-- One node as text: "Bolt of Silk Cloth x6: make 6 (you have 2), 1g 20s". Pure but for names.
function WS.NodeText(node, name)
    name = name or WS.Name
    local bits = {}
    if node.mode == "have" then
        if (node.have or 0) > 0 or (node.spare or 0) == 0 then bits[#bits + 1] = L["you have them"] end
    elseif node.mode == "make" then
        bits[#bits + 1] = (L["make %d"]):format(node.times or 0)
        if (node.made or 1) > 1 or node.madeMax then
            bits[#bits + 1] = node.madeMax and (L["%d to %d a craft"]):format(node.made or 1, node.madeMax) or (L["%d a craft"]):format(node.made)
        end
        if node.madeMax and (node.surplusMax or 0) > (node.surplus or 0) then
            bits[#bits + 1] = (L["%d to %d left over"]):format(node.surplus or 0, node.surplusMax)
        elseif (node.surplus or 0) > 0 then
            bits[#bits + 1] = (L["%d left over"]):format(node.surplus)
        end
        if node.unconfirmed then bits[#bits + 1] = L["recipe not confirmed"] end
    else
        bits[#bits + 1] = node.buyEach and (L["buy at %s each"]):format(WS.Money(node.buyEach)) or L["get them (no price seen)"]
        if node.cycle then bits[#bits + 1] = L["its recipe needs itself, so it's got, not made"] end
        if node.cut then bits[#bits + 1] = L["the tree is too deep to follow further"] end
    end
    if node.have and node.have > 0 and node.mode ~= "have" then bits[#bits + 1] = (L["you have %d"]):format(node.have) end
    if (node.spare or 0) > 0 then bits[#bits + 1] = (L["%d left over from another craft"]):format(node.spare) end
    if node.depth == 0 and node.held and node.held > 0 then bits[#bits + 1] = (L["you hold %d"]):format(node.held) end
    local text = ("%s x%d: %s"):format(name(node.id), node.need, table.concat(bits, ", "))
    if node.mode ~= "have" then
        if node.cost then text = text .. " · " .. WS.Money(node.cost)
        elseif node.mode == "make" then text = text .. " · " .. L["some prices missing"] end
    end
    return text
end

-- The tree as lines { { text, node, depth, open } }; closed parts hide their
-- children. Pure but for names.
function WS.Lines(root, closed, name)
    closed = closed or {}
    local out = {}
    local function Go(node)
        local kids = node.mode == "make" and node.children and #node.children > 0
        local open = kids and not closed[node.path]
        local mark = kids and (open and "[-] " or "[+] ") or "    "
        out[#out + 1] = { text = ("  "):rep(node.depth) .. mark .. WS.NodeText(node, name), node = node, depth = node.depth, open = open }
        if open then for _, c in ipairs(node.children) do Go(c) end end
    end
    if root then Go(root) end
    return out
end

---------------------------------------------------------------------------
-- Make or buy (6038)
---------------------------------------------------------------------------

-- What one costs to make (from scratch, at your prices) against buying it:
-- { make = each, buy = each, kind, age, unknown, prof, verdict = "make" |
-- "buy" | "same" | nil }. Pure but for deps; what you hold isn't counted
-- (it's worth what it sells for). nil when nobody's recipe makes it.
function WS.MakeOrBuy(id, deps)
    deps = Deps(deps)
    local r = deps.recipe(id)
    if not r then return nil end
    local tree = WS.Tree(id, tonumber(r.made) or 1, { recipe = deps.recipe, price = deps.price, have = function() return 0 end,
        force = { [tostring(id)] = "make" } })
    if not tree then return nil end
    local sum = WS.Sum(tree)
    local out = { prof = r.prof, unknown = sum.unknown, made = tree.made or 1, confirmed = r.confirmed ~= false }
    if sum.unknown == 0 then out.make = tree.makeCost and tree.makeCost / (tree.made or 1) end
    out.buy, out.kind, out.age = deps.price(id)
    if out.make and out.buy then
        if out.buy <= out.make * WS.BUY_SHARE then out.verdict = "buy"
        elseif out.make <= out.buy * WS.BUY_SHARE then out.verdict = "make"
        else out.verdict = "same" end
    end
    return out
end

-- Said where a recipe only the Professions pack knows is used.
function WS.UnconfirmedText(id)
    return (L["The recipe for %s comes from the Professions pack: no profession window has shown it yet, so it isn't counted as known. Open the window of a character who knows it."]):format(WS.Name(id))
end

function WS.MakeOrBuyLines(id, count, mob)
    count = count or 1
    local lines = {}
    if not mob then return { (L["No recipe for %s is known yet. Open the profession window of a character who makes it."]):format(WS.Name(id)) } end
    if mob.confirmed == false then lines[#lines + 1] = WS.UnconfirmedText(id) end
    if mob.make then
        lines[#lines + 1] = (L["Make: %s each from materials at your prices (%s for %d)."]):format(WS.Money(mob.make), WS.Money(mob.make * count), count)
    else
        lines[#lines + 1] = (L["Make: %d of its materials have no price yet. Search for them at the auction house."]):format(mob.unknown or 0)
    end
    if mob.buy then
        local where = mob.kind == "vendor" and L["from a merchant"] or L["at the auction house"]
        local line = (L["Buy: %s each %s (%s for %d)."]):format(WS.Money(mob.buy), where, WS.Money(mob.buy * count), count)
        if mob.kind == "auction" and mob.age and mob.age > 0 then line = line .. " " .. (L["Seen %d days ago."]):format(mob.age) end
        local AP = E.AuctionPrices
        if mob.kind == "auction" and AP and AP.Note then line = line .. AP:Note(id) end
        lines[#lines + 1] = line
    else
        lines[#lines + 1] = L["Buy: no price seen yet. Search for it at the auction house."]
    end
    if mob.verdict == "make" then
        lines[#lines + 1] = (L["Make it: you save about %s."]):format(WS.Money((mob.buy - mob.make) * count))
    elseif mob.verdict == "buy" then
        lines[#lines + 1] = (L["Buy it: you save about %s, unless you want the skill points."]):format(WS.Money((mob.make - mob.buy) * count))
    elseif mob.verdict == "same" then
        lines[#lines + 1] = L["About the same either way."]
    end
    return lines
end

E:RegisterSetting({ key = "makeOrBuyLine", section = "professions", default = true,
    label = L["Make or buy under craft steps"],
    tooltip = L["Under a craft step: when buying the item is clearly cheaper than making it, at the prices you've seen."] })

E:RegisterNoteLine("makeOrBuy", function(step)
    if E:GetSetting("makeOrBuyLine") == false or type(step) ~= "table" or step.action ~= "CRAFT" or not step.itemId then return nil end
    local mob = WS.MakeOrBuy(step.itemId)
    if not (mob and mob.verdict == "buy") then return nil end
    return E:ThemeText("|cffffd966") .. (L["Buying is cheaper: %s against %s to make."]):format(WS.Money(mob.buy), WS.Money(mob.make)) .. "|r"
end, 18)

---------------------------------------------------------------------------
-- Ways to get a material (6040)
---------------------------------------------------------------------------

local function Faction() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end

-- Every way to get an item, side by side: { { kind, text, cost } }, kind is
-- "hold", "alts", "auction", "vendor", "make", "drop", "gather" or "object".
-- cost is copper each where it's known. info = { have, others, price =
-- fn(id), recipe = fn(id), source = pack source, npcs, faction, routes,
-- makeOrBuy }. Pure.
function WS.WaysFrom(id, info)
    local out = {}
    local function Add(kind, text, cost) out[#out + 1] = { kind = kind, text = text, cost = cost } end
    if (info.have or 0) > 0 then Add("hold", (L["You hold %d."]):format(info.have)) end
    if info.others then Add("alts", info.others:sub(1, 1):upper() .. info.others:sub(2) .. ".") end
    local p, kind, age = nil, nil, nil
    if info.auction then p, age = info.auction[1], info.auction[2] end
    if p then
        local t = (L["Buy at the auction house: %s each"]):format(WS.Money(p))
        if age and age > 0 then t = t .. " " .. (L["(seen %d days ago)"]):format(age) end
        Add("auction", t .. ".", p)
    end
    local src = type(info.source) == "table" and info.source or {}
    local vendorName
    for _, nid in ipairs(src.vendors or {}) do
        local n = info.npcs and info.npcs[nid]
        if n and (not info.faction or n.side == "Both" or n.side == info.faction) then
            vendorName = (L["%s in %s at %.1f, %.1f"]):format(n.name, n.zone or "?", n.x or 0, n.y or 0)
            break
        end
    end
    if info.vendor or vendorName then
        local t = L["Buy from a merchant"]
        if vendorName then t = t .. ": " .. vendorName end
        if info.vendor then t = t .. ", " .. (L["%s each"]):format(WS.Money(info.vendor)) end
        Add("vendor", t .. ".", info.vendor)
    end
    local mob = info.makeOrBuy
    if mob then
        local t = mob.prof and (L["Make it (%s)"]):format(L[mob.prof] or mob.prof) or L["Make it"]
        if mob.confirmed == false then t = t .. " " .. L["(recipe not confirmed)"] end
        if mob.make then t = t .. ": " .. (L["%s each from materials at your prices"]):format(WS.Money(mob.make))
        else t = t .. ": " .. L["some material prices are missing"] end
        Add("make", t .. ".", mob.make)
    end
    if src.drops and #src.drops > 0 then
        local who = table.concat(src.drops, ", ")
        if (src.dropCount or 0) > #src.drops then who = (L["%s and %d more"]):format(who, src.dropCount - #src.drops) end
        Add("drop", (src.dropZone and (L["Farm it: drops from %s (%s)"]):format(who, src.dropZone) or (L["Farm it: drops from %s"]):format(who)) .. ".")
    end
    if src.objects and #src.objects > 0 then
        Add("object", (L["Farm it: from %s"]):format(table.concat(src.objects, ", ")) .. ".")
    end
    if info.gather then
        local t = (L["Gather it: %s"]):format(info.gather)
        if info.routes and info.routes[1] then t = t .. ", " .. (L["route: %s"]):format(tostring(info.routes[1])) end
        Add("gather", t .. ".")
    end
    return out
end

-- The gathering node an item comes from, by the pack's node names: herbs by
-- name, ore from "<metal> Vein" or "<metal> Deposit". Pure.
function WS.NodeFor(name, nodes)
    if type(name) ~= "string" then return nil end
    local set = {}
    for _, n in ipairs(nodes or {}) do set[n] = true end
    if set[name] then return name end
    local metal = name:match("^(.-) Ore$") or name:match("^(.-) Stone$")
    if metal then
        if set[metal .. " Vein"] then return metal .. " Vein" end
        if set[metal .. " Deposit"] then return metal .. " Deposit" end
    end
    return nil
end

function WS.Ways(id)
    local PD = E.ProfData
    local data = PD and PD.data or {}
    local info = { have = Have(id), faction = Faction(), npcs = data.npcs, source = data.sources and data.sources[id] }
    local PA = E.ProfAlts
    if PA and PA.OthersText then
        local ok, t = pcall(PA.OthersText, PA, id)
        if ok then info.others = t end
    end
    local AP = E.AuctionPrices
    if AP and AP.Price then
        local ok, p, age = pcall(AP.Price, AP, id)
        if ok and p then info.auction = { p, age } end
    end
    local PM = E.ProfMarket
    if PM and PM.Price then
        local ok, p, kind = pcall(PM.Price, PM, id)
        if ok and p then
            if kind == "vendor" then info.vendor = p elseif not info.auction then info.auction = { p } end
        end
    end
    local VS = E.VendorStock
    if VS and VS.Price then
        local ok, p = pcall(VS.Price, VS, id)
        if ok and p and (not info.vendor or p < info.vendor) then info.vendor = p end
    end
    info.makeOrBuy = WS.MakeOrBuy(id)
    local name = WS.Name(id)
    info.gather = WS.NodeFor(name, data.nodes)
    if info.gather then
        local PP = E.ProfessionPlan
        local routes = PP and PP.RoutesFor and PP:RoutesFor(name) or {}
        info.routes = {}
        for _, g in ipairs(routes) do info.routes[#info.routes + 1] = g.title end
    end
    return WS.WaysFrom(id, info)
end

---------------------------------------------------------------------------
-- Finding an item from what you type
---------------------------------------------------------------------------

-- "<item> [count]": an item from a link, an id or a name, and the count.
function WS.ParseItem(rest)
    rest = tostring(rest or ""):match("^%s*(.-)%s*$")
    local count = tonumber(rest:match("%s(%d+)$"))
    local what = count and rest:gsub("%s+%d+$", "") or rest
    if what == "" and count then what, count = tostring(count), nil end
    local CQ = E.CraftQueue
    local id = CQ and CQ.Find and CQ:Find(what) or E.ItemIdOf(what)
    if not id then
        -- A pack recipe's name ("Bolt of Silk Cloth"), when it isn't priced or learned yet.
        local PD = E.ProfData
        local low = what:lower()
        for _, r in pairs(PD and PD.data and PD.data.recipes or {}) do
            if type(r) == "table" and type(r.name) == "string" and r.name:lower() == low and r.makes then id = r.makes; break end
        end
    end
    if count and (count < 1 or count > 10000) then count = nil end
    return id, count
end

---------------------------------------------------------------------------
-- The activity center's workshop pages
---------------------------------------------------------------------------

WS.pages = {}       -- { [prefix] = fn(arg, rows, open) }
WS.skillRows = {}   -- { fn(profession, rows, open) }
WS.homeRows = {}    -- { fn(rows, open) }
WS.closed = {}      -- closed tree parts, by page

function WS:AddPage(prefix, fn) self.pages[prefix] = fn end
function WS:AddSkillRows(fn) self.skillRows[#self.skillRows + 1] = fn end
function WS:AddHomeRows(fn) self.homeRows[#self.homeRows + 1] = fn end

local function Split(page)
    if type(page) ~= "string" then return nil end
    local prefix, arg = page:match("^([%a]+):(.*)$")
    if not prefix then prefix = page end
    return prefix, arg
end

function WS:IsPage(page)
    local prefix = Split(page)
    return prefix ~= nil and self.pages[prefix] ~= nil
end

local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
WS.Row = Row

function WS:Rows(page, rows, open)
    local prefix, arg = Split(page)
    local fn = self.pages[prefix]
    if fn then
        local ok, err = pcall(fn, arg, rows, open)
        if not ok then E:ReportError("workshop page", err) end
    end
    return rows
end

function WS:SkillRows(prof, rows, open)
    for _, fn in ipairs(self.skillRows) do
        local ok, err = pcall(fn, prof, rows, open)
        if not ok then E:ReportError("workshop rows", err) end
    end
end

-- Open a page in the activity center; false when it isn't there.
function WS:Open(page)
    local A = E.Adaptive
    if not (A and A.Open and E.Panels) then return false end
    local ok = pcall(A.Open, A, page)
    return ok
end

WS:AddPage("workshop", function(_, rows, open)
    for _, fn in ipairs(WS.homeRows) do
        local ok, err = pcall(fn, rows, open)
        if not ok then E:ReportError("workshop home", err) end
    end
    Row(rows, L["Recipe tree: /ag tree <item> [count]"], nil, L["What an item needs, down to the raw materials. Click a part to open or close it."])
    Row(rows, L["Make or buy: /ag makeorbuy <item>"], nil, L["What it costs to make at your prices against buying it."])
    Row(rows, L["Ways to get a material: /ag ways <item>"], nil, L["Your bags, your other characters, the auction house, merchants, making it or farming it."])
end)

-- tree:<id>:<count>
WS:AddPage("tree", function(arg, rows, open)
    local id, count = tostring(arg or ""):match("^(%d+):?(%d*)$")
    id, count = tonumber(id), tonumber(count) or 1
    Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
    if not id then return end
    local page = "tree:" .. id .. ":" .. count
    WS.closed[page] = WS.closed[page] or {}
    local closed = WS.closed[page]
    local tree = WS.Tree(id, count)
    local known = WS.Known(id)
    if known == nil then
        Row(rows, (L["No recipe for %s is known yet. Open the profession window of a character who makes it."]):format(WS.Name(id)))
    elseif known == false then
        Row(rows, WS.UnconfirmedText(id))
    end
    for _, line in ipairs(WS.Lines(tree, closed)) do
        local node = line.node
        local click
        if node.mode == "make" and node.children and #node.children > 0 then
            click = function() closed[node.path] = not closed[node.path] or nil; open(page) end
        elseif node.depth > 0 then
            click = function() open("ways:" .. node.id) end
        end
        local tip = function()
            local lines = WS.MakeOrBuyLines(node.id, node.need, WS.MakeOrBuy(node.id))
            if not WS.Recipe(node.id) then
                lines = {}
                for _, w in ipairs(WS.Ways(node.id)) do lines[#lines + 1] = w.text end
            end
            return table.concat(lines, "\n")
        end
        local ok, text = pcall(tip)
        Row(rows, line.text, click, ok and text or nil)
    end
    local sum = WS.Sum(tree)
    if #sum.buy > 0 then
        local text = (L["To get: %d materials"]):format(#sum.buy)
        if sum.cost > 0 then text = text .. ", " .. (L["about %s at your prices"]):format(WS.Money(sum.cost)) end
        if sum.unknown > 0 then text = text .. ", " .. (L["%d with no price yet"]):format(sum.unknown) end
        Row(rows, text)
    end
    for _, line in ipairs(WS.PlanWarnings(sum)) do Row(rows, line) end
    local CPJ = E.CraftProjects
    if CPJ and CPJ.Add then
        Row(rows, L["Add this to your crafting project"], function()
            local _, msg = CPJ:Add(id, count)
            if msg then Say(msg) end
            open("project:")
        end)
    end
end)

-- ways:<id>
WS:AddPage("ways", function(arg, rows, open)
    local id = tonumber(arg)
    Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
    if not id then return end
    Row(rows, (L["Ways to get %s:"]):format(WS.Name(id)))
    local list = WS.Ways(id)
    if #list == 0 then Row(rows, L["Nothing in the data or your prices yet."]) end
    for _, w in ipairs(list) do Row(rows, "  " .. w.text) end
    if WS.Recipe(id) then Row(rows, L["Its recipe tree"], function() open("tree:" .. id .. ":1") end) end
end)

WS:AddSkillRows(function(_, rows, open)
    Row(rows, L["Profession workshop"], function() open("workshop") end, L["Crafting projects, recipe trees, make or buy and ways to get materials."])
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

function WS.PrintTree(tree)
    for _, line in ipairs(WS.Lines(tree, {})) do AetherGuide.Out("  " .. line.text) end
    local sum = WS.Sum(tree)
    if sum.cost > 0 then AetherGuide.Out("  " .. (L["About %s at the prices you've seen."]):format(WS.Money(sum.cost))) end
    if sum.unknown > 0 then AetherGuide.Out("  " .. (L["%d materials have no price yet: search for them at the auction house."]):format(sum.unknown)) end
    for _, line in ipairs(WS.PlanWarnings(sum)) do AetherGuide.Out("  " .. line) end
end

E:RegisterSlash("tree", function(rest)
    local id, count = WS.ParseItem(rest)
    if not id then return Say(L["Type /ag tree and an item you can make (shift-click it), and how many."]) end
    count = count or 1
    if not WS.Recipe(id) then
        return Say((L["No recipe for %s is known yet. Open the profession window of a character who makes it."]):format(WS.Name(id)))
    end
    if WS:Open("tree:" .. id .. ":" .. count) then return end
    Say((L["What %d %s needs:"]):format(count, WS.Name(id)))
    WS.PrintTree(WS.Tree(id, count))
end, L["what an item needs, down to the raw materials: /ag tree <item> [count]"])

E:RegisterSlash("makeorbuy", function(rest)
    local id, count = WS.ParseItem(rest)
    if not id then return Say(L["Type /ag makeorbuy and an item (shift-click it), and how many."]) end
    Say((L["%s: make or buy?"]):format(WS.Name(id)))
    for _, line in ipairs(WS.MakeOrBuyLines(id, count or 1, WS.MakeOrBuy(id))) do AetherGuide.Out("  " .. line) end
end, L["whether to make an item or buy it, from your own prices: /ag makeorbuy <item> [count]"])

E:RegisterSlash("ways", function(rest)
    local id = WS.ParseItem(rest)
    if not id then return Say(L["Type /ag ways and a material (shift-click it)."]) end
    local list = WS.Ways(id)
    Say((L["Ways to get %s:"]):format(WS.Name(id)))
    if #list == 0 then AetherGuide.Out("  " .. L["Nothing in the data or your prices yet."]) end
    for _, w in ipairs(list) do AetherGuide.Out("  " .. w.text) end
end, L["every way to get a material, side by side: /ag ways <item>"])

-- 8.1: other files add words after /ag workshop (WS:AddCommand(word, fn, help)).
WS.commands, WS.commandOrder = {}, {}
function WS:AddCommand(word, fn, help)
    word = tostring(word or ""):lower()
    if word == "" or type(fn) ~= "function" or self.commands[word] then return false end
    self.commands[word] = { fn = fn, help = help }
    self.commandOrder[#self.commandOrder + 1] = word
    return true
end

-- Runs "/ag workshop <word> <rest>": true when a word took it.
function WS:Command(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S+)%s*(.-)%s*$")
    local c = word and self.commands[word:lower()]
    if not c then return false end
    local ok, err = pcall(c.fn, arg or "")
    if not ok then E:ReportError("workshop " .. word, err) end
    return true
end

E:RegisterSlash("workshop", function(rest)
    if WS:Command(rest) then return end
    if tostring(rest or ""):match("%S") and #WS.commandOrder > 0 then
        Say(L["Workshop words:"])
        for _, w in ipairs(WS.commandOrder) do AetherGuide.Out(("  /ag workshop %s: %s"):format(w, tostring(WS.commands[w].help or ""))) end
        return
    end
    if not WS:Open("workshop") then E.slashCommands.project.fn("") end
end, L["the profession workshop: projects, recipes, milestones and what a profession has cost you"])
