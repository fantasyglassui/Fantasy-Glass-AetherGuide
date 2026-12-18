-- AetherGuide/ZoneBags.lua
-- 9.0 Bag space before a zone: when the guide is about to take you into a
-- new zone (the next zone stay starts within ZB.AHEAD steps), or you have
-- just entered one (its first ZB.ENTER steps), count the quest items you
-- will collect there and the bag slots they need, and say so when your
-- free slots fall short ("Westfall: quest items need 9 bag slots, 6 free.").
-- Quest items: the objective items of the quests the guide does in that
-- stay (QuestFacts "i"), how many from your quest log, else the data's
-- count ("ic"); slots from the item's stack size when the game has it
-- (ceil(count / stack)), else one slot an item and the line says "about".
-- What you already carry is taken off. Free slots: ordinary bags 0-4
-- (Bags:FreeSlots). It uses the quest data once something has loaded it
-- (the zone shopping card, a quest window, Items to buy), as the other
-- quest lines do: it never loads it itself.
-- 10.0: what the bank held when you last opened it counts ("Have 3 (2 in
-- the bank)": those are fetched, not collected, but still need room), and
-- each item's stack size, once the game has told it, is kept (account-wide,
-- at most ZB.STACK_KEEP items) so the line needn't say "about" before the
-- game has loaded the item again. QuestieDB, the add-on's item data, has no
-- stack sizes, so none are shipped. One quiet line on the Modern Glass tracker and on
-- Today's Up next, a line under the step on the classic tracker. Nothing is
-- sold, moved or saved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local ZB = {}
E.ZoneBags = ZB

ZB.MIN_RUN = 3     -- steps in a row on one zone before it is a stay (as the zone shopping card)
ZB.AHEAD = 6       -- warn when the next stay starts within this many steps
ZB.ENTER = 3       -- ...or in the first steps of the stay you entered
ZB.KEEP = 2        -- seconds a result is kept (the tracker asks often)
ZB.TIP_ITEMS = 8   -- items the tooltip lists
ZB.STACK_KEEP = 300 -- stack sizes kept between sessions (AetherGuideDB.itemStacks)

E:RegisterSetting({
    key = "zoneBagSpace", section = "quests", default = true,
    label = L["Bag space before a zone"],
    tooltip = L["Before the guide takes you into a new zone, count the bag slots the quest items there need and warn when your free slots fall short."],
    onChange = function() ZB.cache = nil; if E.RedrawTracker then pcall(E.RedrawTracker) end end,
})

local function Plain(v) return E.Plain(v) end
local function Fighting() return InCombatLockdown and Plain(InCombatLockdown()) == true end

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------

