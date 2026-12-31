-- AetherGuide/TownVisit.lua
-- Town visit plan (6.0 #6075): the best order for everything you need to do
-- in town. When you walk into a town (three or more service NPCs close by),
-- AetherGuide works out what you need from what you carry and wear:
--   * repairs (your most worn piece under 80%), grey items to sell,
--   * food and drinks, ammo and reagents you're low on (Supplies.lua),
--   * trade goods to bank and items to mail (Errands.lua), mail waiting,
--   * new spells at your class trainer (TrainingCost.lua's saved prices)
-- and picks the nearest NPC in town for each from the service data
-- (ReferenceWorld services, the NPC data's repair flag, banks from
-- Errands.lua, mailboxes from MailReminder.lua). Stops at the same NPC are
-- joined, and the stops are put in the shortest order from where you stand
-- to where the route goes next.
--   /ag town          the plan
--   /ag town go       point the arrow at the first stop
--   /ag town skip     leave out the first stop for this visit
-- The side panel shows a Town visit button while you're in a town with stops.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local TV = {}
E.TownVisit = TV

TV.TOWN_NEAR = 150     -- yards: this many service NPCs this close means a town
TV.TOWN_COUNT = 3
TV.TOWN_RADIUS = 400   -- yards: stops are picked from NPCs this close
TV.REPAIR_AT = 80      -- repair when your most worn piece is under this %
TV.REPAIR_FLAG = 16384 -- the NPC data's repair flag
TV.BRUTE = 6           -- up to this many stops, every order is tried

E:RegisterSetting({
    key = "townVisit", section = "travel", default = true,
    label = L["Town visit plan"],
    tooltip = L["When you walk into a town, one line in chat if you have errands there: repairs, selling, food, training, the bank or the mail. /ag town gives the stops in the best order."],
})

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------

-- Words in a vendor's title that say what they sell (English data).
TV.SELLS = {
    food = { "innkeeper", "food", "drink", "baker", "bread", "butcher", "cheese", "fruit", "bartender", "barmaid",
        "mushroom", "fungus", "wine", "ale", "general" },
    ammo = { "bow", "gun", "arrow", "ammo", "ammunition" },
    reagents = { "reagent" },
}

-- Does a vendor's title match one of the words? Pure.
function TV.Sells(sub, kind)
    sub = tostring(sub or ""):lower()
    if sub == "" then return false end
    for _, w in ipairs(TV.SELLS[kind] or {}) do
        if sub:find(w, 1, true) then return true end
    end
    return false
end

-- Training is due when a level with saved training is at or under yours and
-- above the level you last opened your class trainer at. Pure.
function TV.TrainDue(level, costs, lastTrained)
    level, lastTrained = tonumber(level) or 1, tonumber(lastTrained) or 0
    for l, cost in pairs(type(costs) == "table" and costs or {}) do
        l = tonumber(l)
        if l and l <= level and l > lastTrained and (tonumber(cost) or 0) >= 0 then return true end
    end
    return false
end

-- Distance in yards between two map points (0-100) on a map of w x h yards.
function TV.Dist(a, b, w, h)
    w, h = tonumber(w) or 1000, tonumber(h) or tonumber(w) or 1000
    local dx, dy = (a.x - b.x) / 100 * w, (a.y - b.y) / 100 * h
    return math.sqrt(dx * dx + dy * dy)
end

-- The shortest order through the stops from start, ending at finish when
-- there is one. Every order is tried up to TV.BRUTE stops; past that, the
-- nearest stop each time, then swapped pairs while that helps. Pure.
-- Returns the stops in order and the yards walked.
function TV.Order(start, stops, w, h, finish)
    local n = #stops
    local function D(a, b) return TV.Dist(a, b, w, h) end
    local function Length(order)
        local total, at = 0, start
        for _, i in ipairs(order) do total = total + D(at, stops[i]); at = stops[i] end
        if finish then total = total + D(at, finish) end
        return total
    end
    local best, bestLen
    if n <= TV.BRUTE then
        local used, cur = {}, {}
        local function Walk(len, at)
            if bestLen and len >= bestLen then return end
            if #cur == n then
                local total = len + (finish and D(at, finish) or 0)
                if not bestLen or total < bestLen then
                    bestLen = total
                    best = {}
                    for i, v in ipairs(cur) do best[i] = v end
                end
                return
            end
            for i = 1, n do
                if not used[i] then
                    used[i] = true
                    cur[#cur + 1] = i
                    Walk(len + D(at, stops[i]), stops[i])
                    cur[#cur] = nil
                    used[i] = nil
                end
            end
        end
        Walk(0, start)
        best = best or {}
    else
        best = {}
        local left, at = {}, start
        for i = 1, n do left[i] = true end
        for _ = 1, n do
            local pick, pd
            for i in pairs(left) do
                local d = D(at, stops[i])
                if not pd or d < pd then pick, pd = i, d end
            end
            best[#best + 1] = pick
            left[pick] = nil
            at = stops[pick]
        end
        bestLen = Length(best)
        local better = true
        while better do
            better = false
            for i = 1, n - 1 do
                for j = i + 1, n do
                    local try = {}
                    for k = 1, n do try[k] = best[k] end
                    -- Reverse the stretch i..j.
                    for k = 0, j - i do try[i + k] = best[j - k] end
                    local len = Length(try)
                    if len + 0.01 < bestLen then best, bestLen, better = try, len, true end
                end
            end
        end
    end
    local out = {}
    for _, i in ipairs(best) do out[#out + 1] = stops[i] end
    return out, bestLen or 0
end

-- What each need is called in a stop.
local function TaskText(kind, need)
    if kind == "repair" then return (L["repair (gear at %d%%)"]):format(need)
    elseif kind == "junk" then return need == 1 and L["sell 1 grey item"] or (L["sell %d grey items"]):format(need)
    elseif kind == "food" then return L["buy food and drinks"]
    elseif kind == "ammo" then return L["buy ammo"]
    elseif kind == "reagents" then return L["buy reagents"]
    elseif kind == "buy" then
        -- Quest items this vendor sells (BuyList.lua rows).
        local parts = {}
        for _, r in ipairs(type(need) == "table" and need or {}) do
            local n = E.BuyList and E.BuyList.ToBuy(r)
            parts[#parts + 1] = n and n > 0 and ("%d %s"):format(n, r.name) or r.name
        end
        return (L["buy %s"]):format(table.concat(parts, ", "))
    elseif kind == "train" then return L["train new spells"]
    elseif kind == "bank" then return need == 1 and L["bank 1 item"] or (L["bank %d items"]):format(need)
    elseif kind == "mail" then return need == true and L["read your mail"] or L["mail items to your alt"]
    end
    return tostring(kind)
end
TV.TaskText = TaskText

TV.NEED_ORDER = { "repair", "junk", "food", "ammo", "reagents", "buy", "train", "bank", "mail" }

-- The plan. Pure on its input:
--   needs = { repair = pct, junk = n, food = true, ammo = true, reagents = true,
--             train = true, bank = n, mail = true or n, buy = { vendor rows },
--             auction = { Auction House rows } } (buy/auction: BuyList.lua
--             rows for the quests ahead; buy rows carry their vendors' ids)
--   npcs = { { name, x, y (0-100), kind = "vendor"|"trainer", sub, repair } }
--   me = { x, y }; extra = { bank = {x,y}, mailbox = {x,y}, finish = {x,y},
--   class = "mage", skip = { [name] = true } }; w, h = map yards.
-- Returns { stops = { { name, x, y, tasks = { text } } }, missing = { kind },
-- yards }.
function TV.Plan(needs, npcs, me, w, h, extra)
    extra = extra or {}
    local skip = extra.skip or {}
    local byKey, list, missing = {}, {}, {}
    local function Nearest(test)
        local best, bd
        for _, n in ipairs(npcs or {}) do
            if not skip[n.name] and test(n) then
                local d = TV.Dist(me, n, w, h)
                if not bd or d < bd then best, bd = n, d end
            end
        end
        return best
    end
    local function Add(where, kind, need)
        local key = ("%s@%.1f,%.1f"):format(tostring(where.name), where.x, where.y)
        local stop = byKey[key]
        if not stop then
            stop = { name = where.name, x = where.x, y = where.y, tasks = {}, kinds = {} }
            byKey[key] = stop
            list[#list + 1] = stop
        end
        stop.tasks[#stop.tasks + 1] = TaskText(kind, need)
        stop.kinds[#stop.kinds + 1] = kind
    end
    local repairer
    for _, kind in ipairs(TV.NEED_ORDER) do
        local need = needs and needs[kind]
        if kind == "buy" and type(need) == "table" then
            -- Quest items: at the nearest vendor in town that sells each one;
            -- items no vendor here sells aren't a town errand.
            local at, order = {}, {}
            for _, r in ipairs(need) do
                local ids = {}
                for _, id in ipairs(r.vendors or {}) do ids[tonumber(id) or -1] = true end
                local where = Nearest(function(n) return n.kind == "vendor" and ids[tonumber(n.id) or 0] == true end)
                if where then
                    if not at[where] then at[where] = {}; order[#order + 1] = where end
                    table.insert(at[where], r)
                end
            end
            for _, where in ipairs(order) do Add(where, kind, at[where]) end
            need = nil
        end
        if need and need ~= 0 then
            local where
            if kind == "repair" then
                where = Nearest(function(n) return n.repair end)
                repairer = where
            elseif kind == "junk" then
                where = repairer or Nearest(function(n) return n.kind == "vendor" end)
            elseif kind == "food" or kind == "ammo" or kind == "reagents" then
                where = Nearest(function(n) return n.kind == "vendor" and TV.Sells(n.sub, kind) end)
            elseif kind == "train" then
                local word = tostring(extra.class or ""):lower()
                where = word ~= "" and Nearest(function(n)
                    local sub = tostring(n.sub or ""):lower()
                    return n.kind == "trainer" and sub:find(word, 1, true) ~= nil and sub:find("trainer", 1, true) ~= nil
                end) or nil
            elseif kind == "bank" then
                if extra.bank and not skip[L["Bank"]] then where = { name = L["Bank"], x = extra.bank.x, y = extra.bank.y } end
            elseif kind == "mail" then
                if extra.mailbox and not skip[L["Mailbox"]] then where = { name = L["Mailbox"], x = extra.mailbox.x, y = extra.mailbox.y } end
            end
            if where then Add(where, kind, need) else missing[#missing + 1] = kind end
        end
    end
    local ordered, yards = TV.Order(me, list, w, h, extra.finish)
    return { stops = ordered, missing = missing, yards = yards, auction = needs and needs.auction or nil }
end

---------------------------------------------------------------------------
-- From the game
---------------------------------------------------------------------------
local function P(v) return E.Plain(v) end

function TV.Here()
    local R = E.ReferenceWorld
    if not (R and R.PlayerPoint) then return nil end
    local mid, x, y = R:PlayerPoint()
    if not mid then return nil end
    local G = E.Guidance
    local w, h
    if G and G.MapYards then w, h = G.MapYards(mid) end
    return mid, x * 100, y * 100, w, h
end

local function Side() return UnitFactionGroup and P(UnitFactionGroup("player")) or nil end

-- Service NPCs on a map as plan rows, cached per map.
local npcCache = {}
function TV:NPCs(mid)
    if npcCache[mid] then return npcCache[mid] end
    local R = E.ReferenceWorld
    local out = {}
    if R and R.Services then
        for _, s in ipairs(R:Services(mid, nil, Side()) or {}) do
            if s[3] == "vendor" or s[3] == "trainer" then
                -- The service pack carries a projection of the matching NPC flags.
                -- Older service packs can still use the full reference.
                local repair = R.repairNPCs and R.repairNPCs[s[1]] == true
                if not R.repairNPCs then
                    local npc = R.NPC and R:NPC(s[1])
                    repair = math.floor((npc and tonumber(npc.npcFlags) or 0) / TV.REPAIR_FLAG) % 2 == 1
                end
                out[#out + 1] = { id = s[1], name = s[2], kind = s[3], x = s[5], y = s[6], sub = s[7],
                    repair = repair }
            end
        end
    end
    E.BoundedSet(npcCache, mid, out, 128)
    return out
end

-- The NPCs near you, and whether that's a town.
function TV:Around()
    local mid, x, y, w, h = TV.Here()
    if not mid then return nil end
    local me = { x = x, y = y }
    local near, close, seen = {}, 0, {}
    for _, n in ipairs(self:NPCs(mid)) do
        local d = TV.Dist(me, n, w, h)
        if d <= TV.TOWN_RADIUS then near[#near + 1] = n end
        if d <= TV.TOWN_NEAR and not seen[n.name] then seen[n.name] = true; close = close + 1 end
    end
    return { map = mid, me = me, w = w, h = h, npcs = near, town = close >= TV.TOWN_COUNT }
end

function TV:InTown()
    local a = self:Around()
    return a ~= nil and a.town, a
end

local function ClassWord()
    if not UnitClass then return nil end
    local name, token = UnitClass("player")
    return P(token) or P(name)
end

-- What you need now, from your bags, gear and saved prices.
function TV:Needs()
    local needs = {}
    local D = E.Dashboard
    local ok, v = pcall(function() return D and D.ReadRightNow and D.ReadRightNow() end)
    v = ok and v or {}
    if v.durability and v.durability < TV.REPAIR_AT then needs.repair = v.durability end
    local BT = E.BagTrash
    if BT and BT.Greys then
        local okG, greys = pcall(BT.Greys, BT)
        if okG and type(greys) == "table" and #greys > 0 then needs.junk = #greys end
    end
    local SU = E.Supplies
    if SU then
        local okF, short = pcall(SU.FoodWater, SU)
        if okF and type(short) == "table" and #short > 0 then needs.food = true end
        local okA, low = pcall(SU.LowAmmoReagents, SU)
        for _, x in ipairs(okA and type(low) == "table" and low or {}) do needs[x.kind] = true end
    end
    local Er = E.Errands
    if Er and Er.List then
        local okE, list = pcall(Er.List, Er)
        if okE and type(list) == "table" then
            if #list.bank > 0 then needs.bank = #list.bank end
            if #list.mail > 0 then needs.mail = #list.mail end
        end
    end
    if not needs.mail and HasNewMail and P(HasNewMail()) then needs.mail = true end
    -- 9.0: what the quests ahead ask for that you can buy (BuyList.lua).
    local BL = E.BuyList
    if BL and BL.Ahead then
        local okB, list = pcall(BL.Ahead, BL.TOWN_CAP)
        if okB and type(list) == "table" then
            if #list.vendor > 0 then needs.buy = list.vendor end
            if #list.auction > 0 then needs.auction = list.auction end
        end
    end
    local TC = E.TrainingCost
    if TC and TC.Costs then
        local level = UnitLevel and P(UnitLevel("player")) or 1
        local cdb = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or {}
        local okT, costs = pcall(TC.Costs, TC)
        if okT and TV.TrainDue(level, costs, cdb.townTrainedLevel) then needs.train = true end
    end
    return needs
end

-- The bank and nearest mailbox on this map, and where the route goes next.
function TV:Extra(around)
    local extra = { class = ClassWord(), skip = TV.skipped or {} }
    local Er = E.Errands
    local city = Er and Er.CITIES and Er.CITIES[around.map]
    if city then extra.bank = { x = city.x, y = city.y } end
    local MR = E.MailReminder
    if MR and MR.Boxes then
        local best, bd
        for _, b in ipairs(MR:Boxes(around.map) or {}) do
            local p = { x = b[1] * 100, y = b[2] * 100 }
            local d = TV.Dist(around.me, p, around.w, around.h)
            if d <= TV.TOWN_RADIUS and (not bd or d < bd) then best, bd = p, d end
        end
        extra.mailbox = best
    end
    local step = E.GetActiveStep and E:GetActiveStep()
    if step and E.GetStepPoint then
        local mid, nx, ny = E:GetStepPoint(step)
        if mid == around.map and nx and ny then extra.finish = { x = nx * 100, y = ny * 100 } end
    end
    return extra
end

-- The plan for where you are now, or nil (not in a town, or nothing to do).
-- Kept for a few seconds, since the side panel and the tracker both ask.
TV.KEEP = 3
local cache = {}
function TV:Current(fresh)
    local now = GetTime and GetTime() or os.clock()
    local rev = E.routeRevision or 0
    if not fresh and cache.at and now - cache.at < TV.KEEP and cache.rev == rev then return cache.plan, cache.around end
    local plan, around = self:Build()
    cache.at, cache.plan, cache.around, cache.rev = now, plan, around, rev
    return plan, around
end
function TV:Forget() cache.at = nil end

function TV:Build()
    local around = self:Around()
    if not (around and around.town) then return nil, around end
    if TV.skipMap ~= around.map then TV.skipped, TV.skipMap = {}, around.map end
    local plan = TV.Plan(self:Needs(), around.npcs, around.me, around.w, around.h, self:Extra(around))
    plan.map = around.map
    return plan, around
end

function TV.Lines(plan)
    local lines = {}
    if not plan or #plan.stops == 0 then return lines end
    local yards = math.floor((plan.yards or 0) + 0.5)
    lines[#lines + 1] = #plan.stops == 1 and (L["Town visit: 1 stop, about %d yards:"]):format(yards)
        or (L["Town visit: %d stops in this order, about %d yards:"]):format(#plan.stops, yards)
    for i, s in ipairs(plan.stops) do
        lines[#lines + 1] = ("  %d. %s (%.0f, %.0f): %s"):format(i, s.name, s.x, s.y, table.concat(s.tasks, ", "))
    end
    local NAMES = { repair = L["repairs"], food = L["food and drinks"], ammo = L["ammo"], reagents = L["reagents"],
        train = L["your class trainer"], bank = L["the bank"], mail = L["a mailbox"], junk = L["a vendor"] }
    if plan.auction and #plan.auction > 0 then
        local parts = {}
        for i, r in ipairs(plan.auction) do
            if i > 4 then parts[#parts + 1] = (L["%d more"]):format(#plan.auction - 4); break end
            local n = E.BuyList and E.BuyList.ToBuy(r)
            parts[#parts + 1] = n and n > 0 and ("%d %s"):format(n, r.name) or r.name
        end
        lines[#lines + 1] = "  " .. (L["For your quests, at the Auction House: %s."]):format(table.concat(parts, ", "))
    end
    if #plan.missing > 0 then
        local names = {}
        for _, k in ipairs(plan.missing) do names[#names + 1] = NAMES[k] or k end
        lines[#lines + 1] = "  " .. (L["Not known in this town: %s."]):format(table.concat(names, ", "))
    end
    return lines
end

function TV:Go(plan)
    plan = plan or self:Current()
    local s = plan and plan.stops[1]
    if not s then return nil end
    E:SetWaypoint({ action = "TRAVEL", zoneMapId = plan.map, x = s.x, y = s.y, note = s.name }, true)
    return s
end

-- Opening your class trainer counts as training at your level.
E:OnGameEvent("TRAINER_SHOW", "TownVisit", function()
    if IsTradeskillTrainer and P(IsTradeskillTrainer()) then return end
    if type(AetherGuideCharDB) == "table" and UnitLevel then
        AetherGuideCharDB.townTrainedLevel = P(UnitLevel("player"))
    end
end)

---------------------------------------------------------------------------
-- Walking into a town
---------------------------------------------------------------------------
TV.wasInTown = false
function TV:Check()
    local r=E.ReferenceWorld
    if r and r.DataReady and not r:DataReady("services") then return end
    local ok, inTown, around = pcall(self.InTown, self)
    if not ok then return end
    -- Only walking into a town is announced: logging in inside one stays quiet
    -- (/ag town still works).
    local first = not self.checked
    self.checked = true
    if inTown and not self.wasInTown then
        self.wasInTown = true
        self.townMap = around and around.map
        if first or not E:GetSetting("townVisit") then return end
        local plan = self:Current(true)
        if plan and #plan.stops > 0 then
            local kinds = {}
            for _, s in ipairs(plan.stops) do for _, t in ipairs(s.tasks) do kinds[#kinds + 1] = t end end
            E:Print(#plan.stops == 1 and (L["Town visit: %s at %s. /ag town go points the arrow there."]):format(table.concat(kinds, ", "), plan.stops[1].name)
                or (L["Town visit: %d stops (%s). /ag town gives the best order."]):format(#plan.stops, table.concat(kinds, ", ")))
        end
    elseif not inTown and self.wasInTown then
        self.wasInTown = false
        TV.skipped, TV.skipMap = {}, nil
        E:FireEvent("TOWN_LEFT")
    end
end

if E.RegisterNavigationTask then
    E:RegisterNavigationTask("townVisit", 5, function()
        return E:GetSetting("townVisit") == true or E:GetSetting("departureChecklist") == true
    end, function() TV:Check() end)
end

E:RegisterSlash("town", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    local plan, around = TV:Current(true)
    if not plan then
        if around and not around.town then E:Print(L["You're not in a town. /ag town works where there are shops and trainers close by."])
        else E:Print(L["Your spot can't be read here."]) end
        return
    end
    if #plan.stops == 0 then E:Print(L["Nothing to do in town: no repairs, selling, shopping, training or errands."]); return end
    if word == "skip" then
        local s = plan.stops[1]
        TV.skipped[s.name] = true
        E:Print((L["Left out for this visit: %s."]):format(s.name))
        plan = TV:Current(true)
        if not plan or #plan.stops == 0 then return end
        word = "go"
    end
    if word == "go" or word == "next" then
        local s = TV:Go(plan)
        if s then E:Print((L["The arrow points at %s: %s."]):format(s.name, table.concat(s.tasks, ", "))) end
        return
    end
    for i, l in ipairs(TV.Lines(plan)) do
        if i == 1 then E:Print(l) else AetherGuide.Out(l) end
    end
    E:Print(L["/ag town go points the arrow at the first stop; /ag town skip leaves it out."])
end, L["the best order for your errands in town: repairs, selling, food, training, bank and mail"])

-- The side panel: a Town visit button while you're in a town with stops.
local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        if context ~= "questing" or not TV.wasInTown then return nil end
        local ok, plan = pcall(TV.Current, TV)
        if not (ok and plan and #plan.stops > 0) then return nil end
        return { { word = "town", label = (L["Town visit (%d)"]):format(#plan.stops) } }
    end)
end
