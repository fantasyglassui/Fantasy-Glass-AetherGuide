-- AetherGuide/Dashboard.lua
-- The dashboard (4.0): the tracker's gear opens one window. A pill across the
-- top (who you are, a search through every guide, Characters, Settings and
-- close) over one glass panel: a rail of kinds of guide with a few quick
-- switches under them, and the main area. "For you" opens first: the guide
-- you're on with Carry on, and a few good picks for your level, one click to
-- start, each with the reason counted from your quest log, route, class
-- quests or progress. A kind lists its guides as rows, those at your level
-- first; hovering a row previews the guide (zones, time, progress, first
-- steps). Kinds you have no guides for are hidden, and "Get more guides"
-- lists the packs you don't have. Characters shows each one's guide and
-- what's next for them, from their saved summary. /ag dashboard opens it
-- too. The setting "Gear button opens settings" keeps the old behaviour.
--
-- The window is made the first time it opens. UI.lua's gear asks
-- Engine.OnGearClick first (UI.lua is at its local limit, so the hook lives
-- here).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)

local D = {}
Engine.Dashboard = D

D.WIDTH, D.HEIGHT = 900, 600
D.RAIL = 200
D.PACK_SITE = "aetherguide.fantasyglassui.com"

local function DB() return AetherGuideDB or {} end
local function CharDB() return AetherGuideCharDB or {} end
local function Plain(v) return Engine.Plain(v) end

Engine:RegisterSetting({
    key = "gearOpensSettings", section = "display", default = false,
    label = "Gear button opens settings",
    tooltip = "On: the gear on the tracker opens the settings window, as before. Off: it opens the dashboard, with your guides, characters and settings. /ag dashboard always opens the dashboard.",
})

---------------------------------------------------------------------------
-- Kinds of guide (the rail down the left)
---------------------------------------------------------------------------
D.KINDS = {
    { id = "foryou", label = L["For you"] },
    { id = "leveling", label = L["Leveling"] },
    { id = "class", label = L["Class"] },
    { id = "dungeons", label = L["Dungeons"] },
    { id = "professions", label = L["Professions"] },
    { id = "endgame", label = L["Endgame"] },
    { id = "exploring", label = L["Exploring"] },
    { id = "gold", label = L["Gold"] },
    { id = "collecting", label = L["Mounts and pets"] },
    { id = "pvp", label = L["Battlegrounds"] },
    { id = "events", label = L["World events"] },
    { id = "more", label = L["More"] },
}

-- Catalog categories, by kind. Anything else: starter and campaign routes
-- are leveling, the rest goes under More.
D.CATEGORY_KIND = {
    ["Class guides"] = "class",
    ["Dungeon walkthroughs"] = "dungeons", ["Dungeon quests"] = "dungeons",
    ["Professions"] = "professions", ["Crafting professions"] = "professions",
    ["Fishing and cooking"] = "professions", ["Gathering routes"] = "professions",
    ["Endgame pack"] = "endgame",
    ["Zone completionist: Eastern Kingdoms"] = "exploring", ["Zone completionist: Kalimdor"] = "exploring",
    ["Explorer and achievements"] = "exploring", ["Treasure and rare hunter"] = "exploring",
    ["Bounties and elite quests"] = "exploring",
    ["Zone completionist: Forever's new zones"] = "exploring", ["Secret quests"] = "exploring",
    ["Skyborne"] = "exploring", ["Lore chains"] = "exploring", ["World secrets"] = "exploring", ["Chest routes"] = "exploring",
    ["Gold maker"] = "gold",
    ["Mounts and pets"] = "collecting",
    ["Battlegrounds"] = "pvp",
    ["World events"] = "events",
}
local KIND_OF_GUIDE_KIND = { class = "class", walkthrough = "dungeons", profession = "professions" }

function D.KindOf(g)
    local cat = tostring(g.category or "")
    local k = D.CATEGORY_KIND[cat] or KIND_OF_GUIDE_KIND[g.kind or ""]
    if k then return k end
    local lc = cat:lower()
    if lc:find("starter", 1, true) or lc:find("campaign", 1, true) or lc:find("route (12-60)", 1, true)
        or lc:find("leveling", 1, true) then
        return "leveling"
    end
    if lc:find("dungeon", 1, true) or lc:find("raid", 1, true) then return "dungeons" end
    if lc:find("profession", 1, true) then return "professions" end
    return "more"
end

-- The pack a guide comes with, in words ("Professions pack").
D.PACK_NAMES = {
    AetherGuide_Battlegrounds = L["Battlegrounds pack"],
    AetherGuide_DungeonsAndClasses = L["Dungeons and classes pack"],
    AetherGuide_Explorer = L["Explorer pack"],
    AetherGuide_ForeverExtras = L["Forever extras pack"],
    AetherGuide_Gold = L["Gold pack"],
    AetherGuide_MountsPets = L["Mounts and pets pack"],
    AetherGuide_Professions = L["Professions pack"],
    AetherGuide_Treasure = L["Treasure pack"],
    AetherGuide_WorldEvents = L["World events pack"],
    AetherGuide_Endgame = L["Endgame pack"],
}
function D.PackName(addon)
    if D.PACK_NAMES[addon] then return D.PACK_NAMES[addon] end
    local short = tostring(addon or ""):gsub("^AetherGuide_", "")
    return (L["%s pack"]):format(short)
end

---------------------------------------------------------------------------
-- The guides (pure enough to test)
---------------------------------------------------------------------------
local function Installed(name)
    if not (name and C_AddOns and C_AddOns.GetAddOnInfo) then return false end
    local ok, _, _, _, loadable, reason = pcall(C_AddOns.GetAddOnInfo, name)
    if not ok then return false end
    return loadable == true or reason == "DEMAND_LOADED"
end
D.Installed = Installed

local function PlayerClass()
    if not UnitClass then return nil end
    local _, file = UnitClass("player")
    file = Plain(file)
    return type(file) == "string" and file:upper() or nil
end
local function PlayerLevel() return tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1 end
local function PlayerFaction() return Plain(UnitFactionGroup and UnitFactionGroup("player")) end

-- A class guide's class ("HUNTER"), from the guide or its id, or nil.
function D.ClassOf(g)
    if type(g.class) == "string" then return g.class:upper() end
    local c = tostring(g.id or ""):match("_class_(%a+)_")
    return c and c:upper() or nil
end

-- Every guide this character could pick: loaded ones, installed ones not
-- loaded yet, and pack guides not installed (owned = false). who = { faction,
-- class } for another character (its saved summary); you when left out.
function D.Collect(who)
    local out, seen = {}, {}
    local faction, class
    if who then
        faction, class = who.faction, type(who.class) == "string" and who.class:upper() or nil
    else
        faction, class = PlayerFaction(), PlayerClass()
    end
    local experimental = Engine:GetSetting("experimentalRoutes")
    local function add(g, loaded, owned)
        if seen[g.id] or type(g.title) ~= "string" then return end
        local f = g.faction or "Both"
        if g.experimental and not experimental then return end
        if faction and f ~= "Both" and f ~= faction then return end
        local kind = D.KindOf(g)
        local gc = kind == "class" and D.ClassOf(g)
        if gc and class and gc ~= class then return end
        seen[g.id] = true
        out[#out + 1] = { id = g.id, title = g.title, category = g.category, kind = kind,
            minLevel = tonumber(g.minLevel), maxLevel = tonumber(g.maxLevel),
            blurb = g.description or g.summary or g.blurb, unloaded = not loaded or nil,
            guide = loaded and g or nil, owned = owned, addon = g.addon, nextGuideId = g.nextGuideId }
    end
    for _, g in pairs(Engine:GetAllGuides()) do add(g, true, true) end
    if Engine.GetUnloadedGuides then
        for _, g in pairs(Engine:GetUnloadedGuides()) do add(g, false, true) end
    end
    for _, catalog in ipairs({ Engine.AdaptiveCatalog or {}, Engine.GuideCatalog or {} }) do
        for _, g in pairs(catalog) do
            if g.addon and not Installed(g.addon) then add(g, false, false) end
        end
    end
    return out
end