-- Zone stays: { { zone, first, last } }. zoneOf(step) -> zone or nil (a
-- step without a map goes with the stay before it). Stretches shorter than
-- ZB.MIN_RUN are flickers, and the same zone on both sides of one is one
-- stay. The zone shopping card (ZoneShop.lua) uses the same rule; when it
-- is there its Runs is used.
function ZB.Runs(steps, zoneOf)
    local ZS = E.ZoneShop
    if ZS and type(ZS.Runs) == "function" then return ZS.Runs(steps, zoneOf) end
    local raw = {}
    for i, s in ipairs(steps or {}) do
        local z = type(s) == "table" and zoneOf(s) or nil
        local last = raw[#raw]
        if z == nil then
            if last then last.last = i end
        elseif last and last.zone == z then
            last.last, last.n = i, last.n + 1
        else
            raw[#raw + 1] = { zone = z, first = i, last = i, n = 1 }
        end
    end
    local out = {}
    for _, r in ipairs(raw) do
        if r.n >= ZB.MIN_RUN then
            local prev = out[#out]
            if prev and prev.zone == r.zone then prev.last = r.last
            else out[#out + 1] = { zone = r.zone, first = r.first, last = r.last } end
        end
    end
    return out
end

-- The stay to warn about from step idx, and the step to count from: the
-- next stay when it starts within `ahead` steps, else the stay you just
-- entered (its first `enter` steps). Pure.
function ZB.Target(runs, idx, ahead, enter)
    idx = tonumber(idx)
    if not idx then return nil end
    ahead, enter = ahead or ZB.AHEAD, enter or ZB.ENTER
    for k, r in ipairs(runs or {}) do
        if idx >= r.first and idx <= r.last then
            local nxt = runs[k + 1]
            if nxt and nxt.first - idx <= ahead then return nxt, nxt.first end
            if idx - r.first < enter then return r, idx end
            return nil
        elseif r.first > idx then
            if r.first - idx <= ahead then return r, r.first end
            return nil
        end
    end
end

-- The bag slots the quest items of quests need. quests = { q, ... };
-- look = { facts(q), done(q), log(q) -> objectives, count(item),
-- stack(item) -> max stack or nil, name(item), bank(item) (optional) }.
-- Returns { items = { { item, name, need, have, bank, missing, slots,
-- about } }, count, slots, about }: missing is what neither your bags nor
-- the bank hold; slots what the whole count takes beyond what you carry.
-- Pure on look.
function ZB.Need(quests, look)
    local byItem, order = {}, {}
    for _, q in ipairs(quests or {}) do
        local f = look.facts(q)
        if type(f) == "table" and type(f.i) == "table" and not look.done(q) then
            local log
            for _, item in ipairs(f.i) do
                item = tonumber(item)
                if item then
                    local name = look.name(item)
                    log = log or look.log(q) or {}
                    local n
                    for _, o in ipairs(log) do
                        local text = type(o.text) == "string" and o.text:lower()
                        if text and name and text:find(name:lower(), 1, true) and tonumber(o.need) then n = tonumber(o.need) break end
                    end
                    local about = false
                    if not n then
                        n = type(f.ic) == "table" and tonumber(f.ic[item]) or nil
                        if not n then n, about = 1, true end
                    end
                    local row = byItem[item]
                    if not row then
                        row = { item = item, name = name, need = 0, about = false }
                        byItem[item] = row
                        order[#order + 1] = row
                    end
                    row.need = row.need + n
                    row.about = row.about or about
                end
            end
        end
    end
    local out = { items = {}, count = 0, slots = 0, about = false }
    for _, row in ipairs(order) do
        local have = math.max(0, tonumber(look.count(row.item)) or 0)
        local bank = math.max(0, look.bank and tonumber(look.bank(row.item)) or 0)
        row.have, row.bank = have, bank
        row.missing = math.max(0, row.need - have - bank)
        if row.need > have then
            local stack = tonumber(look.stack(row.item))
            if stack and stack >= 1 then
                row.slots = math.ceil(row.need / stack) - math.ceil(math.min(have, row.need) / stack)
            else
                -- Unknown stack: a slot for an item you don't carry yet.
                row.slots = have > 0 and 0 or 1
                row.about = true
            end
            out.items[#out.items + 1] = row
            out.count = out.count + row.missing
            out.slots = out.slots + row.slots
            out.about = out.about or row.about
        end
    end
    return out
end

-- The quests the guide does in steps first..last: applicable(step, i). Pure.
function ZB.QuestsIn(steps, first, last, applicable)
    local out, seen = {}, {}
    for i = first, math.min(last, #steps) do
        local s = steps[i]
        local q = type(s) == "table" and tonumber(s.questId)
        if q and not seen[q] and applicable(s, i) then seen[q] = true; out[#out + 1] = q end
    end
    return out
end

-- The warning, or nil when the slots are there. need: ZB.Need's result;
-- greys: grey items you could sell. Returns text, tip lines. Pure but for words.
function ZB.Text(zoneName, need, free, greys)
    if type(need) ~= "table" or not tonumber(free) or need.slots <= free then return nil end
    local text = (need.about and L["%s: quest items need about %d bag slots, %d free."]
        or L["%s: quest items need %d bag slots, %d free."]):format(zoneName, need.slots, free)
    local hint = (greys or 0) > 0 and (L["Sell %d grey items at the next vendor, or bank some."]):format(greys)
        or L["Make room at the next vendor or the bank."]
    local tip = {}
    for k, row in ipairs(need.items) do
        if k > ZB.TIP_ITEMS then
            tip[#tip + 1] = (L["%d more"]):format(#need.items - ZB.TIP_ITEMS)
            break
        end
        local line = (L["%s: %d to collect"]):format(row.name or ("#" .. row.item), row.missing)
        if (row.bank or 0) > 0 then
            line = line .. "; " .. (L["Have %d (%d in the bank)"]):format((row.have or 0) + row.bank, row.bank)
        end
        tip[#tip + 1] = line
    end
    if need.about then tip[#tip + 1] = L["Some stack sizes aren't known yet: one slot each is counted."] end
    return text .. " " .. hint, tip
end

---------------------------------------------------------------------------
-- The game
---------------------------------------------------------------------------

-- A step's zone: its map, or the zone a cave, building or town map is in.
local zoneOfMap = {}
function ZB.ZoneOfMap(map)
    local ZS = E.ZoneShop
    if ZS and type(ZS.ZoneOfMap) == "function" then return ZS.ZoneOfMap(map) end
    map = tonumber(map)
    if not map then return nil end
    if zoneOfMap[map] then return zoneOfMap[map] end
    local zone, at = map, map
    if C_Map and C_Map.GetMapInfo then
        for _ = 1, 3 do
            local ok, info = pcall(C_Map.GetMapInfo, at)
            local kind = ok and type(info) == "table" and tonumber(Plain(info.mapType))
            local parent = ok and type(info) == "table" and tonumber(Plain(info.parentMapID))
            if not (kind and kind > 3 and parent and parent > 0) then break end
            zone, at = parent, parent
        end
    end
    zoneOfMap[map] = zone
    return zone
end

local function ZoneName(zone)
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, zone)
        local name = ok and type(info) == "table" and Plain(info.name)
        if type(name) == "string" and name ~= "" then return name end
    end
    return (L["Map %d"]):format(tonumber(zone) or 0)
end

-- Stack sizes the game has told (account-wide, at most ZB.STACK_KEEP).
local function Stacks()
    local db = AetherGuideDB
    if type(db) ~= "table" then return nil end
    if type(db.itemStacks) ~= "table" then db.itemStacks = {} end
    return db.itemStacks
end
ZB.Stacks = Stacks

-- Keep one: when full, the smallest item ids go first (as HistoryBounds does).
function ZB.KeepStack(t, item, stack)
    if type(t) ~= "table" or not (tonumber(item) and tonumber(stack)) then return end
    if t[item] == stack then return end
    t[item] = stack
    local n, keys = 0, {}
    for k in pairs(t) do n = n + 1; keys[n] = k end
    if n <= ZB.STACK_KEEP then return end
    table.sort(keys, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    for i = 1, n - ZB.STACK_KEEP do t[keys[i]] = nil end
end

local function Stack(item)
    local saved = Stacks()
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    local ok, name, stack, _
    if info then ok, name, _, _, _, _, _, _, stack = pcall(info, item) end
    stack = ok and Plain(name) ~= nil and tonumber(Plain(stack)) or nil
    if stack and stack >= 1 then
        ZB.KeepStack(saved, item, stack)
        return stack
    end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
    return saved and tonumber(saved[item]) or nil
end
ZB.Stack = Stack

local function Look()
    local QM, BL = E.QuestMastery, E.BuyList
    return {
        facts = function(q) return QM.Facts(q) end,
        done = QM.Done, log = QM.LogObjectives,
        count = BL and BL.BagCount or function() return 0 end,
        bank = BL and BL.BankCount or nil,
        stack = Stack, name = QM.ItemName,
    }
end

local runsOf = setmetatable({}, { __mode = "k" })
local function RunsOf(guide)
    local c = runsOf[guide]
    if c and c.n == #guide.steps then return c.runs end
    local runs = ZB.Runs(guide.steps, function(s) return ZB.ZoneOfMap(s.zoneMapId) end)
    runsOf[guide] = { n = #guide.steps, runs = runs }
    return runs
end

local function Greys()
    local B = E.Bags
    if not (B and B.Greys) then return 0 end
    local ok, list = pcall(B.Greys, B)
    return ok and type(list) == "table" and #list or 0
end

-- { text, tip, zone, need, free } for the guide at idx, or nil.
function ZB:Check(guide, idx)
    if E:GetSetting("zoneBagSpace") == false then return nil end
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not tonumber(idx) then return nil end
    local QM, B = E.QuestMastery, E.Bags
    if not (QM and QM.Data and B and B.FreeSlots) then return nil end
    local now = GetTime and GetTime() or 0
    local key = tostring(guide.id) .. ":" .. tostring(idx)
    local c = self.cache
    if c and c.key == key and now - c.at < ZB.KEEP then return c.result end
    -- In a fight: what was there stays (nothing is worked out).
    if Fighting() then return c and c.key == key and c.result or nil end
    local result
    local run, from = ZB.Target(RunsOf(guide), idx)
    if run and QM.Data() then
        local quests = ZB.QuestsIn(guide.steps, from, run.last, function(s, i)
            return E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i)
        end)
        local ok, need = pcall(ZB.Need, quests, Look())
        local free = B:FreeSlots()
        if ok and need and free then
            local name = ZoneName(run.zone)
            local text, tip = ZB.Text(name, need, free, need.slots > free and Greys() or 0)
            if text then result = { text = text, tip = tip, zone = name, need = need, free = free } end
        end
    end
    self.cache = { key = key, at = now, result = result }
    return result
end

function ZB:Current()
    local _, idx, guide = E:GetActiveStep()
    return self:Check(guide, idx)
end

local function Drop() ZB.cache = nil end
E:OnGameEvent("BAG_UPDATE_DELAYED", "ZoneBags", Drop)
E:OnGameEvent("QUEST_LOG_UPDATE", "ZoneBags", Drop)
E:OnGameEvent("GET_ITEM_INFO_RECEIVED", "ZoneBags", Drop)

-- The Modern Glass tracker and Today (E.TrackerAdvice, GlassTracker.lua).
E.TrackerAdvice = E.TrackerAdvice or {}
table.insert(E.TrackerAdvice, { id = "zoneBags", order = 20, fn = function(_, guide, idx)
    local r = ZB:Check(guide, idx)
    if not r then return nil end
    return { text = r.text, tone = "caution", tipTitle = (L["Bag space for %s"]):format(r.zone), tip = r.tip }
end })

-- The classic tracker: a line under the step.
E:RegisterNoteLine("zoneBags", function(_, guide, idx)
    local C = E.ConceptA
    if C and C.GlassTrackerActive and C:GlassTrackerActive() then return nil end
    local r = ZB:Check(guide, idx)
    return r and (E:ThemeText("|cffffcc85") .. r.text .. "|r") or nil
end, 41)
