-- AetherGuide/DungeonNudge.lua
-- 9.0 (feature 9): a dungeon nudge in the campaign. When your level fits a
-- dungeon (its walkthrough's level range: the loaded walkthrough, else the
-- Dungeons and classes pack's catalog entry, AdaptiveCatalog.lua) and at
-- least two quests in your quest log are for it (steps marked with that
-- dungeon in any loaded guide, the campaign's dungeon quest guide for it, and
-- the walkthrough's own quests), Today shows one card:
--   "Ready for The Deadmines" / "You have 3 quests for it (level 16-21)."
--   with the quests, "Open the dungeon guide" and "Not now".
-- Each dungeon is offered once per character: either answer is remembered
-- (AetherGuideCharDB.dungeonNudges, one small entry a dungeon, capped in
-- HistoryBounds.lua). "Open the dungeon guide" loads the pack only then, and
-- only out of combat, and opens the dungeon's page (maps, bosses, quests,
-- loot); it never changes the guide you're on. On the tracker, one quiet line
-- while you're in that dungeon's zone (its entrance's map) or inside it,
-- unless you said "Not now".
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DN = {}
E.DungeonNudge = DN

DN.MIN_QUESTS = 2   -- quests in your log for a dungeon before it's offered
DN.KEEP = 40        -- dungeons remembered (there are fewer than 40)
DN.SHOW_QUESTS = 4  -- quests listed on the card
DN.LINE_KEEP = 5    -- seconds the tracker line is kept (the tracker asks often)

E:RegisterSetting({
    key = "dungeonReadyCard", section = "party", default = true,
    label = L["Ready for a dungeon"],
    tooltip = L["When your level fits a dungeon and you have two or more quests for it, Today offers its guide once. It never changes the guide you're on."],
})

local function Plain(v)
    if E.Plain then return E.Plain(v) end
    return v
end
local function Now() return (time and time()) or 0 end
local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end
local function Fighting() return InCombatLockdown and InCombatLockdown() == true end

-- A dungeon's name for matching: lower case, no "The ", no " walkthrough"
-- or " quests" at the end. Pure.
function DN.Key(name)
    local s = tostring(name or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    s = s:gsub(" walkthrough$", ""):gsub(" quests$", ""):gsub("^the ", "")
    return s
end

local function DisplayName(g)
    if type(g.dungeon) == "string" and g.dungeon ~= "" then return g.dungeon end
    local t = tostring(g.title or "?")
    return (t:gsub(" walkthrough$", ""))
end

local function IsRaid(g)
    local DI = E.DungeonIntel
    if DI and DI.IsRaid then return Safe(DI.IsRaid, g) == true end
    return g.purpose == "raid_walkthrough" or (tonumber(g.raidSize) or 0) > 5
end

-- The dungeons there are walkthroughs for, one per instance (the lowest
-- guide id): { iid, name, key, minLevel, maxLevel, guideId, guide (when
-- loaded), entranceMap }. Loaded walkthroughs first, then the catalog's.
function DN.Dungeons()
    local out, byIid = {}, {}
    local function add(g, loaded)
        local iid = tonumber(g.instanceId)
        local lo, hi = tonumber(g.minLevel), tonumber(g.maxLevel)
        if not (iid and lo and hi) or IsRaid(g) then return end
        local have = byIid[iid]
        if have and (have.guide or not loaded) and tostring(have.guideId) <= tostring(g.id) then return end
        local d = { iid = iid, name = DisplayName(g), minLevel = lo, maxLevel = hi, guideId = g.id,
            guide = loaded and g or nil,
            -- The entrance's map: the loaded walkthrough's, else the catalog's
            -- copy of it (entranceMap), so the tracker line shows at the
            -- entrance before the pack is loaded.
            entranceMap = (type(g.entrance) == "table" and tonumber(g.entrance.zoneMapId)) or tonumber(g.entranceMap) or nil }
        d.key = DN.Key(d.name)
        byIid[iid] = d
    end
    local DD = E.DungeonData
    for _, g in pairs(DD and Safe(DD.Walkthroughs, DD) or {}) do
        if type(g) == "table" then add(g, true) end
    end
    for _, g in pairs(E.AdaptiveCatalog or {}) do
        if type(g) == "table" and g.kind == "walkthrough" and not byIid[tonumber(g.instanceId) or -1] then add(g, false) end
    end
    for _, d in pairs(byIid) do out[#out + 1] = d end
    table.sort(out, function(a, b)
        if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
        return a.iid < b.iid
    end)
    return out
end

-- Which quests are for which dungeon, from the loaded guides:
-- { byKey = { [key] = { [questId] = true } }, byIid = { [iid] = {...} } }.
-- Kept until the guide list changes. Pure on the guide list.
function DN.QuestIndex(guides)
    local byKey, byIid = {}, {}
    local function put(t, k, q)
        t[k] = t[k] or {}
        t[k][q] = true
    end
    for _, g in pairs(guides or {}) do
        if type(g) == "table" and type(g.steps) == "table" then
            local iid = g.kind == "walkthrough" and tonumber(g.instanceId)
            local own = g.category == "Dungeon quests" and type(g.title) == "string" and DN.Key(g.title) or nil
            for _, s in ipairs(g.steps) do
                local q = type(s) == "table" and tonumber(s.questId)
                if q then
                    if iid then put(byIid, iid, q) end
                    if own then put(byKey, own, q) end
                    if type(s.dungeon) == "string" and s.dungeon ~= "" then put(byKey, DN.Key(s.dungeon), q) end
                end
            end
        end
    end
    return { byKey = byKey, byIid = byIid }
end

local indexCache
function DN.Index()
    local rev = E.registryRevision
    if indexCache and rev ~= nil and indexCache.rev == rev then return indexCache.index end
    local index = DN.QuestIndex(E.GetAllGuides and E:GetAllGuides() or {})
    indexCache = { rev = rev, index = index }
    return index
end

-- The quests of a dungeon you have in your log (sorted). Pure.
function DN.QuestsFor(d, index, log)
    local seen, out = {}, {}
    local function take(set)
        for q in pairs(set or {}) do
            if log[q] and not seen[q] then seen[q] = true; out[#out + 1] = q end
        end
    end
    take(index.byIid[d.iid])
    take(index.byKey[d.key])
    table.sort(out)
    return out
end

-- Dungeons your level fits with at least MIN_QUESTS quests in your log:
-- { { dungeon, quests } }, most quests first. Pure.
function DN.Candidates(dungeons, level, index, log)
    local out = {}
    level = tonumber(level) or 0
    for _, d in ipairs(dungeons or {}) do
        if level >= d.minLevel and level <= d.maxLevel then
            local quests = DN.QuestsFor(d, index, log)
            if #quests >= DN.MIN_QUESTS then out[#out + 1] = { dungeon = d, quests = quests } end
        end
    end
    table.sort(out, function(a, b)
        if #a.quests ~= #b.quests then return #a.quests > #b.quests end
        return a.dungeon.minLevel < b.dungeon.minLevel
    end)
    return out
end

---------------------------------------------------------------------------
-- What you answered, per character: { [iid] = { at, state } } where state
-- is "shown" (offered, not answered yet), "opened" or "later" (Not now).
---------------------------------------------------------------------------
function DN.Store()
    local db = AetherGuideCharDB
    if type(db) ~= "table" then return {} end
    if type(db.dungeonNudges) ~= "table" then db.dungeonNudges = {} end
    return db.dungeonNudges
end

-- Keep at most KEEP dungeons (the oldest go first). Pure on the table.
function DN.Trim(store, keep)
    keep = keep or DN.KEEP
    local keys = {}
    for k, v in pairs(store) do keys[#keys + 1] = { k = k, at = type(v) == "table" and tonumber(v.at) or 0 } end
    if #keys <= keep then return end
    table.sort(keys, function(a, b) return a.at < b.at end)
    for i = 1, #keys - keep do store[keys[i].k] = nil end
end

function DN.Answered(store, iid)
    local e = store[iid]
    return type(e) == "table" and (e.state == "opened" or e.state == "later")
end

function DN.Mark(iid, state)
    local store = DN.Store()
    local e = store[iid]
    if type(e) ~= "table" then e = {}; store[iid] = e end
    if state == "shown" and (DN.Answered(store, iid) or e.state == "shown") then return end
    e.state, e.at = state, Now()
    DN.Trim(store)
end

local function Level()
    local DD = E.DungeonData
    if DD and DD.Level then return DD.Level() end
    return Plain(UnitLevel and UnitLevel("player")) or 1
end

-- The quests in your log: { [questId] = true }.
function DN.Log(candidates)
    local D = E.Dashboard
    if D and D.QuestLogIds then return D.QuestLogIds() end
    local out = {}
    for q in pairs(candidates or {}) do
        local ok, on = pcall(C_QuestLog and C_QuestLog.IsOnQuest or function() return false end, q)
        if ok and Plain(on) == true then out[q] = true end
    end
    return out
end

-- Every dungeon your level and log fit now (answered or not).
function DN:Fitting()
    if E:GetSetting("dungeonReadyCard") == false then return {} end
    local index = DN.Index()
    local all = {}
    for _, set in pairs(index.byKey) do for q in pairs(set) do all[q] = true end end
    for _, set in pairs(index.byIid) do for q in pairs(set) do all[q] = true end end
    -- One quest can appear under several names for the same dungeon.
    -- Count distinct log matches before sorting the entire catalogue.
    local log, n = DN.Log(all), 0
    for q in pairs(all) do
        if log[q] then
            n = n + 1
            if n >= DN.MIN_QUESTS then return DN.Candidates(DN.Dungeons(), Level(), index, log) end
        end
    end
    return {}
end

-- The one dungeon to offer on Today: fits, not answered yet.
function DN:Offer()
    local store = DN.Store()
    for _, c in ipairs(self:Fitting()) do
        if not DN.Answered(store, c.dungeon.iid) then return c end
    end
end

local function QuestName(q)
    local t = E.QuestTitle and Safe(E.QuestTitle, E, q)
    if type(t) == "string" and t ~= "" then return t end
    return (L["Quest #%s"]):format(q)
end

-- "Open the dungeon guide": out of combat only; loads the pack (if its
-- walkthrough isn't there yet) and opens the dungeon's page. The guide
-- you're on stays as it is.
function DN:OpenGuide(d)
    if Fighting() then
        E.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["After the fight: the dungeon guide opens out of combat."])
        return false
    end
    DN.Mark(d.iid, "opened")
    local DD = E.DungeonData
    local loaded = DD and Safe(DD.Walkthroughs, DD) or {}
    if not loaded[d.iid] and d.guideId and E.EnsureGuideLoaded then Safe(E.EnsureGuideLoaded, E, d.guideId) end
    local page = "instance:" .. d.iid
    local C = E.ConceptA
    if C and C.IsShown and Safe(C.IsShown, C) and C.OpenEmbedded then
        return Safe(C.OpenEmbedded, C, page, (L["Ready for %s"]):format(d.name)) ~= nil
    end
    local DI = E.DungeonIntel
    if DI and DI.Open then DI.Open(page) elseif E.Adaptive and E.Adaptive.Open then E.Adaptive:Open(page) end
    return true
end

function DN:NotNow(d)
    DN.Mark(d.iid, "later")
end

-- The Today card (C.Card's shape), or nil.
function DN:TodayCard(C)
    local c = self:Offer()
    if not (c and C and C.Card) then return nil end
    local d = c.dungeon
    DN.Mark(d.iid, "shown")
    local rows = { (L["You have %d quests for it (level %d-%d)."]):format(#c.quests, d.minLevel, d.maxLevel) }
    for i, q in ipairs(c.quests) do
        if i > DN.SHOW_QUESTS then
            rows[#rows + 1] = { label = (L["and %d more"]):format(#c.quests - DN.SHOW_QUESTS), tone = "muted" }
            break
        end
        rows[#rows + 1] = { label = QuestName(q), tone = "muted" }
    end
    local card = C.Card((L["Ready for %s"]):format(d.name), rows, {
        { label = L["Open the dungeon guide"], run = function() DN:OpenGuide(d); if C.Render and C.IsShown and C:IsShown() then C:Render() end end },
        { label = L["Not now"], run = function() DN:NotNow(d); if C.Render then C:Render() end end },
    }, nil, nil, "dungeonReady", "quest")
    card.dungeonNudge = d.iid
    return card
end

-- Are you in this dungeon's zone (its entrance's map) or inside it?
function DN.InArea(d, mapId, instanceId)
    if instanceId and tonumber(instanceId) == d.iid then return true end
    return mapId ~= nil and d.entranceMap ~= nil and tonumber(mapId) == d.entranceMap
end

local function Where()
    local mapId = C_Map and C_Map.GetBestMapForUnit and Plain(Safe(C_Map.GetBestMapForUnit, "player"))
    local WT = E.Walkthrough
    local inside, iid
    if WT and WT.CurrentInstance then inside, iid = Safe(WT.CurrentInstance, WT) end
    return tonumber(mapId), inside and tonumber(Plain(iid)) or nil
end

-- The tracker's one quiet line, or nil.
local lineCache = { at = -100 }
function DN:TrackerLine()
    if E:GetSetting("dungeonReadyCard") == false then return nil end
    local t = (GetTime and GetTime()) or 0
    if t - lineCache.at < DN.LINE_KEEP then return lineCache.text end
    local text
    local mapId, iid = Where()
    if mapId or iid then
        local store = DN.Store()
        for _, c in ipairs(self:Fitting()) do
            local e = store[c.dungeon.iid]
            if not (type(e) == "table" and e.state == "later") and DN.InArea(c.dungeon, mapId, iid) then
                text = (L["%d quests in your log are for %s."]):format(#c.quests, c.dungeon.name)
                break
            end
        end
    end
    lineCache.at, lineCache.text = t, text
    return text
end
function DN.ClearLine() lineCache.at = -100 end

E:RegisterNoteLine("dungeonReady", function() return DN:TrackerLine() end, 62)
E:OnGameEvent("QUEST_LOG_UPDATE", "DungeonNudge", DN.ClearLine)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "DungeonNudge", DN.ClearLine)

-- The Glass tracker's quiet lines (GlassTracker.lua reads E.TrackerQuietLines).
E.TrackerQuietLines = E.TrackerQuietLines or {}
E.TrackerQuietLines[#E.TrackerQuietLines + 1] = function() return DN:TrackerLine() end
