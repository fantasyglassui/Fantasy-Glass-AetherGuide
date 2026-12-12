-- AetherGuide/ProfessionLedger.lua
-- What a profession has cost you, and when it pays you back (6.0 #6036).
-- Off until you turn it on (Settings, Professions). Then, per character
-- and per profession, it notes:
--   * spent: training at a profession trainer, recipes and materials you
--     buy from a merchant, and auction buyouts of them;
--   * earned: auction sales of things the profession makes, when you take
--     the money from the mail.
-- A material counts for the profession of yours whose recipes take it.
-- /ag investment [profession] says where you stand and, from your own
-- pace or your best-selling craft at your prices, when it pays you back.
-- Each profession keeps its last 100 entries; /ag investment clear starts over.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain
local WS = E.Workshop
if not WS then return end

local PL = {}
E.ProfessionLedger = PL

PL.KEEP = 100   -- entries kept per profession
PL.KINDS = { "training", "recipes", "materials", "sales" }
PL.KIND_NAMES = { training = L["training"], recipes = L["recipes"], materials = L["materials"], sales = L["sales"] }

local Say = WS.Say

E:RegisterSetting({ key = "professionLedger", section = "professions", default = false,
    label = L["Note what your professions cost and earn"],
    tooltip = L["Note training, recipes and materials you buy and the auction sales of what you make, so /ag investment can say when a profession pays you back. Kept on your computer; /ag investment clear starts over."] })

local function On() return E:GetSetting("professionLedger") == true end

local function Book()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.profLedger) ~= "table" then AetherGuideCharDB.profLedger = {} end
    return AetherGuideCharDB.profLedger
end
PL.Book = Book

---------------------------------------------------------------------------
-- Noting (pure on the book passed in)
---------------------------------------------------------------------------

