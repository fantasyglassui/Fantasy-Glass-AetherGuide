-- AetherGuide/CraftProfit.lua
-- Crafting profit list (roadmap #187, with the Gold maker pack): which of
-- your recipes sell for more than their materials today. Recipes are learned
-- from your profession window (what each makes and needs, saved per
-- account); prices from your own auction scans (AuctionPrices.lua) and the
-- vendor prices you've seen (VendorStock.lua). Nothing is guessed: a recipe
-- with an unknown price is left out and counted.
--   /ag crafts [profession]
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local CP = {}
Engine.CraftProfit = CP

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- { [profession] = { [productId] = { name, made, r = { [reagentId] = count } } } }
function CP:Recipes()
    if type(AetherGuideDB) ~= "table" then return {} end
    AetherGuideDB.craftRecipes = type(AetherGuideDB.craftRecipes) == "table" and AetherGuideDB.craftRecipes or {}
    return AetherGuideDB.craftRecipes
end

-- made: what one craft makes for sure (the low end); madeMax: the high end
-- when a craft makes a varying number (9.0 N071: never an average).
function CP:Learn(prof, product, name, made, reagents, madeMax)
    if not (prof and product and next(reagents or {})) then return end
    local all = self:Recipes()
    all[prof] = all[prof] or {}
    made = math.max(1, math.floor(tonumber(made) or 1))
    madeMax = tonumber(madeMax)
    madeMax = madeMax and math.floor(madeMax) > made and math.floor(madeMax) or nil
    all[prof][product] = { name = name, made = made, madeMax = madeMax, r = reagents }
end

function CP:ScanWindow()
    if not (GetTradeSkillLine and GetNumTradeSkills and GetTradeSkillInfo) then return 0 end
    local prof = Plain((GetTradeSkillLine()))
    if not prof or prof == "UNKNOWN" then return 0 end
    local learned = 0
    for i = 1, (Plain(GetNumTradeSkills()) or 0) do
        local name, kind = GetTradeSkillInfo(i)
        name, kind = Plain(name), Plain(kind)
        local product = kind ~= "header" and GetTradeSkillItemLink and Engine.ItemIdOf(Plain(GetTradeSkillItemLink(i)))
        if product then
            local lo, hi = GetTradeSkillNumMade(i)
            lo, hi = Plain(lo) or 1, Plain(hi) or Plain(lo) or 1
            local reagents, complete = {}, true
            for j = 1, (Plain(GetTradeSkillNumReagents(i)) or 0) do
                local _, _, need = GetTradeSkillReagentInfo(i, j)
                local rid = Engine.ItemIdOf(Plain(GetTradeSkillReagentItemLink(i, j)))
                need = Plain(need)
                if rid and need then reagents[rid] = need else complete = false end
            end
            if complete then
                self:Learn(prof, product, name, lo, reagents, hi)
                learned = learned + 1
            end
        end
    end
    return learned
end

-- Cheapest known price of an item: a vendor's or the auction house's.
function CP.Cost(id)
    local v = Engine.VendorStock and Engine.VendorStock:Price(id)
    local a = Engine.AuctionPrices and Engine.AuctionPrices:Price(id)
    if v and a then return math.min(v, a) end
    return v or a
end

-- How sure a material's cost is (7.0 #7064): the merchant's price is sure;
-- an auction price is rated by AuctionPrices. nil with no price.
function CP.CostConfidence(id)
    local v = Engine.VendorStock and Engine.VendorStock:Price(id)
    local AP = Engine.AuctionPrices
    local a = AP and AP:Price(id)
    if v and (not a or v <= a) then return AP and AP.RateVendor and AP.RateVendor() or { level = "high", score = 1, vendor = true } end
    return a and AP.Confidence and AP:Confidence(id) or nil
end

-- A craft's rating: the weakest of its sale and its materials' costs.
function CP.Confidence(product, reagents)
    local AP = Engine.AuctionPrices
    if not (AP and AP.Weakest) then return nil end
    local list = { AP:Confidence(product) }
    for rid in pairs(reagents or {}) do list[#list + 1] = CP.CostConfidence(rid) end
    return AP.Weakest(list)
end

-- What a craft sells for: the auction price less the house's cut.
function CP.Sale(id)
    local AP = Engine.AuctionPrices
    local p = AP and AP:Price(id)
    return p and p * (1 - AP.CUT[AP.MyHouse()])
end

-- { rows (profit > 0, best first), unknown = recipes left out }
function CP:List(only)
    local rows, unknown = {}, 0
    for prof, recipes in pairs(self:Recipes()) do
        if not only or prof:lower() == only:lower() then
            for product, r in pairs(recipes) do
                local sale, cost = self.Sale(product), 0
                for rid, n in pairs(r.r or {}) do
                    local c = self.Cost(rid)
                    if not c then cost = nil; break end
                    cost = cost + c * n
                end
                if sale and cost then
                    local profit = sale * (r.made or 1) - cost
                    if profit > 0 then
                        rows[#rows + 1] = { id = product, prof = prof, name = r.name, profit = profit, cost = cost, sale = sale * (r.made or 1),
                            conf = self.Confidence(product, r.r) }
                    end
                else
                    unknown = unknown + 1
                end
            end
        end
    end
    table.sort(rows, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end; return a.id < b.id end)
    return rows, unknown
end

local pending = false
local events = AetherGuide:EventFrame("CraftProfit")
AetherGuide.SafeRegister(events, "TRADE_SKILL_SHOW")
AetherGuide.SafeRegister(events, "TRADE_SKILL_UPDATE")
events:SetScript("OnEvent", Engine:Guard("craft profit", function()
    if pending then return end
    pending = true
    local run = function() pending = false; CP:ScanWindow() end
    if C_Timer and C_Timer.After then C_Timer.After(1, Engine:Guard("craft profit scan", run)) else run() end
end))

Engine:RegisterSlash("crafts", function(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    -- 7.0 #7062: the crafting portfolio (MarketIntel.lua).
    if rest:lower():match("^portfolio") and Engine.MarketIntel then return Engine.MarketIntel:PortfolioCommand(rest:sub(10)) end
    if next(CP:Recipes()) == nil then
        return Say(L["open your profession window once, so your recipes are known. Prices come from your auction scans."])
    end
    local rows, unknown = CP:List(rest ~= "" and rest or nil)
    local money = Engine.AuctionPrices and Engine.AuctionPrices.Money or tostring
    if #rows == 0 then
        Say(L["none of your crafts sells for more than its materials, from the prices you've seen."])
    else
        Say(L["crafts that sell for more than their materials (auction cut taken off):"])
        for i = 1, math.min(10, #rows) do
            local r = rows[i]
            AetherGuide.Out(("  %d. %s (%s): %s"):format(i, r.name or ("item " .. r.id), r.prof,
                (L["%s profit (sells for %s, materials %s)"]):format(money(r.profit), money(r.sale), money(r.cost))
                .. (Engine.AuctionPrices and Engine.AuctionPrices.ConfidenceNote and Engine.AuctionPrices.ConfidenceNote(r.conf, true) or "")))
        end
    end
    if unknown > 0 then
        AetherGuide.Out("  " .. (L["%d recipes left out: a price is missing. Search their items at the auction house."]):format(unknown))
    end
end, L["your crafts that sell for more than their materials, from your own price scans"])
