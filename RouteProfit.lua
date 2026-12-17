-- AetherGuide/RouteProfit.lua
-- Gold an hour on farming and gathering loops (4.5, with the Professions and
-- Gold maker packs). While a repeatable guide is active (the gathering
-- routes, the gold farms, the daily gold loop), what you loot and the time
-- you spend on it are saved for that guide, per account. What it earned is
-- worked out when you look, from the prices you have seen yourself: your own
-- auction scans (after the house's cut), or the game's vendor price when an
-- item has no auction price. Time only counts while you keep looting or
-- moving through the loop: a break of more than a few minutes isn't counted.
--   /ag routegold   your loops, best gold an hour first
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local RP = {}
Engine.RouteProfit = RP

RP.IDLE = 300        -- seconds: a longer gap between two things you did isn't time on the loop
RP.MIN_TIME = 600    -- seconds on a loop before its gold an hour is shown

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(math.floor(c)) end
    return tostring(math.floor(c)) .. "c"
end

-- { [guideId] = { seconds, money, runs, items = { [id] = count }, last } }
function RP:Book()
    if type(AetherGuideDB) ~= "table" then return {} end
    AetherGuideDB.routeProfit = type(AetherGuideDB.routeProfit) == "table" and AetherGuideDB.routeProfit or {}
    return AetherGuideDB.routeProfit
end

function RP:Entry(id)
    local b = self:Book()
    local e = b[id]
    if type(e) ~= "table" then
        e = { seconds = 0, money = 0, runs = 0, items = {} }
        b[id] = e
    end
    return e
end

-- The repeatable guide you're on, or nil.
function RP:ActiveLoop()
    local g = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if type(g) == "table" and g.repeatable and g.id then return g end
end

-- Something happened on the loop at `now`: time since the last thing counts,
-- unless it was a break.
-- 9.0 (N087): a break is left out of the time, and marked: how many, the
-- seconds left out and the loop steps they happened at (gapAt, at most
-- RP.MAX_GAP_STEPS steps), so the comparison says which runs had downtime.
RP.MAX_GAP_STEPS = 30
function RP:Tick(id, now)
    local e = self:Entry(id)
    now = now or Engine.Now()
    if e.last and now > e.last then
        local gap = now - e.last
        if gap <= self.IDLE then
            e.seconds = e.seconds + gap
        else
            e.breaks = (e.breaks or 0) + 1
            e.idle = (e.idle or 0) + gap
            if e.at then
                e.gapAt = type(e.gapAt) == "table" and e.gapAt or {}
                local n = 0
                for _ in pairs(e.gapAt) do n = n + 1 end
                if e.gapAt[e.at] or n < self.MAX_GAP_STEPS then e.gapAt[e.at] = (e.gapAt[e.at] or 0) + 1 end
            end
        end
    end
    e.last = now
    return e
end

-- The markers on a loop's numbers: { { kind = "downtime", n, seconds, steps
-- = { idx } }, { kind = "missing", n } (items with no price), { kind =
-- "short", seconds } (too little time to compare) }. Pure.
function RP.Markers(e, unknown, minTime)
    local out = {}
    if type(e) ~= "table" then return out end
    if (e.breaks or 0) > 0 then
        local steps = {}
        for idx in pairs(type(e.gapAt) == "table" and e.gapAt or {}) do steps[#steps + 1] = idx end
        table.sort(steps)
        out[#out + 1] = { kind = "downtime", n = e.breaks, seconds = e.idle or 0, steps = steps }
    end
    if (unknown or 0) > 0 then out[#out + 1] = { kind = "missing", n = unknown } end
    if (e.seconds or 0) < (minTime or RP.MIN_TIME) then out[#out + 1] = { kind = "short", seconds = e.seconds or 0 } end
    return out
end

function RP.MarkerText(m)
    if m.kind == "downtime" then
        local text = (L["%d breaks left out (%d min)"]):format(m.n, math.floor((m.seconds or 0) / 60 + 0.5))
        if #m.steps > 0 then
            local parts = {}
            for i, idx in ipairs(m.steps) do if i <= 5 then parts[#parts + 1] = tostring(idx) end end
            text = text .. " " .. (L["at steps %s"]):format(table.concat(parts, ", "))
        end
        return text
    elseif m.kind == "missing" then
        return (L["%d items with no price yet"]):format(m.n)
    elseif m.kind == "short" then
        return (L["only %d min timed"]):format(math.floor((m.seconds or 0) / 60))
    end
end

function RP:Loot(id, itemId, count, now)
    itemId, count = tonumber(itemId), tonumber(count) or 1
    if not (id and itemId and count > 0) then return end
    local e = self:Tick(id, now)
    e.items[itemId] = (e.items[itemId] or 0) + count
end

function RP:Coins(id, copper, now)
    copper = tonumber(copper)
    if not (id and copper and copper > 0) then return end
    local e = self:Tick(id, now)
    e.money = e.money + copper
end

-- A step back to the start of the loop is one more run round it.
function RP:Step(id, idx, prevIdx, now)
    local e = self:Tick(id, now)
    if prevIdx and idx and idx < prevIdx then e.runs = e.runs + 1 end
    e.at = tonumber(idx) or e.at
end

-- What one item sells for, from what you've seen: your auction scans less
-- the cut, or the game's vendor price. nil when neither is known.
function RP.Worth(itemId)
    local AP = Engine.AuctionPrices
    local p = AP and AP:Price(itemId)
    if p then return p * (1 - AP.CUT[AP.MyHouse()]) end
    if GetItemInfo then
        local sell = Plain(select(11, GetItemInfo(itemId)))
        if type(sell) == "number" and sell > 0 then return sell end
    end
    return nil
end

-- copper earned, and how many kinds of item have no price yet.
function RP:Value(e)
    local total, unknown = tonumber(e.money) or 0, 0
    for id, n in pairs(e.items or {}) do
        local w = self.Worth(id)
        if w then total = total + w * n else unknown = unknown + 1 end
    end
    return total, unknown
end

-- Every loop with enough time on it, best gold an hour first.
function RP:List()
    local rows = {}
    for id, e in pairs(self:Book()) do
        if type(e) == "table" and (e.seconds or 0) >= self.MIN_TIME then
            local value, unknown = self:Value(e)
            rows[#rows + 1] = { id = id, perHour = value * 3600 / e.seconds, minutes = e.seconds / 60,
                                runs = e.runs or 0, unknown = unknown, markers = RP.Markers(e, unknown) }
        end
    end
    table.sort(rows, function(a, b) if a.perHour ~= b.perHour then return a.perHour > b.perHour end; return a.id < b.id end)
    return rows
end

function RP:Line(id)
    local e = self:Book()[id]
    if type(e) ~= "table" or (e.seconds or 0) < self.MIN_TIME then return nil end
    local value, unknown = self:Value(e)
    local text = (L["about %s an hour over %d minutes"]):format(Money(value * 3600 / e.seconds), math.floor(e.seconds / 60 + 0.5))
    if (e.runs or 0) > 0 then
        text = text .. (L[", %d minutes a round"]):format(math.floor(e.seconds / 60 / e.runs + 0.5))
    end
    if unknown > 0 then text = text .. (L[" (%d items with no price yet)"]):format(unknown) end
    return AetherGuide:ThemeText(L["|cffffd966Your runs:|r "]) .. text
end

-- Under the first step of a loop and its "go round again" steps.
Engine:RegisterNoteLine("routeProfit", function(step, guide, idx)
    if type(guide) ~= "table" or not guide.repeatable or type(step) ~= "table" then return nil end
    if idx ~= 1 and step.action ~= "GATHER_LOOP" then return nil end
    return RP:Line(guide.id)
end, 16)

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------
local function PatternFrom(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%d%%%$", "%%"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

-- (item id, count) from a chat line saying you looted or received an item.
function RP.ParseLoot(msg)
    msg = Plain(msg)
    if type(msg) ~= "string" then return nil end
    local multi = { LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.", LOOT_ITEM_PUSHED_SELF_MULTIPLE or "You receive item: %sx%d." }
    for _, fmt in ipairs(multi) do
        local p = PatternFrom(fmt)
        local link, n
        if p then link, n = msg:match(p) end
        if link and tonumber(n) then return Engine.ItemIdOf(link), tonumber(n) end
    end
    local single = { LOOT_ITEM_SELF or "You receive loot: %s.", LOOT_ITEM_PUSHED_SELF or "You receive item: %s." }
    for _, fmt in ipairs(single) do
        local p = PatternFrom(fmt)
        local link = p and msg:match(p)
        if link then return Engine.ItemIdOf(link), 1 end
    end
    return nil
end

-- Copper from a "You loot 1 Gold, 2 Silver" line.
function RP.ParseCoins(msg)
    msg = Plain(msg)
    if type(msg) ~= "string" then return nil end
    local total, found = 0, false
    for _, unit in ipairs({ { GOLD_AMOUNT or "%d Gold", 10000 }, { SILVER_AMOUNT or "%d Silver", 100 }, { COPPER_AMOUNT or "%d Copper", 1 } }) do
        local p = unit[1]:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%d", "(%%d+)")
        local n = msg:match(p)
        if tonumber(n) then total, found = total + tonumber(n) * unit[2], true end
    end
    return found and total or nil
end

local lastIdx = {}
Engine:RegisterCallback("STEP_CHANGED", function(guide, _, idx)
    if type(guide) ~= "table" or not guide.repeatable or not guide.id then return end
    RP:Step(guide.id, idx, lastIdx[guide.id])
    lastIdx[guide.id] = idx
end)

local events = AetherGuide:EventFrame("RouteProfit")
AetherGuide.SafeRegister(events, "CHAT_MSG_LOOT")
AetherGuide.SafeRegister(events, "CHAT_MSG_MONEY")
events:SetScript("OnEvent", Engine:Guard("route profit", function(_, event, msg)
    local g = RP:ActiveLoop()
    if not g then return end
    if event == "CHAT_MSG_LOOT" then
        local id, n = RP.ParseLoot(msg)
        if id then RP:Loot(g.id, id, n) end
    else
        RP:Coins(g.id, RP.ParseCoins(msg))
    end
end))

Engine:RegisterSlash("routegold", function()
    local rows = RP:List()
    if #rows == 0 then
        return Say(L["no loop has enough time on it yet. Follow a gathering route or a Gold maker farm for ten minutes or more; what you loot is counted."])
    end
    Say(L["your loops, best gold an hour first (prices from your own scans):"])
    for i = 1, math.min(10, #rows) do
        local r = rows[i]
        local g = Engine.GetGuide and Engine:GetGuide(r.id)
        local line = (L["%s an hour (%d minutes)"]):format(Money(r.perHour), math.floor(r.minutes + 0.5))
        -- 9.0 (N087): breaks and missing prices are marked, so runs compare fairly.
        local marks = {}
        for _, m in ipairs(r.markers or {}) do marks[#marks + 1] = RP.MarkerText(m) end
        if #marks > 0 then line = line .. " · " .. table.concat(marks, "; ") end
        AetherGuide.Out(("  %d. %s: %s"):format(i, g and g.title or r.id, line))
    end
end, L["gold an hour on the gathering and farming loops you've run, from your own prices"])