-- Near enough to your level (the guide menu's filter: 2 under to 3 over).
function D.Fits(e, level)
    level = level or PlayerLevel()
    if not e.minLevel and not e.maxLevel then return true end
    return level >= (e.minLevel or 1) - 2 and level <= (e.maxLevel or 60) + 3
end

-- Where you are in a guide: text, percent, finished, and for a loaded guide
-- you've started, the step you're on and how many there are.
function D.StateOf(e)
    local progress = CharDB().guideProgress or {}
    local idx = progress[e.id]
    if CharDB().activeGuideId == e.id then idx = CharDB().stepIndex or idx end
    local g = e.guide
    if not idx then return L["Not started"], 0, false end
    if not g then return L["Started"], 0, false end
    local steps = g.steps and #g.steps or 0
    if idx > steps then return L["Finished"], 100, true end
    local done, total = Engine:GetApplicableProgress(g, idx)
    if total == 0 or done >= total then return L["Finished"], 100, true end
    return (L["Step %d of %d"]):format(done + 1, total), math.floor(done / total * 100 + 0.5), false, done + 1, total
end

-- The same for another character, from its saved summary (Packs.lua, with
-- the progress this file adds): a function like D.StateOf. Counts every step,
-- since which ones apply depends on that character.
function D.SavedState(c)
    local progress = type(c.progress) == "table" and c.progress or {}
    return function(e)
        local idx = tonumber(progress[e.id])
        local total = e.guide and e.guide.steps and #e.guide.steps or nil
        if c.guideId == e.id then
            if c.done then return L["Finished"], 100, true end
            idx = tonumber(c.step) or idx
            total = total or tonumber(c.steps)
        end
        if not idx then return L["Not started"], 0, false end
        if not total or total == 0 then return L["Started"], 0, false end
        if idx > total then return L["Finished"], 100, true end
        return (L["Step %d of %d"]):format(idx, total), math.floor((idx - 1) / total * 100 + 0.5), false, idx, total
    end
end

local function HasAll(text, words)
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end
local function Words(query)
    if Engine.Search and Engine.Search.Words then return Engine.Search.Words(query) end
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    return words
end

-- Guides with a step that matches the search (Search.lua: quests, zones,
-- dungeons), for queries of three letters or more.
function D.StepHits(query)
    local hits = {}
    local S = Engine.Search
    if not (S and S.Find) or #(query or "") < 3 then return hits end
    local ok, results = pcall(S.Find, S, query, S.MAX_RESULTS)
    if ok and type(results) == "table" then
        for _, r in ipairs(results) do if r.guideId then hits[r.guideId] = true end end
    end
    return hits
end

-- What a kind shows. opts = { query, mine (level filter), level, active, hits }
local function Matches(e, kind, opts)
    if opts.words and #opts.words > 0 then
        local text = (tostring(e.title) .. " " .. tostring(e.category or "")):lower()
        if not (HasAll(text, opts.words) or (opts.hits and opts.hits[e.id])) then return false end
    end
    local fits = D.Fits(e, opts.level)
    if kind == "foryou" then
        -- Searching looks in every guide; otherwise what suits you now.
        if opts.words and #opts.words > 0 then return true end
        if e.id == opts.active then return true end
        -- Guides from packs you don't have show too, after yours (with a Pack badge).
        if not fits then return false end
        if e.kind ~= "leveling" and e.kind ~= "class" and e.kind ~= "dungeons" then return false end
        local _, _, finished = D.StateOf(e)
        return not finished
    end
    if e.kind ~= kind then return false end
    if opts.mine and not fits and e.id ~= opts.active then return false end
    return true
end

-- The guides one kind shows, sorted, and how many each kind has.
function D.Filter(entries, kind, opts)
    opts = opts or {}
    opts.level = opts.level or PlayerLevel()
    opts.active = opts.active or CharDB().activeGuideId
    opts.words = Words(opts.query)
    local counts, shown = {}, {}
    for _, k in ipairs(D.KINDS) do counts[k.id] = 0 end
    for _, e in ipairs(entries) do
        for _, k in ipairs(D.KINDS) do
            if Matches(e, k.id, opts) then counts[k.id] = counts[k.id] + 1 end
        end
        if Matches(e, kind, opts) then shown[#shown + 1] = e end
    end
    local level = opts.level
    table.sort(shown, function(a, b)
        if (a.id == opts.active) ~= (b.id == opts.active) then return a.id == opts.active end
        if a.owned ~= b.owned then return a.owned end
        local fa, fb = D.Fits(a, level), D.Fits(b, level)
        if fa ~= fb then return fa end
        local la, lb = a.minLevel or 0, b.minLevel or 0
        if la ~= lb then return la < lb end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    return shown, counts
end

function D.LevelText(e)
    if not e.minLevel and not e.maxLevel then return L["Any level"] end
    if (e.minLevel or 1) <= 1 and (e.maxLevel or 60) >= 60 then return L["Any level"] end
    return ("%d-%d"):format(e.minLevel or 1, e.maxLevel or 60)
end

function D.BlurbOf(e)
    if type(e.blurb) == "string" and e.blurb ~= "" then return e.blurb end
    return e.category and L[e.category] or ""
end

-- Why a pack guide can't be picked, and where to get it.
function D.PackNote(e)
    return (L["%s comes with the %s. Get guide packs at %s; once a pack is installed, its guides show here like the others."])
        :format(e.title, D.PackName(e.addon), D.PACK_SITE)
end

-- Pick a guide (the guide menu's call). Returns true, or false and why.
function D:Pick(e)
    if not e then return false end
    if not e.owned then return false, D.PackNote(e) end
    if Engine:SelectGuide(e.id) then
        self:Hide()
        return true
    end
    return false, L["That guide could not be loaded."]
end

-- The guides you have, per kind (the rail's counts; For you has none).
function D.Counts(entries)
    local counts = {}
    for _, k in ipairs(D.KINDS) do if k.id ~= "foryou" then counts[k.id] = 0 end end
    for _, e in ipairs(entries) do
        if e.owned and counts[e.kind] then counts[e.kind] = counts[e.kind] + 1 end
    end
    return counts
end

-- The order rows show in: the guide you're on, yours before pack guides,
-- near your level, then by level and title.
local function SortEntries(list, active, level)
    table.sort(list, function(a, b)
        if (a.id == active) ~= (b.id == active) then return a.id == active end
        if a.owned ~= b.owned then return a.owned end
        local fa, fb = D.Fits(a, level), D.Fits(b, level)
        if fa ~= fb then return fa end
        local la, lb = a.minLevel or 0, b.minLevel or 0
        if la ~= lb then return la < lb end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    return list
end

-- Every guide that matches a search: title, blurb and category, or a step
-- (hits from D.StepHits).
function D.Search(entries, query, hits, opts)
    opts = opts or {}
    local words = Words(query)
    local out = {}
    if #words == 0 then return out end
    for _, e in ipairs(entries) do
        local text = (tostring(e.title) .. " " .. tostring(e.blurb or "") .. " " .. tostring(e.category or "")
            .. " " .. (e.category and tostring(L[e.category]) or "")):lower()
        if HasAll(text, words) or (hits and hits[e.id]) then out[#out + 1] = e end
    end
    return SortEntries(out, opts.active or CharDB().activeGuideId, opts.level or PlayerLevel())
end

-- One kind's guides in two groups: at your level (and not finished, or the
-- one you're on), and the rest.
function D.Groups(entries, kind, opts)
    opts = opts or {}
    local level = opts.level or PlayerLevel()
    local active = opts.active or CharDB().activeGuideId
    local stateOf = opts.state or D.StateOf
    local near, rest = {}, {}
    for _, e in ipairs(entries) do
        if e.kind == kind then
            local _, _, finished = stateOf(e)
            if e.id == active or (D.Fits(e, level) and not finished) then near[#near + 1] = e
            else rest[#rest + 1] = e end
        end
    end
    return SortEntries(near, active, level), SortEntries(rest, active, level)
end

-- A row's button: its text and what it does ("on", "carry", "start", "pack").
function D.ButtonFor(e, active, stateOf)
    if not e.owned then return L["In a pack"], "pack" end
    if e.id == (active or CharDB().activeGuideId) then return L["On it"], "on" end
    local _, pct, finished = (stateOf or D.StateOf)(e)
    if not finished and (pct or 0) > 0 then return L["Carry on"], "carry" end
    return L["Start"], "start"
end

-- The small round mark on a pick: a picture for its kind.
D.MARKS = {
    leveling = "Interface\\GossipFrame\\AvailableQuestIcon",
    class = "Interface\\Icons\\INV_Misc_Book_09",
    dungeons = "Interface\\Icons\\INV_Misc_Key_03",
    professions = "Interface\\Icons\\Trade_Engineering",
}
function D.MarkOf(e) return D.MARKS[e.kind] or "Interface\\Icons\\INV_Misc_Map_01" end

-- How many class quests you can take now. For a loaded guide: the pickups
-- ahead of where you are that apply to you, that you haven't done and that
-- you can take at your level (a number, 0 for none). A guide not loaded yet:
-- true or false, whether its levels fit (it can't say how many).
function D.ClassQuestCount(e, level)
    local g = e.guide
    if not (g and type(g.steps) == "table") then return D.Fits(e, level) end
    local from = tonumber((CharDB().guideProgress or {})[e.id]) or 1
    local n, seen = 0, {}
    for i = math.max(1, from), #g.steps do
        local s = g.steps[i]
        if s.questId and not seen[s.questId] and s.action == "ACCEPT" and (tonumber(s.minLevel) or 0) <= level
            and Engine:IsStepApplicable(s)
            and not (Engine.IsQuestDone and Engine:IsQuestDone(s.questId)) then
            local ok, avail = true, "ok"
            if Engine.QuestAvailability then ok, avail = pcall(Engine.QuestAvailability, Engine, s, g) end
            if not ok or avail == "ok" then seen[s.questId] = true; n = n + 1 end
        end
    end
    return n
end

-- Does a class guide have quests for you now? (D.ClassQuestCount, yes or no.)
function D.ClassQuestsNow(e, level)
    local n = D.ClassQuestCount(e, level)
    return n == true or (type(n) == "number" and n > 0)
end

-- The quests in your quest log: { [questId] = true }. Read safely: an empty
-- set when the game won't say.
function D.QuestLogIds()
    local out = {}
    pcall(function()
        local Q = C_QuestLog
        local num
        if Q and Q.GetNumQuestLogEntries then num = Q.GetNumQuestLogEntries()
        elseif GetNumQuestLogEntries then num = GetNumQuestLogEntries() end
        num = tonumber(Plain(num)) or 0
        for i = 1, math.min(num, 200) do
            local id, header
            if Q and Q.GetInfo then
                local info = Q.GetInfo(i)
                if type(info) == "table" then id, header = Plain(info.questID), Plain(info.isHeader) end
            elseif GetQuestLogTitle then
                local _, _, _, isHeader, _, _, _, qid = GetQuestLogTitle(i)
                id, header = Plain(qid), Plain(isHeader)
            end
            id = tonumber(id)
            if id and id > 0 and not header then out[id] = true end
        end
    end)
    return out
end

local function QuestSet(g)
    local set = {}
    if g and type(g.steps) == "table" then
        for _, s in ipairs(g.steps) do if s.questId then set[s.questId] = true end end
    end
    return set
end
-- How many of a guide's quests are in a set (your route, your quest log).
local function SharedQuests(g, set)
    local n, seen = 0, {}
    if not (g and type(g.steps) == "table" and set) then return 0 end
    for _, s in ipairs(g.steps) do
        local q = s.questId
        if q and set[q] and not seen[q] then seen[q] = true; n = n + 1 end
    end
    return n
end
local function Mid(e) return ((e.minLevel or 1) + (e.maxLevel or 60)) / 2 end
local function Ranged(e)
    return (e.minLevel or e.maxLevel) and not ((e.minLevel or 1) <= 1 and (e.maxLevel or 60) >= 60)
end

-- Why a dungeon: its quests in your quest log, then on your route.
local function DungeonWhy(inLog, onRoute)
    if inLog == 1 then return L["1 of its quests is in your quest log"] end
    if inLog > 1 then return (L["%d of its quests are in your quest log"]):format(inLog) end
    if onRoute == 1 then return L["1 of its quests is on your route"] end
    if onRoute > 1 then return (L["%d of its quests are on your route"]):format(onRoute) end
    return L["Dungeon for your level"]
end

-- The For you picks: up to four guides you have that suit your level, each
-- { entry, why, mark }. In order: the next guide in your campaign or starter
-- chain, your class guide when it has quests for you now, a dungeon for your
-- level (most quests in your quest log, then on your route, then the closest
-- fit), then the best other fits. Each says why, from what was counted; the
-- plain reason when there's nothing to count.
-- opts: active (guide id), state (fn like D.StateOf), classNow (fn like
-- D.ClassQuestCount: a number, or true/false), questLog (a set like
-- D.QuestLogIds; read when left out), max (default 4).
function D.Picks(entries, level, opts)
    opts = opts or {}
    level = level or PlayerLevel()
    local active = opts.active
    if active == nil then active = CharDB().activeGuideId end
    local classNow = opts.classNow or D.ClassQuestCount
    local questLog = opts.questLog or D.QuestLogIds()
    local max = opts.max or 4
    -- Each guide's state once (a loaded route's progress walks its steps).
    local rawState, states = opts.state or D.StateOf, {}
    local function stateOf(e)
        local s = states[e.id]
        if not s then s = { rawState(e) }; states[e.id] = s end
        return s[1], s[2], s[3], s[4], s[5]
    end
    local byId, cur = {}, nil
    for _, e in ipairs(entries) do
        byId[e.id] = byId[e.id] or e
        if e.id == active then cur = e end
    end
    local picks, taken = {}, {}
    local function Open(e)
        if not e or not e.owned or e.id == active or taken[e.id] then return false end
        local _, _, finished = stateOf(e)
        return not finished
    end
    local function Add(e, why)
        if #picks >= max then return end
        taken[e.id] = true
        picks[#picks + 1] = { entry = e, why = why, mark = D.MarkOf(e) }
    end

    -- 1. Up next after the guide you're on.
    if cur and cur.kind == "leveling" then
        local nxt, hops = cur.nextGuideId and byId[cur.nextGuideId], 0
        while nxt and not Open(nxt) and hops < 20 do
            nxt = nxt.nextGuideId and byId[nxt.nextGuideId]
            hops = hops + 1
        end
        if not (nxt and Open(nxt)) then
            nxt = nil
            for _, e in ipairs(entries) do
                if Open(e) and e.kind == "leveling" and e.category == cur.category and D.Fits(e, level)
                    and (e.minLevel or 0) >= (cur.minLevel or 0)
                    and (not nxt or (e.minLevel or 0) < (nxt.minLevel or 0)
                        or ((e.minLevel or 0) == (nxt.minLevel or 0) and e.title < nxt.title)) then
                    nxt = e
                end
            end
        end
        if nxt then
            local campaign = tostring(cur.category or ""):lower():find("campaign", 1, true)
            Add(nxt, (campaign and L["Next in the campaign after %s"] or L["Next on your route after %s"])
                :format(tostring(cur.title)))
        end
    end

    -- 2. Your class guide, when it has quests for you now.
    for _, e in ipairs(entries) do
        if Open(e) and e.kind == "class" then
            local n = classNow(e, level)
            if n == true then
                Add(e, L["Class guide for your level"])
                break
            elseif type(n) == "number" and n > 0 then
                Add(e, n == 1 and L["1 class quest you can take now"]
                    or (L["%d class quests you can take now"]):format(n))
                break
            end
        end
    end

    -- 3. A dungeon for your level: most quests in your log, then on your
    -- route, then the closest fit.
    local route = cur and QuestSet(cur.guide)
    local count = {}
    local function Counts(e)
        local c = count[e.id]
        if not c then
            c = { SharedQuests(e.guide, questLog), route and SharedQuests(e.guide, route) or 0 }
            count[e.id] = c
        end
        return c[1], c[2]
    end
    local best
    for _, e in ipairs(entries) do
        if Open(e) and e.kind == "dungeons" and D.Fits(e, level) then
            local better = not best
            if best then
                local la, ra = Counts(e)
                local lb, rb = Counts(best)
                if la ~= lb then better = la > lb
                elseif ra ~= rb then better = ra > rb
                else
                    local da, db = math.abs(Mid(e) - level), math.abs(Mid(best) - level)
                    better = da < db or (da == db and e.title < best.title)
                end
            end
            if better then best = e end
        end
    end
    if best then Add(best, DungeonWhy(Counts(best))) end

    -- 4. The best other fits: ones you've started, then ones made for your level.
    local rest = {}
    for _, e in ipairs(entries) do
        if Open(e) and D.Fits(e, level) then rest[#rest + 1] = e end
    end
    local function Started(e) local _, pct = stateOf(e); return (pct or 0) > 0 end
    table.sort(rest, function(a, b)
        local sa, sb = Started(a), Started(b)
        if sa ~= sb then return sa end
        local ra, rb = Ranged(a) and true or false, Ranged(b) and true or false
        if ra ~= rb then return ra end
        local da, db = math.abs(Mid(a) - level), math.abs(Mid(b) - level)
        if da ~= db then return da < db end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    for _, e in ipairs(rest) do
        if #picks >= max then break end
        if not taken[e.id] then
            local why = L["Good for your level"]
            if Started(e) then
                local _, _, _, step, total = stateOf(e)
                why = (step and total) and (L["Started: step %d of %d"]):format(step, total) or L["You've started this one"]
            elseif e.kind == "leveling" then why = L["Leveling at your level"]
            elseif e.kind == "dungeons" then why = DungeonWhy(Counts(e)) end
            Add(e, why)
        end
    end
    return picks
end

---------------------------------------------------------------------------
-- What the For you view shows (pure enough to test)
---------------------------------------------------------------------------
-- { title, step, pace, pct, next } for the guide you're on, or nil.
function D.Current()
    local step, idx, guide = Engine:GetActiveStep()
    if not guide then return nil end
    local done, total = Engine:GetApplicableProgress(guide, idx)
    local out = { title = guide.title or guide.id, pct = total > 0 and math.floor(done / total * 100 + 0.5) or 0 }
    if not step or total == 0 or done >= total then
        out.step, out.pct = L["Finished"], 100
    else
        out.step = (L["Step %d of %d"]):format(done + 1, total)
        local note = Engine.GetStepNote and Engine:GetStepNote(step, guide, idx) or step.note
        local text = (type(note) == "string" and note ~= "") and note
            or (Engine.DescribeStep and Engine:DescribeStep(step)) or ""
        out.next = (L["Next: %s"]):format(text)
    end
    local P = Engine.Pace
    if P and P.TimeToLevelText then
        local ok, text = pcall(P.TimeToLevelText, P, PlayerLevel() + 1)
        if ok then out.pace = text end
    end
    return out
end

-- The quick switches: existing settings, read and changed the way their own
-- rows in the settings window do.
D.QUICK = {
    { label = L["Show the arrow"],
      get = function() return Engine:GetSetting("arrowShown") ~= false end,
      set = function(v) Engine:SetSetting("arrowShown", v) end },
    { label = L["Take and hand in quests"],
      get = function() return DB().autoInteract == true end,
      set = function(v) if AetherGuideDB then AetherGuideDB.autoInteract = v end end },
    { label = L["Compact tracker"],
      get = function() return DB().compact == true end,
      set = function(v)
          if AetherGuideDB then AetherGuideDB.compact = v end
          if Engine.ApplyCompactMode then Engine.ApplyCompactMode() end
      end },
    -- StepPreview.lua's "Coming up" list under the tracker.
    { label = L["Show Coming up"], key = "stepPreview",
      get = function() return Engine:GetSetting("stepPreview") == true end,
      set = function(v) Engine:SetSetting("stepPreview", v) end },
}

-- A line under each settings section's card.
D.SECTION_BLURBS = {
    look = L["Theme, see-through, size and layouts."],
    travel = L["Flights, boats, Hearthstone and Hardcore paths."],
    quests = L["Taking and handing in quests, rewards, smart order."],
    gear = L["Upgrade tips, the equip prompt and your bags."],
    map = L["The arrow, map pins and waypoints."],
    display = L["What the tracker shows, sounds, the minimap button."],
    party = L["Group steps and sharing."],
    other = L["Everything else."],
}

-- The Settings view's rows: one per section, and your spec when the talent
-- order is there (Engine.TalentOrder).
function D.SettingsCards()
    local cards = {}
    for _, sec in ipairs(Engine.SETTING_SECTIONS or {}) do
        local id = sec.id
        cards[#cards + 1] = { title = L[sec.label], blurb = D.SECTION_BLURBS[id] or "",
            click = function() D:Hide(); Engine:ShowSettingsSection(id) end }
    end
    local TO = Engine.TalentOrder
    if TO then
        local blurb = L["The order to spend your talent points in."]
        for _, name in ipairs({ "Summary", "Line" }) do
            if type(TO[name]) == "function" then
                local ok, text = pcall(TO[name], TO)
                if ok and type(text) == "string" and text ~= "" then blurb = text; break end
            end
        end
        local open
        for _, name in ipairs({ "Open", "Toggle", "Show" }) do
            if type(TO[name]) == "function" then open = TO[name]; break end
        end
        cards[#cards + 1] = { title = L["Your spec"], blurb = blurb, spec = true,
            click = function() D:Hide(); if open then pcall(open, TO) end end }
    end
    return cards
end

---------------------------------------------------------------------------
-- A guide's preview (the tooltip on its row), made on hover and kept
---------------------------------------------------------------------------
D.previewCache = {}
D.PREVIEW_ZONES, D.PREVIEW_STEPS = 6, 3

local function ZoneName(map)
    local ok, info = pcall(C_Map and C_Map.GetMapInfo or function() end, map)
    local name = ok and type(info) == "table" and info.name or nil
    return type(name) == "string" and name ~= "" and name or nil
end
local function Short(text, n)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " ")
    if #text > n then text = text:sub(1, n - 3):gsub("%s+%S*$", "") .. "..." end
    return text
end
local function StepText(g, s, i)
    local note = Engine.GetStepNote and Engine:GetStepNote(s, g, i) or s.note
    if type(note) == "string" and note ~= "" then return note end
    return (Engine.DescribeStep and Engine:DescribeStep(s)) or s.action or ""
end

-- { title, lines } for a guide's row: what it is and its levels; for a loaded
-- guide the zones it covers in order, its steps and quests, the time it
-- should take (ClassTime's estimate, when there is one), your progress and
-- the next three steps that apply to you. A guide not loaded shows what the
-- catalog has. Kept per guide until the dashboard opens again or you move on
-- a step.
function D.Preview(e)
    if not e then return nil end
    local cached = D.previewCache[e.id]
    if cached then return cached end
    local lines = {}
    local function Add(text, color) lines[#lines + 1] = { text = text, color = color } end
    local what = D.LevelText(e)
    if e.category then what = what .. "  ·  " .. tostring(L[e.category]) end
    Add(what, "muted")
    local blurb = type(e.blurb) == "string" and e.blurb ~= "" and e.blurb or nil
    if blurb then Add(blurb) end
    local g = e.guide
    if g and type(g.steps) == "table" then
        local zones, order, quests, nq = {}, {}, {}, 0
        for _, s in ipairs(g.steps) do
            local q = tonumber(s.questId)
            if q and q > 0 and not quests[q] then quests[q] = true; nq = nq + 1 end
            local m = tonumber(s.zoneMapId)
            if m and m > 0 and not zones[m] then zones[m] = true; order[#order + 1] = m end
        end
        local names, seen = {}, {}
        for _, m in ipairs(order) do
            local name = ZoneName(m)
            if name and not seen[name] then seen[name] = true; names[#names + 1] = name end
        end
        if #names > 0 then
            local shown = {}
            for i = 1, math.min(#names, D.PREVIEW_ZONES) do shown[i] = names[i] end
            Add((L["Zones: %s"]):format(table.concat(shown, ", ") .. (#names > D.PREVIEW_ZONES and ", ..." or "")))
        end
        Add((L["%d steps, %d quests"]):format(#g.steps, nq))
        local text, pct, finished = D.StateOf(e)
        local progress = (CharDB().guideProgress or {})[e.id]
        if CharDB().activeGuideId == e.id then progress = CharDB().stepIndex or progress end
        local from = (not finished and tonumber(progress)) or 1
        local CT = Engine.ClassTime
        if CT and CT.Minutes and not finished then
            local ok, minutes = pcall(CT.Minutes, CT, g, from)
            if ok and tonumber(minutes) and minutes > 0 then
                Add((L["Time: about %s"]):format(CT.Format and CT.Format(minutes) or (math.floor(minutes) .. "m")))
            end
        end
        Add((L["Your progress: %s"]):format(text), (pct or 0) > 0 and "gold" or nil)
        if not finished then
            local next = {}
            for i = from, #g.steps do
                local s = g.steps[i]
                if Engine:IsStepApplicable(s) then
                    local ok, t = pcall(StepText, g, s, i)
                    if ok and t ~= "" then next[#next + 1] = "  " .. Short(t, 90) end
                    if #next >= D.PREVIEW_STEPS then break end
                end
            end
            if #next > 0 then
                Add(from > 1 and L["Your next steps:"] or L["First steps:"], "gold")
                for _, t in ipairs(next) do Add(t) end
            end
        end
    elseif e.owned then
        Add(L["Zones and steps show once the guide loads. Start loads it."])
        local text = D.StateOf(e)
        Add((L["Your progress: %s"]):format(text))
    else
        Add(D.PackNote(e))
    end
    local p = { title = e.title, lines = lines }
    D.previewCache[e.id] = p
    return p
end

---------------------------------------------------------------------------
-- Kinds you have guides for, and the packs you don't have
---------------------------------------------------------------------------
-- The kinds the rail hides: no guide of that kind that you have.
function D.HiddenKinds(counts)
    local out = {}
    for _, k in ipairs(D.KINDS) do
        if k.id ~= "foryou" and (counts[k.id] or 0) == 0 then out[#out + 1] = k end
    end
    return out
end

local function KindLabel(id)
    for _, k in ipairs(D.KINDS) do if k.id == id then return k.label end end
    return id
end

-- The packs you don't have, from the guides the catalogs know for this
-- character: { addon, name, count, kinds (labels), blurb, titles }, by name.
function D.MissingPacks(entries)
    local byAddon, list = {}, {}
    for _, e in ipairs(entries) do
        if not e.owned and e.addon then
            local p = byAddon[e.addon]
            if not p then
                p = { addon = e.addon, name = D.PackName(e.addon), count = 0, kinds = {}, kindSeen = {}, titles = {} }
                byAddon[e.addon] = p
                list[#list + 1] = p
            end
            p.count = p.count + 1
            p.titles[#p.titles + 1] = e.title
            if not p.kindSeen[e.kind] then p.kindSeen[e.kind] = true; p.kinds[#p.kinds + 1] = KindLabel(e.kind) end
        end
    end
    for _, p in ipairs(list) do
        table.sort(p.titles)
        p.blurb = (p.count == 1 and L["1 guide for you: %s"] or L["%d guides for you: %s"])
        p.blurb = p.count == 1 and p.blurb:format(table.concat(p.kinds, ", "))
            or p.blurb:format(p.count, table.concat(p.kinds, ", "))
        p.kindSeen = nil
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- Whether the rail shows "Get more guides": a kind is hidden or a pack missing.
function D.WantsMore(entries, counts)
    return #D.HiddenKinds(counts or D.Counts(entries)) > 0 or #D.MissingPacks(entries) > 0
end

---------------------------------------------------------------------------
-- Your characters, and what's next for each
---------------------------------------------------------------------------
-- The saved summary (Packs.lua, Alts.lua) gets each guide's step too, so the
-- Characters view can work out picks for a character you're not on. Saved
-- when the summary is (logging out, a new step, a level).
local Packs = Engine.Packs
if Packs and Packs.SaveCharacter then
    local saveCharacter = Packs.SaveCharacter
    function Packs:SaveCharacter(...)
        local c = saveCharacter(self, ...)
        if type(c) == "table" then
            c.level = tonumber(Plain(c.level)) or c.level
            local class, faction = Plain(c.class), Plain(c.faction)
            c.class = type(class) == "string" and class or nil
            c.faction = type(faction) == "string" and faction or nil
            local progress = {}
            for id, idx in pairs(CharDB().guideProgress or {}) do
                if type(id) == "string" and tonumber(idx) then progress[id] = tonumber(idx) end
            end
            c.progress = progress
        end
        return c
    end
end

-- A character's picks, the For you way, from what was saved for it: its
-- level, faction, class, the guide it's on and how far it got in each. Its
-- quest log and class quests aren't known, so those reasons aren't given.
D.altPicks = {}
function D.AltPicks(c)
    if type(c) ~= "table" then return {} end
    local key = c.key or c.name
    if key and D.altPicks[key] then return D.altPicks[key] end
    local entries = D.Collect({ faction = c.faction, class = c.class })
    local picks = D.Picks(entries, tonumber(c.level) or 1, {
        active = c.guideId or false, state = D.SavedState(c), questLog = {},
        classNow = function(e, lvl) return D.Fits(e, lvl) end })
    if key then D.altPicks[key] = picks end
    return picks
end

-- The Characters view's rows (Packs.lua / Alts.lua's saved summary): name,
-- level, guide, step, and the first pick for them.
function D.CharacterRows()
    local P = Engine.Packs
    if not P then return {} end
    pcall(P.SaveCharacter, P)
    local me = P.CharacterKey and P.CharacterKey()
    local rows = {}
    for _, c in ipairs(P:Characters()) do
        local step
        if not c.guideTitle then step = ""
        elseif c.done then step = L["Finished"]
        else step = (L["Step %d of %d"]):format(c.step or 1, c.steps or 1) end
        local isMe = c.key == me
        local picks
        if isMe then
            local ok, list = pcall(D.Picks, D:Entries())
            picks = ok and list or {}
        else
            local ok, list = pcall(D.AltPicks, c)
            picks = ok and list or {}
        end
        rows[#rows + 1] = { key = c.key, name = c.name or c.key, level = (L["Level %s"]):format(tostring(c.level or "?")),
            guide = c.guideTitle or L["No guide picked"], step = step, me = isMe, realm = c.realm,
            picks = picks, next = picks[1] and picks[1].entry.title or L["Nothing fits yet"] }
    end
    return rows
end

-- "Thalwyn, level 23 Night Elf Hunter"
function D.WhoLine()
    local name = Plain(UnitName and UnitName("player")) or "?"
    local race = UnitRace and Plain((UnitRace("player"))) or nil
    local class = UnitClass and Plain((UnitClass("player"))) or nil
    local what = table.concat({ race or "", class or "" }, " "):gsub("^%s+", ""):gsub("%s+$", "")
    return (L["%s, level %d %s"]):format(tostring(name), PlayerLevel(), what)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local frame, parts
local GOLD = { 1, 0.85, 0.42 }
local MUTED = { 0.70, 0.67, 0.59 }
local FAINT = { 0.56, 0.53, 0.47 }
local BRIGHT = { 0.95, 0.93, 0.85 }
local PILL_H, GAP = 46, 6
local PAD = 18                     -- the main area's inner margin
local ROW_H, GROUP_H = 48, 24      -- a guide row; a group's heading
local LIST_TOP = 48                -- the list starts under the heading line

local function Text(parent, template, size)
    local fs
    if Engine.Panels and Engine.Panels.Text then fs = Engine.Panels:Text(parent, template)
    else fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall"); fs:SetJustifyH("LEFT") end
    if size and fs.SetFont then
        local font, _, flags = fs:GetFont()
        if font then fs:SetFont(font, size, flags) end
    end
    return fs
end
local function Muted(fs) fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3]); return fs end
local function Gold(fs) fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3]); return fs end
local function Bright(fs) fs:SetTextColor(BRIGHT[1], BRIGHT[2], BRIGHT[3]); return fs end
local function Title(fs, size) if Engine.StyleTitle then Engine:StyleTitle(fs, size) else Gold(fs) end; return fs end

-- A pill button; primary ones are filled with the theme's gold.
local function Pill(parent, w, h, label)
    local b = Engine.CreateGlassButton(parent, w, h, label)
    Engine.RoundGlass(b, "pill", true)
    return b
end
local function SetPrimary(b, on)
    if on then
        Engine.StylePrimary(b)
    else
        Engine.ApplyGlassStyle(b, 0.52)
        if b.label and b.label.SetTextColor then b.label:SetTextColor(1, 1, 1) end
    end
    b.primary = on and true or nil
end
-- "On it": dark with gold letters.
local function SetDim(b)
    Engine.ApplyGlassStyle(b, 0.9)
    b:SetBackdropColor(0.23, 0.165, 0.05, 1)
    if b.label and b.label.SetTextColor then b.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
    b.primary = nil
end

-- A round button with a picture (the pill's Characters and Settings).
local function RoundButton(parent, size, icon)
    local b = Engine.CreateGlassButton(parent, size, size, "")
    Engine.RoundGlass(b, "pill", true)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", 6, -6)
    tex:SetPoint("BOTTOMRIGHT", -6, 6)
    tex:SetTexture(icon)
    tex:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    b.icon = tex
    return b
end

-- A thin line in the theme's gold.
local function Rule(parent, alpha)
    local t = parent:CreateTexture(nil, "BORDER")
    t:SetHeight(1)
    t:SetColorTexture(0.66, 0.52, 0.17, alpha or 0.3)
    return t
end

-- A progress line: a dark track with a gold fill.
local function Bar(parent, height)
    local bg = parent:CreateTexture(nil, "ARTWORK")
    bg:SetHeight(height or 4)
    bg:SetColorTexture(0, 0, 0, 0.5)
    local fill = parent:CreateTexture(nil, "OVERLAY")
    fill:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
    fill:SetColorTexture(0.91, 0.73, 0.14, 1)
    bg.fill = fill
    function bg:SetPercent(pct, width)
        fill:SetWidth(math.max(1, (width or self:GetWidth() or 100) * math.max(0, math.min(100, pct or 0)) / 100))
        if (pct or 0) <= 0 then fill:Hide() else fill:Show() end
    end
    return bg
end

-- An on/off switch: a pill with a knob that sits right when on.
local function Switch(parent)
    local s = CreateFrame("Button", nil, parent, "BackdropTemplate")
    s:SetSize(32, 18)
    Engine.ApplyGlassStyle(s, 0.6)
    Engine.RoundGlass(s, "pill", true)
    local knob = CreateFrame("Frame", nil, s, "BackdropTemplate")
    knob:SetSize(12, 12)
    Engine.ApplyGlassStyle(knob, 1)
    Engine.RoundGlass(knob, "pill")
    s.knob = knob
    function s:SetOn(on)
        self.on = on and true or false
        knob:ClearAllPoints()
        if on then
            knob:SetPoint("RIGHT", self, "RIGHT", -3, 0)
            Engine.StylePrimary(self)
            knob:SetBackdropColor(0.08, 0.06, 0.03, 1)
        else
            knob:SetPoint("LEFT", self, "LEFT", 3, 0)
            Engine.ApplyGlassStyle(self, 0.6)
            knob:SetBackdropColor(MUTED[1], MUTED[2], MUTED[3], 1)
        end
    end
    return s
end

-- A tooltip: fn(self) gives a title and a body, a string or a list of
-- { text, color } lines (color "gold", "muted" or none).
local TIP_COLORS = { gold = GOLD, muted = MUTED }
local function Tip(region, fn, anchor)
    region:SetScript("OnEnter", function(self)
        local title, body = fn(self)
        if not title then return end
        GameTooltip:SetOwner(self, anchor or "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 1, 1, 1, true)
        if type(body) == "table" then
            for _, l in ipairs(body) do
                local c = TIP_COLORS[l.color] or { 0.85, 0.82, 0.72 }
                GameTooltip:AddLine(l.text, c[1], c[2], c[3], true)
            end
        elseif body then
            GameTooltip:AddLine(body, 0.85, 0.82, 0.72, true)
        end
        GameTooltip:Show()
    end)
    region:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A row's hover glow and the line under it.
local function RowChrome(r)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.85, 0.42, 0.07)
    local line = Rule(r, 0.2)
    line:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
    r.line = line
end

local function SavePosition(f)
    if not AetherGuideDB then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    local point, _, relPoint, x, y = f:GetPoint(1)
    AetherGuideDB.panels.dashboard = { point, relPoint, x, y }
end

-- What a row's button does: start or carry on (closes), or say which pack.
function D:Press(e, note)
    if not e then return end
    if not e.owned then
        if note then note:SetText(D.PackNote(e)) end
        return
    end
    if e.id == CharDB().activeGuideId then self:Hide(); return end
    local ok, why = self:Pick(e)
    if not ok and why and note then note:SetText(why) end
end

local function SetRowButton(b, e)
    local text, what = D.ButtonFor(e)
    b:SetText(text)
    b.what = what
    if what == "on" or what == "pack" then SetDim(b) else SetPrimary(b, true) end
end

local function ButtonTip(b)
    Tip(b, function(self)
        local e = self.entry
        if not e then return nil end
        if not e.owned then return e.title, D.PackNote(e) end
        if self.what == "on" then return e.title, L["You're on this guide. Click to go back to it."] end
        return e.title, L["One click starts it. The tracker switches over."]
    end)
end

---------------------------------------------------------------------------
-- The pill: the mark, who you are, search, Characters, Settings and close
---------------------------------------------------------------------------
local function BuildPill()
    local pill = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    pill:SetHeight(PILL_H)
    pill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    pill:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    Engine.ApplyGlassStyle(pill, 0.92)
    Engine.RoundGlass(pill, "pill")
    pill:EnableMouse(true)
    pill:RegisterForDrag("LeftButton")
    pill:SetScript("OnDragStart", function() if not DB().locked then frame:StartMoving() end end)
    pill:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); SavePosition(frame) end)
    parts.pill = pill
    local mark = CreateFrame("Frame", nil, pill, "BackdropTemplate")
    mark:SetSize(34, 34)
    mark:SetPoint("LEFT", pill, "LEFT", 6, 0)
    Engine.ApplyGlassStyle(mark, 1)
    Engine.RoundGlass(mark, "pill")
    mark:SetBackdropColor(0.23, 0.165, 0.05, 1)
    local icon = mark:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\AetherGuideIcon")
    local name = Title(Text(pill, "GameFontNormal"), 14)
    name:SetPoint("TOPLEFT", mark, "TOPRIGHT", 10, -2)
    name:SetText("AetherGuide")
    local who = Muted(Text(pill, "GameFontHighlightSmall"))
    who:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    who:SetWidth(186)
    who:SetWordWrap(false)
    parts.who = who

    local close = RoundButton(pill, 30, "Interface\\Buttons\\UI-StopButton")
    close:SetPoint("RIGHT", pill, "RIGHT", -8, 0)
    close:SetScript("OnClick", function() D:Hide() end)
    Tip(close, function() return L["Close"], L["Escape closes it too."] end)
    parts.close = close
    local settings = RoundButton(pill, 30, "Interface\\Icons\\INV_Misc_Gear_01")
    settings:SetPoint("RIGHT", close, "LEFT", -8, 0)
    settings:SetScript("OnClick", function() D:ToggleView("settings") end)
    Tip(settings, function() return L["Settings"], L["Click again to go back."] end)
    parts.settingsButton = settings
    local chars = RoundButton(pill, 30, "Interface\\Icons\\INV_Misc_GroupNeedMore")
    chars:SetPoint("RIGHT", settings, "LEFT", -8, 0)
    chars:SetScript("OnClick", function() D:ToggleView("characters") end)
    Tip(chars, function() return L["Your characters"], L["Click again to go back."] end)
    parts.charactersButton = chars

    -- The search box: every guide, by title, blurb, kind, quest or zone.
    local box = CreateFrame("Frame", nil, pill, "BackdropTemplate")
    box:SetHeight(32)
    box:SetPoint("LEFT", pill, "LEFT", 256, 0)
    box:SetPoint("RIGHT", chars, "LEFT", -12, 0)
    Engine.ApplyGlassStyle(box, 0.85)
    Engine.RoundGlass(box, "pill")
    box:SetBackdropColor(0.10, 0.08, 0.055, 1)
    local glass = box:CreateTexture(nil, "ARTWORK")
    glass:SetSize(14, 14)
    glass:SetPoint("LEFT", box, "LEFT", 12, 0)
    glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    glass:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", box, "TOPLEFT", 32, -4)
    edit:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -12, 4)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(60)
    if edit.SetFontObject and ChatFontNormal then edit:SetFontObject(ChatFontNormal) end
    local hint = Muted(Text(box, "GameFontDisableSmall"))
    hint:SetPoint("LEFT", box, "LEFT", 32, 0)
    hint:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    hint:SetWordWrap(false)
    hint:SetText(L["Search every guide: a zone, quest, dungeon or profession"])
    local function SyncHint() if (edit:GetText() or "") == "" and not edit:HasFocus() then hint:Show() else hint:Hide() end end
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusGained", SyncHint)
    edit:SetScript("OnEditFocusLost", SyncHint)
    edit:SetScript("OnTextChanged", function(self)
        SyncHint()
        D:SetQuery(self:GetText() or "")
    end)
    parts.search, parts.hint, parts.searchBox = edit, hint, box
end

---------------------------------------------------------------------------
-- The rail: kinds of guide, then the quick switches
---------------------------------------------------------------------------
local function BuildRail(panel)
    local rail = CreateFrame("Frame", nil, panel)
    rail:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    rail:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
    rail:SetWidth(D.RAIL)
    local tint = rail:CreateTexture(nil, "BACKGROUND", nil, 2)
    tint:SetPoint("TOPLEFT", rail, "TOPLEFT", 2, -2)
    tint:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", 0, 2)
    tint:SetColorTexture(1, 0.85, 0.42, 0.025)
    local edge = rail:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPRIGHT", rail, "TOPRIGHT", 0, -2)
    edge:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", 0, 2)
    edge:SetWidth(1)
    edge:SetColorTexture(0.66, 0.52, 0.17, 0.35)
    -- One button per kind; RefreshRail places the ones you have guides for.
    local function RailButton(label, id)
        local b = CreateFrame("Button", nil, rail)
        b:SetHeight(30)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 0.85, 0.42, 0.12)
        b.bg = bg
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.85, 0.42, 0.06)
        local bar = b:CreateTexture(nil, "ARTWORK")
        bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
        bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
        bar:SetWidth(3)
        bar:SetColorTexture(0.91, 0.73, 0.14, 1)
        b.bar = bar
        b.label = Text(b, "GameFontHighlight", 13)
        b.label:SetPoint("LEFT", b, "LEFT", 12, 0)
        b.label:SetText(label)
        b.count = Text(b, "GameFontHighlightSmall")
        b.count:SetPoint("RIGHT", b, "RIGHT", -8, 0)
        b.count:SetJustifyH("RIGHT")
        b.label:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
        b.label:SetWordWrap(false)
        b.kindId = id
        b:SetScript("OnClick", function() D:SetView(id) end)
        return b
    end
    rail.kinds = {}
    for i, def in ipairs(D.KINDS) do rail.kinds[i] = RailButton(def.label, def.id) end
    -- Under the kinds: the packs you don't have (and what they'd add).
    local more = RailButton(L["Get more guides"], "getmore")
    more.count:SetText("+")
    Tip(more, function() return L["Get more guides"], L["The guide packs you don't have yet, and how to get them."] end, "ANCHOR_RIGHT")
    rail.more = more
    -- The quick switches, under a line at the bottom.
    local n = #D.QUICK
    local line = Rule(rail, 0.3)
    line:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 12, 16 + n * 26)
    line:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -12, 16 + n * 26)
    rail.quick = {}
    for i, q in ipairs(D.QUICK) do
        local y = 12 + (n - i) * 26
        local sw = Switch(rail)
        sw:SetPoint("BOTTOMRIGHT", rail, "BOTTOMRIGHT", -12, y + 1)
        local label = Text(rail, "GameFontHighlightSmall")
        label:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 12, y + 4)
        label:SetPoint("RIGHT", sw, "LEFT", -6, 0)
        label:SetWordWrap(false)
        label:SetText(q.label)
        sw:SetScript("OnClick", function(self)
            q.set(not q.get())
            self:SetOn(q.get())
        end)
        rail.quick[i] = { label = label, switch = sw, def = q }
    end
    parts.rail = rail
    parts.quick = { rows = rail.quick } -- older name, kept for tests and other files
end

---------------------------------------------------------------------------
-- The main area's views
---------------------------------------------------------------------------
local function View(main)
    local v = CreateFrame("Frame", nil, main)
    v:SetAllPoints(main)
    return v
end

-- A guide row: title and blurb, levels, progress and state, the button.
local function GuideRow(parent, withMark)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW_H)
    RowChrome(r)
    local left = 8
    if withMark then
        local m = CreateFrame("Frame", nil, r, "BackdropTemplate")
        m:SetSize(26, 26)
        m:SetPoint("LEFT", r, "LEFT", 8, 0)
        Engine.ApplyGlassStyle(m, 1)
        Engine.RoundGlass(m, "pill")
        m:SetBackdropColor(0.165, 0.133, 0.086, 1)
        local t = m:CreateTexture(nil, "ARTWORK")
        t:SetPoint("TOPLEFT", 5, -5)
        t:SetPoint("BOTTOMRIGHT", -5, 5)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        m.icon = t
        r.mark = m
        left = 46
    end
    r.btn = Pill(r, 96, 28, "")
    r.btn:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.btn:SetScript("OnClick", function(self) D:Press(self.entry, parts.note) end)
    ButtonTip(r.btn)
    local right = 8 + 96 + 12
    if not withMark then
        r.state = Muted(Text(r, "GameFontHighlightSmall", 11))
        r.state:SetPoint("RIGHT", r, "RIGHT", -right, -6)
        r.state:SetWidth(120)
        r.state:SetWordWrap(false)
        r.bar = Bar(r, 3)
        r.bar:SetPoint("BOTTOMLEFT", r.state, "TOPLEFT", 0, 4)
        r.bar:SetWidth(120)
        right = right + 120 + 12
    end
    r.levels = Muted(Text(r, "GameFontHighlightSmall", 11))
    r.levels:SetPoint("RIGHT", r, "RIGHT", -right, 0)
    r.levels:SetWidth(70)
    r.levels:SetJustifyH("RIGHT")
    r.title = Bright(Text(r, "GameFontHighlight", 14))
    r.title:SetPoint("TOPLEFT", r, "TOPLEFT", left, -8)
    r.title:SetPoint("RIGHT", r.levels, "LEFT", -12, 0)
    r.title:SetWordWrap(false)
    r.blurb = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.blurb:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.blurb:SetPoint("RIGHT", r.levels, "LEFT", -12, 0)
    r.blurb:SetWordWrap(false)
    -- Hovering a row previews the guide (D.Preview).
    Tip(r, function(self)
        local p = D.Preview(self.entry)
        if not p then return nil end
        return p.title, p.lines
    end, "ANCHOR_RIGHT")
    return r
end

local function FillRow(r, e, why)
    r.entry, r.btn.entry = e, e
    r.title:SetText(e.title)
    r.blurb:SetText(why or D.BlurbOf(e))
    r.levels:SetText(D.LevelText(e))
    if r.state then
        local text, pct = D.StateOf(e)
        if not e.owned then text, pct = D.PackName(e.addon), 0 end
        r.state:SetText(text)
        r.bar:SetPercent(pct, 120)
    end
    if r.mark then r.mark.icon:SetTexture(D.MarkOf(e)) end
    SetRowButton(r.btn, e)
end

-- For you: the guide you're on, and good picks for your level.
local function BuildHome(main)
    local v = View(main)
    local box = CreateFrame("Frame", nil, v, "BackdropTemplate")
    box:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -16)
    box:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -16)
    box:SetHeight(86)
    Engine.ApplyGlassStyle(box, 0.9)
    Engine.RoundGlass(box, 14)
    box:SetBackdropColor(1, 0.85, 0.42, 0.08)
    box:SetBackdropBorderColor(0.91, 0.73, 0.14, 1)
    local go = Pill(box, 120, 34, L["Carry on"])
    go:SetPoint("RIGHT", box, "RIGHT", -14, 0)
    go:SetScript("OnClick", function() D:Hide() end)
    SetPrimary(go, true)
    local title = Title(Text(box, "GameFontNormal"), 16)
    title:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -12)
    title:SetWordWrap(false)
    local step = Muted(Text(box, "GameFontHighlightSmall", 12))
    step:SetPoint("LEFT", title, "RIGHT", 10, 0)
    step:SetPoint("RIGHT", go, "LEFT", -14, 0)
    step:SetWordWrap(false)
    local bar = Bar(box, 4)
    bar:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -36)
    bar:SetPoint("RIGHT", go, "LEFT", -14, 0)
    local nextText = Text(box, "GameFontHighlightSmall", 12.5)
    nextText:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -48)
    nextText:SetPoint("RIGHT", go, "LEFT", -14, 0)
    nextText:SetHeight(30)
    nextText:SetJustifyV("TOP")
    nextText:SetWordWrap(true)
    v.current = { box = box, card = box, title = title, step = step, bar = bar, next = nextText, go = go }
    local head = Title(Text(v, "GameFontNormal"), 15)
    head:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -18)
    local sub = Muted(Text(v, "GameFontHighlightSmall", 12))
    sub:SetPoint("BOTTOMLEFT", head, "BOTTOMRIGHT", 10, 1)
    sub:SetText(L["One click starts it. The tracker switches over."])
    v.head, v.sub = head, sub
    v.picks = {}
    for i = 1, 4 do
        local r = GuideRow(v, true)
        r:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8 - (i - 1) * ROW_H)
        r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
        v.picks[i] = r
    end
    v.none = Muted(Text(v, "GameFontHighlightSmall", 13))
    v.none:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 8, -12)
    v.none:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.none:SetWordWrap(true)
    v.none:SetText(L["Nothing in your guides fits your level right now. Pick a kind on the left to see them all."])
    parts.home = v
    parts.current = v.current
end

-- A kind's guides, or what a search found.
local function BuildList(main)
    local v = View(main)
    v.head = Title(Text(v, "GameFontNormal"), 16)
    v.head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    v.all = Pill(v, 130, 26, L["Show all levels"])
    v.all:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -12)
    v.all:SetScript("OnClick", function()
        D.showAll = not D.showAll
        D.offset = 0
        D:RefreshList()
    end)
    v.rows, v.groups = {}, {}
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 13))
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -LIST_TOP - 8)
    v.empty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.empty:SetWordWrap(true)
    v:EnableMouseWheel(true)
    v:SetScript("OnMouseWheel", function(_, delta) D:Scroll(-(delta or 0)) end)
    parts.list = v
