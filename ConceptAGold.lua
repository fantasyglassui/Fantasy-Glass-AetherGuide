-- AetherGuide/ConceptAGold.lua
-- Concept A: the Gold view (development overlay 9). Everything is read from
-- the gold modules as they are:
--   Wealth.lua       your gold, bags and bank at the prices you've seen, and
--                    what to sell (the sell plan)
--   Spending.lua     where your gold went (only with "Record where your gold
--                    goes" on) and the investment journal (only with "Keep
--                    an investment journal" on)
--   TradingDesk.lua  your watchlist
--   MarketIntel.lua  gold chances (crafts, sales, trades, farms)
--   GoldPlans.lua    your measured farms and the gold goal (Goals.lua)
-- With a recorder off it says so and nothing is recorded or made up: an
-- unknown price or total stays unknown. Nothing here buys, sells, posts or
-- trades. The one change it makes is the gold goal, through /ag goldgoal.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting
local Card = C.Card

C.GOLD_ROWS = 4
C.GOLD_MAX = 1000000

local function Action(label, word, arg) return { label = label, run = function() C:Launch(word, arg) end } end
local function Page(label, key) return { label = label, run = function() C:OpenEmbedded(key, label) end } end
local function RecordingSettings() return { label = L["Recording settings"], run = function() C:Classic("settings", "gear") end } end

-- Copper in the game's coin words, or "unknown".
function C.GoldText(c)
    c = Finite(c)
    if not c then return L["unknown"] end
    local W = E.Wealth
    local t = W and W.Money and Str(Safe(W.Money, c)) or ""
    if t ~= "" then return t end
    local a = math.floor(math.abs(c) + 0.5)
    return (c < 0 and "-" or "") .. ("%dg %ds %dc"):format(math.floor(a / 10000), math.floor(a % 10000 / 100), a % 100)
end

local function Strings(list, max)
    local out = {}
    for _, v in ipairs(type(list) == "table" and list or {}) do
        if type(v) == "string" and v ~= "" then
            out[#out + 1] = v
            if #out >= max then break end
        end
    end
    return out
end

local function Today()
    local now = Finite(Safe(E.Now))
    return now and math.floor(now / 86400)
end

-- Your gold, bags and bank (Wealth.lua's own lines).
function C:WalletLines()
    local W = E.Wealth
    if W and W.Lines then
        local _, lines = Safe(W.Lines, W)
        local out = Strings(lines, C.MAX_ROWS)
        if #out > 0 then return out end
    end
    local money = GetMoney and Finite(U.Plain(Safe(GetMoney)))
    return { (L["Gold: %s"]):format(C.GoldText(money)), L["Bags and bank: unknown (no prices to go by)."] }
end

-- Where gold went in the last 30 days: only what Spending.lua recorded.
function C:LedgerLines()
    if Setting("recordSpending") ~= true then
        return { L["Recording where your gold goes is off, so nothing is recorded."] }, false
    end
    local SP = E.Spending
    local days = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.spending
    local today = Today()
    local t = SP and SP.Totals and type(days) == "table" and today and Safe(SP.Totals, days, today, 30)
    if type(t) ~= "table" or (Finite(t.days) or 0) == 0 then return { L["Nothing recorded yet."] }, true end
    local out = Strings(SP.SummaryLines and Safe(SP.SummaryLines, t, (L["The last %d days"]):format(30)), C.GOLD_ROWS)
    if #out == 0 then out[1] = L["Nothing recorded yet."] end
    return out, true
end

function C:WatchLines()
    local TD = E.TradingDesk
    local store = type(AetherGuideDB) == "table" and AetherGuideDB.tradeDesk
    local out = {}
    if TD and TD.Watched and TD.WatchLine and type(store) == "table" then
        for _, id in ipairs(Safe(TD.Watched, store) or {}) do
            local line = Str(Safe(TD.WatchLine, TD, id))
            if line ~= "" then out[#out + 1] = line end
            if #out >= C.GOLD_ROWS then break end
        end
    end
    if #out == 0 then out[1] = L["Nothing on your watchlist."] end
    return out
end

function C:OpportunityLines()
    local MI = E.MarketIntel
    local out = {}
    if MI and MI.Opportunities and MI.OpportunityLine then
        for _, o in ipairs(Safe(MI.Opportunities, MI, C.GOLD_ROWS) or {}) do
            local line = type(o) == "table" and Str(Safe(MI.OpportunityLine, o)) or ""
            if line ~= "" then out[#out + 1] = line end
        end
    end
    if #out == 0 then out[1] = L["No gold chances from the prices you've seen."] end
    return out
end

function C:FarmLines()
    local GP = E.GoldPlans
    local out = {}
    if GP and GP.Rows and GP.RowLine then
        for _, r in ipairs(Safe(GP.Rows, GP) or {}) do
            local line = Str(Safe(GP.RowLine, r))
            if line ~= "" then out[#out + 1] = line end
            if #out >= C.GOLD_ROWS then break end
        end
    end
    if #out == 0 then out[1] = L["No farm measured yet. /ag farm start measures one."] end
    return out
end

local KINDS = { buy = L["Bought"], sell = L["Sold"], dep = L["Deposit"] }
-- The newest entries of the investment journal (only when it's on).
function C:TransactionLines()
    if Setting("recordTrades") ~= true then
        return { L["The investment journal is off, so nothing is recorded."] }, false
    end
    local j = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.investments
    local list = type(j) == "table" and type(j.list) == "table" and j.list or {}
    local out = {}
    for i = #list, math.max(1, #list - C.GOLD_ROWS + 1), -1 do
        local e = list[i]
        if type(e) == "table" and KINDS[e.k] then
            out[#out + 1] = (L["%s: %s x%d, %s"]):format(KINDS[e.k], Str(e.name), Finite(e.n) or 1, C.GoldText(e.c))
        end
    end
    if #out == 0 then out[1] = L["Nothing in the journal yet."] end
    return out, true
end

function C:SellLines()
    local W = E.Wealth
    local plan = W and W.SellPlanCached and Safe(W.SellPlanCached, W)
    if type(plan) ~= "table" then return { L["No sell plan right now."] } end
    local line = W.PlanSummary and Str(Safe(W.PlanSummary, plan)) or ""
    if line == "" then return { L["No sale recommendations from available prices. Unpriced items may still have value."] } end
    return { line, L["Estimates from the prices you've seen; nothing is sold for you."] }
end

-- Your gold goal (Goals.lua), how far you are and GoldPlans' next step.
function C:GoldGoal()
    local G = E.Goals
    for _, g in ipairs(G and G.List and Safe(G.List) or {}) do
        if type(g) == "table" and g.kind == "gold" and Finite(g.target) and g.target > 0 then return g end
    end
    return nil
end

function C:GoalLines()
    local goal = self:GoldGoal()
    if not goal then return { L["No gold goal yet."] }, nil end
    local money = GetMoney and Finite(U.Plain(Safe(GetMoney)))
    local out = { (L["%s of %s"]):format(C.GoldText(money), C.GoldText(goal.target)) }
    local GP = E.GoldPlans
    local nextText = GP and GP.NextText and Str(Safe(GP.NextText, GP, goal)) or ""
    if nextText ~= "" then out[#out + 1] = nextText end
    return out, money and Clamp(money / goal.target, 0, 1) or nil
end

function C:GoldCards()
    local ledger, spending = self:LedgerLines()
    local trades, journal = self:TransactionLines()
    local goal, share = self:GoalLines()
    local function Ledger() return spending and Action(L["Expenses"], "expenses", "30") or RecordingSettings() end
    local function Journal() return journal and Action(L["Investment journal"], "invest", "") or RecordingSettings() end
    return {
        Card(L["Your gold"], self:WalletLines(), { Action(L["Wealth"], "wealth", ""), Action(L["Balance sheet"], "market", "sheet") },
            nil, nil, nil, "wallet"),
        Card(L["Income and spending"], ledger, { Ledger() }, nil, nil, nil, "ledger"),
        Card(L["Watchlist"], self:WatchLines(), { Page(L["Trading desk"], "@market") }, nil, nil, nil, "watch"),
        Card(L["Gold chances"], self:OpportunityLines(), { Action(L["Crafting portfolio"], "market", "portfolio"),
            Page(L["Crafting projects"], "@projects") }, nil, nil, nil, "gold"),
        Card(L["Farming routes"], self:FarmLines(), { Action(L["Farming routes"], "farmroutes", ""),
            Action(L["What an hour costs"], "oppcost", "") }, nil, nil, nil, "farming"),
        Card(L["Recent trades"], trades, { Journal() }, nil, nil, nil, "ledger"),
        Card(L["Sell or keep"], self:SellLines(), { Action(L["Sell plan"], "sellplan", "") }, nil, nil, nil, "sell"),
        Card(L["Gold goal"], goal, { Page(L["Set a gold goal"], "@goldgoal"), Action(L["Price calendar"], "pricecal", "") },
            share, nil, nil, "goal"),
    }
end

---------------------------------------------------------------------------
-- Setting the gold goal (the box under the page): "250" or "250 in 7".
---------------------------------------------------------------------------
-- The whole gold and the days, or nil. Pure.
function C.ParseGoldGoal(text)
    text = Str(text)
    local gold, days = text:match("^%s*(%d+)%s+in%s+(%d+)%s*$")
    if not gold then gold = text:match("^%s*(%d+)%s*$") end
    gold, days = tonumber(gold), tonumber(days)
    if not gold or gold < 1 or gold > C.GOLD_MAX then return nil end
    if days and (days < 1 or days > 365) then return nil end
    return gold, days
end

C.CARD_PAGES = C.CARD_PAGES or {}
C.CARD_PAGES["@goldgoal"] = function()
    local goal = C:GoldGoal()
    return { Card(L["Set a gold goal"], {
        L["Type the gold you want, like 250, or 250 in 7 for a week, then Set."],
        goal and (L["Now: %s"]):format(C.GoldText(goal.target)) or L["No gold goal yet."],
        L["It changes your gold goal (/ag goals). Nothing is bought or sold."],
    }, { { label = L["Back"], run = function() C:SetTab("gold") end } }, nil, nil, nil, "goal") }
end
C.EMBED_TITLES["@goldgoal"] = L["Set a gold goal"]

C.INPUT_PAGES["@goldgoal"] = { label = L["Set"],
    initial = function() local g = C:GoldGoal(); return g and tostring(math.floor(g.target / 10000)) or "" end,
    submit = function(text)
        local gold, days = C.ParseGoldGoal(text)
        if not gold then return C:PageFail(L["Type whole gold from 1 to 1000000, like 250 or 250 in 7."]) end
        local cmd = E.slashCommands and E.slashCommands.goldgoal
        if not (cmd and type(cmd.fn) == "function" and E.Goals) then return C:PageFail(L["That tool isn't in this version."]) end
        local ok, err = pcall(cmd.fn, days and (gold .. " in " .. days) or tostring(gold))
        if not ok then U.Report("gold goal", err) end
        local g = C:GoldGoal()
        if not (g and g.target == gold * 10000) then return C:PageFail(L["The gold goal didn't change. /ag goals shows your goals."]) end
        C.embedded = nil
        C:SetTab("gold")
        C:Notify((L["Gold goal: %s."]):format(C.GoldText(g.target)))
        return true
    end }
