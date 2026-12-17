-- AetherGuide/CraftQueue.lua
-- Crafting queues (4.5, with the Professions pack): pick an item you want to
-- make and get the order to craft it in (the parts you make yourself first)
-- and a shopping list of what's still missing after your bags and bank, with
-- where each comes from and what it costs at the prices you've seen.
-- Recipes come from your own profession windows (any character, saved for
-- the account) and the Professions pack's leveling recipes; prices only from
-- your auction scans and the vendors you've visited. Nothing is guessed: a
-- material without a price is listed and counted, not priced.
--   /ag craftqueue <item> [count]
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local CQ = {}
Engine.CraftQueue = CQ

CQ.DEPTH = 6   -- parts of parts: never deeper than this

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(math.floor(c + 0.5)) end
    return tostring(math.floor(c + 0.5)) .. "c"
end

-- 9.0 (N071): what one craft makes, as whole numbers: the sure count and,
-- when it varies, the most. Saved recipes from before kept an average (1.5
-- for "1 to 2"): its floor is the sure count, its ceiling the most. Pure.
function CQ.Yield(made, madeMax)
    made = tonumber(made) or 1
    local lo = math.max(1, math.floor(made))
    local hi = tonumber(madeMax)
    if hi then hi = math.floor(hi) elseif made > lo then hi = math.ceil(made) end
    if hi and hi <= lo then hi = nil end
    return lo, hi
end