end

local function ListRow(v, i)
    if not v.rows[i] then v.rows[i] = GuideRow(v, false) end
    return v.rows[i]
end
local function GroupHead(v, i)
    if not v.groups[i] then
        local fs = Muted(Text(v, "GameFontHighlightSmall", 12))
        v.groups[i] = fs
    end
    return v.groups[i]
end

-- Your characters: a row each (level, guide and step, what's next for
-- them); a click on another character's row shows its picks under it.
local CHAR_H, PICK_H = 44, 18
local function CharRow(v, i)
    if v.rows[i] then return v.rows[i] end
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(CHAR_H)
    RowChrome(r)
    r.name = Title(Text(r, "GameFontNormal"), 13)
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -7)
    r.name:SetWidth(150)
    r.name:SetWordWrap(false)
    r.level = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.level:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
    r.guide = Bright(Text(r, "GameFontHighlightSmall", 13))
    r.guide:SetPoint("TOPLEFT", r, "TOPLEFT", 170, -7)
    r.guide:SetWidth(220)
    r.guide:SetWordWrap(false)
    r.step = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.step:SetPoint("TOPLEFT", r.guide, "BOTTOMLEFT", 0, -3)
    r.chevron = r:CreateTexture(nil, "ARTWORK")
    r.chevron:SetSize(14, 14)
    r.chevron:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.chevron:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    r.chevron:SetVertexColor(0.66, 0.52, 0.17)
    r.nextHead = Muted(Text(r, "GameFontHighlightSmall", 11))
    r.nextHead:SetPoint("TOPLEFT", r, "TOPLEFT", 410, -7)
    r.nextHead:SetPoint("RIGHT", r.chevron, "LEFT", -8, 0)
    r.next = Bright(Text(r, "GameFontHighlightSmall", 13))
    r.next:SetPoint("TOPLEFT", r.nextHead, "BOTTOMLEFT", 0, -3)
    r.next:SetPoint("RIGHT", r.chevron, "LEFT", -8, 0)
    r.next:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
        if not self.data then return end
        if self.data.me then D:SetView("foryou"); return end
        D.openChar = (D.openChar ~= self.data.key) and self.data.key or nil
        D:RefreshCharacters()
    end)
    Tip(r, function(self)
        local c = self.data
        if not c then return nil end
        if c.me then return c.name, L["That's you. Click for your picks."] end
        return c.name, D.openChar == c.key and L["Click to hide their picks."] or L["Click to see their picks."]
    end)
    v.rows[i] = r
    return r
