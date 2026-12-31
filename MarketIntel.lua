-- AetherGuide/MarketIntel.lua
-- 7.0 phase 07, market intelligence: what your gold, goods and crafts are
-- worth and where the next gold is, from the prices you've seen yourself.
--   * Balance sheet (7061): /ag wealth sheet (or /ag market sheet) puts
--     gold, bags, bank, what's set aside for your projects, open auction buys,
--     what your professions cost and your other characters in one place,
--     with how sure the values are.
--   * Crafting portfolio (7062): /ag crafts portfolio: per profession, what
--     you know, what's priced and what sells at a profit, your projects and
--     the profession's costs; with "Keep a record of what you craft" on, what
--     you made and what it was worth.
--   * Materials for your goals (7063): /ag market materials adds up what your
--     profession goals, item goals and crafting projects still take.
--   * How sure a price is (7064): AuctionPrices.lua rates every price by how
--     new it is and on how many days you've seen it (AP:Confidence); every
--     price line uses it. /ag market confidence lists what to scan again.
--   * Vendor and auction (7065): /ag prices vendor: what a merchant sells for
--     less than it fetches at auction, and what the auction house sells for
--     less than a merchant pays.
--   * Break-even (7066): /ag investment breakeven <profession> [gold]: when
--     a profession pays back what it cost, what's still planned and any sum
--     you name.
--   * What's ahead needs (7067): /ag market demand: what your route, your
--     projects and set-aside items, your goals and the raid you're on take
--     from your bags, and what you're still short.
--   * Farming mix (7068): /ag farmroutes mix: other farms worth time when
--     your best one leans on one item or its prices fall.
--   * Price replay (7069): /ag prices replay <item>: its price, or for a
--     craft its profit, on each day you scanned.
--   * Gold opportunities (7070): /ag market and the dashboard's "Gold to
--     make" row: crafts, sales, flips, merchant buys and farms in one list.
-- Every figure comes from your own scans, the merchants you've seen and the
-- game's own vendor price; nothing is guessed, and estimates say so.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local MI = {}
E.MarketIntel = MI

MI.LOG_MAX = 200        -- items kept in the craft record
MI.AHEAD = 60           -- route steps looked at for what's ahead
MI.ARB_GAIN = 1.2       -- the other side must pay this much more
MI.ARB_MIN = 100        -- and at least this much (copper) each
MI.LEAN = 0.5           -- a farm leaning this much on one item is worth spreading
MI.FALL = -15           -- a top item this many percent down is worth a look
MI.REWARD_HALF = 50000  -- copper that counts as half the reward for an opportunity

local function Now() return E.Now() end
local function Today() return math.floor(Now() / 86400) end
local function AP() return E.AuctionPrices end

function MI.Money(c)
    local W = E.Wealth
    if W and W.Money then return W.Money(c) end
    return tostring(math.floor((tonumber(c) or 0) + 0.5)) .. "c"
end
local Money = MI.Money

local function Name(id)
    local A = AP()
    local b = A and A:Book()
    if b and type(b.names[id]) == "string" then return b.names[id] end
    local WS = E.Workshop
    if WS and WS.Name then
        local ok, n = pcall(WS.Name, id)
        if ok and n then return n end
    end
    return A and A:Name(id) or ("#" .. tostring(id))
end
MI.Name = Name

local function Say(text) E:Print(text) end
local function Run(word, arg)
    local c = E.slashCommands and E.slashCommands[word]
    if c and c.fn then c.fn(arg or "") end
end

-- The note after a price: " - fair" (short) or with its reasons.
local function Note(r, short)
    local A = AP()
    return (A and A.ConfidenceNote) and A.ConfidenceNote(r, short) or ""
end

local function Have(id)
    if not GetItemCount then return 0 end
    return tonumber(Plain(GetItemCount(id, true))) or 0
end

-- What one costs to get (cheapest of a merchant and the auction house) and
-- how sure that is; what one sells for at auction after the cut and how sure.
function MI.CostOf(id)
    local CP = E.CraftProfit
    local each = CP and CP.Cost and CP.Cost(id)
    return each, each and CP.CostConfidence and CP.CostConfidence(id) or nil
end
function MI.SaleOf(id)
    local CP, A = E.CraftProfit, AP()
    local each = CP and CP.Sale and CP.Sale(id)
    return each, each and A and A:Confidence(id) or nil
end

-- 0..1 from copper, for ranking opportunities. Pure.
function MI.Reward(copper)
    copper = math.max(0, tonumber(copper) or 0)
    return copper / (copper + MI.REWARD_HALF)
end

local function GoldGoal()
    local G = E.Goals
    for _, goal in ipairs(G and G.List and G.List() or {}) do
        if goal.kind == "gold" then return goal end
    end
end
local function Relevance() return GoldGoal() and 0.8 or 0.5 end

---------------------------------------------------------------------------
-- Balance sheet (7061)
---------------------------------------------------------------------------

-- o = { snap (Wealth's W.Read), worth(id) -> copper each, reserved = { [id] =
-- { n } }, positions = { { left, cost (what the left ones cost), id } },
-- professions = { [prof] = { spent, earned } }, others = { n, money, goods } }.
-- { gold, goods, setAside, free, invest = { n, cost, worth }, prof = { spent,
-- earned }, others, total }. Pure but for worth.
function MI.Sheet(o)
    local s = o.snap or {}
    local out = { gold = s.money or 0, bags = s.bags or 0, bank = s.bank or 0, hasBank = s.hasBank, unknown = s.unknown or 0 }
    out.goods = out.bags + out.bank
    local aside = 0
    for id, r in pairs(o.reserved or {}) do
        local each = o.worth(id)
        if each and type(r) == "table" and (r.n or 0) > 0 then aside = aside + each * r.n end
    end
    out.setAside = math.min(aside, out.goods)
    out.free = out.goods - out.setAside
    local inv = { n = 0, cost = 0, worth = 0, unknown = 0 }
    for _, p in ipairs(o.positions or {}) do
        if (p.left or 0) > 0 then
            inv.n = inv.n + p.left
            inv.cost = inv.cost + (p.cost or 0)
            local each = p.id and o.worth(p.id)
            if each then inv.worth = inv.worth + each * p.left else inv.unknown = inv.unknown + 1 end
        end
    end
    out.invest = inv
    local prof = { spent = 0, earned = 0, n = 0 }
    for _, p in pairs(o.professions or {}) do
        if type(p) == "table" then
            prof.spent, prof.earned, prof.n = prof.spent + (tonumber(p.spent) or 0), prof.earned + (tonumber(p.earned) or 0), prof.n + 1
        end
    end
    out.prof = prof
    out.others = o.others or { n = 0, money = 0, goods = 0 }
    out.total = out.gold + out.goods + (out.others.money or 0) + (out.others.goods or 0)
    return out
end

