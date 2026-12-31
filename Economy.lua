-- AetherGuide/Economy.lua
-- 5.0 phase 7: gathering and gold. Auction price history, the gathering
-- heat map, gold an hour on loops, farm comparison and crafting profit were
-- already there; this adds:
--
--   * Smarter gathering routes (#61): /ag gatherroute picks the Professions
--     pack's gathering route for your skill and level, nearest first.
--   * Fishing spots (#63): every catch is noted (zone, fish, your skill);
--     /ag fishing <fish> says where you've caught it most at your skill.
--   * Farming sessions (#65): /ag farm start ... /ag farm stop counts what
--     you looted, its worth at the prices you've seen, what you spent and
--     for how long; the last sessions are kept, with gold an hour.
--   * Gold an hour (#64): /ag goldhour puts the loops (RouteProfit), your
--     farming sessions and quest money this session side by side.
--   * Useful vendors nearby (#68): /ag vendors lists trade supply vendors in
--     this zone and the materials on your shopping list a vendor sells for
--     less than the auction house.
--   * Daily gold plan (#69): /ag goldplan: today's best farm, a craft that
--     sells for more than it costs, and cooldowns that are ready.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local EC = {}
E.Economy = EC
EC.Now = function() return (time and time()) or os.time() end

local function Money(c)
    local PM = E.ProfMarket
    if PM and PM.Money then return PM.Money(math.floor((c or 0) + 0.5)) end
    return tostring(math.floor((c or 0) + 0.5)) .. "c"
end
EC.Money = Money

local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Smarter gathering routes (61)
---------------------------------------------------------------------------

-- The skill each band of gathering routes needs (the band is in the route id:
-- professions_route_ore_20_...): what the band's main node asks for.
EC.BAND_SKILL = {
    ore = { [10] = 1, [20] = 65, [30] = 125, [40] = 175, [50] = 245 },
    herb = { [10] = 1, [20] = 70, [30] = 125, [40] = 170, [50] = 230 },
}

-- Routes you can gather on: { { guide, kind, band, need, yards } }, nearest of
-- the ones at your level first. distance(guide) gives yards or nil.
function EC.GatherRoutes(guides, kind, skill, level, distance)
    local out = {}
    for _, g in pairs(guides) do
        local k, band = tostring(g.id or ""):match("^professions_route_(%a+)_(%d+)_")
        band = tonumber(band)
        if k == kind and band then
            local need = (EC.BAND_SKILL[kind] or {})[band] or 1
            local fits = (not g.minLevel or level >= g.minLevel - 3)
            if skill >= need and fits then
                out[#out + 1] = { guide = g, kind = k, band = band, need = need, yards = distance and distance(g) }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.band ~= b.band then return a.band > b.band end     -- the richest nodes you can gather
        if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
        if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
        return tostring(a.guide.id) < tostring(b.guide.id)
    end)
    return out
end

local function FirstStepYards(g)
    for _, s in ipairs(g.steps or {}) do
        if s.zoneMapId then return E:GetDistanceToStep(s) end
    end
end

E:RegisterSlash("gatherroute", function(rest)
    local B = E.Branches
    local picks = {}
    for kind, prof in pairs({ ore = "Mining", herb = "Herbalism" }) do
        local skill = B and B.GetProfessionSkill and B:GetProfessionSkill(prof)
        if skill and (rest == "" or rest == nil or tostring(rest):lower():find(kind, 1, true) or prof:lower():find(tostring(rest):lower(), 1, true)) then
            local list = EC.GatherRoutes(E:GetAllGuides(), kind, skill, (UnitLevel and UnitLevel("player")) or 1, FirstStepYards)
            if list[1] then picks[#picks + 1] = { prof = prof, skill = skill, r = list[1] } end
        end
    end
    if #picks == 0 then Say(L["No gathering route fits: it needs Mining or Herbalism and the Professions pack."]); return end
    for _, p in ipairs(picks) do
        local g = p.r.guide
        Say((L["%s %d: %s. /ag start it from the guide list."]):format(L[p.prof] or p.prof, p.skill, tostring(g.title)))
    end
end, L["the gathering route for your Mining or Herbalism skill and level"])

---------------------------------------------------------------------------
-- Fishing spots (63)
---------------------------------------------------------------------------

local function FishBook()
    AetherGuideDB = AetherGuideDB or {}
    if type(AetherGuideDB.fishing) ~= "table" then AetherGuideDB.fishing = {} end
    return AetherGuideDB.fishing
end
EC.FishBook = FishBook

-- Note a catch: book[zone][itemId] = { n, lo, hi } (skill range you caught it at).
function EC.NoteCatch(book, zone, itemId, skill)
    if type(zone) ~= "string" or zone == "" or not tonumber(itemId) then return false end
    book[zone] = book[zone] or {}
    local e = book[zone][itemId] or { n = 0 }
    e.n = e.n + 1
    if tonumber(skill) then
        e.lo = e.lo and math.min(e.lo, skill) or skill
        e.hi = e.hi and math.max(e.hi, skill) or skill
    end
    book[zone][itemId] = e
    return true
end

-- Where a fish was caught most, at or below your skill: { { zone, n, share } }.
function EC.FishSpots(book, itemId, skill)
    local out = {}
    for zone, fish in pairs(book) do
        local e = fish[itemId]
        if e and (not skill or not e.lo or e.lo <= skill) then
            local total = 0
            for _, f in pairs(fish) do total = total + (f.n or 0) end
            out[#out + 1] = { zone = zone, n = e.n, share = total > 0 and e.n / total or 0 }
        end
    end
    table.sort(out, function(a, b) if a.share ~= b.share then return a.share > b.share end return a.zone < b.zone end)
    return out
end

local function FishingSkill()
    local B = E.Branches
    return B and B.GetProfessionSkill and B:GetProfessionSkill("Fishing")
end

local function NoteLoot()
    if not (IsFishingLoot and IsFishingLoot() and GetNumLootItems and GetLootSlotLink) then return end
    local zone = GetRealZoneText and Plain(GetRealZoneText())
    local skill = FishingSkill()
    for i = 1, (Plain(GetNumLootItems()) or 0) do
        local link = Plain(GetLootSlotLink(i))
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then EC.NoteCatch(FishBook(), zone, id, skill) end
    end
end

E:RegisterSlash("fishing", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local book = FishBook()
    if rest == "" then
        local n = 0
        for _ in pairs(book) do n = n + 1 end
        Say((L["Catches noted in %d zones. /ag fishing <fish> says where you caught one most."]):format(n))
        return
    end
    local id = tonumber(rest)
    if not id then
        local want = rest:lower()
        for _, fish in pairs(book) do
            for fid in pairs(fish) do
                local name = GetItemInfo and Plain(GetItemInfo(fid))
                if type(name) == "string" and name:lower():find(want, 1, true) then id = fid; break end
            end
            if id then break end
        end
    end
    local spots = id and EC.FishSpots(book, id, FishingSkill()) or {}
    if #spots == 0 then Say(L["You haven't caught that yet: every catch is noted as you fish."]); return end
    for i = 1, math.min(3, #spots) do
        local s = spots[i]
        Say((L["%s: %d caught, %d%% of your catches there."]):format(s.zone, s.n, math.floor(s.share * 100 + 0.5)))
    end
end, L["where you've caught a fish most, from your own catches"])

---------------------------------------------------------------------------
-- Farming sessions (65) and gold an hour (64)
---------------------------------------------------------------------------

EC.KEEP_SESSIONS = 10

local function Sessions()
    AetherGuideCharDB = AetherGuideCharDB or {}
    if type(AetherGuideCharDB.farmSessions) ~= "table" then AetherGuideCharDB.farmSessions = {} end
    return AetherGuideCharDB.farmSessions
end

function EC:Session() return AetherGuideCharDB and AetherGuideCharDB.farmSession end

local lastMoney
local function cash()
    local value=GetMoney and E.Plain(GetMoney())
    if type(value)=="number" and value>=0 then return value end
end

function EC:StartSession(name)
    lastMoney=cash()
    AetherGuideCharDB = AetherGuideCharDB or {}
    AetherGuideCharDB.farmSession = { name = name ~= "" and name or nil, at = self.Now(), items = {},
        money = lastMoney, spent = 0, coins = 0, attributed = true, excluded = 0, unresolved = 0 }
end

function EC:Loot(itemId, count)
    local s = self:Session()
    if s and tonumber(itemId) then s.items[itemId] = (s.items[itemId] or 0) + (tonumber(count) or 1) end
end

-- What a session's loot is worth: copper, and how many kinds have no price.
function EC.Worth(items, worth)
    worth = worth or (E.RouteProfit and E.RouteProfit.Worth) or function() return nil end
    local total, unknown = 0, 0
    for id, n in pairs(items or {}) do
        local w = worth(id)
        if w then total = total + w * n else unknown = unknown + 1 end
    end
    return total, unknown
end

-- { name, minutes, worth, coins, spent, perHour, unknown } for a session.
function EC.Summary(s, now, worth)
    local secs = math.max(1, (now or EC.Now()) - (s.at or now or 0))
    local value, unknown = EC.Worth(s.items, worth)
    local gain = value + (s.coins or 0) - (s.spent or 0)
    return { name = s.name, minutes = math.floor(secs / 60 + 0.5), worth = value, coins = s.coins or 0,
        spent = s.spent or 0, perHour = (s.attributed and gain-value or gain) * 3600 / secs, unknown = unknown,
        excluded = s.excluded, unresolved = s.unresolved, attributed = s.attributed,
        netPerHour = ((s.coins or 0) - (s.spent or 0)) * 3600 / secs }
end

function EC:StopSession()
    local s = self:Session()
    if not s then return nil end
    local sum = EC.Summary(s)
    sum.at = s.at
    local list = Sessions()
    table.insert(list, 1, sum)
    while #list > self.KEEP_SESSIONS do table.remove(list) end
    AetherGuideCharDB.farmSession = nil
    return sum
end

local function SessionLine(sum)
    local text = (L["%s: %d min, loot worth %s, %s in coins, %s spent: %s an hour."]):format(
        tostring(sum.name or L["Farming"]), sum.minutes, Money(sum.worth), Money(sum.coins), Money(sum.spent), Money(sum.netPerHour or sum.perHour))
    if sum.attributed then
        text = "Estimated trip earnings   /   " .. text .. " Excluded movements " .. Money(sum.excluded)
            .. ". Unclassified " .. Money(sum.unresolved) .. ". Loot estimates excluded."
    elseif sum.netPerHour then
        text = "Net cash change   /   " .. text .. " Loot estimates excluded. Transfers can affect cash."
    else
        text = "Historical estimate including loot   /   " .. text
    end
    if sum.unknown > 0 then text = text .. " " .. (L["(%d kinds without a price yet)"]):format(sum.unknown) end
    return text
end
EC.SessionLine = SessionLine

-- Wallet changes include transfers and unrelated quest rewards. Suppress
-- ambiguous sources even when a recent merchant event could explain the gain.
function EC.ClassifyTrip(s,delta,ctx)
    if delta==0 then return end
    local recentQuest=ctx.questAt and ctx.now and ctx.now>=ctx.questAt and ctx.now-ctx.questAt<=2
    local field="unresolved"
    if ctx.mail or ctx.trade or ctx.bank or ctx.auction or ctx.trainer or ctx.quest or recentQuest then
        field="excluded"
    elseif delta>0 and (ctx.loot or ctx.merchant) then field="coins"
    elseif delta<0 and (ctx.merchant or ctx.taxi or ctx.repair) then field="spent" end
    s[field]=(s[field] or 0)+math.abs(delta)
end
E:OnGameEvent("PLAYER_MONEY", "Economy", function()
    local prev=lastMoney
    lastMoney=cash()
    local s=EC:Session()
    if not s or not prev or not lastMoney then return end
    local d=lastMoney-prev
    if not s.attributed then
        if d>0 then s.coins=(s.coins or 0)+d else s.spent=(s.spent or 0)-d end
        return
    end
    local source=E.Spending or E.MoneyTrend
    local ctx=source and source.Context and source:Context(EC.Now()) or {}
    EC.ClassifyTrip(s,d,ctx)
end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "Economy", function() lastMoney=cash() end)
E:OnGameEvent("CHAT_MSG_LOOT", "Economy", function(_, msg)
    if not EC:Session() then return end
    local RP = E.RouteProfit
    local id, n
    if RP and RP.ParseLoot then id, n = RP.ParseLoot(Plain(msg)) end
    if id then EC:Loot(id, n) end
end)
E:OnGameEvent("LOOT_OPENED", "Economy", function() pcall(NoteLoot) end)

E:RegisterSlash("farm", function(rest)
    local word, name = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "start" then
        EC:StartSession(name or "")
        Say(L["Farming session started: /ag farm stop to see what it made."])
    elseif word == "stop" then
        local sum = EC:StopSession()
        if not sum then Say(L["No farming session running: /ag farm start."]); return end
        Say(SessionLine(sum))
    else
        local s = EC:Session()
        if s then Say(SessionLine(EC.Summary(s))) end
        for i, sum in ipairs(Sessions()) do
            if i > 5 then break end
            Say("  " .. SessionLine(sum))
        end
        if not s and #Sessions() == 0 then Say(L["/ag farm start [name], then /ag farm stop: what you looted, its worth, what you spent and gold an hour."]) end
    end
end, L["a farming session: what you looted, its worth, what you spent, gold an hour"])

-- Gold an hour from everything that measured it: { { what, perHour } }, best first.
function EC:GoldHourRows()
    local rows = {}
    local RP = E.RouteProfit
    for _, r in ipairs(RP and RP.List and RP:List() or {}) do
        local g = E:GetGuide(r.id)
        rows[#rows + 1] = { what = g and g.title or r.id, perHour = r.perHour, kind = L["loop"] .. " (estimate)" }
    end
    for _, s in ipairs(Sessions()) do
        rows[#rows + 1] = { what = s.name or L["Farming"], perHour = s.netPerHour or s.perHour, kind = s.netPerHour and "cash change" or "historical estimate" }
    end
    local MT = E.MoneyTrend
    local snap = MT and MT.Snapshot and MT:Snapshot()
    local q = snap and snap.seconds and snap.seconds >= (MT.MIN_SECONDS or 600) and (snap.earnedBy or {}).quest
    if q and q > 0 then rows[#rows + 1] = { what = L["Quests this session"], perHour = q * 3600 / snap.seconds, kind = L["quests"] } end
    table.sort(rows, function(a, b) return a.perHour > b.perHour end)
    return rows
end

E:RegisterSlash("goldhour", function()
    local rows = EC:GoldHourRows()
    if #rows == 0 then Say(L["Nothing measured yet: play a gold loop, or /ag farm start."]); return end
    Say(L["Gold an hour, measured:"])
    for i = 1, math.min(8, #rows) do
        local r = rows[i]
        Say(("  %s (%s): %s"):format(tostring(r.what), r.kind, Money(r.perHour)))
    end
end, L["gold an hour from your loops, farming sessions and quests, side by side"])

---------------------------------------------------------------------------
-- Useful vendors nearby (68)
---------------------------------------------------------------------------

-- Materials a vendor sells for less than the auction house: { { id, vendor, auction } }.
function EC.VendorBuys(ids, price)
    local out = {}
    local PM = E.ProfMarket
    for _, id in ipairs(ids) do
        local p, where = price(id)
        local book = PM and PM.Bucket and PM.Bucket()[id]
        local v = type(book) == "table" and book.v
        local a = type(book) == "table" and book.a
        if v and a and v < a then out[#out + 1] = { id = id, vendor = v, auction = a } end
    end
    return out
end

E:RegisterSlash("vendors", function()
    local R = E.ReferenceWorld
    local mid, x, y
    if R and R.PlayerPoint then mid, x, y = R:PlayerPoint() end
    local side = UnitFactionGroup and UnitFactionGroup("player")
    local list = {}
    for _, s in ipairs((mid and x and y) and R:Services(mid, "vendor", side) or {}) do
        if tostring(s[7] or ""):find("Trade", 1, true) or tostring(s[7] or ""):find("Supplies", 1, true) then
            list[#list + 1] = { s = s, d = (x - s[5] / 100) ^ 2 + (y - s[6] / 100) ^ 2 }
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    if #list == 0 then Say(L["No supply vendor known in this zone."]) else
        Say(L["Supply vendors in this zone, nearest first:"])
        for i = 1, math.min(3, #list) do
            local s = list[i].s
            Say(("  %s (%s), %.0f, %.0f"):format(tostring(s[2]), tostring(s[7] or ""), s[5], s[6]))
        end
    end
    local PM = E.ProfMarket
    if PM and PM.Bucket then
        local ids = {}
        for id in pairs(PM.Bucket()) do ids[#ids + 1] = id end
        local buys = EC.VendorBuys(ids, function(id) return PM:Price(id) end)
        for i = 1, math.min(5, #buys) do
            local b = buys[i]
            Say("  " .. (L["%s: %s at a vendor, %s at the auction house."]):format(
                (E.ProfData and E.ProfData.ItemName and E.ProfData:ItemName(b.id)) or ("#" .. b.id), Money(b.vendor), Money(b.auction)))
        end
    end
end, L["supply vendors in this zone, and what a vendor sells for less than the auction house"])

---------------------------------------------------------------------------
-- Daily gold plan (69)
---------------------------------------------------------------------------

function EC:Plan()
    local out = {}
    local rows = self:GoldHourRows()
    if rows[1] and rows[1].kind ~= L["quests"] then
        out[#out + 1] = (L["Farm: %s, about %s an hour last time."]):format(tostring(rows[1].what), Money(rows[1].perHour))
    end
    local CP = E.CraftProfit
    local crafts = CP and CP.List and CP:List() or {}
    if type(crafts) == "table" and crafts[1] then
        table.sort(crafts, function(a, b) return a.profit > b.profit end)
        local c = crafts[1]
        out[#out + 1] = (L["Craft: %s, %s profit each at the prices you've seen."]):format(tostring(c.name or c.id), Money(c.profit))
    end
    local CD = E.ProfCooldowns
    if CD and CD.Rows and AetherGuideDB and type(AetherGuideDB.profCooldowns) == "table" then
        local now = self.Now()
        for _, r in ipairs(CD.Rows(AetherGuideDB.profCooldowns)) do
            if r.readyAt <= now then out[#out + 1] = (L["Cooldown: %s."]):format(CD.Text(r, now)) end
        end
    end
    return out
end

E:RegisterSlash("goldplan", function()
    local plan = EC:Plan()
    if #plan == 0 then
        Say(L["No plan yet: scan the auction house, open your profession window and play a gold loop once, then ask again."])
        return
    end
    Say(L["Today's gold plan:"])
    for i, line in ipairs(plan) do Say(("  %d. %s"):format(i, line)) end
end, L["a short plan for today's gold from what you've measured"])