end
local function PickLine(v, i)
    if v.lines[i] then return v.lines[i] end
    local fs = Text(v, "GameFontHighlightSmall", 12)
    fs:SetWordWrap(false)
    v.lines[i] = fs
    return fs
end

local function BuildCharacters(main)
    local v = View(main)
    local head = Title(Text(v, "GameFontNormal"), 16)
    head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    head:SetText(L["Your characters"])
    v.rows, v.lines = {}, {}
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 13))
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -LIST_TOP - 8)
    v.empty:SetText(L["Log in on a character to see it here."])
    v:EnableMouseWheel(true)
    v:SetScript("OnMouseWheel", function(_, delta)
        D.charOffset = math.max(0, (D.charOffset or 0) - (delta or 0))
        D:RefreshCharacters()
    end)
    parts.characters = v
end

-- Get more guides: the packs you don't have, what each adds, and where to get them.
local function BuildGetMore(main)
    local v = View(main)
    v.head = Title(Text(v, "GameFontNormal"), 16)
    v.head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    v.head:SetText(L["Get more guides"])
    v.how = Muted(Text(v, "GameFontHighlightSmall", 12))
    v.how:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -LIST_TOP + 4)
    v.how:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.how:SetWordWrap(true)
    v.hidden = Muted(Text(v, "GameFontHighlightSmall", 12))
    v.hidden:SetPoint("BOTTOMLEFT", v, "BOTTOMLEFT", PAD, 34)
    v.hidden:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.hidden:SetWordWrap(true)
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 13))
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -LIST_TOP - 36)
    v.empty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.empty:SetWordWrap(true)
    v.empty:SetText(L["You have every guide pack."])
    v.rows = {}
    parts.getmore = v