-- How to make an item: { made = n, madeMax, madeKnown, r = { [id] = count }, prof } or nil.
function CQ:Recipe(id)
    id = tonumber(id)
    if not id then return nil end
    local CP = Engine.CraftProfit
    local all = CP and CP:Recipes() or {}
    local professions = {}; for prof in pairs(all) do if type(prof)=="string" then professions[#professions+1]=prof end end
    table.sort(professions)
    for _, prof in ipairs(professions) do
        local recipes=all[prof]
        local r = type(recipes)=="table" and recipes[id]
        if type(r) == "table" and type(r.r) == "table" and next(r.r) then
            local made, madeMax = CQ.Yield(r.made, r.madeMax)
            return { made = made, madeMax = madeMax, r = r.r, prof = prof, confirmed = true, madeKnown = true }
        end
    end
    local PD = Engine.ProfData
    if PD then
        local learned, from = nil, nil
        if PD.Reagents then learned, from = PD:Reagents(nil, id) end
        if learned then
            local r = {}
            for _, v in ipairs(learned) do r[v.id] = v.count end
            -- What the craft makes wasn't read with its reagents: one is the floor.
            return { made = 1, r = r, confirmed = from == "game", madeKnown = false }
        end
        -- The Professions pack knows how it's made, but no profession window
        -- has shown the recipe: usable for plans, never counted as known
        -- (6.0 final #04).
        for _, p in pairs(PD.data and PD.data.recipes or {}) do
            if type(p) == "table" and p.makes == id and type(p.reagents) == "table" then
                local r = {}
                for _, v in ipairs(p.reagents) do r[v[1]] = v[2] end
                -- A pack may document what one craft makes (made, madeMax);
                -- without it, one is the floor and the plan says so.
                local made, madeMax = CQ.Yield(p.made, p.madeMax)
                return { made = made, madeMax = madeMax, r = r, prof = p.profession, confirmed = false, source = "pack",
                    madeKnown = p.made ~= nil }
            end
        end
    end
    return nil
end

local function Have(id)
    if not GetItemCount then return 0 end
    return tonumber(Plain(GetItemCount(id, true))) or 0
end

-- The plan for `count` of `id`: crafts in the order to make them (parts
-- first) and what to get. `have(id)` says how many you hold. Pure but for
-- Recipe and have.
function CQ:Plan(id, count, have)
    have = have or Have
    id, count = tonumber(id), tonumber(count) or 1
    local function valid(n,limit) return type(n)=="number" and n==n and n>=1 and n<=limit and n%1==0 end
    if not valid(id,2147483647) or not valid(count,100000) then return {crafts={},buy={},cost=0,unknown=0,error="invalid item or quantity"} end
    local calls, aborted = 0, false
    local stock, crafts, order, buy, buyOrder, seen = {}, {}, {}, {}, {}, {}
    local function Stock(i)
        if stock[i] == nil then
            local ok,n=pcall(have,i);stock[i]=ok and type(n)=="number" and n==n and n>=0 and n<1e12 and math.floor(n) or 0
        end
        return stock[i]
    end
    local function Need(i, n, depth)
        calls=calls+1
        if aborted or calls>10000 or not valid(i,2147483647) or not valid(n,1000000000) then aborted=true;return end
        if depth > 0 then
            local take = math.min(Stock(i), n)
            stock[i] = Stock(i) - take
            n = n - take
        end
        if n <= 0 then return end
        local r = depth < self.DEPTH and not seen[i] and self:Recipe(i)
        if r then
            if not valid(r.made,100000) or type(r.r)~="table" then aborted=true;return end
            for rid,amount in pairs(r.r) do if not valid(rid,2147483647) or not valid(amount,100000) then aborted=true;return end end
            local times = math.ceil(n / r.made)
            seen[i] = true
            local ids = {}
            for rid in pairs(r.r) do ids[#ids + 1] = rid end
            table.sort(ids)
            for _, rid in ipairs(ids) do Need(rid, r.r[rid] * times, depth + 1) end
            seen[i] = nil
            if not crafts[i] then order[#order + 1] = i; crafts[i] = { id = i, times = 0, made = r.made, prof = r.prof } end
            crafts[i].times = crafts[i].times + times
            -- What's made beyond the need is kept for later parts.
            stock[i] = Stock(i) + times * r.made - n
        else
            if not buy[i] then buyOrder[#buyOrder + 1] = i; buy[i] = 0 end
            buy[i] = buy[i] + n
        end
    end
    Need(id,count,0)
    if aborted then return {crafts={},buy={},cost=0,unknown=0,error="recipe data or expansion exceeds safe limits"} end
    local plan = { crafts = {}, buy = {}, cost = 0, unknown = 0 }
    for _, i in ipairs(order) do plan.crafts[#plan.crafts + 1] = crafts[i] end
    local Cost = Engine.CraftProfit and Engine.CraftProfit.Cost
    for _, i in ipairs(buyOrder) do
        local each = Cost and Cost(i)
        plan.buy[#plan.buy + 1] = { id = i, count = buy[i], each = each }
        if type(each)=="number" and each==each and each>=0 and each<1e12 then plan.cost = plan.cost + each * buy[i] else plan.buy[#plan.buy].each=nil;plan.unknown = plan.unknown + 1 end
    end
    return plan
end

function CQ:Name(id)
    local PD = Engine.ProfData
    if PD and PD.ItemName then return PD:ItemName(id) end
    local AP = Engine.AuctionPrices
    return AP and AP:Name(id) or ("item " .. tostring(id))
end

-- An item from a link, an ID, or the name of something you can craft or have priced.
function CQ:Find(text)
    local id = Engine.ItemIdOf(text)
    if id then return id end
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local CP = Engine.CraftProfit
    for _, recipes in pairs(CP and CP:Recipes() or {}) do
        for pid, r in pairs(recipes) do
            if type(r) == "table" and type(r.name) == "string" and r.name:lower() == text then return pid end
        end
    end
    local PD = Engine.ProfData
    for iid, name in pairs(PD and PD.data and PD.data.itemNames or {}) do
        if type(name) == "string" and name:lower() == text then return iid end
    end
    local AP = Engine.AuctionPrices
    return AP and AP:Find(text)
end

function CQ:Lines(plan, count, id)
    local lines = {}
    if plan.error then return {plan.error} end
    if #plan.crafts > 1 then
        local parts = {}
        for i = 1, #plan.crafts - 1 do
            local c = plan.crafts[i]
            parts[#parts + 1] = ("%d %s"):format(c.times * c.made, self:Name(c.id))
        end
        lines[#lines + 1] = (L["Make first: %s."]):format(table.concat(parts, ", "))
    end
    if #plan.buy > 0 then
        local parts = {}
        for _, b in ipairs(plan.buy) do parts[#parts + 1] = ("%d %s"):format(b.count, self:Name(b.id)) end
        local text = (L["Still to get: %s"]):format(table.concat(parts, ", "))
        if plan.cost > 0 then text = text .. (L[" (about %s at your prices)"]):format(Money(plan.cost)) end
        local CP, AP = Engine.CraftProfit, Engine.AuctionPrices
        if plan.cost > 0 and CP and CP.CostConfidence and AP and AP.Weakest then
            local list = {}
            for _, b in ipairs(plan.buy) do list[#list + 1] = CP.CostConfidence(b.id) end
            text = text .. AP.ConfidenceNote(AP.Weakest(list), true)
        end
        lines[#lines + 1] = text .. "."
    end
    return lines
end

-- Under a CRAFT step: the parts to make first and what's still missing.
Engine:RegisterNoteLine("craftQueue", function(step)
    if type(step) ~= "table" or step.action ~= "CRAFT" or not step.itemId then return nil end
    if not CQ:Recipe(step.itemId) then return nil end
    local plan = CQ:Plan(step.itemId, step.count or 1)
    local lines = CQ:Lines(plan)
    if #lines == 0 then return nil end
    return AetherGuide:ThemeText(L["|cffb6e3a1Queue:|r "]) .. table.concat(lines, " ")
end, 17)

Engine:RegisterSlash("craftqueue", function(rest)
    rest = rest or ""
    local count = tonumber(rest:match("%s(%d+)%s*$"))
    local what = count and rest:gsub("%s%d+%s*$", "") or rest
    local id = CQ:Find(what)
    if not id then
        return Say(L["type /ag craftqueue and an item you can make (shift-click it), and how many. Open your profession window once so its recipes are known."])
    end
    if not CQ:Recipe(id) then
        return Say((L["no recipe for %s is known yet. Open the profession window of a character who makes it."]):format(CQ:Name(id)))
    end
    count = count or 1
    local plan = CQ:Plan(id, count)
    Say((L["to make %d %s:"]):format(count, CQ:Name(id)))
    for i, c in ipairs(plan.crafts) do
        AetherGuide.Out(("  %d. %s"):format(i, (L["make %s %d times (%s)"]):format(CQ:Name(c.id), c.times, c.prof or L["a known recipe"])))
    end
    if #plan.buy == 0 then
        AetherGuide.Out("  " .. L["You have every material."])
        return
    end
    AetherGuide.Out("  " .. L["Shopping list (after your bags and bank):"])
    local PD = Engine.ProfData
    -- 9.0: where to buy each (BuyList.lua): a vendor, or the Auction House
    -- with the last price you saw; else where the data says it comes from.
    local BL, places = Engine.BuyList, {}
    if BL and BL.Places then
        local entries = {}
        for _, b in ipairs(plan.buy) do entries[#entries + 1] = { item = b.id, need = b.count, have = 0 } end
        places = BL.Places(entries)
    end
    for _, b in ipairs(plan.buy) do
        local line = ("    %d %s"):format(b.count, CQ:Name(b.id))
        if b.each then line = line .. ": " .. (L["%s each"]):format(Money(b.each)) end
        local place = places[b.id] and BL.PlaceText(places[b.id])
        local src = place or (PD and PD.Source and PD:Source(b.id))
        if src then line = line .. " - " .. src end
        AetherGuide.Out(line)
    end
    if plan.cost > 0 then AetherGuide.Out("  " .. (L["About %s at the prices you've seen."]):format(Money(plan.cost))) end
    if plan.unknown > 0 then
        AetherGuide.Out("  " .. (L["%d materials have no price yet: search for them at the auction house."]):format(plan.unknown))
    end
end, L["the craft order and shopping list for an item you want to make: /ag craftqueue <item> [count]"])