function MI.SheetLines(sh, sureLine)
    local lines = {}
    lines[#lines + 1] = (L["Gold: %s."]):format(Money(sh.gold))
    local goods = sh.hasBank and (L["Bags and bank: %s."]):format(Money(sh.goods))
        or (L["Bags: %s (open your bank once to count it)."]):format(Money(sh.goods))
    lines[#lines + 1] = goods
    if sh.setAside > 0 then
        lines[#lines + 1] = (L["Set aside for your crafting projects: %s; free to sell: %s."]):format(Money(sh.setAside), Money(sh.free))
    end
    if sh.invest.n > 0 then
        local line = (L["Auction buys not sold yet: %d items that cost %s, worth about %s now."]):format(sh.invest.n, Money(sh.invest.cost), Money(sh.invest.worth))
        if sh.invest.unknown > 0 then line = line .. " " .. (L["%d without a price."]):format(sh.invest.unknown) end
        lines[#lines + 1] = line
    end
    if sh.prof.n > 0 then
        local net = sh.prof.earned - sh.prof.spent
        lines[#lines + 1] = (L["Professions: spent %s, earned %s (%s)."]):format(Money(sh.prof.spent), Money(sh.prof.earned),
            (net >= 0 and "+" or "-") .. Money(math.abs(net)))
    end
    if (sh.others.n or 0) > 0 then
        lines[#lines + 1] = (L["Your other characters here (%d): %s in gold, %s in bags and banks."]):format(sh.others.n, Money(sh.others.money), Money(sh.others.goods))
    end
    if sh.unknown > 0 then lines[#lines + 1] = (L["%d kinds of item have no price yet: search them at the auction house."]):format(sh.unknown) end
    if sureLine then lines[#lines + 1] = sureLine end
    return lines
end

local function Worth(id)
    local W = E.Wealth
    return W and W.Best(W.PricesOf(id))
end

function MI:BuildSheet()
    local W = E.Wealth
    if not W then return nil end
    local snap = W:Mine()
    local CPJ = E.CraftProjects
    local okR, reserved = false, nil
    if CPJ and CPJ.ReservedNow then okR, reserved = pcall(CPJ.ReservedNow, CPJ) end
    local positions = {}
    local SPd = E.Spending
    if SPd and SPd.Positions and E:GetSetting("recordTrades") == true then
        local A = AP()
        for _, p in ipairs(SPd.Positions(SPd.Journal().list)) do
            if p.left > 0 then
                positions[#positions + 1] = { left = p.left, cost = p.avg * p.left, id = A and A:Find(p.name) }
            end
        end
    end
    local PL = E.ProfessionLedger
    local prof = (PL and PL.Book and E:GetSetting("professionLedger") == true) and PL.Book() or {}
    local others
    local PA = E.ProfAlts
    if PA and PA.Me and AetherGuideDB then
        local ok, _, me = pcall(PA.Me, PA)
        if ok and me then others = W.Others(AetherGuideDB.profChars or {}, AetherGuideDB.characters or {}, me) end
    end
    local sh = MI.Sheet({ snap = snap, worth = Worth, reserved = okR and reserved or {}, positions = positions, professions = prof, others = others })
    local sure = E:GetSetting("priceConfidence") ~= false and W.SureLine and W.SureLine(W.SureShares(snap.items)) or nil
    return sh, MI.SheetLines(sh, sure)
end

function MI:SheetCommand()
    local sh, lines = self:BuildSheet()
    if not sh then return end
    Say((L["Your balance sheet: about %s in all."]):format(Money(sh.total)))
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

---------------------------------------------------------------------------
-- Craft record (part of 7062, off until turned on)
---------------------------------------------------------------------------

E:RegisterSetting({ key = "recordCrafts", section = "professions", default = false,
    label = L["Keep a record of what you craft"],
    tooltip = L["Note what you make and what it was worth at your prices then, for the crafting portfolio (/ag crafts portfolio). The last 200 items are kept; /ag crafts portfolio clear empties it."] })

local function CraftLog()
    if type(AetherGuideCharDB) ~= "table" then return { items = {} } end
    local c = AetherGuideCharDB.craftLog
    if type(c) ~= "table" then c = { items = {} }; AetherGuideCharDB.craftLog = c end
    if type(c.items) ~= "table" then c.items = {} end
    return c
end
MI.CraftLog = CraftLog

-- Note n of an item made, worth `value` and costing `cost` each (either may
-- be nil). The item made longest ago is dropped past max. Pure on the log.
function MI.NoteCraft(log, id, n, value, cost, day, max)
    id, n = tonumber(id), tonumber(n) or 1
    if not id or n <= 0 or n > 1000 then return false end
    local e = log.items[id]
    if not e then
        e = { n = 0, value = 0, cost = 0, priced = 0, first = day }
        log.items[id] = e
    end
    e.n, e.last = e.n + n, day
    if value and cost then
        e.value, e.cost, e.priced = e.value + value * n, e.cost + cost * n, e.priced + n
    end
    local count, oldest, oldestDay = 0, nil, nil
    for iid, x in pairs(log.items) do
        count = count + 1
        if not oldestDay or (x.last or 0) < oldestDay or ((x.last or 0) == oldestDay and iid < oldest) then oldest, oldestDay = iid, x.last or 0 end
    end
    if count > (max or MI.LOG_MAX) and oldest then log.items[oldest] = nil end
    return true
end

-- "You create: [Bolt of Silk Cloth]x2." -> item id, count. Pure but for the
-- game's own strings.
function MI.ParseCreated(msg)
    if type(msg) ~= "string" then return nil end
    local function Pattern(fmt)
        if type(fmt) ~= "string" then return nil end
        local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
        return "^" .. p .. "$"
    end
    local multi = Pattern(LOOT_ITEM_CREATED_SELF_MULTIPLE or "You create: %sx%d.")
    local link, n = msg:match(multi)
    if not link then link = msg:match(Pattern(LOOT_ITEM_CREATED_SELF or "You create: %s.")) end
    local id = link and E.ItemIdOf(link)
    if not id then return nil end
    return id, tonumber(n) or 1
end

local function RecipeOf(id)
    local CP = E.CraftProfit
    for _, list in pairs(CP and CP:Recipes() or {}) do
        local r = type(list) == "table" and list[id]
        if type(r) == "table" and type(r.r) == "table" then return r end
    end
end

-- One craft's materials at your prices: cost (all), or nil and how many lack one.
local function MaterialCost(r)
    local cost, unknown = 0, 0
    for rid, n in pairs(r.r or {}) do
        local each = MI.CostOf(rid)
        if each then cost = cost + each * n else unknown = unknown + 1 end
    end
    if unknown > 0 then return nil, unknown end
    return cost
end

-- Chat line IDs distinguish a repeated event from a second identical craft.
-- Do not collapse messages by their text or timing on clients without IDs.
local recent,nextLine={},1
function MI:OnLoot(msg,line)
    if E:GetSetting("recordCrafts") ~= true then return end
    local id, n = MI.ParseCreated(Plain(msg))
    if not id then return end
    line=Plain(line)
    if type(line)=="number" and line>0 and line<math.huge then
        for _,seen in ipairs(recent) do if seen==line then return end end
        recent[nextLine]=line
        nextLine=nextLine%32+1
    end
    local value, cost = MI.SaleOf(id), nil
    local r = RecipeOf(id)
    if r then
        local c = MaterialCost(r)
        if c then cost = c / math.max(1, r.made or 1) end
    end
    MI.NoteCraft(CraftLog(), id, n, value, cost, Today())
end
E:OnGameEvent("CHAT_MSG_LOOT", "MarketIntel", function(_,msg,...) MI:OnLoot(msg,select(10,...)) end)

---------------------------------------------------------------------------
-- Crafting portfolio (7062)
---------------------------------------------------------------------------

-- Every recipe of yours at your prices, profit or loss: { [prof] = { known,
-- priced, profitable, rows = { { id, name, profit, margin, conf } } } }.
-- recipes = CraftProfit's; sale(id), cost(id), conf(product, reagents). Pure but for those.
function MI.Portfolio(recipes, sale, cost, conf)
    local out = {}
    for prof, list in pairs(recipes or {}) do
        local p = { known = 0, priced = 0, profitable = 0, rows = {} }
        out[prof] = p
        for product, r in pairs(type(list) == "table" and list or {}) do
            if type(r) == "table" then
                p.known = p.known + 1
                local s, c = sale(product), 0
                for rid, n in pairs(r.r or {}) do
                    local each = cost(rid)
                    if not each then c = nil; break end
                    c = c + each * n
                end
                if s and c then
                    p.priced = p.priced + 1
                    local made = tonumber(r.made) or 1
                    local profit = s * made - c
                    if profit > 0 then p.profitable = p.profitable + 1 end
                    p.rows[#p.rows + 1] = { id = product, name = r.name, profit = profit, cost = c, sale = s * made,
                        margin = c > 0 and profit / c or nil, conf = conf and conf(product, r.r) or nil }
                end
            end
        end
        table.sort(p.rows, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.id < b.id end)
    end
    return out
end

-- The craft record in sum: { n, value, cost, priced, kinds, since, top = { id, n } }. Pure.
function MI.LogSum(log)
    local s = { n = 0, value = 0, cost = 0, priced = 0, kinds = 0 }
    for id, e in pairs(log and log.items or {}) do
        s.n, s.kinds = s.n + (e.n or 0), s.kinds + 1
        s.value, s.cost, s.priced = s.value + (e.value or 0), s.cost + (e.cost or 0), s.priced + (e.priced or 0)
        if e.first and (not s.since or e.first < s.since) then s.since = e.first end
        if not s.top or (e.n or 0) > s.top.n or ((e.n or 0) == s.top.n and id < s.top.id) then s.top = { id = id, n = e.n or 0 } end
    end
    return s
end

function MI:PortfolioLines(only)
    local CP = E.CraftProfit
    local lines = {}
    if not CP then return lines end
    local port = MI.Portfolio(CP:Recipes(), CP.Sale, CP.Cost, CP.Confidence)
    local names = {}
    for prof in pairs(port) do
        if not only or prof:lower():find(only:lower(), 1, true) == 1 then names[#names + 1] = prof end
    end
    table.sort(names)
    local PL = E.ProfessionLedger
    for _, prof in ipairs(names) do
        local p = port[prof]
        lines[#lines + 1] = (L["%s: %d recipes known, %d priced, %d sell for more than their materials."]):format(L[prof] or prof, p.known, p.priced, p.profitable)
        local best = p.rows[1]
        if best and best.profit > 0 then
            lines[#lines + 1] = "  " .. (L["Best: %s, about %s profit each (%d%% over materials)"]):format(best.name or Name(best.id), Money(best.profit),
                math.floor((best.margin or 0) * 100 + 0.5)) .. Note(best.conf, true)
        end
        local worst = p.rows[#p.rows]
        if worst and worst.profit < 0 then
            lines[#lines + 1] = "  " .. (L["Sells for less than its materials: %s (%s each)"]):format(worst.name or Name(worst.id), Money(-worst.profit)) .. Note(worst.conf, true)
        end
        if PL and PL.StatusOf and E:GetSetting("professionLedger") == true then
            local ok, st = pcall(PL.StatusOf, PL, prof)
            if ok and st then
                lines[#lines + 1] = "  " .. (L["Costs so far: spent %s, earned %s."]):format(Money(st.spent), Money(st.earned))
            end
        end
    end
    local CPJ = E.CraftProjects
    if CPJ and CPJ.PlanAll and type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.craftProjects) == "table" then
        local WS = E.Workshop
        local ok, plans = pcall(CPJ.PlanAll, AetherGuideCharDB.craftProjects, WS and WS.Have or Have)
        if ok then
            local n, buy, unknown = 0, 0, 0
            for _, x in pairs(plans) do n, buy, unknown = n + 1, buy + (x.sum.cost or 0), unknown + (x.sum.unknown or 0) end
            if n > 0 then
                local line = (L["Crafting projects: %d open, about %s still to buy."]):format(n, Money(buy))
                if unknown > 0 then line = line .. " " .. (L["%d without a price."]):format(unknown) end
                lines[#lines + 1] = line
            end
        end
    end
    if E:GetSetting("recordCrafts") == true then
        local s = MI.LogSum(CraftLog())
        if s.n > 0 then
            local line = (L["You made %d items (%d kinds)"]):format(s.n, s.kinds)
            if s.priced > 0 then
                line = line .. ", " .. (L["worth about %s from %s of materials, at your prices when you made them"]):format(Money(s.value), Money(s.cost))
            end
            lines[#lines + 1] = line .. "."
            if s.top then lines[#lines + 1] = "  " .. (L["Made most: %s (%d)."]):format(Name(s.top.id), s.top.n) end
        else
            lines[#lines + 1] = L["Nothing made since the craft record was turned on."]
        end
    else
        lines[#lines + 1] = L["Turn on \"Keep a record of what you craft\" (Settings, Professions) to see what your crafting made."]
    end
    return lines
end

function MI:PortfolioCommand(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if rest:lower() == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.craftLog = nil end
        return Say(L["Your craft record was cleared."])
    end
    local CP = E.CraftProfit
    if not CP or next(CP:Recipes()) == nil then
        return Say(L["Open your profession window once, so your recipes are known. Prices come from your auction scans."])
    end
    Say(L["Your crafting portfolio, at the prices you've seen:"])
    for _, l in ipairs(self:PortfolioLines(rest ~= "" and rest or nil)) do AetherGuide.Out("  " .. l) end
end

E:RegisterSettingAction({ id = "craftLogClear", section = "professions", label = L["Empty the craft record"],
    tooltip = L["Forget what you've crafted on this character."], button = L["Empty"],
    run = function() if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.craftLog = nil end; Say(L["Your craft record was cleared."]) end })

---------------------------------------------------------------------------
-- Materials for your goals (7063) and what's ahead needs (7067)
---------------------------------------------------------------------------

-- Needs from several activities, added up: needs = { { why, items = { [id]
-- = n } } }; have(id); cost(id) -> each, conf. Rows { id, need, have, short,
-- each, cost, conf, why = { ... } }, the ones you're short of first (dearest
-- first), and { cost, unknown, short }. Pure but for have and cost.
function MI.Needs(needs, have, cost)
    local by, rows = {}, {}
    for _, src in ipairs(needs or {}) do
        for id, n in pairs(src.items or {}) do
            n = tonumber(n) or 0
            if tonumber(id) and n > 0 then
                local r = by[id]
                if not r then r = { id = id, need = 0, why = {} }; by[id] = r; rows[#rows + 1] = r end
                r.need = r.need + n
                local dup = false
                for _, w in ipairs(r.why) do if w == src.why then dup = true end end
                if not dup then r.why[#r.why + 1] = src.why end
            end
        end
    end
    local tot = { cost = 0, unknown = 0, short = 0 }
    for _, r in ipairs(rows) do
        r.have = math.max(0, math.floor(tonumber(have(r.id)) or 0))
        r.short = math.max(0, r.need - r.have)
        if cost and r.short > 0 then
            r.each, r.conf = cost(r.id)
            if r.each then r.cost = r.each * r.short; tot.cost = tot.cost + r.cost else tot.unknown = tot.unknown + 1 end
        end
        if r.short > 0 then tot.short = tot.short + 1 end
    end
    table.sort(rows, function(a, b)
        if (a.short > 0) ~= (b.short > 0) then return a.short > 0 end
        if (a.cost or 0) ~= (b.cost or 0) then return (a.cost or 0) > (b.cost or 0) end
        return a.id < b.id
    end)
    return rows, tot
end

local GATHER = { Mining = true, Herbalism = true, Skinning = true, Fishing = true }

-- What your goals take: crafting skill goals (the recipes to the goal),
-- item goals you can make, and your open crafting projects.
function MI:GoalNeeds()
    local out = {}
    local G, PP = E.Goals, E.ProfessionPlan
    for _, goal in ipairs(G and G.List and G.List() or {}) do
        if goal.kind == "skill" and PP and PP.ShoppingList and not GATHER[goal.what] then
            local skill, cap = PP:Skill(goal.what)
            if skill and skill < goal.target then
                local ok, list, target, complete, conditional = pcall(PP.ShoppingList, PP, goal.what, skill, function() return 0 end, nil, nil, goal.target)
                if ok and #list > 0 then
                    local items = {}
                    for _, it in ipairs(list) do items[it.id] = it.need end
                    local why = (L["%s to %d"]):format(L[goal.what] or goal.what, target or goal.target)
                    if conditional then why = why .. " " .. L["(needs recipes you may not know)"]
                    elseif not complete then why = why .. " " .. L["(stops early)"] end
                    out[#out + 1] = { why = why, items = items }
                end
                if cap and goal.target > cap then out.capNote = (L["%s: train past %d first; the list stops there."]):format(L[goal.what] or goal.what, cap) end
            end
        elseif goal.kind == "item" and goal.what then
            local WS = E.Workshop
            local r = WS and WS.Recipe(goal.what)
            if r and Have(goal.what) < (goal.target or 1) then
                local ok, tree = pcall(WS.Tree, goal.what, (goal.target or 1), { have = function() return 0 end })
                if ok and tree then
                    local sum = WS.Sum(tree)
                    local items = {}
                    for _, b in ipairs(sum.buy) do items[b.id] = (items[b.id] or 0) + b.count end
                    out[#out + 1] = { why = (G.Name and G.Name(goal)) or Name(goal.what), items = items }
                end
            end
        end
    end
    for _, n in ipairs(self:ProjectNeeds()) do out[#out + 1] = n end
    return out
end

-- Each open crafting project: what it takes from your bags and what's left to get.
function MI:ProjectNeeds()
    local out = {}
    local CPJ, WS = E.CraftProjects, E.Workshop
    if not (CPJ and CPJ.PlanAll and WS) or type(AetherGuideCharDB) ~= "table" or type(AetherGuideCharDB.craftProjects) ~= "table" then return out end
    local ok, plans = pcall(CPJ.PlanAll, AetherGuideCharDB.craftProjects, WS.Have)
    if not ok then return out end
    for _, p in ipairs(AetherGuideCharDB.craftProjects.list or {}) do
        local x = plans[p]
        if x then
            local items = {}
            for id, n in pairs(x.sum.stock) do items[id] = (items[id] or 0) + n end
            for _, b in ipairs(x.sum.buy) do items[b.id] = (items[b.id] or 0) + b.count end
            if next(items) then out[#out + 1] = { why = (L["project %s"]):format(tostring(p.name)), items = items } end
        end
    end
    return out
end

local function RowLine(r)
    local why = table.concat(r.why, ", ")
    if r.short <= 0 then return (L["%s: %d (you have %d) - %s"]):format(Name(r.id), r.need, r.have, why) end
    if not r.cost then return (L["%s: %d (you have %d, %d to get) - %s"]):format(Name(r.id), r.need, r.have, r.short, why) end
    return (L["%s: %d (you have %d, %d to get for about %s%s) - %s"]):format(Name(r.id), r.need, r.have, r.short, Money(r.cost), Note(r.conf, true), why)
end
MI.RowLine = RowLine

function MI:MaterialsCommand()
    local needs = self:GoalNeeds()
    if #needs == 0 then
        Say(L["No goal needs materials yet. Set one: /ag goals skill tailoring 150, /ag goals item <item> or /ag project new <name>."])
        if needs.capNote then AetherGuide.Out("  " .. needs.capNote) end
        return
    end
    local rows, tot = MI.Needs(needs, Have, MI.CostOf)
    Say(L["What your goals still take:"])
    for i = 1, math.min(12, #rows) do AetherGuide.Out("  " .. RowLine(rows[i])) end
    if #rows > 12 then AetherGuide.Out("  " .. (L["and %d more"]):format(#rows - 12)) end
    if tot.short > 0 then
        local line = (L["To buy: about %s at your prices."]):format(Money(tot.cost))
        if tot.unknown > 0 then line = line .. " " .. (L["%d have no price yet: search them at the auction house."]):format(tot.unknown) end
        AetherGuide.Out("  " .. line)
    else
        AetherGuide.Out("  " .. L["You hold everything your goals take."])
    end
    if needs.capNote then AetherGuide.Out("  " .. needs.capNote) end
end

-- What's ahead: your route's coming steps, what's set aside (projects and by
-- hand), item goals, and the raid you're on.
function MI:DemandNeeds()
    local out = {}
    local g = E.GetActiveGuide and E:GetActiveGuide()
    if type(g) == "table" and type(g.steps) == "table" then
        local cur = type(AetherGuideCharDB) == "table" and tonumber(AetherGuideCharDB.stepIndex) or 1
        local items = {}
        for i = cur, math.min(#g.steps, cur + MI.AHEAD) do
            local s = g.steps[i]
            local id = type(s) == "table" and tonumber(s.itemId)
            if id and (s.action == "CRAFT" or s.action == "HANDIN" or s.action == "GATHER" or s.action == "BUY" or s.action == "ACQUIRE")
                and (not E.IsStepApplicable or E:IsStepApplicable(s)) and not (E.IsStepSkipped and E:IsStepSkipped(g.id, i)) then
                items[id] = math.max(items[id] or 0, tonumber(s.count) or 1)
            end
        end
        if next(items) then out[#out + 1] = { why = L["your route"], items = items } end
    end
    local CPJ = E.CraftProjects
    if CPJ and CPJ.ReservedNow then
        local ok, res = pcall(CPJ.ReservedNow, CPJ)
        if ok then
            local by = {}
            for id, r in pairs(res) do
                local why = table.concat(r.why or {}, ", ")
                by[why] = by[why] or {}
                by[why][id] = r.need or r.n
            end
            for why, items in pairs(by) do out[#out + 1] = { why = (L["set aside: %s"]):format(why), items = items } end
            table.sort(out, function(a, b) return tostring(a.why) < tostring(b.why) end)
        end
    end
    local G = E.Goals
    local goalItems = {}
    for _, goal in ipairs(G and G.List and G.List() or {}) do
        if goal.kind == "item" and goal.what then goalItems[goal.what] = goal.target or 1 end
    end
    if next(goalItems) then out[#out + 1] = { why = L["your goals"], items = goalItems } end
    local C = E.Consumables
    local data = E.PackData and E:PackData("consumables")
    if C and C.Current and type(data) == "table" then
        local okK, key = pcall(C.Current, C, data)
        local r = okK and key and data[key]
        if type(r) == "table" and type(r.items) == "table" then
            local okR, roles = pcall(C.Roles, C)
            local items = {}
            for _, row in ipairs(r.items) do
                if tonumber(row.id) and (not okR or C.ForRoles(row, roles or {})) then items[row.id] = tonumber(row.n) or 1 end
            end
            if next(items) then out[#out + 1] = { why = (L["the raid (%s)"]):format(tostring(r.raid or key)), items = items } end
        end
    end
    return out
end

-- Food, water and ammo against the amounts set for shopping stops.
function MI:SupplyRows()
    local out = {}
    local Shop = E.Shopping
    if not (Shop and Shop.Targets and Shop.Have and Shop.Wants) then return out end
    local t = Shop:Targets()
    local names = { food = L["food"], water = L["water"], ammo = L["ammo"] }
    for _, kind in ipairs({ "food", "water", "ammo" }) do
        local okW, wants = pcall(Shop.Wants, Shop, kind)
        if okW and wants and (tonumber(t[kind]) or 0) > 0 then
            local okH, have = pcall(Shop.Have, Shop, kind, kind == "ammo" and Shop:AmmoKind() or nil)
            have = okH and tonumber(have) or 0
            if have < t[kind] then out[#out + 1] = { kind = kind, name = names[kind], have = have, need = t[kind] } end
        end
    end
    return out
end

function MI:Demand()
    return MI.Needs(self:DemandNeeds(), Have, MI.CostOf)
end

function MI:DemandCommand()
    local rows, tot = self:Demand()
    local supplies = self:SupplyRows()
    if #rows == 0 and #supplies == 0 then
        return Say(L["Nothing ahead needs materials from your bags: no route items, projects, goals or set-aside items."])
    end
    Say(L["What's ahead needs from your bags:"])
    for i = 1, math.min(12, #rows) do AetherGuide.Out("  " .. RowLine(rows[i])) end
    if #rows > 12 then AetherGuide.Out("  " .. (L["and %d more"]):format(#rows - 12)) end
    for _, s in ipairs(supplies) do
        AetherGuide.Out("  " .. (L["%s: %d of the %d you set (/ag shop)"]):format(s.name, s.have, s.need))
    end
    if tot.short > 0 then
        AetherGuide.Out("  " .. (L["Short of %d; buying them costs about %s at your prices."]):format(tot.short, Money(tot.cost)))
        AetherGuide.Out("  " .. L["/ag reserve <item> <count> sets something aside so you're warned before selling it."])
    else
        AetherGuide.Out("  " .. L["You hold everything listed. /ag sellplan keeps it out of what to sell."])
    end
end

---------------------------------------------------------------------------
-- How sure your prices are (7064)
---------------------------------------------------------------------------

-- How many prices at a house are sure, fair, rough or out of date. Pure but for rate.
function MI.ConfidenceCounts(ids, rate)
    local out = { high = 0, medium = 0, low = 0, none = 0 }
    for id in pairs(ids or {}) do
        local r = rate(id)
        if r then out[r.level] = (out[r.level] or 0) + 1 end
    end
    return out
end

-- Items your plans lean on whose price is rough or out of date (or missing):
-- { { id, conf, why } }. ids = { [id] = why }. Pure but for rate.
function MI.ToRescan(ids, rate)
    local out = {}
    for id, why in pairs(ids or {}) do
        local r = rate(id)
        if not r or r.level == "low" or r.level == "none" then out[#out + 1] = { id = id, conf = r, why = why } end
    end
    table.sort(out, function(a, b)
        local sa, sb = a.conf and a.conf.score or -1, b.conf and b.conf.score or -1
        if sa ~= sb then return sa < sb end
        return a.id < b.id
    end)
    return out
end

function MI:Leaned()
    local ids = {}
    local ok, rows = pcall(MI.Needs, self:GoalNeeds(), Have, nil)
    for _, r in ipairs(ok and rows or {}) do if r.short > 0 then ids[r.id] = L["your goals"] end end
    local okD, drows = pcall(MI.Needs, self:DemandNeeds(), Have, nil)
    for _, r in ipairs(okD and drows or {}) do if r.short > 0 then ids[r.id] = ids[r.id] or L["what's ahead"] end end
    local CP = E.CraftProfit
    local okL, list = false, nil
    if CP and CP.List then okL, list = pcall(CP.List, CP) end
    for i = 1, math.min(5, okL and #list or 0) do
        ids[list[i].id] = ids[list[i].id] or L["a craft that sells"]
        for prof, recipes in pairs(CP:Recipes()) do
            local r = prof == list[i].prof and recipes[list[i].id]
            for rid in pairs(type(r) == "table" and r.r or {}) do ids[rid] = ids[rid] or L["a craft that sells"] end
        end
    end
    return ids
end

local function Rate(id)
    local CP = E.CraftProfit
    local VS = E.VendorStock
    if VS and VS.Price and VS:Price(id) then return CP and CP.CostConfidence and CP.CostConfidence(id) end
    local A = AP()
    return A and A:Confidence(id)
end

function MI:ConfidenceCommand()
    local A = AP()
    local b = A and A:Book()
    local house = b and b.houses[A.MyHouse()] or {}
    local counts = MI.ConfidenceCounts(house, function(id) return A:Confidence(id) end)
    local total = counts.high + counts.medium + counts.low + counts.none
    if total == 0 then return Say(L["No auction prices yet. Browse the auction house: every page you look at is saved."]) end
    Say((L["Your %d auction prices: %d sure, %d fair, %d rough, %d out of date."]):format(total, counts.high, counts.medium, counts.low, counts.none))
    AetherGuide.Out("  " .. (L["Sure means seen on %d days or more in the last %d, the newest in the last %d days."]):format(A.CONF_SCANS, A.FRESH, A.CONF_FRESH))
    local list = MI.ToRescan(self:Leaned(), Rate)
    if #list == 0 then AetherGuide.Out("  " .. L["Every price your plans use is sure or fair."]); return end
    AetherGuide.Out("  " .. L["Scan these again; your plans use them:"])
    for i = 1, math.min(8, #list) do
        local e = list[i]
        AetherGuide.Out(("    %s (%s): %s"):format(Name(e.id), e.why, e.conf and A.ConfidenceText(e.conf) or L["no price yet"]))
    end
end

---------------------------------------------------------------------------
-- Vendor and auction (7065)
---------------------------------------------------------------------------

-- o = { ids = { [id] = true }, merchant(id) -> what a merchant asks,
-- vendorSell(id) -> what a merchant pays (the game's price), auction(id) ->
-- price, conf; cut; limited(id) -> true for limited stock }. Rows { id, way =
-- "toAuction" | "toVendor", buy, sell, gain, conf, limited }, best gain first. Pure.
function MI.Arbitrage(o)
    local out = {}
    for id in pairs(o.ids or {}) do
        local a, conf = o.auction(id)
        if a then
            local m = o.merchant and o.merchant(id)
            local net = a * (1 - (o.cut or 0.05))
            if m and m > 0 and net >= m * MI.ARB_GAIN and net - m >= MI.ARB_MIN then
                out[#out + 1] = { id = id, way = "toAuction", buy = m, sell = a, gain = net - m, conf = conf, limited = o.limited and o.limited(id) or nil }
            end
            local v = o.vendorSell and o.vendorSell(id)
            if v and v > 0 and v >= a * MI.ARB_GAIN and v - a >= MI.ARB_MIN then
                out[#out + 1] = { id = id, way = "toVendor", buy = a, sell = v, gain = v - a, conf = conf }
            end
        end
    end
    table.sort(out, function(x, y) if x.gain ~= y.gain then return x.gain > y.gain end return x.id < y.id end)
    return out
end

local function VendorSell(id)
    if not GetItemInfo then return nil end
    local v = Plain(select(11, GetItemInfo(id)))
    return type(v) == "number" and v > 0 and v or nil
end

local function MerchantAsk(id)
    local VS = E.VendorStock
    local v = VS and VS.Price and VS:Price(id)
    if v then return v end
    local PM = E.ProfMarket
    local b = PM and PM.Bucket and PM.Bucket()
    local e = type(b) == "table" and b[id]
    return type(e) == "table" and type(e.v) == "number" and e.v > 0 and e.v or nil
end

local function Limited(id)
    local VS = E.VendorStock
    local b = VS and VS.Book and VS:Book()
    for _, e in pairs(b and b.items or {}) do if type(e) == "table" and e.item == id then return true end end
    return nil
end

-- Kept a moment: every scanned item is looked at, and the opportunity list asks often.
MI.ARB_CACHE = 30
local arbCache, arbAt
function MI:ArbitrageRows()
    local A = AP()
    if not A then return {} end
    local t = GetTime and GetTime() or Now()
    if arbCache and arbAt and t - arbAt < MI.ARB_CACHE then return arbCache end
    local ids = {}
    local b = A:Book()
    for id in pairs(b and b.houses[A.MyHouse()] or {}) do ids[id] = true end
    arbCache = MI.Arbitrage({ ids = ids, merchant = MerchantAsk, vendorSell = VendorSell, limited = Limited,
        cut = A.CUT[A.MyHouse()], auction = function(id) local p = A:Price(id); return p, p and A:Confidence(id) end })
    arbAt = t
    return arbCache
end

function MI.ArbitrageLine(r)
    local line
    if r.way == "toAuction" then
        line = (L["%s: a merchant sells it for %s, the auction house pays %s (%s more each after the cut)"]):format(Name(r.id), Money(r.buy), Money(r.sell), Money(r.gain))
        if r.limited then line = line .. ", " .. L["limited stock"] end
    else
        line = (L["%s: %s at the auction house, a merchant pays %s (%s more each)"]):format(Name(r.id), Money(r.buy), Money(r.sell), Money(r.gain))
    end
    return line .. Note(r.conf, true)
end

function MI:VendorCommand()
    arbCache = nil
    local rows = self:ArbitrageRows()
    if #rows == 0 then
        return Say(L["No gap between merchants and the auction house yet, from the prices you've seen. Visit merchants and browse the auction house; both are saved."])
    end
    Say(L["Merchants and the auction house, where one pays clearly more (your prices; check before you buy):"])
    for i = 1, math.min(10, #rows) do AetherGuide.Out(("  %d. %s"):format(i, MI.ArbitrageLine(rows[i]))) end
end

---------------------------------------------------------------------------
-- Break-even (7066)
---------------------------------------------------------------------------

-- o = { spent, earned (so far), planned (more you expect to spend), profit
-- (each sale of your best craft), perDay (what you've earned a day) }.
-- { owed, sales, days, done }. Pure.
function MI.BreakEven(o)
    local owed = (tonumber(o.spent) or 0) + (tonumber(o.planned) or 0) - (tonumber(o.earned) or 0)
    local out = { owed = owed }
    if owed <= 0 then out.done = true; return out end
    if (tonumber(o.profit) or 0) > 0 then out.sales = math.ceil(owed / o.profit) end
    if (tonumber(o.perDay) or 0) > 0 then out.days = math.ceil(owed / o.perDay) end
    return out
end

-- What the recipes to the next milestone (or a skill) cost at your prices:
-- cost, items without a price, target.
function MI:PlannedCost(prof, goal)
    local PP = E.ProfessionPlan
    if not (PP and PP.Skill and PP.ShoppingList) then return nil end
    local skill, cap = PP:Skill(prof)
    if not skill then return nil end
    local ok, list, target = pcall(PP.ShoppingList, PP, prof, skill, nil, nil, cap, goal)
    if not ok or not target or #list == 0 then return nil end
    local cost, unknown, confs = 0, 0, {}
    for _, it in ipairs(list) do
        local each, conf = MI.CostOf(it.id)
        if each then cost = cost + each * (it.need - it.have); confs[#confs + 1] = conf else unknown = unknown + 1 end
    end
    local A = AP()
    return cost, unknown, target, A and A.Weakest(confs)
end

local function ProfName(text)
    text = tostring(text or ""):lower()
    if text == "" then return nil end
    local pools = {}
    local PL, CP = E.ProfessionLedger, E.CraftProfit
    for prof in pairs(PL and PL.Book and PL.Book() or {}) do pools[#pools + 1] = prof end
    for prof in pairs(CP and CP:Recipes() or {}) do pools[#pools + 1] = prof end
    table.sort(pools)
    for _, prof in ipairs(pools) do if prof:lower():find(text, 1, true) == 1 then return prof end end
    return text:sub(1, 1):upper() .. text:sub(2)
end

function MI:BreakEvenCommand(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local gold = tonumber(rest:match("(%d+)%s*$"))
    local prof = ProfName(rest:gsub("%s*%d+%s*$", ""))
    if not prof then return Say(L["Which profession? /ag investment breakeven tailoring, or add a sum: /ag investment breakeven tailoring 50"]) end
    local PL = E.ProfessionLedger
    local st = PL and PL.StatusOf and E:GetSetting("professionLedger") == true and PL:StatusOf(prof) or nil
    local CP = E.CraftProfit
    local okB, rows = false, nil
    if CP and CP.List then okB, rows = pcall(CP.List, CP, prof) end
    local best = okB and rows and rows[1]
    local planned, unknown, target, pconf = self:PlannedCost(prof)
    local extra = gold and gold * 10000 or 0
    local res = MI.BreakEven({ spent = st and st.spent or 0, earned = st and st.earned or 0, planned = (planned or 0) + extra,
        profit = best and best.profit, perDay = st and st.perDay })
    Say((L["%s: when it pays you back"]):format(L[prof] or prof))
    if st then
        AetherGuide.Out("  " .. (L["So far: spent %s, earned %s."]):format(Money(st.spent), Money(st.earned)))
    else
        AetherGuide.Out("  " .. L["Costs so far aren't noted: /ag investment on starts noting them."])
    end
    if planned and planned > 0 then
        local line = (L["The recipes to %d take about %s more in materials at your prices"]):format(target, Money(planned)) .. Note(pconf, true) .. "."
        if unknown and unknown > 0 then line = line .. " " .. (L["%d without a price."]):format(unknown) end
        AetherGuide.Out("  " .. line)
    end
    if extra > 0 then AetherGuide.Out("  " .. (L["With the %s you named."]):format(Money(extra))) end
    if res.done then AetherGuide.Out("  " .. (L["It has paid you back: %s ahead."]):format(Money(-res.owed))); return end
    AetherGuide.Out("  " .. (L["To break even: %s."]):format(Money(res.owed)))
    if res.sales then
        AetherGuide.Out("  " .. (L["About %d sales of %s (%s profit each at your prices)"]):format(res.sales, best.name or Name(best.id), Money(best.profit)) .. Note(best.conf, true) .. ".")
    else
        AetherGuide.Out("  " .. L["None of your crafts sells for more than its materials at your prices yet, so no count of sales can be given."])
    end
    if res.days then AetherGuide.Out("  " .. (L["At your pace so far (%s a day): about %d days."]):format(Money(st.perDay), res.days)) end
    AetherGuide.Out("  " .. L["An estimate from your own scans: prices change."])
end

---------------------------------------------------------------------------
-- Farming mix (7068)
---------------------------------------------------------------------------

-- rows = GoldPlans' farm rows, best first; trend(id) -> percent against the
-- last scans or nil. { best, reasons = { text }, alts = { { row, loss, why } },
-- mix = { perHour, share (of the best's top item) } }. Pure but for trend.
function MI.Diversify(rows, trend)
    local best = rows and rows[1]
    if not best then return nil end
    local out = { best = best, reasons = {}, alts = {} }
    if best.top and (best.topShare or 0) >= MI.LEAN then
        out.reasons[#out.reasons + 1] = { kind = "lean", share = best.topShare, id = best.top }
    end
    local pct = best.top and trend and trend(best.top)
    if pct and pct <= MI.FALL then out.reasons[#out.reasons + 1] = { kind = "fall", pct = pct, id = best.top } end
    if (best.riskyShare or 0) > 0.5 then out.reasons[#out.reasons + 1] = { kind = "swing" } end
    for i = 2, #rows do
        local r = rows[i]
        if not (best.top and r.top == best.top) then
            local why
            if r.top and best.top then why = "other"
            elseif (r.coinShare or 0) >= 0.5 then why = "coins" else why = "other" end
            local rp = r.top and trend and trend(r.top)
            out.alts[#out.alts + 1] = { row = r, loss = math.max(0, best.perHour - r.perHour), why = why, trend = rp }
        end
    end
    local alt = out.alts[1]
    if alt then
        -- Two parts on the best farm, one on the other.
        out.mix = { perHour = (2 * best.perHour + alt.row.perHour) / 3,
            share = (2 * (best.topShare or 0) + ((alt.row.top == best.top) and (alt.row.topShare or 0) or 0)) / 3 }
    end
    return out
end

local function Pct(x) local p = math.floor(math.abs(x) + 0.5); return (x >= 0 and "+" or "-") .. p .. "%" end

function MI:DiversifyLines()
    local GP = E.GoldPlans
    if not (GP and GP.Rows) then return nil end
    local rows = GP:Rows()
    local A = AP()
    local trend = function(id) if not A then return nil end local _, _, pct = A:Trend(id); return pct end
    local d = MI.Diversify(rows, trend)
    if not d then return nil end
    local lines = {}
    lines[#lines + 1] = (L["Your best farm: %s, %s an hour."]):format(GP.RowName(d.best), Money(d.best.perHour))
    for _, r in ipairs(d.reasons) do
        if r.kind == "lean" then
            lines[#lines + 1] = (L["%d%% of it comes from %s: if that price drops, so does the farm."]):format(math.floor(r.share * 100 + 0.5), Name(r.id))
        elseif r.kind == "fall" then
            lines[#lines + 1] = (L["%s is %s against its last scans."]):format(Name(r.id), Pct(r.pct))
        elseif r.kind == "swing" then
            lines[#lines + 1] = L["Most of its value is from prices that swing."]
        end
    end
    for i = 1, math.min(3, #d.alts) do
        local a = d.alts[i]
        local line = (L["Also worth time: %s, %s an hour (%s less)"]):format(GP.RowName(a.row), Money(a.row.perHour), Money(a.loss))
        if a.why == "coins" then line = line .. ", " .. L["mostly coins, so prices don't move it"]
        elseif a.row.top then line = line .. ", " .. (L["mostly %s"]):format(Name(a.row.top)) end
        if a.trend and a.trend >= 10 then line = line .. ", " .. (L["its price is %s"]):format(Pct(a.trend)) end
        lines[#lines + 1] = line .. "."
    end
    if d.mix then
        lines[#lines + 1] = (L["Two hours on your best for one on the next: about %s an hour, and less riding on one item."]):format(Money(d.mix.perHour))
    end
    local un = GP.Unmeasured and GP:Unmeasured(rows) or {}
    if #un > 0 then
        local names = {}
        for i = 1, math.min(3, #un) do names[#names + 1] = tostring(un[i].title or un[i].id) end
        lines[#lines + 1] = (L["Not measured yet, worth a try: %s."]):format(table.concat(names, ", "))
    end
    if #d.reasons == 0 and #d.alts == 0 then
        lines[#lines + 1] = L["Measure another farm (/ag farm start) to have something to switch to."]
    end
    return lines, d
end

function MI:DiversifyCommand()
    local lines = self:DiversifyLines()
    if not lines then
        return Say(L["Nothing measured yet. Follow a gathering route or a gold farm for ten minutes, or time a farm with /ag farm start."])
    end
    Say(L["Spreading your farming (from your own measured farms):"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

---------------------------------------------------------------------------
-- Price replay (7069)
---------------------------------------------------------------------------

-- Price on day d from a history: the latest scan on or before d, no older
-- than fresh days. Pure.
function MI.PriceOn(h, d, fresh)
    for i = #(h or {}), 1, -1 do
        local e = h[i]
        if e[1] <= d then
            if d - e[1] <= (fresh or 14) then return e[2] end
            return nil
        end
    end
    return nil
end

-- o = { product, made, reagents = { [id] = n } (nil for a plain item),
-- history(id) -> { { day, price } }, cut, fresh }. For each day any of them
-- was scanned (with every price known): { day, price } for an item, or
-- { day, cost, sale, profit } for a craft. And a summary { first, last, low,
-- high, avg, n }. Pure but for history.
function MI.Replay(o)
    local days, seen = {}, {}
    local function AddDays(id)
        for _, e in ipairs(o.history(id) or {}) do
            if not seen[e[1]] then seen[e[1]] = true; days[#days + 1] = e[1] end
        end
    end
    AddDays(o.product)
    for rid in pairs(o.reagents or {}) do AddDays(rid) end
    table.sort(days)
    local rows = {}
    local ph = o.history(o.product) or {}
    for _, d in ipairs(days) do
        local price = MI.PriceOn(ph, d, o.fresh)
        if not o.reagents then
            if price then rows[#rows + 1] = { day = d, value = price } end
        else
            local cost = 0
            for rid, n in pairs(o.reagents) do
                local p = MI.PriceOn(o.history(rid), d, o.fresh)
                if not p then cost = nil; break end
                cost = cost + p * n
            end
            if cost and price then
                local sale = price * (1 - (o.cut or 0.05)) * (o.made or 1)
                rows[#rows + 1] = { day = d, cost = cost, sale = sale, value = sale - cost }
            elseif cost then
                rows[#rows + 1] = { day = d, cost = cost }
            end
        end
    end
    local sum = { n = 0, total = 0 }
    for _, r in ipairs(rows) do
        local v = r.value
        if v then
            sum.n, sum.total = sum.n + 1, sum.total + v
            if not sum.low or v < sum.low.value then sum.low = r end
            if not sum.high or v > sum.high.value then sum.high = r end
            sum.first = sum.first or r
            sum.last = r
        end
        if r.cost then
            sum.costFirst = sum.costFirst or r
            sum.costLast = r
        end
    end
    sum.avg = sum.n > 0 and sum.total / sum.n or nil
    return rows, sum
end

local function DayText(day)
    local D = E.Dates
    local when = D and D.Date and D:Date(day * 86400 + 43200)
    if when and when ~= "" then return when end
    local ago = Today() - day
    return ago == 0 and L["today"] or ago == 1 and L["yesterday"] or (L["%d days ago"]):format(ago)
end

local function Signed(c) return (c >= 0 and "" or "-") .. Money(math.abs(c)) end

function MI:ReplayLines(id)
    local A = AP()
    if not A then return {} end
    local r = RecipeOf(id)
    local rows, sum = MI.Replay({ product = id, made = r and r.made or 1, reagents = r and r.r or nil, fresh = A.FRESH,
        cut = A.CUT[A.MyHouse()], history = function(i) return A:History(i) end })
    local lines = {}
    if sum.n == 0 and not sum.costFirst then return lines end
    local what = r and L["Profit per craft"] or L["Price"]
    if sum.n > 0 then
        lines[#lines + 1] = (L["%s over %d scanned days: %s at first (%s), now %s."]):format(what, sum.n, Signed(sum.first.value), DayText(sum.first.day), Signed(sum.last.value))
        lines[#lines + 1] = (L["Lowest %s (%s), highest %s (%s), average %s."]):format(Signed(sum.low.value), DayText(sum.low.day),
            Signed(sum.high.value), DayText(sum.high.day), Signed(sum.avg))
        if sum.avg ~= 0 then
            local pct = (sum.last.value - sum.avg) / math.abs(sum.avg) * 100
            lines[#lines + 1] = (L["Now: %s against its average."]):format(Pct(pct))
        end
    end
    if r and sum.costFirst and sum.costLast and sum.costFirst ~= sum.costLast and sum.costFirst.cost > 0 then
        local pct = (sum.costLast.cost - sum.costFirst.cost) / sum.costFirst.cost * 100
        lines[#lines + 1] = (L["Its materials cost %s on %s and %s now (%s)."]):format(Money(sum.costFirst.cost), DayText(sum.costFirst.day),
            Money(sum.costLast.cost), Pct(pct))
    end
    local recent = {}
    for i = math.max(1, #rows - 4), #rows do
        local x = rows[i]
        if x.value then recent[#recent + 1] = ("%s %s"):format(DayText(x.day), Signed(x.value)) end
    end
    if #recent > 1 then lines[#lines + 1] = (L["Last scans: %s."]):format(table.concat(recent, ", ")) end
    return lines
end

function MI:ReplayCommand(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local CQ, A = E.CraftQueue, AP()
    local id = (CQ and CQ.Find and CQ:Find(rest)) or (A and A:Find(rest))
    if not id then return Say(L["Which item? Shift-click it or type its name as the auction house shows it."]) end
    local lines = self:ReplayLines(id)
    if #lines == 0 then return Say((L["No scans of %s yet. Search for it at an auction house on a few days."]):format(Name(id))) end
    Say((L["%s, from your scans:"]):format(Name(id)))
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

---------------------------------------------------------------------------
-- Gold opportunities (7070): sources for the Adventure Director, the
-- "Gold to make" row on the dashboard, and /ag market.
---------------------------------------------------------------------------

local function CanMake(r)
    local n
    for rid, need in pairs(r.r or {}) do
        local can = math.floor(Have(rid) / math.max(1, need))
        n = n and math.min(n, can) or can
    end
    return n or 0
end

E:RegisterOpportunitySource("market.crafts", function(ctx)
    local CP = E.CraftProfit
    if not (CP and CP.List) then return {} end
    local rows = CP:List()
    local out = {}
    for _, row in ipairs(rows) do
        if #out >= 3 then break end
        local r = CP:Recipes()[row.prof]
        r = r and r[row.id]
        local can = r and math.min(CanMake(r), 20) or 0
        if can > 0 then
            out[#out + 1] = { id = "market.craft:" .. row.id, kind = "craft", title = (L["Make %d %s"]):format(can, row.name or Name(row.id)),
                why = (L["about %s profit at your prices"]):format(Money(row.profit * can)) .. Note(row.conf, true),
                minutes = 5 + can / 6, difficulty = 1, reward = MI.Reward(row.profit * can), relevance = Relevance(),
                verified = false, command = "/ag crafts", gold = row.profit * can, conf = row.conf }
        end
    end
    return out
end)

E:RegisterOpportunitySource("market.sell", function()
    local W = E.Wealth
    if not (W and W.SellPlanCached) then return {} end
    local plan = W:SellPlanCached()
    local out = {}
    if #plan.auction > 0 and plan.auctionTotal > 0 then
        out[#out + 1] = { id = "market.sell:auction", kind = "sell", title = (L["Put %d items on the auction house"]):format(#plan.auction),
            why = (L["about %s after the cut, from your scans"]):format(Money(plan.auctionTotal)), minutes = 10, difficulty = 1,
            reward = MI.Reward(plan.auctionTotal), relevance = Relevance(), verified = false, command = "/ag sellplan", gold = plan.auctionTotal }
    end
    if #plan.vendor > 0 and plan.vendorTotal > 0 then
        out[#out + 1] = { id = "market.sell:vendor", kind = "sell", title = (L["Sell %d items to a merchant"]):format(#plan.vendor),
            why = (L["%s at the game's prices"]):format(Money(plan.vendorTotal)), minutes = 3, difficulty = 1,
            reward = MI.Reward(plan.vendorTotal), relevance = Relevance(), verified = true, command = "/ag sellplan", gold = plan.vendorTotal }
    end
    return out
end)

E:RegisterOpportunitySource("market.trade", function()
    local A = AP()
    if not (A and A.Flips) then return {} end
    local out = {}
    for i, e in ipairs(A:Flips()) do
        if i > 2 then break end
        local conf = A.Weakest({ A:Confidence(e.id, e.from), A:Confidence(e.id, e.to) })
        out[#out + 1] = { id = "market.flip:" .. e.id, kind = "trade", title = (L["Flip %s"]):format(e.name or Name(e.id)),
            why = (L["%s more each after the cut"]):format(Money(e.gain)) .. Note(conf, true), minutes = 20, difficulty = 2,
            reward = MI.Reward(e.gain * 5), relevance = Relevance(), verified = false, command = "/ag prices flip", gold = e.gain, conf = conf }
    end
    for i, r in ipairs(MI:ArbitrageRows()) do
        if i > 2 then break end
        out[#out + 1] = { id = "market.vendor:" .. r.way .. ":" .. r.id, kind = "trade",
            title = r.way == "toAuction" and (L["Buy %s from a merchant to sell at auction"]):format(Name(r.id))
                or (L["Buy %s at auction to sell to a merchant"]):format(Name(r.id)),
            why = (L["%s more each"]):format(Money(r.gain)) .. Note(r.conf, true), minutes = 15, difficulty = 1,
            reward = MI.Reward(r.gain * 5), relevance = Relevance(), verified = false, command = "/ag prices vendor", gold = r.gain, conf = r.conf }
    end
    return out
end)

E:RegisterOpportunitySource("market.farms", function()
    local GP = E.GoldPlans
    if not (GP and GP.Rows) then return {} end
    local rows = GP:Rows()
    local out = {}
    local A = AP()
    local d = MI.Diversify(rows, function(id) if not A then return nil end local _, _, p = A:Trend(id); return p end)
    if not d then return out end
    local sure = GP.Sureness(d.best)
    out[#out + 1] = { id = "market.farm:" .. tostring(d.best.id), kind = "farm", title = (L["Farm %s"]):format(GP.RowName(d.best)),
        why = (L["%s an hour, your best measured farm"]):format(Money(d.best.perHour)), minutes = 60, difficulty = 1,
        reward = MI.Reward(d.best.perHour), relevance = Relevance(), verified = sure == "good", command = "/ag farmroutes", gold = d.best.perHour }
    local alt = d.alts[1]
    if alt and #d.reasons > 0 then
        out[#out + 1] = { id = "market.farm:" .. tostring(alt.row.id), kind = "farm", title = (L["Farm %s"]):format(GP.RowName(alt.row)),
            why = L["spreads your farming over other items"], minutes = 60, difficulty = 1,
            reward = MI.Reward(alt.row.perHour), relevance = Relevance() * 0.9, verified = GP.Sureness(alt.row) == "good",
            command = "/ag farmroutes mix", gold = alt.row.perHour }
    end
    return out
end)

MI.SOURCES = { ["market.crafts"] = true, ["market.sell"] = true, ["market.trade"] = true, ["market.farms"] = true }

-- Every gold opportunity, ranked like the rest (E:Opportunities).
function MI:Opportunities(limit)
    local Asc = E.Ascension
    local out = {}
    for id in pairs(MI.SOURCES) do
        local fn = Asc and Asc.sources[id]
        local ok, list = false, nil
        if fn then ok, list = pcall(fn, {}) end
        for _, o in ipairs(ok and type(list) == "table" and list or {}) do
            o.source = id
            o.score = Asc.Score(o)
            if not (Asc.dismissed and Asc.dismissed[o.id]) then out[#out + 1] = o end
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return tostring(a.id) < tostring(b.id) end)
    for i = #out, (limit or 99) + 1, -1 do out[i] = nil end
    return out
end

function MI.OpportunityLine(o)
    local line = o.title
    if o.why then line = line .. ": " .. o.why end
    if o.verified == false and E:GetSetting("priceConfidence") ~= false and not o.conf then line = line .. " " .. L["(an estimate)"] end
    if o.command then line = line .. " (" .. o.command .. ")" end
    return line
end

local ICON = { craft = "Interface\\Icons\\Trade_BlackSmithing", sell = "Interface\\Icons\\INV_Misc_Bag_08",
    trade = "Interface\\Icons\\INV_Misc_Coin_02", farm = "Interface\\Icons\\INV_Misc_Map_01" }

MI.CACHE = 20
local cache, cacheAt
function MI.HomeItems()
    local t = GetTime and GetTime() or Now()
    if cache and cacheAt and t - cacheAt < MI.CACHE then return cache end
    local items = {}
    for _, o in ipairs(MI:Opportunities(4)) do
        local word, arg = tostring(o.command or ""):match("^/ag%s+(%S+)%s*(.*)$")
        items[#items + 1] = { text = o.title, icon = ICON[o.kind] or "Interface\\Icons\\INV_Misc_Coin_01",
            tip = function() return o.title, { { text = o.why or "" }, { text = o.command or "" } } end,
            click = function() if word then Run(word, arg) end end }
    end
    cache, cacheAt = items, t
    return items
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "goldOpportunities", order = 75, head = L["Gold to make"], items = MI.HomeItems })
end

function MI:DashboardCommand()
    local W = E.Wealth
    if W and W.Lines then
        local ok, s = pcall(W.Lines, W)
        if ok and s then Say((L["You're worth about %s. Gold to make, best first:"]):format(Money(s.total))) end
    end
    local list = self:Opportunities(8)
    if #list == 0 then
        AetherGuide.Out("  " .. L["Nothing yet. Browse the auction house, open your profession windows and measure a farm: everything here comes from what you've seen."])
    end
    for i, o in ipairs(list) do AetherGuide.Out(("  %d. %s"):format(i, MI.OpportunityLine(o))) end
    AetherGuide.Out("  " .. L["More: /ag market sheet, crafts, materials, demand, confidence, vendor, farms, breakeven <profession>, replay <item>."])
end

---------------------------------------------------------------------------
-- "item price" knowledge: universal search and the Knowledge Center
---------------------------------------------------------------------------

-- Items you've priced whose name holds the query. names = { [id] = name };
-- price(id) -> copper, conf. Pure but for price.
function MI.SearchPrices(names, query, limit, price)
    local out = {}
    query = tostring(query or ""):lower()
    if query == "" then return out end
    for id, name in pairs(names or {}) do
        local lower = type(name) == "string" and name:lower()
        if lower and lower:find(query, 1, true) then
            local p, conf = price(id)
            local detail = p and ((L["%s each"]):format(Money(p)) .. Note(conf, true)) or L["no recent price"]
            out[#out + 1] = { kind = "item price", id = id, title = name, detail = detail,
                command = "/ag prices " .. name, score = (lower == query and 1) or (lower:sub(1, #query) == query and 0.8) or 0.5 }
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.title < b.title end)
    for i = #out, (limit or 20) + 1, -1 do out[i] = nil end
    return out
end

E:RegisterKnowledgeProvider("item price", {
    search = function(query, limit)
        local A = AP()
        local b = A and A:Book()
        if not b then return {} end
        return MI.SearchPrices(b.names, query, limit, function(id) local p = A:Price(id); return p, p and A:Confidence(id) end)
    end,
    inspect = function(id)
        local A = AP()
        id = tonumber(id)
        if not (A and id) then return nil end
        local lines = A:ItemLines(id)
        for _, l in ipairs(MI:ReplayLines(id)) do lines[#lines + 1] = l end
        for _, r in ipairs(MI:ArbitrageRows()) do if r.id == id then lines[#lines + 1] = MI.ArbitrageLine(r) end end
        return lines
    end,
})

---------------------------------------------------------------------------
-- Side panel: at a merchant, the auction house or the mailbox; while crafting
---------------------------------------------------------------------------

local SPn = E.SidePanel
if SPn and SPn.AddRows then
    SPn:AddRows(function(context)
        if context == "trading" then
            local rows = {}
            local ok, list = pcall(MI.Demand, MI)
            local parts = {}
            for _, r in ipairs(ok and list or {}) do
                if r.short > 0 and #parts < 3 then parts[#parts + 1] = ("%s %d"):format(Name(r.id), r.short) end
            end
            if #parts > 0 then rows[#rows + 1] = { text = (L["Still needed for what's ahead: %s"]):format(table.concat(parts, ", ")) } end
            rows[#rows + 1] = { word = "market", label = L["Gold to make"] }
            return rows
        elseif context == "crafting" then
            return { { word = "crafts", label = L["Crafting portfolio"], rest = "portfolio" } }
        end
    end)
end

---------------------------------------------------------------------------
-- /ag market
---------------------------------------------------------------------------

local SUB = {
    sheet = function() MI:SheetCommand() end,
    crafts = function(rest) MI:PortfolioCommand(rest) end,
    portfolio = function(rest) MI:PortfolioCommand(rest) end,
    materials = function() MI:MaterialsCommand() end,
    demand = function() MI:DemandCommand() end,
    confidence = function() MI:ConfidenceCommand() end,
    vendor = function() MI:VendorCommand() end,
    farms = function() MI:DiversifyCommand() end,
    breakeven = function(rest) MI:BreakEvenCommand(rest) end,
    replay = function(rest) MI:ReplayCommand(rest) end,
}
MI.SUB = SUB

E:RegisterSlash("market", function(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local fn = SUB[(word or ""):lower()]
    if fn then return fn(arg) end
    MI:DashboardCommand()
end, L["gold to make and your market: /ag market, or sheet, crafts, materials, demand, confidence, vendor, farms, breakeven <profession>, replay <item>"])