end

local GETMORE_ROWS, GETMORE_H = 9, 42
local function PackRow(v, i)
    if v.rows[i] then return v.rows[i] end
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(GETMORE_H)
    r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -LIST_TOP - 28 - (i - 1) * GETMORE_H)
    r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    RowChrome(r)
    r.title = Bright(Text(r, "GameFontHighlight", 14))
    r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -6)
    r.blurb = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.blurb:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.blurb:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.blurb:SetWordWrap(false)
    Tip(r, function(self)
        local p = self.pack
        if not p then return nil end
        local lines = {}
        for i2, t in ipairs(p.titles) do
            if i2 > 12 then lines[#lines + 1] = { text = "...", color = "muted" }; break end
            lines[#lines + 1] = { text = t }
        end
        return p.name, lines
    end, "ANCHOR_RIGHT")
    v.rows[i] = r
    return r
end

-- Settings: a row per section, one click opens it.
local function BuildSettings(main)
    local v = View(main)
    local head = Title(Text(v, "GameFontNormal"), 16)
    head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    head:SetText(L["Settings"])
    local all = Pill(v, 120, 26, L["All settings"])
    all:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -12)
    all:SetScript("OnClick", function() D:Hide(); Engine.OpenSettings() end)
    v.all = all
    v.rows = {}
    v.cards = v.rows -- older name
    parts.settings = v
end

local function SettingsRow(v, i)
    if v.rows[i] then return v.rows[i] end
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(44)
    r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -LIST_TOP - (i - 1) * 44)
    r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    RowChrome(r)
    r.chevron = r:CreateTexture(nil, "ARTWORK")
    r.chevron:SetSize(14, 14)
    r.chevron:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.chevron:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    r.chevron:SetVertexColor(0.66, 0.52, 0.17)
    r.title = Bright(Text(r, "GameFontHighlight", 14))
    r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -7)
    r.blurb = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.blurb:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.blurb:SetPoint("RIGHT", r.chevron, "LEFT", -10, 0)
    r.blurb:SetWordWrap(false)
    r:SetScript("OnClick", function(self) if self.def then self.def.click() end end)
    v.rows[i] = r
    return r
