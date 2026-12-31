-- AetherGuide/ZoneShop.lua
-- 9.0: a shopping list when the guide takes you into a new zone. When the
-- step you're on starts a stay in another zone (or a new guide, the next
-- chapter of a campaign, starts), the tracker shows what the quests you'll
-- hand in there ask for that a vendor sells or the Auction House can have,
-- how many you need and how many are missing (E.BuyList: the quest log,
-- the quest data's counts, the guide's notes). Items you already carry
-- enough of, and items that drop only or bind to you, are left out (the
-- last are counted). The Modern Glass tracker shows it as a small card
-- (GlassTracker.lua) with Dismiss and Full list (the Guides page's Items to
-- buy); the classic tracker as one line under the step.
--
-- A zone stay: ZS.MIN_RUN steps or more in a row on one zone's map. A
-- shorter stretch somewhere else (a flight, a turn-in in town and back) is
-- a flicker: it neither shows a list nor ends the stay. Each stay of each
-- guide shows its list once: the last ZS.KEEP stays are remembered in the
-- character's saved data, so a reload doesn't show it again. /ag shoplist
-- zone shows it again. Hidden in combat; nothing is ever bought.
-- The quest data (AetherGuide_QuestFacts, load on demand) is never loaded
-- at login for this: only when a new stay starts while you play, in the
-- background and out of combat (or at once for /ag shoplist zone).
--
-- 10.0: vendor rows are grouped by the town the vendor stands in, towns the
-- route ahead passes first ("on the way"); a vendor row sets a waypoint to
-- that vendor (10-304, 10-305). "Next town" hides the card until you next
-- walk into a town with a vendor (10-303). The list also shows when you
-- arrive in the zone of a stay ahead (ZONE_CHANGED_NEW_AREA), not only on
-- the step change; still once per stay (10-306). What's in the bank counts
-- (BuyList.lua).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local ZS = {}
E.ZoneShop = ZS

ZS.MIN_RUN = 3   -- steps in a row on one zone before you're there (fewer: a flicker)
ZS.ROWS = 6      -- item rows the tracker card shows; "and N more" for the rest
ZS.KEEP = 40     -- zone stays remembered between sessions
ZS.CAP = 30      -- rows the list keeps (BuyList)

local function Plain(v) return E.Plain(v) end
local function Fighting() return InCombatLockdown and Plain(InCombatLockdown()) == true end

E:RegisterSetting({
    key = "zoneShopList", section = "display", default = true,
    label = L["Shopping list when entering a zone"],
    tooltip = L["When the guide takes you into a new zone, the tracker lists what the quests there ask for that you can buy from a vendor or the Auction House, and how many. Once per zone; /ag shoplist zone shows it again. Nothing is bought for you."],
    onChange = function(v)
        if v == false then ZS:Clear() else ZS:Check(nil, nil) end
    end,
})

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------

