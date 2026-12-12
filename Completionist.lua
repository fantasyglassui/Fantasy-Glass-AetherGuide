-- AetherGuide/Completionist.lua
-- 8.2 collections and completionism (phase 11), on top of the 7.0 mount and
-- pet planner (Collections.lua), the matching looks (Wardrobe.lua), the world
-- events (WorldEventIntel.lua, dates only from the game's calendar) and your
-- other characters' bags and bank (ProfessionAlts.lua notes them already).
--   * 8101 account-wide atlas: every mount, pet and look across your
--     characters. Items count from each character's bags and bank as the game
--     last showed them; with "Remember collections" on, each character also
--     writes down what it has (quest mounts too) when you play it
--     (AetherGuideDB.collectAtlas, on this computer, at most 50 characters).
--   * 8102 how hard each one is, from what the data says: a vendor, a quest
--     chain, a reputation, a drop, a raid with one try a lockout, a drop not
--     confirmed on WoW: Forever. No drop chances: the data has none.
--   * 8103 duplicates: more than one copy here, or the same one on another
--     character; item tooltips say whether you have it already.
--   * 8104 your wishlist ranked: goals and wished-for looks, best next first,
--     with the reasons (ready now, an event on now, saved to the raid, close
--     by, affordable, the last piece of a look).
--   * 8105 limited-time calendar: what each world event gives, when it's on
--     (the game's calendar), and your raid lockouts for raid drops.
--   * 8106 preparation: what one needs before you can get it, ticked off.
--   * 8109 by zone: how much of each zone's and dungeon's collectibles you have.
--   * 8110 completionist adventure: unfinished goals grouped into runs by
--     place, the best few, onto /ag trip.
-- Commands (all under /ag collect): atlas [on|off|clear], dupes, about <n|name>,
-- prep, plan, events, zones, here, adventure [go], looks (Wardrobe.lua).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CP = {}
E.Completionist = CP

CP.MAX_CHARS = 50       -- characters kept in the atlas
CP.MAX_KEYS = 600       -- collectibles kept per character
CP.SHOW = 15            -- rows printed per list
CP.RUNS = 4             -- runs in a completionist adventure

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function CO() return E.Collections end
local function WD() return E.Wardrobe end
local function Norm(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("[^%w]", "")) end
CP.Norm = Norm

E:RegisterSetting({
    key = "rememberCollections", section = "other", default = false,
    label = L["Remember collections"],
    tooltip = L["Each character writes down which mounts, pets and looks it has when you play it, so /ag collect atlas can show them across your characters. Kept on this computer."],
})
E:RegisterSetting({
    key = "collectionTooltip", section = "other", default = true,
    label = L["Collection line on item tooltips"],
    tooltip = L["On a mount, pet or look piece, say whether you or your other characters have it already."],
})

---------------------------------------------------------------------------
-- Everything collectible (mounts, pets, looks)
---------------------------------------------------------------------------
-- The raids are the ones WoW: Forever's own data has: the raid walkthroughs
-- the packs ship (RaidJournal reads them). No list of our own.
local RAID
function CP.RaidNames()
    if RAID then return RAID end
    local set = {}
    local RJ = E.RaidJournal
    if RJ and RJ.Raids then
        local ok, list = pcall(RJ.Raids, RJ)
        if ok then for _, g in ipairs(list or {}) do set[Norm(g.dungeon or g.title)] = true end end
    end
    if next(set) then RAID = set end
    return set
end
function CP.ForgetRaids() RAID = nil end

-- A raid: one of the packs' raids, or the guide's note says so.
function CP.IsRaid(e)
    if e.dungeon and CP.RaidNames()[Norm(e.dungeon)] then return true end
    return type(e.detail) == "string" and e.detail:find("A raid", 1, true) ~= nil
end

-- Every item an entry can be (a reputation mount has several). Pure.
function CP.Ids(e)
    local out = {}
    if e.itemId then out[#out + 1] = e.itemId end
    for _, id in ipairs(e.items or {}) do if tonumber(id) and tonumber(id) ~= e.itemId then out[#out + 1] = tonumber(id) end end
    return out
end

local cache
function CP:Entries()
    local rev = E.registryRevision or 0
    if cache and cache.rev == rev then return cache.list, cache.byItem end
    local list, byItem = {}, {}
    local C, W = CO(), WD()
    for _, e in ipairs(C and C:Data().entries or {}) do list[#list + 1] = e end
    for _, e in ipairs(W and W:Data().entries or {}) do list[#list + 1] = e end
    for _, e in ipairs(list) do
        for _, id in ipairs(CP.Ids(e)) do byItem[id] = byItem[id] or e end
    end
    cache = { rev = rev, list = list, byItem = byItem }
    return list, byItem
end

local function Loaded() local C = CO(); return C and C:Loaded() end

local function Side() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end

-- Rows for this character: mounts and pets that fit, looks for your side.
function CP:MyRows(have)
    local C, W = CO(), WD()
    local rows = {}
    for _, r in ipairs(C and C:List(nil, have) or {}) do rows[#rows + 1] = r end
    if W then
        local me = { level = (UnitLevel and tonumber(Plain(UnitLevel("player")))) or 1, rep = function() return nil end }
        for _, r in ipairs(W:List(have)) do
            for _, row in ipairs((W.SetRows(r.set, have))) do
                row.needs = C.Needs(row.e, me)
                rows[#rows + 1] = row
            end
        end
    end
    return rows
end

---------------------------------------------------------------------------
-- 8101 Across your characters
---------------------------------------------------------------------------
local function Key()
    local P = E.Packs
    if P and P.CharacterKey then return P.CharacterKey() end
    local name = UnitName and Plain(UnitName("player"))
    if not name then return nil end
    local realm = GetRealmName and Plain(GetRealmName())
    return name .. (realm and ("-" .. realm) or ""), name, realm
end
local function Chars()
    return type(AetherGuideDB) == "table" and type(AetherGuideDB.profChars) == "table" and AetherGuideDB.profChars or {}
end
local function Snaps()
    return type(AetherGuideDB) == "table" and type(AetherGuideDB.collectAtlas) == "table" and AetherGuideDB.collectAtlas or {}
end
CP.Chars, CP.Snaps = Chars, Snaps

local function Held(c, id)
    return (tonumber((c.bags or {})[id]) or 0) + (tonumber((c.bank or {})[id]) or 0)
end

-- Does one character have it, from its bags and bank or its own record? n or 0. Pure.
function CP.CharHas(e, key, chars, snaps)
    local n = 0
    local c = chars[key]
    if type(c) == "table" then
        for _, id in ipairs(CP.Ids(e)) do n = n + Held(c, id) end
    end
    local s = snaps[key]
    if n == 0 and type(s) == "table" and type(s.have) == "table" and s.have[e.key] then n = 1 end
    return n
end

-- Your other characters with it: { { key, name, n } }, by name. Pure.
function CP.HoldersOf(e, chars, snaps, meKey)
    local out, seen = {}, {}
    local function Add(key, rec)
        if key == meKey or seen[key] then return end
        seen[key] = true
        local n = CP.CharHas(e, key, chars, snaps)
        if n > 0 then out[#out + 1] = { key = key, name = (type(rec) == "table" and rec.name) or tostring(key):match("^[^-]+") or key, n = n } end
    end
    for key, c in pairs(chars or {}) do Add(key, c) end
    for key, s in pairs(snaps or {}) do Add(key, s) end
    table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return out
end

-- Per kind: { total, me, account, chars = { [name] = n } }. mine(e) says
-- whether this character has it. Pure.
function CP.Atlas(entries, mine, chars, snaps, meKey)
    local kinds = {}
    local keys = {}
    for key in pairs(chars or {}) do keys[key] = (chars[key] or {}).name end
    for key, s in pairs(snaps or {}) do keys[key] = keys[key] or (type(s) == "table" and s.name) end
    for _, e in ipairs(entries) do
        local k = kinds[e.kind]
        if not k then k = { total = 0, me = 0, account = 0, chars = {} }; kinds[e.kind] = k end
        k.total = k.total + 1
        local any = false
        if mine(e) then k.me = k.me + 1; any = true end
        for key, name in pairs(keys) do
            if key ~= meKey and CP.CharHas(e, key, chars, snaps) > 0 then
                any = true
                local label = name or tostring(key)
                k.chars[label] = (k.chars[label] or 0) + 1
            end
        end
        if any then k.account = k.account + 1 end
    end
    return kinds
end

-- What this character has now, as a record for the atlas. Pure on rows.
function CP.Snapshot(rows, now, who)
    local have, n = {}, 0
    for _, r in ipairs(rows) do
        if r.have and n < CP.MAX_KEYS then have[r.e.key] = true; n = n + 1 end
    end
    return { name = who.name, realm = who.realm, faction = who.faction, class = who.class, at = now, have = have }
end

-- Keep at most max characters: the ones not played for longest go. Pure on t.
function CP.Trim(t, max)
    local keys = {}
    for k, v in pairs(t) do keys[#keys + 1] = { k = k, at = type(v) == "table" and tonumber(v.at) or 0 } end
    if #keys <= max then return 0 end
    table.sort(keys, function(a, b) if a.at ~= b.at then return a.at < b.at end return tostring(a.k) < tostring(b.k) end)
    local gone = 0
    for i = 1, #keys - max do t[keys[i].k] = nil; gone = gone + 1 end
    return gone
end

function CP:Remember()
    if E:GetSetting("rememberCollections") ~= true or not Loaded() or type(AetherGuideDB) ~= "table" then return false end
    local key, name, realm = Key()
    if not key then return false end
    local all, own = {}, {}
    for _, e in ipairs((self:Entries())) do all[#all + 1] = e end
    local C = CO()
    for _, e in ipairs(all) do own[#own + 1] = { e = e, have = C.Has(e) } end
    if type(AetherGuideDB.collectAtlas) ~= "table" then AetherGuideDB.collectAtlas = {} end
    local class = UnitClass and select(2, UnitClass("player"))
    AetherGuideDB.collectAtlas[key] = CP.Snapshot(own, (time and time()) or 0,
        { name = name, realm = realm, faction = Side(), class = Plain(class) })
    CP.Trim(AetherGuideDB.collectAtlas, CP.MAX_CHARS)
    return true
end

local pending = false
local function Soon()
    if pending or E:GetSetting("rememberCollections") ~= true then return end
    pending = true
    local run = function()
        pending = false
        local ok, err = pcall(CP.Remember, CP)
        if not ok and E.ReportError then E:ReportError("collection atlas", err) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(10, run) else run() end
end
E:OnGameEvent("PLAYER_ENTERING_WORLD", "Completionist", Soon)
E:OnGameEvent("BAG_UPDATE_DELAYED", "Completionist", Soon)
E:OnGameEvent("QUEST_TURNED_IN", "Completionist", Soon)

---------------------------------------------------------------------------
-- 8103 Duplicates
---------------------------------------------------------------------------
-- Collectibles you hold more than once on your account: { e, here, others }.
-- count(id) is this character's count; holders(e) the others. Pure.
function CP.Dupes(entries, count, holders)
    local out = {}
    for _, e in ipairs(entries) do
        local ids = CP.Ids(e)
        if #ids > 0 then
            local here = 0
            for _, id in ipairs(ids) do here = here + (count(id) or 0) end
            local others = holders(e)
            if here > 1 or (here > 0 and #others > 0) then out[#out + 1] = { e = e, here = here, others = others } end
        end
    end
    table.sort(out, function(a, b) return tostring(a.e.name) < tostring(b.e.name) end)
    return out
end

local function Names(list)
    local t = {}
    for _, h in ipairs(list) do t[#t + 1] = h.name end
    return table.concat(t, ", ")
end

function CP.DupeLine(d)
    local C = CO()
    local parts = { C.Name(d.e) }
    if d.here > 1 then parts[#parts + 1] = (L["%d here"]):format(d.here) end
    if #d.others > 0 then parts[#parts + 1] = (L["also on %s"]):format(Names(d.others)) end
    return table.concat(parts, ", ")
end

-- The tooltip line for an item, or nil. Pure on its reads.
function CP.TooltipText(e, here, others)
    if not e then return nil end
    if here > 1 then return (L["Collection: you have %d already"]):format(here)
    elseif here > 0 then
        if #others > 0 then return (L["Collection: you have it, and so does %s"]):format(Names(others)) end
        return L["Collection: you have it"]
    elseif #others > 0 then return (L["Collection: %s has it"]):format(Names(others)) end
    return L["Collection: not on any of your characters yet"]
end

local function AddLine(tooltip)
    if E:GetSetting("collectionTooltip") == false or not Loaded() then return end
    if not tooltip or not tooltip.GetItem then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    local _, link = tooltip:GetItem()
    link = Plain(link)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    local _, byItem = CP:Entries()
    local e = id and byItem[id]
    if not e then return end
    local C = CO()
    local text = CP.TooltipText(e, C.Count(id), CP.HoldersOf(e, Chars(), Snaps(), Key()))
    if text then
        tooltip:AddLine(text, 0.6, 0.85, 1)
        if tooltip.Show then tooltip:Show() end
    end
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, E:Guard("collection tooltip", AddLine))
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", E:Guard("collection tooltip", AddLine))
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", E:Guard("collection tooltip", AddLine)) end
end

---------------------------------------------------------------------------
-- 8102 How hard it is (from the data, never a drop chance)
---------------------------------------------------------------------------
CP.TIERS = { L["Easy"], L["Some effort"], L["Hard"], L["Very hard"] }

-- { tier (1-4), word, reasons = { text }, confidence }. Pure.
function CP.Rarity(e)
    local score, why = 0, {}
    local function Add(n, text) score = score + n; why[#why + 1] = text end
    if e.how == "vendor" then Add(0, L["sold by a vendor"])
    elseif e.how == "quest" then
        local n = #(e.quests or {})
        if n > 3 then Add(1, (L["a chain of %d quests"]):format(n)) else Add(0, L["a quest reward"]) end
    elseif e.how == "class" then Add(2, (L["your class's quest chain (%d quests)"]):format(#(e.quests or {})))
    elseif e.how == "reputation" then Add(3, L["exalted with another home city"])
    elseif e.how == "drop" then Add(2, L["a drop: the data has no drop chance, so luck decides"]) end
    if e.dungeon then
        if CP.IsRaid(e) then Add(2, (L["in %s, a raid: one try per lockout"]):format(e.dungeon))
        else Add(1, (L["in %s"]):format(e.dungeon)) end
    end
    local mobs = e.luck and type(e.luck.mobIds) == "table" and #e.luck.mobIds or 0
    if e.how == "drop" and mobs == 1 then Add(0, L["only one monster carries it"]) end
    if (e.level or 0) >= 60 then Add(1, L["level 60"]) end
    if type(e.detail) == "string" and e.detail:find("confirmed on WoW: Forever", 1, true) then
        Add(1, L["not confirmed on WoW: Forever yet"])
    end
    local tier = score <= 0 and 1 or score <= 2 and 2 or score <= 4 and 3 or 4
    -- The reasons come from the data; the tier is our reading of them.
    return { tier = tier, word = CP.TIERS[tier], reasons = why, confidence = 0.6 }
end

---------------------------------------------------------------------------
-- 8105 Events and lockouts
---------------------------------------------------------------------------
-- World events with what they give: { { title, id, cal, items = { {id, name} } } },
-- on now first, then soonest. events: WorldEventIntel entries; guideOf(e);
-- calFor(title). Pure on its inputs.
function CP.EventItems(events, guideOf, calFor)
    local out = {}
    for _, ev in ipairs(events or {}) do
        local g = guideOf(ev)
        local items, seen = {}, {}
        local function Add(id, name)
            id = tonumber(id)
            if id and not seen[id] then seen[id] = true; items[#items + 1] = { id = id, name = name } end
        end
        for _, r in ipairs(type(g) == "table" and type(g.rewards) == "table" and g.rewards or {}) do
            if type(r) == "table" then Add(r.id, r.name) else Add(r) end
        end
        for _, s in ipairs(type(g) == "table" and type(g.steps) == "table" and g.steps or {}) do
            for _, id in ipairs(type(s.rewardItems) == "table" and s.rewardItems or {}) do Add(id) end
        end
        if #items > 0 then out[#out + 1] = { title = ev.title, id = ev.id, cal = calFor(ev.title), items = items } end
    end
    table.sort(out, function(a, b)
        local ao, bo = a.cal and a.cal.on or false, b.cal and b.cal.on or false
        if ao ~= bo then return ao end
        local as, bs = a.cal and a.cal.secs or math.huge, b.cal and b.cal.secs or math.huge
        if as ~= bs then return as < bs end
        return a.title < b.title
    end)
    return out
end

local evCache
function CP:Events(load)
    local now = (GetTime and GetTime()) or 0
    if evCache and not load and now - evCache.at < 60 then return evCache.list end
    local WE = E.WorldEventIntel
    if not WE then return {} end
    local calBy = WE:Calendar()
    local list = CP.EventItems(WE:List(), function(ev)
        local ok, g = pcall(WE.Guide, WE, ev, load and not (InCombatLockdown and InCombatLockdown()))
        return ok and g or ev.guide
    end, function(title) return WE.CalendarFor(title, calBy) end)
    evCache = { at = now, list = list }
    return list
end

-- [itemId] = event, for the ranking. Pure.
function CP.EventOf(list)
    local out = {}
    for _, ev in ipairs(list) do for _, it in ipairs(ev.items) do out[it.id] = out[it.id] or ev end end
    return out
end

-- Raid and dungeon lockouts: [normalised name] = seconds to the reset.
function CP.Lockouts()
    local out = {}
    local P = E.Planner
    local ok, list = pcall(function() return P and P:Lockouts() or {} end)
    for _, l in ipairs(ok and list or {}) do out[Norm(l.name)] = tonumber(l.reset) end
    return out
end

local function Duration(s)
    local EC = E.EventCountdown
    if EC and EC.Duration then return EC.Duration(s) end
    return ("%dh"):format(math.floor((s or 0) / 3600))
end

function CP.EventStatus(cal)
    local WE = E.WorldEventIntel
    if WE and WE.StatusText then return WE.StatusText(cal) end
    if not cal then return L["not on the calendar for the next few months"] end
    return cal.on and L["on now"] or L["coming"]
end

---------------------------------------------------------------------------
-- The context: what the ranking, the preparation and the runs read
---------------------------------------------------------------------------
local function PriceOf(id)
    local WS = E.Workshop
    if WS and WS.Price then
        local ok, p = pcall(WS.Price, id)
        if ok and type(p) == "number" then return p end
    end
    return nil
end

function CP:Context()
    local C = CO()
    local ctx = {
        level = (UnitLevel and tonumber(Plain(UnitLevel("player")))) or 1,
        side = UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil,
        money = GetMoney and tonumber(Plain(GetMoney())) or 0,
        rep = function(fid) local RP = E.RepProgress; return fid and RP and RP.Read(fid) end,
        done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end,
        price = PriceOf, lockouts = CP.Lockouts(), eventOf = CP.EventOf(self:Events(false)),
        goals = {}, seconds = {}, setLeft = {},
        luck = function(id)
            local d = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.dropLuck) == "table" and AetherGuideCharDB.dropLuck[id]
            return type(d) == "table" and tonumber(d.attempts) or 0
        end,
    }
    for i, k in ipairs(C and C.Goals() or {}) do ctx.goals[k] = i end
    local W = WD()
    if W then
        for _, r in ipairs(W:List()) do ctx.setLeft[r.set.key] = r.total - r.have end
    end
    return ctx
end

---------------------------------------------------------------------------
-- 8106 Preparation
---------------------------------------------------------------------------
local function Money(c)
    if E.Workshop and E.Workshop.Money then return E.Workshop.Money(c) end
    return ("%dg"):format(math.floor((c or 0) / 10000))
end

-- What it needs first: { { text, done = true|false|nil } } (nil: for your
-- information). Pure on e and ctx.
function CP.Prep(e, ctx)
    local out = {}
    local function Add(done, text) out[#out + 1] = { done = done, text = text } end
    -- 9.0 (9050): one side's collectible can't be had by the other side.
    if CP.OtherSide(e, ctx) then Add(false, (L["Only for the %s: this character can't get it"]):format(L[e.faction] or e.faction)) end
    if e.level then Add(ctx.level >= e.level, (L["Reach level %d"]):format(e.level)) end
    if e.rep then
        local r = ctx.rep(e.rep.factionId)
        local RC = E.RepCenter and E.RepCenter.NAMES or {}
        local name = (r and r.name) or (L["faction #%d"]):format(e.rep.factionId or 0)
        Add(r ~= nil and r.standing >= e.rep.standing, (L["%s with %s"]):format(L[RC[e.rep.standing] or "Exalted"], name))
    end
    local s = e.step
    if type(s) == "table" and type(s.pre) == "table" and #s.pre > 0 then
        local n = 0
        for _, q in ipairs(s.pre) do if ctx.done(q) then n = n + 1 end end
        local need = tonumber(s.preNeed) or #s.pre
        Add(n >= need, (L["The quests before it: %d of %d done"]):format(math.min(n, need), need))
    end
    if (e.how == "quest" or e.how == "class") and e.quests and #e.quests > 0 then
        local n = 0
        for _, q in ipairs(e.quests) do if ctx.done(q.id) then n = n + 1 end end
        if e.how == "class" or e.kind ~= "mount" then
            Add(n >= #e.quests, (L["Its quests: %d of %d done"]):format(n, #e.quests))
        end
    end
    if e.dungeon then
        local secs = ctx.lockouts[Norm(e.dungeon)]
        if CP.IsRaid(e) then Add(nil, (L["A raid group for %s"]):format(e.dungeon))
        else Add(nil, (L["A group for %s"]):format(e.dungeon)) end
        if secs then Add(false, (L["You're saved to %s: it resets in %s"]):format(e.dungeon, Duration(secs))) end
    end
    if e.how == "vendor" and e.itemId then
        local p = ctx.price(e.itemId)
        if p then Add(ctx.money >= p, (L["Gold: about %s (you have %s)"]):format(Money(p), Money(ctx.money)))
        else Add(nil, L["Gold: no price seen yet (visit the vendor)"]) end
    end
    if e.how == "drop" and e.itemId then
        Add(nil, (L["Luck: %d attempts so far; the data has no drop chance"]):format(ctx.luck(e.itemId)))
    end
    for _, id in ipairs(CP.Ids(e)) do
        local ev = ctx.eventOf[id]
        if ev then Add(ev.cal and ev.cal.on or false, (L["Only during %s: %s"]):format(ev.title, CP.EventStatus(ev.cal))); break end
    end
    return out
end

function CP.PrepLine(p)
    local mark = p.done == true and "|cff66ff66+|r " or (p.done == false and "|cffff6666-|r " or "  ")
    return mark .. p.text
end

---------------------------------------------------------------------------
-- 8104 Your wishlist, best next first
---------------------------------------------------------------------------
-- score, reasons, blocked (saved to its raid, or its event isn't on) for
-- one row. Pure on row and ctx.
-- Is it the other side's? ctx.side ("Alliance" or "Horde"); unknown sides
-- never block. Pure.
function CP.OtherSide(e, ctx)
    local side = ctx and ctx.side
    return type(e.faction) == "string" and e.faction ~= "Both" and side ~= nil and e.faction ~= side
end

function CP.Score(row, ctx)
    local e = row.e
    local s, why, blocked = 50, {}, false
    local function Add(n, text) s = s + n; if text then why[#why + 1] = text end end
    if CP.OtherSide(e, ctx) then
        return -100, { (L["only for the %s"]):format(L[e.faction] or e.faction) }, true
    end
    -- 9.0 (9234): what may no longer be got goes last; what isn't confirmed counts less.
    local tier, tierWhy = CP.EvidenceTier(e)
    if tier == "historical" then return -90, { (L["historical: %s"]):format(tierWhy) }, true end
    if tier == "uncertain" then Add(-5, (L["uncertain: %s"]):format(tierWhy)) end
    if #row.needs == 0 then Add(25, L["you can get it now"])
    else Add(-10 * #row.needs, (L["needs %s"]):format(table.concat(row.needs, ", "))) end
    if e.dungeon then
        local secs = ctx.lockouts[Norm(e.dungeon)]
        if secs then Add(-30, (L["saved to %s for %s"]):format(e.dungeon, Duration(secs))); blocked = true end
    end
    for _, id in ipairs(CP.Ids(e)) do
        local ev = ctx.eventOf[id]
        if ev then
            if ev.cal and ev.cal.on then Add(30, (L["%s is on now"]):format(ev.title))
            else Add(-40, (L["only during %s (%s)"]):format(ev.title, CP.EventStatus(ev.cal))); blocked = true end
            break
        end
    end
    if e.how == "drop" then Add(-10, L["a drop: luck decides"]) end
    if e.how == "vendor" and e.itemId then
        local p = ctx.price(e.itemId)
        if p and ctx.money >= p then Add(10, L["you can afford it"])
        elseif p then Add(-10, L["costs more than you have"]) end
    end
    local secs = ctx.seconds[e.key]
    if secs and secs < 300 then Add(15, L["close by"]) elseif secs and secs < 900 then Add(8, nil) end
    local pos = ctx.goals[e.key]
    if pos and pos <= 3 then Add(10 - 3 * (pos - 1), L["high on your goals"]) end
    if e.set and ctx.setLeft[e.set.key] == 1 and not row.have then Add(10, (L["the last piece of %s"]):format(e.set.name)) end
    return s, why, blocked
end

-- Rows not had yet, best first: { row, score, reasons }. Pure.
function CP.Rank(rows, ctx)
    local out = {}
    -- 9.0 (9239): the same collectible twice, or one you have through another entry, isn't suggested.
    local C = CO()
    if C and C.Suppress and not (ctx and ctx.again) then rows = (C.Suppress(rows)) end
    for i, r in ipairs(rows) do
        if not r.have then
            local s, why, blocked = CP.Score(r, ctx)
            out[#out + 1] = { row = r, score = s, reasons = why, blocked = blocked, i = i }
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.i < b.i end)
    return out
end

-- Your wishlist: collection goals, wanted looks' missing pieces.
function CP:WishRows(have)
    local C, W = CO(), WD()
    local rows, seen = {}, {}
    for _, r in ipairs(C and C:GoalRows(have) or {}) do seen[r.e.key] = true; rows[#rows + 1] = r end
    for _, r in ipairs(W and W:GoalRows(have) or {}) do
        if not seen[r.e.key] then seen[r.e.key] = true; rows[#rows + 1] = r end
    end
    return rows
end

local function WithSeconds(ctx, rows)
    local C = CO()
    local ok, route = pcall(C.Route, C, C.Routable(rows, true))
    for _, st in ipairs(ok and route or {}) do
        if st.seconds and st.e then ctx.seconds[st.e.key] = st.seconds end
    end
end

function CP:Plan()
    local rows = self:WishRows()
    local ctx = self:Context()
    WithSeconds(ctx, rows)
    return CP.Rank(rows, ctx), ctx
end

---------------------------------------------------------------------------
-- 8109 By zone
---------------------------------------------------------------------------
local function ZoneName(map)
    local WI = E.World
    return (WI and WI.ZoneName(map)) or (L["map %d"]):format(map or 0)
end

-- { { name, map, dungeon, have, total, rows } }, unfinished first and the
-- closest to done first. zoneOf(map) -> name. Pure.
function CP.Regions(rows, zoneOf)
    local by, out = {}, {}
    for _, r in ipairs(rows) do
        local s = r.e.step
        local map = type(s) == "table" and tonumber(s.zoneMapId) or nil
        local name = r.e.dungeon or (map and zoneOf(map)) or L["Where isn't known"]
        local g = by[name]
        if not g then g = { name = name, map = map, dungeon = r.e.dungeon, have = 0, total = 0, rows = {} }; by[name] = g; out[#out + 1] = g end
        g.total = g.total + 1
        if r.have then g.have = g.have + 1 end
        g.rows[#g.rows + 1] = r
    end
    table.sort(out, function(a, b)
        local ad, bd = a.have >= a.total, b.have >= b.total
        if ad ~= bd then return bd end
        local as, bs = a.have / a.total, b.have / b.total
        if as ~= bs then return as > bs end
        return a.name < b.name
    end)
    return out
end

function CP.RegionLine(g, n)
    local line = ("%s: %d/%d"):format(g.name, g.have, g.total)
    if g.have >= g.total then line = line .. " - " .. L["complete"] end
    return (n and (n .. ". ") or "") .. line
end

---------------------------------------------------------------------------
-- 8110 Completionist adventure: unfinished objectives grouped into runs
---------------------------------------------------------------------------
-- Runs from ranked rows: one per dungeon or zone, members you can do now
-- (nothing missing, not saved, no event off). { { name, map, x, y, dungeon,
-- items = { ranked }, score } }, best first, at most n. Pure.
function CP.Runs(ranked, n)
    local by, out = {}, {}
    for _, r in ipairs(ranked) do
        local e = r.row.e
        local blocked = #r.row.needs > 0 or r.blocked
        local s = e.step
        if not blocked and type(s) == "table" and s.zoneMapId then
            local key = e.dungeon or ("zone:" .. s.zoneMapId)
            local g = by[key]
            if not g then
                g = { key = key, dungeon = e.dungeon, map = tonumber(s.zoneMapId), step = s, items = {}, score = 0 }
                by[key] = g
                out[#out + 1] = g
            end
            g.items[#g.items + 1] = r
            g.score = g.score + r.score
        end
    end
    for _, g in ipairs(out) do g.score = g.score + 10 * (#g.items - 1) end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.key < b.key end)
    while #out > (n or CP.RUNS) do out[#out] = nil end
    return out
end

function CP.RunLine(g, k)
    local C = CO()
    local names = {}
    for i, r in ipairs(g.items) do
        if i > 4 then names[#names + 1] = (L["%d more"]):format(#g.items - 4); break end
        names[#names + 1] = C.Name(r.row.e)
    end
    local where = g.dungeon and (L["Run %s"]):format(g.dungeon) or (L["Visit %s"]):format(ZoneName(g.map))
    return ("%d. %s: %s"):format(k, where, table.concat(names, ", "))
end

-- Your wishlist first; when that gives fewer than the runs wanted, anything
-- for you that isn't had yet fills in.
function CP:Adventure()
    local ctx = self:Context()
    local wish = self:WishRows()
    WithSeconds(ctx, wish)
    local runs = CP.Runs(CP.Rank(wish, ctx), CP.RUNS)
    if #runs < CP.RUNS then
        local have = {}
        for _, g in ipairs(runs) do have[g.key] = true end
        local more = CP.Runs(CP.Rank(self:MyRows(), ctx), CP.RUNS * 2)
        for _, g in ipairs(more) do
            if #runs >= CP.RUNS then break end
            if not have[g.key] then g.filler = true; runs[#runs + 1] = g end
        end
    end
    local extras = {}
    local WF = E.WorldFeats
    if WF and WF.Facts then
        local ok, facts = pcall(WF.Facts, WF)
        if ok then
            for _, p in ipairs(WF.Closest(WF.Progress(facts, WF:Earned()), 2)) do
                extras[#extras + 1] = (L["Feat %s: %d/%d"]):format(p.feat.name, p.have, p.need)
            end
        end
    end
    for _, ev in ipairs(self:Events(false)) do
        if ev.cal and ev.cal.on then extras[#extras + 1] = (L["%s is on now: /ag collect events"]):format(ev.title); break end
    end
    return runs, extras
end

function CP:ToTrip(runs)
    local IT = E.Itinerary
    if not (IT and IT.AddStops) then return 0 end
    local list = {}
    for k, g in ipairs(runs) do
        local map, x, y = E:GetStepPoint(g.step)
        if map then
            list[#list + 1] = { name = (CP.RunLine(g, k):gsub("^%d+%. ", "")), map = map, x = x, y = y }
        end
    end
    return IT:AddStops(list)
end

---------------------------------------------------------------------------
-- 9.0 work order 26: collectible accuracy
---------------------------------------------------------------------------
-- 9234 How sure the data is that it can be got: "confirmed" (a pack
-- documents where it comes from and nothing doubts it), "uncertain" (the
-- pack says it isn't confirmed on WoW: Forever, or a drop no monster is
-- documented to carry) or "historical" (marked unavailable, or gone from
-- the data since you last checked: /ag collect audit). tier, reason. Pure.
CP.EVIDENCE = { confirmed = L["documented obtainable"], uncertain = L["uncertain"], historical = L["historical"] }
function CP.EvidenceTier(e)
    local s, g = type(e.step) == "table" and e.step or {}, type(e.guide) == "table" and e.guide or {}
    if e.historical or e.removed or s.historical or s.available == false or g.historical then
        return "historical", L["marked as no longer obtainable"]
    end
    local text = (type(e.detail) == "string" and e.detail or "") .. " " .. (type(s.note) == "string" and s.note or "")
    local low = text:lower()
    if low:find("not yet confirmed", 1, true) or low:find("not confirmed", 1, true) then
        return "uncertain", L["the pack says it isn't confirmed on WoW: Forever"]
    end
    if e.how == "drop" then
        local mobs = e.luck and type(e.luck.mobIds) == "table" and #e.luck.mobIds or 0
        if mobs == 0 and not e.dungeon then return "uncertain", L["a drop no monster is documented to carry"] end
    end
    return "confirmed", L["a pack documents where it comes from"]
end

-- 9235 Unlocks that serve more than one of your goals: { { key, text, done,
-- names = { goal names } } }, biggest first. Only documented unlocks: a
-- standing (repGoal or repReward), quests before it (the step's pre), and
-- a dungeon. ctx: rep(fid), done(q). Pure on rows and ctx.
function CP.SharedUnlocks(rows, ctx, name)
    local by, order = {}, {}
    local function Add(key, text, done, r)
        local g = by[key]
        if not g then g = { key = key, text = text, done = done, names = {}, keys = {} }; by[key] = g; order[#order + 1] = g end
        if not g.keys[r.e.key] then g.keys[r.e.key] = true; g.names[#g.names + 1] = name and name(r.e) or r.e.key end
    end
    local RCN = E.RepCenter and E.RepCenter.NAMES or {}
    for _, r in ipairs(rows or {}) do
        local e = r.e
        if not r.have then
            if e.rep and e.rep.factionId then
                local st = ctx.rep and ctx.rep(e.rep.factionId)
                local fname = (st and st.name) or (L["faction #%d"]):format(e.rep.factionId)
                Add("rep:" .. e.rep.factionId .. ":" .. (e.rep.standing or 8), (L["%s with %s"]):format(L[RCN[e.rep.standing or 8] or "Exalted"], fname),
                    st ~= nil and st.standing >= (e.rep.standing or 8), r)
            end
            local s = e.step
            for _, q in ipairs(type(s) == "table" and type(s.pre) == "table" and s.pre or {}) do
                local title = E.QuestTitle and E:QuestTitle(q) or ("#" .. tostring(q))
                Add("quest:" .. tostring(q), (L["the quest %s"]):format(tostring(title)), ctx.done and ctx.done(q) or false, r)
            end
            if e.dungeon then Add("dungeon:" .. Norm(e.dungeon), (L["a run of %s"]):format(e.dungeon), nil, r) end
        end
    end
    local out = {}
    for _, g in ipairs(order) do if #g.names >= 2 then g.keys = nil; out[#out + 1] = g end end
    table.sort(out, function(a, b) if #a.names ~= #b.names then return #a.names > #b.names end return a.key < b.key end)
    return out
end

-- 9236 What it costs, part by part, each with how it's known: { purchase =
-- { copper, label }, travel = { seconds, label }, prereq = { { text, label } } }.
-- label: "observed" (a price you've seen), "estimate" (straight-line
-- travel, reputation left), "documented" (the data's quests and levels),
-- "unknown". ctx as CP:Context(). Pure on e and ctx.
CP.COST_LABEL = { observed = L["a price you've seen"], estimate = L["an estimate"], documented = L["from the data"], unknown = L["not known"] }
function CP.Costs(e, ctx)
    local out = { prereq = {} }
    local ids = CP.Ids(e)
    if e.how == "vendor" or e.how == "reputation" then
        local p
        for _, id in ipairs(ids) do p = p or (ctx.price and ctx.price(id)) end
        out.purchase = p and { copper = p, label = "observed" } or { label = "unknown" }
    else
        out.purchase = { copper = 0, label = "documented", none = true }
    end
    local secs = ctx.seconds and ctx.seconds[e.key]
    out.travel = secs and { seconds = secs, label = "estimate" } or { label = "unknown" }
    if e.level and (ctx.level or 0) < e.level then
        out.prereq[#out.prereq + 1] = { text = (L["%d more levels"]):format(e.level - (ctx.level or 0)), label = "documented" }
    end
    if e.rep and e.rep.factionId then
        local r = ctx.rep and ctx.rep(e.rep.factionId)
        local RCt = E.RepCenter
        local left = r and RCt and RCt.Left and RCt.Left(r, e.rep.standing or 8)
        if left and left > 0 then
            out.prereq[#out.prereq + 1] = { text = (L["%d reputation with %s"]):format(left, r.name or "?"), label = "estimate" }
        elseif not r then
            out.prereq[#out.prereq + 1] = { text = L["reputation with a faction you haven't met"], label = "unknown" }
        end
    end
    local quests = 0
    for _, q in ipairs(type(e.step) == "table" and type(e.step.pre) == "table" and e.step.pre or {}) do
        if not (ctx.done and ctx.done(q)) then quests = quests + 1 end
    end
    if (e.how == "quest" or e.how == "class") and (e.how == "class" or e.kind ~= "mount") then
        for _, q in ipairs(e.quests or {}) do if not (ctx.done and ctx.done(q.id)) then quests = quests + 1 end end
    end
    if quests > 0 then out.prereq[#out.prereq + 1] = { text = (L["%d quests"]):format(quests), label = "documented" } end
    return out
end

function CP.CostLines(e, c, name)
    local lines = { (L["What %s costs:"]):format(name or e.key) }
    local p = c.purchase
    if p.none then lines[#lines + 1] = (L["Purchase: none documented (%s)."]):format(CP.COST_LABEL.documented)
    elseif p.copper then lines[#lines + 1] = (L["Purchase: about %s (%s)."]):format(Money(p.copper), CP.COST_LABEL[p.label])
    else lines[#lines + 1] = (L["Purchase: %s; visit the vendor to see the price."]):format(CP.COST_LABEL.unknown) end
    local t = c.travel
    if t.seconds then lines[#lines + 1] = (L["Travel: about %s on foot in straight lines (%s)."]):format(Duration(t.seconds), CP.COST_LABEL.estimate)
    else lines[#lines + 1] = (L["Travel: %s from here."]):format(CP.COST_LABEL.unknown) end
    if #c.prereq == 0 then lines[#lines + 1] = L["Before it: nothing documented that you're missing."] end
    for _, q in ipairs(c.prereq) do lines[#lines + 1] = (L["Before it: %s (%s)."]):format(q.text, CP.COST_LABEL[q.label]) end
    return lines
end

-- 9238 A pet's source and restrictions as the data has them, and how you're
-- known to have it. how: CO.HasHow's answer. Pure apart from L.
CP.HAS_HOW = { bags = L["seen in your bags or bank"], journal = L["the game's journal says so"], luck = L["you noted the drop"],
    quest = L["its quest is done"], confirmed = L["you said so"] }
function CP.SourceLine(e, how, ctx, name)
    local C = CO()
    local parts = { (C and C.HOW[e.how]) or e.how }
    if e.faction and e.faction ~= "Both" then parts[#parts + 1] = (L["%s only"]):format(L[e.faction] or e.faction) end
    if e.level then parts[#parts + 1] = (L["level %d"]):format(e.level) end
    if e.dungeon then parts[#parts + 1] = (L["in %s"]):format(e.dungeon) end
    for _, id in ipairs(CP.Ids(e)) do
        local ev = ctx and ctx.eventOf and ctx.eventOf[id]
        if ev then parts[#parts + 1] = (L["only during %s"]):format(ev.title); break end
    end
    local have = how and CP.HAS_HOW[how] or L["not seen on this character"]
    return ("%s: %s - %s"):format(name or e.key, table.concat(parts, ", "), have)
end

-- 9240 What the data claims about each collectible, to compare between
-- content versions: { [key] = "how|tier|name" }. Pure but for the names.
CP.CLAIMS_MAX = 1000
CP.REVIEW_MAX = 100
function CP.Claims(entries, name)
    local out, n = {}, 0
    for _, e in ipairs(entries or {}) do
        if n >= CP.CLAIMS_MAX then break end
        if e.key and not out[e.key] then
            n = n + 1
            out[e.key] = ("%s|%s|%s"):format(tostring(e.how or "?"), (CP.EvidenceTier(e)), tostring(name and name(e) or e.key):gsub("|", ""))
        end
    end
    return out
end

-- { removed = { { key, name, how } }, changed = { { key, name, from, to } },
-- added = n }, sorted by key. Pure.
function CP.ClaimDiff(old, new)
    local out = { removed = {}, changed = {}, added = 0 }
    local function Split(v) local how, tier, nm = tostring(v):match("^([^|]*)|([^|]*)|(.*)$"); return how, tier, nm end
    for key, v in pairs(old or {}) do
        local how, tier, nm = Split(v)
        local now = new and new[key]
        if not now then out.removed[#out.removed + 1] = { key = key, name = nm, how = how }
        else
            local h2, t2 = Split(now)
            if h2 ~= how or t2 ~= tier then out.changed[#out.changed + 1] = { key = key, name = nm, from = how .. "/" .. tier, to = h2 .. "/" .. t2 } end
        end
    end
    for key in pairs(new or {}) do if not (old and old[key]) then out.added = out.added + 1 end end
    table.sort(out.removed, function(a, b) return a.key < b.key end)
    table.sort(out.changed, function(a, b) return a.key < b.key end)
    return out
end

local function PackVersion()
    local p = E.GetPacks and E:GetPacks() or {}
    return tostring(p.mounts_pets and p.mounts_pets.version or "?")
end
CP.PackVersion = PackVersion

-- Compare the data with the kept claims. version: the pack's. Returns the
-- review (kept until /ag collect audit ok) and whether it's the first look.
function CP:Audit(entries, version, now)
    if type(AetherGuideDB) ~= "table" then return nil end
    local C = CO()
    local claims = CP.Claims(entries, C and C.Name)
    local st = AetherGuideDB.collectClaims
    if type(st) ~= "table" or type(st.c) ~= "table" then
        AetherGuideDB.collectClaims = { v = version, at = now or 0, c = claims }
        return nil, true
    end
    if st.v ~= version then
        local d = CP.ClaimDiff(st.c, claims)
        while #d.removed > CP.REVIEW_MAX do d.removed[#d.removed] = nil end
        while #d.changed > CP.REVIEW_MAX do d.changed[#d.changed] = nil end
        st.review = { from = st.v, to = version, removed = d.removed, changed = d.changed, added = d.added }
        st.v, st.c, st.at = version, claims, now or 0
    end
    return st.review, false
end

function CP.AuditLines(review, goals)
    if not review then return { L["No change to review: the data's claims are as you last checked them."] } end
    local lines = { (L["Collections changed from %s to %s: %d gone, %d changed, %d new."]):format(tostring(review.from), tostring(review.to),
        #review.removed, #review.changed, review.added or 0) }
    for i, r in ipairs(review.removed) do
        if i > 10 then lines[#lines + 1] = (L["%d more."]):format(#review.removed - 10); break end
        lines[#lines + 1] = (L["Gone: %s (was %s). Treat it as historical until a source shows it again."]):format(tostring(r.name), tostring(r.how))
        if goals and goals[r.key] then lines[#lines + 1] = "  " .. L["It was on your collection goals."] end
    end
    for i, c in ipairs(review.changed) do
        if i > 10 then lines[#lines + 1] = (L["%d more."]):format(#review.changed - 10); break end
        lines[#lines + 1] = (L["Changed: %s, from %s to %s."]):format(tostring(c.name), c.from, c.to)
    end
    lines[#lines + 1] = L["/ag collect audit ok marks this reviewed."]
    return lines
end

---------------------------------------------------------------------------
-- The commands (/ag collect ...)
---------------------------------------------------------------------------
local function Remember(rows)
    local C = CO()
    C.last = {}
    for i, r in ipairs(rows) do C.last[i] = r.row or r end
end

-- The one you mean, among mounts, pets and looks: a number from the last
-- list, or a name.
function CP:Pick(arg)
    local C = CO()
    local e = C:Pick(arg)
    if e or tonumber(arg) then return e end
    local q = tostring(arg or ""):lower():match("^%s*(.-)%s*$")
    if q == "" then return nil end
    for _, x in ipairs((self:Entries())) do
        if tostring(C.Name(x)):lower():find(q, 1, true) then return x end
    end
end

function CP.About(e)
    local C = CO()
    local ctx = CP:Context()
    Say(("%s (%s)"):format(C.Name(e), C.HOW[e.how] or e.how))
    local rar = CP.Rarity(e)
    AetherGuide.Out("  " .. (L["How hard: %s (%s), because: %s."]):format(rar.word, E:ConfidenceLabel(rar.confidence):lower(), table.concat(rar.reasons, "; ")))
    local tier, why = CP.EvidenceTier(e)
    AetherGuide.Out("  " .. (L["Can it be got: %s, because %s."]):format(CP.EVIDENCE[tier], why))
    local holders = CP.HoldersOf(e, Chars(), Snaps(), Key())
    local mine = C.Has(e)
    if mine then AetherGuide.Out("  " .. L["You have it."]) end
    if #holders > 0 then AetherGuide.Out("  " .. (L["Also on: %s."]):format(Names(holders))) end
    local prep = CP.Prep(e, ctx)
    if #prep > 0 then
        AetherGuide.Out("  " .. L["Before you can get it:"])
        for _, p in ipairs(prep) do AetherGuide.Out("    " .. CP.PrepLine(p)) end
    end
    if e.detail then AetherGuide.Out("  " .. e.detail) end
end

local function Atlas(arg)
    local word = arg:lower()
    if word == "on" or word == "off" then
        E:SetSetting("rememberCollections", word == "on")
        if word == "on" then
            CP:Remember()
            return Say(L["Collections are remembered: each character writes down what it has when you play it."])
        end
        return Say(L["Collections are no longer written down. What's kept stays until /ag collect atlas clear."])
    elseif word == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.collectAtlas = nil end
        return Say(L["The collection atlas was cleared."])
    end
    local C = CO()
    local entries = (CP:Entries())
    local kinds = CP.Atlas(entries, function(e) return C.Has(e) end, Chars(), Snaps(), Key())
    Say(L["Your collections across your characters:"])
    for _, kind in ipairs({ "mount", "pet", "look" }) do
        local k = kinds[kind]
        if k then
            local label = kind == "mount" and L["Mounts"] or kind == "pet" and L["Companion pets"] or L["Look pieces"]
            AetherGuide.Out(("  %s: %s"):format(label, (L["%d of %d on this character, %d on any"]):format(k.me, k.total, k.account)))
            local names = {}
            for name, n in pairs(k.chars) do names[#names + 1] = ("%s %d"):format(name, n) end
            table.sort(names)
            if #names > 0 then AetherGuide.Out("    " .. table.concat(names, ", ")) end
        end
    end
    if E:GetSetting("rememberCollections") ~= true then
        AetherGuide.Out("  " .. L["Counted from bags and banks. /ag collect atlas on also remembers quest mounts and what each character uses."])
    end
end

local function Dupes()
    local C = CO()
    local list = CP.Dupes((CP:Entries()), C.Count, function(e) return CP.HoldersOf(e, Chars(), Snaps(), Key()) end)
    if #list == 0 then return Say(L["No duplicates: nothing you collect is held twice."]) end
    Say(L["Collected more than once (a spare could go to another character or the auction house):"])
    for i, d in ipairs(list) do if i <= CP.SHOW then AetherGuide.Out("  " .. CP.DupeLine(d)) end end
end

local function Plan()
    local ranked = CP:Plan()
    if #ranked == 0 then return Say(L["Nothing on your wishlist. /ag collect goal <n> or /ag collect looks goal <n> adds one."]) end
    Say(L["Your wishlist, best next first:"])
    Remember(ranked)
    local C = CO()
    for i, r in ipairs(ranked) do
        if i > CP.SHOW then break end
        AetherGuide.Out(("  %d. %s - %s"):format(i, C.Name(r.row.e), table.concat(r.reasons, ", ")))
    end
    AetherGuide.Out("  " .. L["/ag collect about <n> says what it needs; /ag collect adventure groups them into runs."])
end

local function Prep()
    local C = CO()
    local ctx = CP:Context()
    local rows = CP:WishRows()
    local any = false
    for _, r in ipairs(rows) do
        if not r.have then
            local open = {}
            for _, p in ipairs(CP.Prep(r.e, ctx)) do if p.done == false then open[#open + 1] = p.text end end
            if #open > 0 then
                if not any then Say(L["What your wishlist still needs first:"]); any = true end
                AetherGuide.Out(("  %s: %s"):format(C.Name(r.e), table.concat(open, "; ")))
            end
        end
    end
    if not any then Say(#rows == 0 and L["Nothing on your wishlist. /ag collect goal <n> or /ag collect looks goal <n> adds one."]
        or L["Nothing is in the way: everything on your wishlist can be got now."]) end
end

local function Events()
    local list = CP:Events(true)
    local C = CO()
    if #list == 0 then return Say(L["No world event with collectibles in the loaded data. The World events pack lists them."]) end
    Say(L["Collectibles from world events (dates from the game's calendar):"])
    for _, ev in ipairs(list) do
        AetherGuide.Out(("  %s - %s"):format(ev.title, CP.EventStatus(ev.cal)))
        local names = {}
        for _, it in ipairs(ev.items) do
            local got = C.Count(it.id) > 0
            names[#names + 1] = (it.name or E:ItemName(it.id)) .. (got and (" (" .. L["you have it"] .. ")") or "")
        end
        AetherGuide.Out("    " .. table.concat(names, ", "))
    end
    local lock = CP.Lockouts()
    local raids = {}
    for _, r in ipairs(CP:WishRows()) do
        if not r.have and r.e.dungeon and CP.IsRaid(r.e) and not raids[r.e.dungeon] then
            raids[r.e.dungeon] = true
            local secs = lock[Norm(r.e.dungeon)]
            AetherGuide.Out("  " .. (secs and (L["%s: saved, resets in %s"]):format(r.e.dungeon, Duration(secs))
                or (L["%s: not saved, you can try this lockout"]):format(r.e.dungeon)))
        end
    end
end

local function Zones(here)
    local rows = CP:MyRows()
    local groups = CP.Regions(rows, ZoneName)
    if here then
        local WI = E.World
        local map = WI and WI.Here()
        local name = map and ZoneName(map)
        local found
        for _, g in ipairs(groups) do if g.map == map and not g.dungeon then found = g end end
        local inside = {}
        for _, g in ipairs(groups) do if g.map == map and g.dungeon then inside[#inside + 1] = g end end
        if not found and #inside == 0 then return Say((L["Nothing to collect in %s in the loaded data."]):format(name or "?")) end
        local list = {}
        for _, g in ipairs(found and { found } or {}) do for _, r in ipairs(g.rows) do list[#list + 1] = r end end
        for _, g in ipairs(inside) do for _, r in ipairs(g.rows) do list[#list + 1] = r end end
        Say((L["Collectibles in %s:"]):format(name or "?"))
        Remember(list)
        local C = CO()
        for i, r in ipairs(list) do if i <= CP.SHOW * 2 then AetherGuide.Out("  " .. C.Line(r, i)) end end
        return
    end
    Say(L["Collections by zone and dungeon (yours of what's there):"])
    for i, g in ipairs(groups) do if i <= CP.SHOW * 2 then AetherGuide.Out("  " .. CP.RegionLine(g)) end end
end

local function Adventure(arg)
    local runs, extras = CP:Adventure()
    if #runs == 0 then return Say(L["No run to suggest: nothing you can collect now has a place on the map."]) end
    Say(L["A completionist adventure, best runs first:"])
    for k, g in ipairs(runs) do AetherGuide.Out("  " .. CP.RunLine(g, k) .. (g.filler and (" (" .. L["not on your wishlist"] .. ")") or "")) end
    if #extras > 0 then AetherGuide.Out("  " .. (L["While you're out: %s."]):format(table.concat(extras, "; "))) end
    if arg:lower() == "go" then
        return Say((L["%d stops added to your trip. /ag trip go starts it."]):format(CP:ToTrip(runs)))
    end
    AetherGuide.Out("  " .. L["/ag collect adventure go puts the runs on your trip."])
end

-- 9.0 work order 26 commands.
local function PickOrSay(arg)
    local e = CP:Pick(arg)
    if not e then Say(L["Which one? /ag collect mounts, pets or plan lists them with numbers."]) end
    return e
end

local function Tiers()
    local C = CO()
    local rows = CP:MyRows()
    local n = { confirmed = 0, uncertain = 0, historical = 0 }
    local doubt = {}
    for _, r in ipairs(rows) do
        local tier, why = CP.EvidenceTier(r.e)
        n[tier] = n[tier] + 1
        if tier ~= "confirmed" then doubt[#doubt + 1] = ("%s: %s, %s"):format(C.Name(r.e), CP.EVIDENCE[tier], why) end
    end
    Say((L["Your collectibles: %d documented obtainable, %d uncertain, %d historical."]):format(n.confirmed, n.uncertain, n.historical))
    for i, l in ipairs(doubt) do if i <= CP.SHOW then AetherGuide.Out("  " .. l) end end
end

local function Shared()
    local C = CO()
    local rows = CP:WishRows()
    local list = CP.SharedUnlocks(rows, CP:Context(), C.Name)
    if #list == 0 then return Say(L["None of your goals share an unlock the data documents."]) end
    Say(L["Unlocks that serve more than one of your goals:"])
    for _, g in ipairs(list) do
        AetherGuide.Out("  " .. (L["%s%s: %s"]):format(g.text, g.done and (" (" .. L["done"] .. ")") or "", table.concat(g.names, ", ")))
    end
end

local function Cost(arg)
    local e = PickOrSay(arg)
    if not e then return end
    local ctx = CP:Context()
    WithSeconds(ctx, { { e = e, have = false, needs = {} } })
    local lines = CP.CostLines(e, CP.Costs(e, ctx), CO().Name(e))
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

local function Riding(arg)
    local C = CO()
    local list = {}
    if arg ~= "" then
        local e = PickOrSay(arg)
        if not e then return end
        list[1] = e
    else
        for _, r in ipairs(C:List("mount")) do if #list < CP.SHOW then list[#list + 1] = r.e end end
    end
    Say(L["Mounts: having one and riding it, apart:"])
    for _, e in ipairs(list) do
        local me = C:RidingFacts(e)
        local r = C.Riding(e, me)
        local own = r.owned and (L["you have it"] .. " (" .. (CP.HAS_HOW[r.owned] or r.owned) .. ")") or L["you don't have it"]
        local ride = r.riding == "known" and (L["riding known: %s"]):format(r.why) or (L["riding unknown: %s"]):format(r.why)
        local line = ("%s: %s; %s"):format(C.Name(e), own, ride)
        if #r.needs > 0 then line = line .. "; " .. (L["needs %s"]):format(table.concat(r.needs, ", ")) end
        AetherGuide.Out("  " .. line)
    end
end

local function Got(arg)
    local C = CO()
    local e = PickOrSay(arg)
    if not e then return end
    local added = C.Confirm(C.Confirmed(), e.key, (time and time()) or 0)
    if added == nil then return Say((L["That's %d confirmed already: take one back first."]):format(C.MAX_CONFIRMED)) end
    Say((added and L["Noted that you have %s (you said so; the game doesn't show it here)."] or L["Taken back: %s is no longer noted as yours."]):format(C.Name(e)))
end

local function Sources()
    local C = CO()
    local ctx = CP:Context()
    Say(L["Companion pets, where they come from and how you're known to have them:"])
    local n = 0
    for _, r in ipairs(C:List("pet")) do
        n = n + 1
        if n <= CP.SHOW * 2 then AetherGuide.Out("  " .. CP.SourceLine(r.e, C.HasHow(r.e), ctx, C.Name(r.e))) end
    end
    AetherGuide.Out("  " .. L["Only this character's bags, bank and the game's journal are seen; a pet kept elsewhere shows only if you note it (/ag collect got <n>)."])
end

local function Audit(arg)
    local C = CO()
    if arg:lower() == "ok" then
        local st = type(AetherGuideDB) == "table" and AetherGuideDB.collectClaims
        if type(st) == "table" then st.review = nil end
        return Say(L["Collection changes marked reviewed."])
    end
    local review, first = CP:Audit(C:Data().entries, PackVersion(), (time and time()) or 0)
    if first then return Say((L["Kept what the data says about %d collectibles (version %s); the next version is compared with it."]):format(
        (function() local k = 0; for _ in pairs(AetherGuideDB.collectClaims.c) do k = k + 1 end; return k end)(), PackVersion())) end
    local goals = {}
    for _, k in ipairs(C.Goals()) do goals[k] = true end
    local lines = CP.AuditLines(review, goals)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

CP.SUBS = {
    atlas = Atlas, dupes = function() Dupes() end, duplicates = function() Dupes() end,
    tiers = function() Tiers() end, evidence = function() Tiers() end, shared = function() Shared() end,
    cost = Cost, costs = Cost, riding = Riding, got = Got, sources = function() Sources() end, audit = Audit,
    about = function(arg)
        local e = CP:Pick(arg)
        if not e then return Say(L["Which one? /ag collect mounts, pets or plan lists them with numbers."]) end
        CP.About(e)
    end,
    prep = function() Prep() end, plan = function() Plan() end, priority = function() Plan() end,
    events = function() Events() end, zones = function() Zones(false) end, here = function() Zones(true) end,
    adventure = Adventure,
    looks = function(arg) local W = WD(); if W then W:Slash(arg) end end,
}

-- Hand the words above to /ag collect.
if E.Collections then
    E.Collections.SUBS = E.Collections.SUBS or {}
    for word, fn in pairs(CP.SUBS) do E.Collections.SUBS[word] = fn end
end

---------------------------------------------------------------------------
-- Pages, the home, the Adventure Director
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

E.ActivityPages = E.ActivityPages or {}
local basePage = E.ActivityPages.collect
if basePage then
    E.ActivityPages.collect = function(page, rows, open)
        basePage(page, rows, open)
        if not Loaded() then return end
        Row(rows, L["Your wishlist, best next first"], function() open("collectplan") end)
        Row(rows, L["Matching looks"], function() open("collectlooks") end)
        Row(rows, L["Collections by zone"], function() open("collectzones") end)
    end
end
E.ActivityPages.collectplan = function(_, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    local C = CO()
    if not C:Ensure() then Row(rows, L["This needs the Mounts and pets pack."]); return end
    local ranked = CP:Plan()
    if #ranked == 0 then Row(rows, L["Nothing on your wishlist. /ag collect goal <n> or /ag collect looks goal <n> adds one."]); return end
    for i, r in ipairs(ranked) do
        if i > CP.SHOW then break end
        local x = r
        Row(rows, ("%d. %s"):format(i, C.Name(x.row.e)), function() CP.About(x.row.e) end,
            table.concat(x.reasons, "\n"))
    end
    local runs = CP:Adventure()
    if #runs > 0 then
        Row(rows, (L["Put %d runs on your trip (/ag trip)"]):format(#runs), function()
            Say((L["%d stops added to your trip. /ag trip go starts it."]):format(CP:ToTrip(runs)))
        end)
    end
end
E.ActivityPages.collectlooks = function(_, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    local W = WD()
    if not (W and CO():Ensure()) then Row(rows, L["This needs the Mounts and pets pack."]); return end
    for _, r in ipairs(W:List()) do
        local x = r
        Row(rows, W.SetLine(x), function()
            CO().Toggle(W.Goals(), x.set.key, W.MAX_GOALS)
            open("collectlooks")
        end, L["Click to wish for it or take it off."])
    end
end
E.ActivityPages.collectzones = function(_, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    if not CO():Ensure() then Row(rows, L["This needs the Mounts and pets pack."]); return end
    for i, g in ipairs(CP.Regions(CP:MyRows(), ZoneName)) do
        if i > CP.SHOW * 2 then break end
        Row(rows, CP.RegionLine(g))
    end
end

-- The dashboard's home: the best next on your wishlist (order 92).
local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "completionist", order = 92, head = L["Collection wishlist"], items = function()
        local out = {}
        if not Loaded() then return out end
        local C = CO()
        for i, r in ipairs((CP:Plan())) do
            if i > 3 then break end
            local x = r
            out[#out + 1] = { text = C.Name(x.row.e),
                icon = x.row.e.kind == "mount" and "Interface\\Icons\\Ability_Mount_RidingHorse"
                    or x.row.e.kind == "pet" and "Interface\\Icons\\INV_Box_PetCarrier_01" or "Interface\\Icons\\INV_Chest_Leather_08",
                tip = function()
                    local lines = {}
                    for _, w in ipairs(x.reasons) do lines[#lines + 1] = w end
                    lines[#lines + 1] = L["Click to go there with its guide."]
                    return C.Name(x.row.e), lines
                end,
                click = function()
                    local e = x.row.e
                    if e.guide then E:SelectGuide(e.guide.id) end
                end }
        end
        return out
    end })
end

if E.RegisterOpportunitySource then
    -- A run that collects two or more things on your wishlist at once.
    E:RegisterOpportunitySource("completionist", function()
        if not Loaded() then return {} end
        local out = {}
        local ctx = CP:Context()
        local runs = CP.Runs(CP.Rank(CP:WishRows(), ctx), 2)
        for k, g in ipairs(runs) do
            if #g.items >= 2 then
                out[#out + 1] = { id = "completionist:" .. g.key, kind = "collection",
                    title = (CP.RunLine(g, k):gsub("^%d+%. ", "")),
                    why = (L["%d on your wishlist in one place."]):format(#g.items),
                    minutes = g.dungeon and 60 or 30, difficulty = g.dungeon and 2 or 1, reward = 0.6, relevance = 0.7,
                    verified = true, command = "/ag collect adventure" }
            end
        end
        return out
    end)
end