end

local function Build()
    if frame then return frame end
    parts = {}
    frame = CreateFrame("Frame", "AetherGuideDashboard", UIParent)
    frame:SetSize(D.WIDTH, D.HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    local saved = DB().panels and DB().panels.dashboard
    if type(saved) == "table" and saved[1] then
        frame:SetPoint(saved[1], UIParent, saved[2] or saved[1], tonumber(saved[3]) or 0, tonumber(saved[4]) or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "AetherGuideDashboard") end
    BuildPill()
    -- One glass panel under the pill: the rail and the main area.
    local panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(PILL_H + GAP))
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    Engine.ApplyGlassStyle(panel, 0.92)
    Engine.RoundGlass(panel, 16)
    parts.panel = panel
    BuildRail(panel)
    local main = CreateFrame("Frame", nil, panel)
    main:SetPoint("TOPLEFT", panel, "TOPLEFT", D.RAIL + 1, 0)
    main:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
    parts.main = main
    BuildHome(main)
    BuildList(main)
    BuildCharacters(main)
    BuildGetMore(main)
    BuildSettings(main)
    -- A line at the bottom for what a click couldn't do (a pack guide, say).
    local note = Muted(Text(main, "GameFontHighlightSmall", 11))
    note:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", PAD, 10)
    note:SetPoint("RIGHT", main, "RIGHT", -PAD, 0)
    note:SetWordWrap(true)
    parts.note = note
    frame:SetScript("OnHide", function()
        if parts.search then parts.search:ClearFocus() end
    end)
    frame:Hide()
    return frame