-- kind: "training", "recipes", "materials" (spent) or "sales" (earned).
function PL.Note(book, prof, kind, amount, item, now)
    amount = tonumber(amount)
    if type(prof) ~= "string" or prof == "" or not amount or amount <= 0 or amount ~= amount or amount > 1e10 then return false end
    local p = book[prof]
    if type(p) ~= "table" then p = { spent = 0, earned = 0, by = {}, log = {}, first = now }; book[prof] = p end
    amount = math.floor(amount + 0.5)
    if kind == "sales" then p.earned = p.earned + amount else p.spent = p.spent + amount end
    p.by[kind] = (p.by[kind] or 0) + amount
    p.log[#p.log + 1] = { t = now, k = kind, a = amount, i = item }
    while #p.log > PL.KEEP do table.remove(p.log, 1) end
    p.last = now
    return true
end

-- Where a profession stands: { spent, earned, net, days, perDay, payDays,
-- sales = n needed of the best craft, best } or nil. best = { name, profit }
-- from CraftProfit at your prices. Pure.
function PL.Status(p, now, best)
    if type(p) ~= "table" then return nil end
    local out = { spent = p.spent or 0, earned = p.earned or 0, by = p.by or {} }
    out.net = out.earned - out.spent
    out.days = math.max(0, ((now or 0) - (p.first or now or 0)) / 86400)
    if out.net < 0 then
        local left = -out.net
        if out.earned > 0 and out.days >= 1 then
            out.perDay = out.earned / out.days
            out.payDays = math.ceil(left / out.perDay)
        end
        if best and best.profit and best.profit > 0 then
            out.best = best
            out.sales = math.ceil(left / best.profit)
        end
    end
    return out
end

function PL.Lines(prof, st)
    local lines = {}
    lines[#lines + 1] = (L["%s: spent %s, earned %s."]):format(L[prof] or prof, WS.Money(st.spent), WS.Money(st.earned))
    local parts = {}
    for _, k in ipairs(PL.KINDS) do
        if (st.by[k] or 0) > 0 and k ~= "sales" then parts[#parts + 1] = ("%s %s"):format(PL.KIND_NAMES[k], WS.Money(st.by[k])) end
    end
    if #parts > 0 then lines[#lines + 1] = (L["Spent on: %s."]):format(table.concat(parts, ", ")) end
    if st.net >= 0 then
        lines[#lines + 1] = (L["It has paid you back: %s ahead."]):format(WS.Money(st.net))
    else
        lines[#lines + 1] = (L["%s still to earn back."]):format(WS.Money(-st.net))
        if st.payDays then
            lines[#lines + 1] = (L["At your pace (%s a day) it pays you back in about %d days."]):format(WS.Money(st.perDay), st.payDays)
        end
        if st.sales then
            local AP = E.AuctionPrices
            local note = (AP and AP.ConfidenceNote and st.best.conf) and AP.ConfidenceNote(st.best.conf, true) or ""
            lines[#lines + 1] = (L["Or sell %d %s (about %s profit each at your prices)."]):format(st.sales, tostring(st.best.name), WS.Money(st.best.profit)) .. note
        end
        if not st.payDays and not st.sales then
            lines[#lines + 1] = L["Sell what you make at the auction house to start earning it back. /ag crafts shows what sells for more than its materials."]
        end
    end
    return lines
end

---------------------------------------------------------------------------
-- Which profession an item belongs to
---------------------------------------------------------------------------

local function MyProfessions()
    local B = E.Branches
    local out = {}
    if not (B and B.GetProfessionSkill) then return out end
    for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring",
        "Cooking", "First Aid", "Mining", "Herbalism", "Skinning", "Fishing", "Jewelcrafting", "Inscription" }) do
        local ok, skill = pcall(B.GetProfessionSkill, B, prof)
        if ok and skill then out[prof] = true end
    end
    return out
end

-- The profession of yours an item is for: a recipe item's own profession, or
-- the one whose recipes take it. mine = { [prof] = true }; recipes from the
-- pack and your windows. Pure.
function PL.ProfFor(id, mine, data, windows)
    local ri = data.recipeItems and data.recipeItems[id]
    if type(ri) == "table" and ri.profession and mine[ri.profession] then return ri.profession, "recipes" end
    local hits = {}
    for _, r in pairs(data.recipes or {}) do
        if type(r) == "table" and mine[r.profession] then
            for _, it in ipairs(r.reagents or {}) do if it[1] == id then hits[r.profession] = true end end
        end
    end
    for prof, list in pairs(windows or {}) do
        if mine[prof] and type(list) == "table" then
            for _, r in pairs(list) do
                if type(r) == "table" and type(r.r) == "table" and r.r[id] then hits[prof] = true end
            end
        end
    end
    local names = {}
    for prof in pairs(hits) do names[#names + 1] = prof end
    table.sort(names)
    if names[1] then return names[1], "materials" end
    return nil
end

-- The profession of yours that makes an item, by its name: only from a
-- recipe the game confirmed, from a profession window (windows) or what this
-- character's window and learned recipes showed (known, RecipeCollection's
-- record). The pack's data alone doesn't say you make it (6.0 final #04). Pure.
function PL.MakerOf(name, mine, data, windows, known)
    if type(name) ~= "string" then return nil end
    for prof, list in pairs(windows or {}) do
        if mine[prof] and type(list) == "table" then
            for _, r in pairs(list) do if type(r) == "table" and r.name == name then return prof end end
        end
    end
    local RC = E.RecipeCollection
    for spell, r in pairs(data.recipes or {}) do
        if type(r) == "table" and mine[r.profession] and r.name == name and type(known) == "table" and RC
            and RC.IsKnown(known[r.profession], { spell = spell, name = r.name }) then
            return r.profession
        end
    end
    return nil
end

local function Data() return E.ProfData and E.ProfData.data or {} end
local function Windows() return E.CraftProfit and E.CraftProfit:Recipes() or {} end

---------------------------------------------------------------------------
-- What the game tells us
---------------------------------------------------------------------------

function PL:OnTrainerBuy(index)
    if not On() or not (IsTradeskillTrainer and Plain(IsTradeskillTrainer())) then return end
    local cost = GetTrainerServiceCost and Plain((GetTrainerServiceCost(index)))
    local prof = GetTrainerServiceSkillLine and Plain(GetTrainerServiceSkillLine(index))
    if not prof or prof == "" then
        -- The trainer's own profession: the one of yours its window is for.
        local name = GetTrainerServiceInfo and Plain((GetTrainerServiceInfo(index)))
        local mine = MyProfessions()
        if name then for p in pairs(mine) do if name:find(p, 1, true) then prof = p end end end
    end
    if prof and cost and cost > 0 then PL.Note(Book(), prof, "training", cost, nil, E.Now()) end
end

function PL:OnMerchantBuy(index, qty)
    if not On() or not (GetMerchantItemLink and GetMerchantItemInfo) then return end
    local id = E.ItemIdOf(Plain(GetMerchantItemLink(index)))
    local _, _, price, stack = GetMerchantItemInfo(index)
    price, stack = Plain(price), Plain(stack)
    if not (id and type(price) == "number" and price > 0) then return end
    stack = (type(stack) == "number" and stack > 0) and stack or 1
    local cost = qty and price / stack * qty or price
    local prof, kind = PL.ProfFor(id, MyProfessions(), Data(), Windows())
    if prof then PL.Note(Book(), prof, kind, cost, id, E.Now()) end
end

function PL:OnAuctionBid(kind, index, bid)
    if not On() or not GetAuctionItemInfo then return end
    local _, _, _, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = GetAuctionItemInfo(kind or "list", index)
    buyout, id, bid = Plain(buyout), Plain(id), Plain(bid)
    if not (id and type(buyout) == "number" and buyout > 0 and type(bid) == "number" and bid >= buyout) then return end
    local prof, k = PL.ProfFor(id, MyProfessions(), Data(), Windows())
    if prof then PL.Note(Book(), prof, k, buyout, id, E.Now()) end
end

function PL:OnTakeMoney(index)
    if not On() or not (GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
    local kind, itemName = GetInboxInvoiceInfo(index)
    kind, itemName = Plain(kind), Plain(itemName)
    if kind ~= "seller" then return end
    local money = Plain(select(5, GetInboxHeaderInfo(index)))
    local RC = E.RecipeCollection
    local prof = PL.MakerOf(itemName, MyProfessions(), Data(), Windows(), RC and RC.Known and RC.Known() or nil)
    if prof and type(money) == "number" and money > 0 then PL.Note(Book(), prof, "sales", money, itemName, E.Now()) end
end

local hooked = false
function PL:Hook()
    if hooked or not hooksecurefunc then return end
    hooked = true
    local function Hook(name, fn)
        if type(_G[name]) == "function" then hooksecurefunc(name, E:Guard("profession ledger", fn)) end
    end
    Hook("BuyTrainerService", function(index) PL:OnTrainerBuy(index) end)
    Hook("BuyMerchantItem", function(index, qty) PL:OnMerchantBuy(index, qty) end)
    Hook("PlaceAuctionBid", function(kind, index, bid) PL:OnAuctionBid(kind, index, bid) end)
    Hook("TakeInboxMoney", function(index) PL:OnTakeMoney(index) end)
end

-- Hooks go in only once it's turned on.
E:RegisterCallback("ENGINE_READY", function() if On() then PL:Hook() end end)
E:RegisterCallback("SETTING_CHANGED", function(key, value) if key == "professionLedger" and value == true then PL:Hook() end end)

---------------------------------------------------------------------------
-- Commands and pages
---------------------------------------------------------------------------

local function Best(prof)
    local CP = E.CraftProfit
    if not (CP and CP.List) then return nil end
    local ok, rows = pcall(CP.List, CP, prof)
    local r = ok and rows and rows[1]
    if not r then return nil end
    return { name = r.name or WS.Name(r.id), profit = r.profit, conf = r.conf, id = r.id }
end

function PL:StatusOf(prof)
    return PL.Status(Book()[prof], E.Now(), Best(prof))
end

function PL:Clear()
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.profLedger = nil end
end

E:RegisterSettingAction({ id = "professionLedgerClear", section = "professions", label = L["Start the profession costs over"],
    tooltip = L["Forget what your professions have cost and earned on this character."], button = L["Start over"],
    run = function() PL:Clear(); Say(L["Profession costs and earnings start over."]) end })

E:RegisterSlash("investment", function(rest)
    rest = tostring(rest or ""):match("^%s*(.-)%s*$")
    if rest:lower() == "clear" then PL:Clear(); return Say(L["Profession costs and earnings start over."]) end
    -- 7.0 #7066: the break-even calculator (MarketIntel.lua).
    if rest:lower():match("^breakeven") and E.MarketIntel then return E.MarketIntel:BreakEvenCommand(rest:sub(10)) end
    if not On() then
        Say(L["Turn on \"Note what your professions cost and earn\" in Settings, Professions (or /ag investment on)."])
        if rest:lower() ~= "on" then return end
    end
    if rest:lower() == "on" then
        E:SetSetting("professionLedger", true)
        PL:Hook()
        return Say(L["Noting what your professions cost and earn from now on."])
    end
    local book = Book()
    local names = {}
    for prof in pairs(book) do
        if rest == "" or prof:lower():find(rest:lower(), 1, true) == 1 then names[#names + 1] = prof end
    end
    table.sort(names)
    if #names == 0 then return Say(L["Nothing noted yet. Train, buy materials or sell what you make, then look again."]) end
    for _, prof in ipairs(names) do
        local lines = PL.Lines(prof, PL:StatusOf(prof))
        Say(lines[1])
        for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
    end
end, L["what a profession has cost you and when it pays you back (/ag investment on, clear)"])

WS:AddSkillRows(function(prof, rows)
    if not On() then return end
    local st = PL:StatusOf(prof)
    if not st then return end
    local lines = PL.Lines(prof, st)
    WS.Row(rows, lines[1], nil, table.concat(lines, "\n", 2))
end)

WS:AddHomeRows(function(rows)
    if not On() then
        WS.Row(rows, L["What your professions cost: /ag investment on"], nil, L["Off until you turn it on."])
        return
    end
    local names = {}
    for prof in pairs(Book()) do names[#names + 1] = prof end
    table.sort(names)
    for _, prof in ipairs(names) do
        local lines = PL.Lines(prof, PL:StatusOf(prof))
        WS.Row(rows, lines[1], nil, table.concat(lines, "\n", 2))
    end
end)
