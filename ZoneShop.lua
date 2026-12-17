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

-- What the card shows from a list (BuyList): groups "vendor" then
-- "auction", at most max rows in all, each row { name, quantity, place },
-- the vendor's place only when it changes from the row before; more: the
-- rows left out; notes: the count of items that can't be bought. Pure but
-- for the words.
function ZS.View(list, max)
    local BL = E.BuyList
    max = max or ZS.ROWS
    local view = { groups = {}, rows = 0, more = 0, notes = {} }
    if type(list) ~= "table" then return view end
    local total = #list.vendor + #list.auction
    for _, g in ipairs({ { "vendor", L["Vendor"] }, { "auction", L["Auction House"] } }) do
        local rows, place = {}, nil
        for _, r in ipairs(list[g[1]]) do
            if view.rows >= max then break end
            local where
            if g[1] == "vendor" then
                where = r.source or L["Vendor listed"]
                if where == place then where = nil else place = where end
            elseif r.price then
                where = (L["Last seen at %s each"]):format(BL.Money(r.price))
            end
            rows[#rows + 1] = { name = r.name, quantity = BL.QuantityText(r), place = where, item = r.item, kind = r.kind }
            view.rows = view.rows + 1
        end
        if #rows > 0 then view.groups[#view.groups + 1] = { kind = g[1], label = g[2], rows = rows } end
    end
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
        if QM and QM.Data and QM.Data() then ZS:Check(nil, nil) end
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
        Changed()
    end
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
                E.Out("    " .. r.name .. ": " .. r.quantity .. (r.place and (", " .. r.place) or ""))
            end
        end
    end
    for _, line in ipairs(view.notes) do E.Out("  " .. line) end
end

-- "zone" after /ag shoplist; true when it was ours. "zone hide" dismisses.
function ZS.Slash(rest)
    local word, more = tostring(rest or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if word ~= "zone" then return false end
    if more == "hide" then ZS:Dismiss() else ZS:Print() end
    return true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
E:RegisterCallback("STEP_CHANGED", function(guide, _, idx) ZS:Check(guide, idx) end)
E:RegisterCallback("ENGINE_READY", function()
    if C_Timer and C_Timer.After then C_Timer.After(3, function() ZS:Check(nil, nil); ZS.ready = true end) end
end)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "ZoneShop", function()
    if ZS.pending then ZS:Check(nil, nil) end
    if ZS.card then Changed() end
end)
E:OnGameEvent("BAG_UPDATE_DELAYED", "ZoneShop", function()
    local card = ZS.card
    if not card or card.dismissed or Fighting() then return end
    local guide, idx = Active()
    if guide ~= card.guide then return end
    card.list = ZS:Build(guide, idx, card.run, card.key) or card.list
    Changed()
end)