end

---------------------------------------------------------------------------
-- Filling it in
---------------------------------------------------------------------------
-- What the main area shows: "foryou", a kind, "characters", "settings" or
-- "getmore" (the packs you don't have).
-- A search with text shows what it found, whatever the view.
D.view = "foryou"
local function KnownView(id)
    if id == "characters" or id == "settings" or id == "getmore" then return true end
    for _, def in ipairs(D.KINDS) do if def.id == id then return true end end
    return false
end
function D:View() return self.view or "foryou" end
function D:Kind()
    local v = self:View()
    if v == "characters" or v == "settings" or v == "getmore" then return nil end
    return v
end
function D:Searching() return (self.query or ""):match("%S") ~= nil end

function D:Entries()
    self.entries = self.entries or D.Collect()
    return self.entries
end

-- Changes the view; the search box empties.
function D:SetView(id)
    if not KnownView(id) then id = "foryou" end
    self.view = id
    self.showAll = false
    self.offset, self.charOffset = 0, 0
    if id ~= "characters" then self.openChar = nil end
    if parts and parts.note then parts.note:SetText("") end
    if parts and parts.search and (parts.search:GetText() or "") ~= "" then
        parts.search:SetText("") -- calls SetQuery("") and refreshes
        self.query = ""
    end
    self.query = ""
    self.hits = nil
    self:RefreshMain()
end

-- Characters and Settings: a click opens it, a second goes back home.
function D:ToggleView(id)
    if self:View() == id and not self:Searching() then self:SetView("foryou") else self:SetView(id) end
end

-- Titles, blurbs and kinds match at once; steps (quests, zones) a moment
-- after typing stops, since that looks through every loaded guide.
function D:SetQuery(q)
    q = q or ""
    if q == (self.query or "") then return end
    self.query = q
    self.offset = 0
    self.hits = nil
    if parts and parts.note then parts.note:SetText("") end
    self:RefreshMain()
    if #q < 3 then return end
    local function Look()
        if self.query ~= q then return end
        self.hits = D.StepHits(q)
        self:RefreshMain()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.3, Look) else Look() end
end

function D:Scroll(rows)
    self.offset = math.max(0, (self.offset or 0) + (rows or 0))
    self:RefreshList()
end