-- The zone stays of a guide's steps: { { zone, first, last } } in order.
-- zoneOf(step) -> a zone id or nil (a step without a map goes with the
-- stay before it). Stretches shorter than ZS.MIN_RUN steps are flickers:
-- they aren't stays, and the same zone on both sides of one is one stay.
function ZS.Runs(steps, zoneOf)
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
        if r.n >= ZS.MIN_RUN then
            local prev = out[#out]
            if prev and prev.zone == r.zone then prev.last = r.last
            else out[#out + 1] = { zone = r.zone, first = r.first, last = r.last } end
        end
    end
    return out
end

-- The stay a step is in, or nil (a flicker between two stays).
function ZS.RunAt(runs, idx)
    idx = tonumber(idx)
    if not idx then return nil end
    for _, r in ipairs(runs or {}) do
        if idx >= r.first and idx <= r.last then return r end
        if r.first > idx then return nil end
    end
end

function ZS.Key(guideId, run)
    return tostring(guideId) .. "@" .. tostring(run.zone) .. "@" .. tostring(run.first)
end

-- What the card shows from a list (BuyList): the vendor rows by town (the
-- town the vendor stands in, else the vendor's zone; towns on the way
-- first), then "auction"; at most max rows in all, each row { name,
-- quantity, place, spot, have }, the vendor only when it changes from the
-- row before; more: the rows left out; notes: the count of items that
-- can't be bought. Pure but for the words.
function ZS.View(list, max)
    local BL = E.BuyList
    max = max or ZS.ROWS
    local view = { groups = {}, rows = 0, more = 0, notes = {} }
    if type(list) ~= "table" then return view end
    local total = #list.vendor + #list.auction
    local towns, byLabel = {}, {}
    for _, r in ipairs(list.vendor) do
        if view.rows >= max then break end
        local town = r.town or (r.spot and r.spot.map and ZS.ZoneName(r.spot.map)) or L["Vendor"]
        local g = byLabel[town]
        if not g then
            g = { kind = "vendor", town = town, label = town, rows = {}, onWay = false }
            byLabel[town] = g
            towns[#towns + 1] = g
        end
        g.onWay = g.onWay or r.onWay == true
        local where = r.spot and (L["Sold by %s"]):format(r.spot.name) or r.source or L["Vendor listed"]
        if where == g.place then where = nil else g.place = where end
        g.rows[#g.rows + 1] = { name = r.name, quantity = BL.QuantityText(r), place = where, item = r.item, kind = r.kind,
            spot = r.spot, have = BL.HaveText(r), onWay = r.onWay == true }
        view.rows = view.rows + 1
    end
    -- Towns on the way first; otherwise the order the rows are needed in.
    local ordered = {}
    for _, g in ipairs(towns) do if g.onWay then ordered[#ordered + 1] = g end end
    for _, g in ipairs(towns) do if not g.onWay then ordered[#ordered + 1] = g end end
    for _, g in ipairs(ordered) do
        if g.onWay then g.label = (L["%s, on the way"]):format(g.town) end
        g.place = nil
        view.groups[#view.groups + 1] = g
    end
    local rows = {}
    for _, r in ipairs(list.auction) do
        if view.rows >= max then break end
        local where = r.price and (L["Last seen at %s each"]):format(BL.Money(r.price)) or nil
        rows[#rows + 1] = { name = r.name, quantity = BL.QuantityText(r), place = where, item = r.item, kind = r.kind, have = BL.HaveText(r) }
        view.rows = view.rows + 1
    end
    if #rows > 0 then view.groups[#view.groups + 1] = { kind = "auction", label = L["Auction House"], rows = rows } end
    view.more = total - view.rows + (list.more or 0)
    if (list.bound or 0) > 0 then
        view.notes[1] = (L["%d items drop only or bind to you, so they can't be bought and aren't listed."]):format(list.bound)
    end
    return view
end

---------------------------------------------------------------------------
-- The game
---------------------------------------------------------------------------

-- A step's zone: its map, or the zone a cave, building or town map is in.
local zoneOfMap = {}
function ZS.ZoneOfMap(map)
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
local function StepZone(step) return ZS.ZoneOfMap(step.zoneMapId) end

function ZS.ZoneName(zone)
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, zone)
        local name = ok and type(info) == "table" and Plain(info.name)
        if type(name) == "string" and name ~= "" then return name end
    end
    return (L["Map %d"]):format(tonumber(zone) or 0)
end

local runsOf = setmetatable({}, { __mode = "k" })
local function RunsOf(guide)
    local c = runsOf[guide]
    if c and c.n == #guide.steps then return c.runs end
    local runs = ZS.Runs(guide.steps, StepZone)
    runsOf[guide] = { n = #guide.steps, runs = runs }
    return runs
end

-- The stays already shown (saved, newest last; this session's too).
local session = {}
local function SeenList()
    local db = AetherGuideCharDB
    if type(db) ~= "table" then return session end
    if type(db.zoneShopSeen) ~= "table" then db.zoneShopSeen = {} end
    return db.zoneShopSeen
end
function ZS.WasShown(key)
    for _, k in ipairs(SeenList()) do if k == key then return true end end
    return false
end
function ZS.Remember(key)
    local seen = SeenList()
    for i = #seen, 1, -1 do if seen[i] == key then table.remove(seen, i) end end
    seen[#seen + 1] = key
    while #seen > ZS.KEEP do table.remove(seen, 1) end
end

local function Changed()
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    E:FireEvent("ZONE_SHOP_CHANGED", ZS.card)
    if E.RedrawTracker and not Fighting() and not (E.ConceptA and E.ConceptA.GlassTrackerActive and E.ConceptA:GlassTrackerActive()) then
        pcall(E.RedrawTracker)
    end
end

-- The list for the steps ahead in this stay (the quest data loaded).
function ZS:Build(guide, idx, run, key)
    local QM, BL = E.QuestMastery, E.BuyList
    local data = QM and QM.Data and QM.Data()
    if not (data and BL and type(guide) == "table") then return nil end
    local ok, list = pcall(BL.FromGuide, guide, idx, BL.GuideLook(guide, data), ZS.CAP, run.last)
    if not (ok and type(list) == "table") then return nil end
    pcall(BL.MarkRoute, list, guide, idx)
    -- The vendor data (which vendor sells what), in the background: then
    -- the list again, with the nearest vendors.
    if BL.WantVendorData then
        BL.WantVendorData("zoneshop", function()
            local card = ZS.card
            if card and card.key == key and not card.dismissed and not Fighting() then
                local _, now, g = E:GetActiveStep()
                if g == guide and now then card.list = ZS:Build(guide, now, run, key) or card.list end
                Changed()
            end
        end)
    end
    BL:Wait("zoneshop", list.waiting, key, function()
        local card = ZS.card
        if card and card.key == key and not Fighting() then
            local _, now, g = E:GetActiveStep()
            if g == guide and now then card.list = ZS:Build(guide, now, run, key) or card.list end
            Changed()
        end
    end)
    return list
end

local function Active()
    local _, idx, guide = E:GetActiveStep()
    if type(guide) == "table" and type(guide.steps) == "table" and idx then return guide, idx end
end

-- The quest data, loaded in the background (a piece a frame, never in
-- combat: Modules.lua); then look again.
local function LoadDataThenCheck()
    if ZS.loading then return end
    local function Done()
        ZS.loading = nil
        if Fighting() then ZS.pending = true; return end
        local QM = E.QuestMastery
        if QM and QM.Data and QM.Data() then
            ZS:Check(nil, nil)
            if ZS.arrivalWait then ZS:Arrived() end
        end
    end
    if E.QueueModule and E:GetModule("AetherGuide_QuestFacts") then
        ZS.loading = E:QueueModule("AetherGuide_QuestFacts", Done) == true or nil
    elseif C_Timer and C_Timer.After then
        ZS.loading = true
        C_Timer.After(0.5, function()
            local QM = E.QuestMastery
            if not Fighting() and QM and QM.Data then QM.Data(true) end
            Done()
        end)
    end
end

-- The step moved (or a guide was picked): a new zone stay shows its list once.
-- ZS.ready: past login (the quest data may be loaded for it from then on).
function ZS:Check(guide, idx)
    if E:GetSetting("zoneShopList") == false then return self:Clear() end
    if Fighting() then self.pending = true; return end
    self.pending = nil
    if type(guide) ~= "table" or not tonumber(idx) then guide, idx = Active() end
    if not guide then return end
    local run = ZS.RunAt(RunsOf(guide), idx)
    if not run then return end -- between two stays: what's there stays
    local key = ZS.Key(guide.id, run)
    local card = self.card
    if card and card.key == key then
        -- The same stay, a step further: the list for the steps still ahead.
        if not card.dismissed and card.from ~= idx then
            card.from = idx
            card.list = self:Build(guide, idx, run, key) or card.list
            Changed()
        end
        return
    end
    if card then self.card = nil end
    if ZS.WasShown(key) then
        if card then Changed() end
        return
    end
    local QM = E.QuestMastery
    if not (QM and QM.Data and QM.Data()) then
        if card then Changed() end
        if ZS.ready then LoadDataThenCheck() end
        return
    end
    ZS.Remember(key)
    local list = self:Build(guide, idx, run, key)
    if list then
        self.card = { key = key, guideId = guide.id, zone = run.zone, name = ZS.ZoneName(run.zone), run = run,
            from = idx, list = list, guide = guide }
    end
    Changed()
end

function ZS:Clear()
    if not self.card then return end
    self.card = nil
    Changed()
end

function ZS:Dismiss()
    if self.card and not self.card.dismissed then
        self.card.dismissed = true
        self.card.remind = nil
        Changed()
    end
end

---------------------------------------------------------------------------
-- 10-303 "Next town": the card goes and comes back when you next walk into
-- a town with a vendor (TownVisit.lua says what a town is: service NPCs
-- close together). Pressed in a town, it waits until you've left it.
---------------------------------------------------------------------------
ZS.TOWN_CHECK = 3  -- seconds between looks while a reminder waits

-- Whether you're in a town with a vendor now (false when it can't be told).
function ZS.InTownWithVendor()
    local TV = E.TownVisit
    if not (TV and TV.InTown) then return false end
    local ok, inTown, around = pcall(TV.InTown, TV)
    if not (ok and inTown and type(around) == "table") then return false end
    for _, n in ipairs(around.npcs or {}) do if n.kind == "vendor" then return true end end
    return false
end

function ZS:RemindLater()
    local card = self.card
    if not card then return end
    card.dismissed, card.remind = true, true
    -- Pressed in a town: that town doesn't count.
    card.remindArmed = not ZS.InTownWithVendor()
    E.Out(L["The shopping list comes back at the next town with a vendor."])
    Changed()
end

-- A look while a reminder waits (a navigation task; never in combat).
function ZS:TownCheck()
    local card = self.card
    if not (card and card.remind) or Fighting() then return end
    local inTown = ZS.InTownWithVendor()
    if not inTown then card.remindArmed = true; return end
    if not card.remindArmed then return end
    card.remind, card.remindArmed, card.dismissed = nil, nil, false
    local guide, idx = Active()
    if guide == card.guide and idx then card.list = self:Build(guide, idx, card.run, card.key) or card.list end
    Changed()
end
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("zoneShopTown", ZS.TOWN_CHECK, function()
        return ZS.card ~= nil and ZS.card.remind == true
    end, function() ZS:TownCheck() end)
end

---------------------------------------------------------------------------
-- 10-306 Arriving in a zone: when the zone you walk into is the zone of a
-- stay ahead in the guide (the next one in that zone), its list shows now,
-- once per stay (the same memory as the step change).
---------------------------------------------------------------------------
-- The stay ahead in zone: the one you're in, or the next one there. Pure.
function ZS.StayAhead(runs, idx, zone)
    idx = tonumber(idx)
    if not (idx and zone) then return nil end
    for _, r in ipairs(runs or {}) do
        if r.last >= idx and r.zone == zone then return r end
    end
end

function ZS:Arrived()
    if E:GetSetting("zoneShopList") == false then return end
    if Fighting() then self.pendingArrival = true; return end
    self.pendingArrival = nil
    local guide, idx = Active()
    if not guide then return end
    local map = C_Map and C_Map.GetBestMapForUnit and tonumber(Plain(C_Map.GetBestMapForUnit("player")))
    local zone = map and ZS.ZoneOfMap(map)
    local run = ZS.StayAhead(RunsOf(guide), idx, zone)
    if not run then return end
    local key = ZS.Key(guide.id, run)
    if (self.card and self.card.key == key) or ZS.WasShown(key) then return end
    local QM = E.QuestMastery
    if not (QM and QM.Data and QM.Data()) then
        self.arrivalWait = true
        if ZS.ready then LoadDataThenCheck() end
        return
    end
    self.arrivalWait = nil
    ZS.Remember(key)
    local list = self:Build(guide, idx, run, key)
    if list then
        self.card = { key = key, guideId = guide.id, zone = run.zone, name = ZS.ZoneName(run.zone), run = run,
            from = idx, list = list, guide = guide }
    end
    Changed()
end

-- Show this zone's list again (/ag shoplist zone): returns the card or nil.
function ZS:ShowAgain()
    if Fighting() then return nil end
    local guide, idx = Active()
    if not guide then return nil end
    local run = ZS.RunAt(RunsOf(guide), idx)
    if not run then
        -- Between two stays: the stay these steps lead into.
        for _, r in ipairs(RunsOf(guide)) do if r.first > idx then run = r; break end end
    end
    if not run then return nil end
    local key = ZS.Key(guide.id, run)
    local QM = E.QuestMastery
    if not (QM and QM.Data and QM.Data(true)) then return nil end
    ZS.Remember(key)
    local list = self:Build(guide, idx, run, key)
    if not list then return nil end
    self.card = { key = key, guideId = guide.id, zone = run.zone, name = ZS.ZoneName(run.zone), run = run,
        from = idx, list = list, guide = guide }
    Changed()
    return self.card
end

-- What the tracker shows now: { title, view } or nil (none, dismissed,
-- the setting off, in combat, nothing left to buy).
function ZS:Card()
    local card = self.card
    if not card or card.dismissed or Fighting() or E:GetSetting("zoneShopList") == false then return nil end
    local view = ZS.View(card.list, ZS.ROWS)
    if view.rows == 0 then return nil end
    view.title = (L["Shopping for %s"]):format(card.name)
    view.key = card.key
    return view
end

-- The Guides page's Items to buy, for the guide this list is from.
function ZS:OpenFull()
    local C, card = E.ConceptA, self.card
    if not (C and card) or Fighting() then return end
    C.guidePreview = card.guideId
    C.guideShoppingBack = nil
    if C.Show then C:Show() end
    if C.IsShown and C:IsShown() then C:OpenEmbedded("@guideshopping", L["Items to buy"]) end
end

-- The classic tracker: one line under the step.
function ZS:Line()
    local C = E.ConceptA
    if C and C.GlassTrackerActive and C:GlassTrackerActive() then return nil end
    local view = self:Card()
    if not view then return nil end
    local BL, parts, shown = E.BuyList, {}, 0
    local list = self.card.list
    for _, kind in ipairs({ "vendor", "auction" }) do
        for _, r in ipairs(list[kind]) do
            if shown < 3 then parts[#parts + 1] = BL.Short(r); shown = shown + 1 end
        end
    end
    local left = #list.vendor + #list.auction + (list.more or 0) - shown
    local text = (L["Shopping for %s"]):format(self.card.name) .. ": " .. table.concat(parts, "; ")
    if left > 0 then text = (L["%s and %d more"]):format(text, left) end
    return text
end
E:RegisterNoteLine("zoneShop", function() return ZS:Line() end, 47)

-- In chat (/ag shoplist zone).
function ZS:Print()
    if Fighting() then E.Out(L["Not in a fight. Try again after it."]); return end
    local card = self:ShowAgain()
    if not card then E.Out(L["No active guide selected."]); return end
    local view = ZS.View(card.list, ZS.CAP)
    if view.rows == 0 then
        E.Out((L["Nothing to buy for the quests ahead in %s."]):format(card.name))
    else
        E.Out((L["Shopping for %s"]):format(card.name))
        for _, g in ipairs(view.groups) do
            E.Out("  " .. g.label)
            for _, r in ipairs(g.rows) do
                E.Out("    " .. r.name .. ": " .. r.quantity .. (r.have and (", " .. r.have) or "") .. (r.place and (", " .. r.place) or ""))
            end
        end
    end
    for _, line in ipairs(view.notes) do E.Out("  " .. line) end
end

-- "zone" after /ag shoplist; true when it was ours. "zone hide" dismisses;
-- "zone later" waits for the next town.
function ZS.Slash(rest)
    local word, more = tostring(rest or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if word ~= "zone" then return false end
    if more == "hide" then ZS:Dismiss()
    elseif more == "later" then ZS:RemindLater()
    else ZS:Print() end
    return true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
E:RegisterCallback("STEP_CHANGED", function(guide, _, idx) ZS:Check(guide, idx) end)
E:RegisterCallback("ENGINE_READY", function()
    if C_Timer and C_Timer.After then C_Timer.After(3, function() ZS:Check(nil, nil); ZS.ready = true end) end
end)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "ZoneShop", function()
    if ZS.ready then ZS:Arrived() end
end)
-- Several bag events may arrive in one frame. Read the live card when
-- the frame ends, and never publish a result for an earlier destination.
local queued,dirty=false,false
local function RefreshBags()
    queued=false
    if not dirty or Fighting() then return end
    dirty=false
    local card=ZS.card
    if not card or card.dismissed then return end
    local guide,idx=Active()
    if guide~=card.guide then return end
    local list=ZS:Build(guide,idx,card.run,card.key)
    if card~=ZS.card or card.dismissed then return end
    -- Preserve the existing list while source data is unavailable.
    card.list=list or card.list
    Changed()
end
E:OnGameEvent("PLAYER_REGEN_ENABLED", "ZoneShop", function()
    if ZS.pending then ZS:Check(nil, nil) end
    if ZS.pendingArrival then ZS:Arrived() end
    if dirty and not queued then RefreshBags()
    elseif ZS.card then Changed() end
end)
E:OnGameEvent("BAG_UPDATE_DELAYED", "ZoneShop", function()
    if not ZS.card or ZS.card.dismissed then return end
    dirty=true
    if queued or Fighting() then return end
    if C_Timer and C_Timer.After then
        queued=true
        C_Timer.After(0,E:Guard("ZoneShop",RefreshBags))
    else RefreshBags() end
end)