-- The guides a list shows now, in order (for tests too): the search's, or
-- the kind's (at your level, then the rest when Show all levels is on).
function D:Shown()
    local entries = self:Entries()
    if self:Searching() then return D.Search(entries, self.query, self.hits) end
    local kind = self:Kind()
    if not kind or kind == "foryou" then
        local out = {}
        for _, p in ipairs(D.Picks(entries)) do out[#out + 1] = p.entry end
        return out
    end
    local near, rest = D.Groups(entries, kind)
    local out = {}
    for _, e in ipairs(near) do out[#out + 1] = e end
    if self.showAll then for _, e in ipairs(rest) do out[#out + 1] = e end end
    return out
end

-- The list's lines: group headings, rows and an empty note.
function D:Lines()
    local lines = {}
    local entries = self:Entries()
    if self:Searching() then
        local found = D.Search(entries, self.query, self.hits)
        lines[#lines + 1] = { group = (L["%d found"]):format(#found) }
        for _, e in ipairs(found) do lines[#lines + 1] = { entry = e } end
        if #found == 0 then lines = { { empty = L["No guide matches that. Try a zone or quest name."] } } end
        return lines
    end
    local near, rest = D.Groups(entries, self:Kind())
    if #near > 0 then
        lines[#lines + 1] = { group = L["At your level"] }
        for _, e in ipairs(near) do lines[#lines + 1] = { entry = e } end
    end
    if self.showAll and #rest > 0 then
        lines[#lines + 1] = { group = L["Other levels and finished"] }
        for _, e in ipairs(rest) do lines[#lines + 1] = { entry = e, dim = true } end
    end
    if #lines == 0 then
        lines[1] = { empty = (#rest > 0) and L["Nothing at your level here. Show all levels to see the rest."]
            or L["No guides of this kind in your packs yet."] }
    end
    return lines
end

function D:RefreshPill()
    if not parts then return end
    parts.who:SetText(D.WhoLine())
    local v = self:Searching() and "" or self:View()
    for _, b in ipairs({ { parts.charactersButton, "characters" }, { parts.settingsButton, "settings" } }) do
        if v == b[2] then
            b[1]:SetBackdropColor(0.23, 0.165, 0.05, 1)
            b[1]:SetBackdropBorderColor(0.91, 0.73, 0.14, 1)
            b[1].on = true
        else
            Engine.ApplyGlassStyle(b[1], 0.52)
            b[1].on = nil
        end
    end
end

function D:RefreshRail()
    if not parts then return end
    local entries = self:Entries()
    local counts = D.Counts(entries)
    local current = (not self:Searching()) and self:View() or nil
    local rail, slot = parts.rail, 0
    local function Place(b, on)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", rail, "TOPLEFT", 8, -12 - slot * 32)
        b:SetPoint("RIGHT", rail, "RIGHT", -8, 0)
        slot = slot + 1
        b.selected = on
        if on then b.bg:Show(); b.bar:Show() else b.bg:Hide(); b.bar:Hide() end
        if on then
            Gold(b.label); b.count:SetTextColor(0.91, 0.73, 0.14)
        else
            b.label:SetTextColor(0.91, 0.89, 0.82); b.count:SetTextColor(FAINT[1], FAINT[2], FAINT[3])
        end
        b:Show()
    end
    -- Kinds you have no guides for are hidden (the one you're looking at stays).
    for _, b in ipairs(rail.kinds) do
        local n = counts[b.kindId]
        b.count:SetText(n and tostring(n) or "")
        local on = b.kindId == current
        b.hidden = (n == 0 and not on) or nil
        if b.hidden then b.selected = false; b:Hide() else Place(b, on) end
    end
    rail.more.wanted = D.WantsMore(entries, counts)
    if rail.more.wanted or current == "getmore" then Place(rail.more, current == "getmore") else rail.more:Hide() end
    for _, r in ipairs(parts.rail.quick) do r.switch:SetOn(r.def.get()) end
end
D.RefreshLeft = D.RefreshRail -- older name

function D:RefreshHome()
    local v = parts.home
    local c, cur = v.current, D.Current()
    if cur then
        c.title:SetText(cur.title)
        c.step:SetText(cur.step)
        c.next:SetText(cur.next or "")
        c.bar:SetPercent(cur.pct, (D.WIDTH - D.RAIL - 2 * PAD) - 28 - 134)
        c.go:Show()
    else
        c.title:SetText(L["No guide yet"])
        c.step:SetText("")
        c.next:SetText(L["Pick one below, or a kind on the left."])
        c.bar:SetPercent(0)
        c.go:Hide()
    end
    local level = PlayerLevel()
    v.head:SetText((L["Good picks for level %d"]):format(level))
    local picks = D.Picks(self:Entries(), level)
    self.picks = picks
    for i, r in ipairs(v.picks) do
        local p = picks[i]
        if p then
            FillRow(r, p.entry, p.why)
            r.why = p.why
            r:Show()
        else
            r.entry, r.btn.entry = nil, nil
            r:Hide()
        end
    end
    if #picks == 0 then v.none:Show() else v.none:Hide() end
end

function D:RefreshList()
    if not (parts and parts.list) then return end
    local v = parts.list
    local searching = self:Searching()
    if searching then
        v.head:SetText(L["Search"])
        v.all:Hide()
    else
        local label = ""
        for _, def in ipairs(D.KINDS) do if def.id == self:Kind() then label = def.label end end
        v.head:SetText(label)
        v.all:SetText(self.showAll and L["Only my level"] or L["Show all levels"])
        v.all:Show()
    end
    local lines = self:Lines()
    self.lines = lines
    -- Scrolled a line at a time; the last offset still fills the area.
    local area = D.HEIGHT - PILL_H - GAP - LIST_TOP - 30
    local function H(l) return l.group and GROUP_H or (l.empty and 40 or ROW_H) end
    local maxOffset, used = 0, 0
    for i = #lines, 1, -1 do
        used = used + H(lines[i])
        if used > area then maxOffset = i; break end
    end
    self.offset = math.max(0, math.min(self.offset or 0, maxOffset))
    local y, nr, ng = -LIST_TOP, 0, 0
    local firstRow, lastRow, totalRows, rowNo = nil, nil, 0, 0
    for _, l in ipairs(lines) do if l.entry then totalRows = totalRows + 1 end end
    v.empty:Hide()
    local full = false
    for i, l in ipairs(lines) do
        if l.entry then rowNo = rowNo + 1 end
        if i > self.offset and not full and (-y - LIST_TOP) + H(l) > area then full = true end
        if i > self.offset and not full then
            if l.group then
                ng = ng + 1
                local g = GroupHead(v, ng)
                g:ClearAllPoints()
                g:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, y - 8)
                g:SetText(l.group)
                g:Show()
            elseif l.empty then
                v.empty:SetText(l.empty)
                v.empty:Show()
            else
                nr = nr + 1
                local r = ListRow(v, nr)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, y)
                r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
                FillRow(r, l.entry)
                r.dim = l.dim and true or nil
                r:SetAlpha(l.dim and 0.6 or 1)
                r:Show()
                firstRow = firstRow or rowNo
                lastRow = rowNo
            end
            y = y - H(l)
        end
    end
    for i = nr + 1, #v.rows do v.rows[i].entry, v.rows[i].btn.entry = nil, nil; v.rows[i]:Hide() end
    for i = ng + 1, #v.groups do v.groups[i]:Hide() end
    v.visibleRows = nr
    if parts.note and not (parts.note:GetText() or ""):find(D.PACK_SITE, 1, true) then
        if firstRow and (firstRow > 1 or lastRow < totalRows) then
            parts.note:SetText((L["%d-%d of %d guides. Scroll for more."]):format(firstRow, lastRow, totalRows))
        else
            parts.note:SetText("")
        end
    end
end
D.RefreshGuides = D.RefreshList -- older name

function D:RefreshCharacters()
    if not (parts and parts.characters) then return end
    local v = parts.characters
    local rows = D.CharacterRows()
    self.charRows = rows
    self.charOffset = math.max(0, math.min(self.charOffset or 0, #rows - 1))
    -- Rows from the scroll offset down, an open one with its picks under it,
    -- until the area is full.
    local area = D.HEIGHT - PILL_H - GAP - LIST_TOP - 30
    local y, nr, nl = -LIST_TOP, 0, 0
    for i = self.charOffset + 1, #rows do
        local c = rows[i]
        if -y - LIST_TOP + CHAR_H > area then break end
        nr = nr + 1
        local r = CharRow(v, nr)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, y)
        r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
        r.data = c
        r.name:SetText(c.name)
        r.level:SetText(c.level)
        r.guide:SetText(c.guide)
        r.step:SetText(c.step)
        r.nextHead:SetText(c.me and L["Next for you"] or L["Next for them"])
        r.next:SetText(c.next)
        r.me = c.me
        r.open = (not c.me and self.openChar == c.key) or nil
        if c.me then Gold(r.guide) else Bright(r.guide) end
        if c.me then r.chevron:Hide() else r.chevron:Show() end
        r:Show()
        y = y - CHAR_H
        if r.open then
            local function Line(text, color)
                if -y - LIST_TOP + PICK_H > area then return end
                nl = nl + 1
                local fs = PickLine(v, nl)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 24, y - 3)
                fs:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
                fs:SetText(text)
                if color == "gold" then Gold(fs) elseif color == "muted" then Muted(fs) else Bright(fs) end
                fs:Show()
                y = y - PICK_H
            end
            Line((L["Picks for %s. Log in on that character to start one."]):format(tostring(c.name)), "muted")
            for _, p in ipairs(c.picks or {}) do
                Line(("%s  (%s)  ·  %s"):format(p.entry.title, D.LevelText(p.entry), p.why))
            end
            if #(c.picks or {}) == 0 then Line(L["Nothing in your guides fits their level right now."], "muted") end
            y = y - 6
        end
    end
    for i = nr + 1, #v.rows do v.rows[i].data = nil; v.rows[i].open = nil; v.rows[i]:Hide() end
    for i = nl + 1, #v.lines do v.lines[i]:Hide() end
    v.visibleRows, v.visibleLines = nr, nl
    if #rows == 0 then v.empty:Show() else v.empty:Hide() end
end

-- Get more guides: one row per pack you don't have.
function D:RefreshGetMore()
    if not (parts and parts.getmore) then return end
    local v = parts.getmore
    local entries = self:Entries()
    local packs = D.MissingPacks(entries)
    v.how:SetText((L["Get guide packs at %s; once a pack is installed, its guides show here like the others."]):format(D.PACK_SITE))
    for i = 1, math.max(#packs, #v.rows) do
        local p = packs[i]
        if p and i <= GETMORE_ROWS then
            local r = PackRow(v, i)
            r.pack = p
            r.title:SetText(p.name)
            r.blurb:SetText(p.blurb)
            r:Show()
        elseif v.rows[i] then
            v.rows[i].pack = nil
            v.rows[i]:Hide()
        end
    end
    if #packs == 0 then v.empty:Show() else v.empty:Hide() end
    local hidden = {}
    for _, k in ipairs(D.HiddenKinds(D.Counts(entries))) do hidden[#hidden + 1] = k.label end
    v.hidden:SetText(#hidden > 0 and (L["Hidden on the left until you have a guide for them: %s."]):format(table.concat(hidden, ", ")) or "")
end

function D:RefreshSettings()
    if not (parts and parts.settings) then return end
    local v = parts.settings
    local cards = D.SettingsCards()
    for i, def in ipairs(cards) do
        local r = SettingsRow(v, i)
        r.def = def
        r.title:SetText(def.title)
        r.blurb:SetText(def.blurb)
        r:Show()
    end
    for i = #cards + 1, #v.rows do v.rows[i]:Hide() end
end

-- Shows the right view and fills it.
function D:RefreshMain()
    if not parts then return end
    local view = self:Searching() and "list" or self:View()
    if view ~= "foryou" and view ~= "characters" and view ~= "settings" and view ~= "getmore" then view = "list" end
    parts.home:SetShown(view == "foryou")
    parts.list:SetShown(view == "list")
    parts.characters:SetShown(view == "characters")
    parts.getmore:SetShown(view == "getmore")
    parts.settings:SetShown(view == "settings")
    if view == "foryou" then self:RefreshHome()
    elseif view == "list" then self:RefreshList()
    elseif view == "characters" then self:RefreshCharacters()
    elseif view == "getmore" then self:RefreshGetMore()
    else self:RefreshSettings() end
    if view ~= "list" and parts.note and not (parts.note:GetText() or ""):find(D.PACK_SITE, 1, true) then
        parts.note:SetText("")
    end
    self:RefreshPill()
    self:RefreshRail()
end

function D:Refresh()
    if not (frame and frame:IsShown()) then return end
    self:RefreshMain()
end

function D:IsShown() return frame ~= nil and frame:IsShown() end

-- Opens on For you, with an empty search.
function D:Show()
    Build()
    self.entries = nil -- packs may have loaded since
    D.previewCache, D.altPicks = {}, {}
    frame:Show()
    self:SetView("foryou")
    return true
end

function D:Hide()
    if frame then frame:Hide() end
end

function D:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
    return true
end

D.Frame = function() return frame end
D.Parts = function() return parts end

---------------------------------------------------------------------------
-- The gear, /ag dashboard, and keeping it current
---------------------------------------------------------------------------
-- UI.lua's gear asks this first: true when the dashboard took the click.
function Engine.OnGearClick()
    if Engine:GetSetting("gearOpensSettings") == true then return false end
    D:Toggle()
    return true
end
-- The gear's tooltip: what a click opens.
function Engine.GearTooltip()
    if Engine:GetSetting("gearOpensSettings") == true then
        return L["Settings"], L["Look, map and arrow, quests, gear, party and more."]
    end
    return L["Dashboard"], L["Your guides, characters and settings."]
end

Engine:RegisterSlash("dashboard", function()
    D:Toggle()
end, L["the dashboard: what you're on, every guide, your characters and settings"])

Engine:RegisterCallback("STEP_CHANGED", function()
    D.previewCache = {}
    if D:IsShown() then D:Refresh() end
end)
Engine:RegisterCallback("SETTING_CHANGED", function() if D:IsShown() then D:RefreshRail() end end)
Engine:RegisterCallback("GUIDE_REGISTERED", function() D.entries = nil; D.previewCache, D.altPicks = {}, {} end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() if D:IsShown() then D:Refresh() end end)
