-- AetherGuide/Dashboard.lua
-- The dashboard (4.1, v3): the tracker's gear opens one glass window. A pill
-- across the top: the mark, who you are with a thin bar of your way to 60
-- (and the time to 60 at your pace), a search through every guide, quest and
-- NPC (Enter starts the top result), Characters (with how many), Settings
-- and close. Under it one panel in three columns: the kinds of guide down the
-- left, the main area, and "Right now" down the right (rest, bags, gear,
-- gold this session, Hearthstone, a few quick switches and what's new since
-- you last played). On a narrow screen the right column folds away behind a
-- "Right now" button in the pill.
--
-- "For you" opens first: the guide you're on with its next three steps and
-- Carry on, then picks for this session (30 min, 1 hour or 2 hours+, saved
-- per character), each with its reason; 1-4 start them, and a pick can be
-- hidden for today. Under them your starred guides and the last ones you
-- used. A kind lists its guides as rows (star any of them); hovering a row
-- previews the guide. Search finds a quest you have and goes straight to
-- the step that covers it (4.5). Your build sits at the top of For you
-- (4.5): your spec and its next talent, or your class's specs to pick from in
-- one click. Settings has a box to find a setting. /ag dashboard
-- opens it too.
--
-- 5.0: every setting lives in the Settings view (DashboardSettings.lua);
-- the old settings window is gone, and /ag settings, the minimap menu and
-- the gear (with "Gear button opens settings" on) open the view. The top of
-- For you shows what you're doing right now (#101: a dungeon's plan, the
-- path at 60, your guide and its progress) and the home's panels can be
-- turned off and put in another order (#106, DashboardPanels.lua).
-- Get more guides lists the packs you don't have; a click on one lists every
-- guide in it (4.5).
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

D.WIDTH, D.HEIGHT = 960, 688
D.RAIL, D.RIGHT = 176, 250        -- the kinds on the left, Right now on the right
D.NARROW = 900                    -- narrower than this, Right now folds away
D.MIN_WIDTH = 720
-- Every guide pack is free and comes in the AetherGuide download (10.1).
D.PACK_SITE = "CurseForge"

local function DB() return AetherGuideDB or {} end
local function CharDB() return AetherGuideCharDB or {} end
local function Plain(v) return Engine.Plain(v) end

Engine:RegisterSetting({
    key = "gearOpensSettings", section = "display", default = false,
    label = "Gear button opens settings",
    tooltip = "On: the gear on the tracker opens the dashboard on its settings. Off: it opens the dashboard's home. /ag dashboard always opens the home.",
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
    AetherGuide_Campaign_Campaign = L["Complete campaign (12-60)"],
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
            blurb = g.description or g.summary or g.blurb, description = g.description, unloaded = not loaded or nil,
            shortTitle = type(g.shortTitle) == "string" and g.shortTitle or nil,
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

local HasAll, Words, Short = Engine.DashboardText.HasAll, Engine.DashboardText.Words, Engine.DashboardText.Short
local function StepText(g, s, i)
    local note = Engine.GetStepNote and Engine:GetStepNote(s, g, i) or s.note
    if type(note) == "string" and note ~= "" then return note end
    return (Engine.DescribeStep and Engine:DescribeStep(s)) or s.action or ""
end

-- The name a search word sits in, from a step's text: the run of capitalised
-- words around it ("Thundris Windweaver"), when it's two words or more.
function D.NameAround(text, word)
    text, word = tostring(text or ""), tostring(word or ""):lower()
    if word == "" then return nil end
    local words = {}
    for w in text:gmatch("[%w'%-]+") do words[#words + 1] = w end
    for i, w in ipairs(words) do
        if w:lower():find(word, 1, true) and w:match("^%u") then
            local a, b = i, i
            while a > 1 and words[a - 1]:match("^%u") do a = a - 1 end
            while b < #words and words[b + 1]:match("^%u") do b = b + 1 end
            -- A sentence's first word isn't part of a name ("Hand Thundris").
            if a == 1 and a < i then a = a + 1 end
            if b > a then return table.concat(words, " ", a, b) end
            return nil
        end
    end
    return nil
end

local function LowerFirst(text)
    return (tostring(text):gsub("^%u", string.lower))
end

-- Guides with a step that matches the search: the step's text, quest name,
-- NPC, zone or dungeon, for queries of three letters or more.
-- { [guideId] = { idx, line, questId, have } }: the first step that matches
-- in each guide, and a line for its row ("Thundris Windweaver: step 18, hand
-- in Bathran's Hair"). A guide that only matches by title isn't here.
-- A quest you have (in your quest log) wins over other matches in the same
-- guide, and points at the step that covers it: the first step after its
-- pickup (its objectives or its turn-in), so a click goes straight there
-- (have = true). questLog: a set like D.QuestLogIds(), read when left out.
function D.StepHits(query, questLog)
    local hits = {}
    if #(query or "") < 3 then return hits end
    local words = Words(query)
    if #words == 0 then return hits end
    questLog = questLog or D.QuestLogIds()
    local S = Engine.Search
    local questCache,zoneCache={},{}
    local function Quest(id)
        if not id then return nil end
        if questCache[id]==nil then questCache[id]=Engine:QuestTitle(id) or false end
        return questCache[id] or nil
    end
    local function Zone(id)
        if not id or not S or not S.ZoneName then return nil end
        if zoneCache[id]==nil then zoneCache[id]=S.ZoneName(id) or false end
        return zoneCache[id] or nil
    end
    local guides
    if S and S.OrderedGuides then
        local ok, list = pcall(S.OrderedGuides)
        if ok then guides = list end
    end
    if not guides then
        guides = {}
        for _, g in pairs(Engine:GetAllGuides()) do guides[#guides + 1] = g end
    end
    local function Applies(s)
        local ok, applies = pcall(Engine.IsStepApplicable, Engine, s)
        return ok and applies
    end
    local function Number(g, idx)
        local okP, done = pcall(Engine.GetApplicableProgress, Engine, g, idx)
        if okP and tonumber(done) then return done + 1 end
        return idx
    end
    local function Text(g, idx)
        local okText, text = pcall(StepText, g, g.steps[idx], idx)
        return Short(okText and text or "", 80)
    end
    -- The step that covers a quest you have: its first step after the pickup.
    local function Covering(g, from, q)
        for i = from, #g.steps do
            local s = g.steps[i]
            if s.questId == q and s.action ~= "ACCEPT" and Applies(s) then return i end
        end
        return from
    end
    for _, g in ipairs(guides) do
        if type(g.steps) == "table" and not hits[g.id] then
            local first
            for idx, s in ipairs(g.steps) do
                if Applies(s) then
                    local quest = Quest(s.questId)
                    local zone = Zone(s.zoneMapId)
                    local npc = type(s.npcName) == "string" and s.npcName or nil
                    local hay = table.concat({ s.note or "", s.title or "", quest or "", npc or "",
                        zone or "", s.dungeon or "" }, " "):lower()
                    if HasAll(hay, words) then
                        local have = s.questId and questLog[s.questId] and quest and HasAll(quest:lower(), words)
                        if have then
                            local at = Covering(g, idx, s.questId)
                            first = { idx = at, questId = s.questId, have = true,
                                line = (L["%s: in your quest log, step %d, %s"]):format(quest, Number(g, at), LowerFirst(Text(g, at))) }
                            break
                        elseif not first then
                            local label
                            if npc and HasAll(npc:lower(), words) then label = npc
                            elseif quest and HasAll(quest:lower(), words) then label = quest
                            else label = D.NameAround(s.note, words[1]) end
                            local text, n = Text(g, idx), Number(g, idx)
                            local line = label and (L["%s: step %d, %s"]):format(label, n, LowerFirst(text))
                                or (L["Step %d: %s"]):format(n, text)
                            first = { idx = idx, line = line, questId = s.questId }
                            -- Without a quest log there's nothing better to find.
                            if not next(questLog) then break end
                        end
                    end
                end
            end
            hits[g.id] = first
        end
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
    return (L["%s comes with the %s, which is free in the AetherGuide download. Update AetherGuide from %s and its guides show here like the others."])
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

-- What a search looks in for a guide itself: title, blurb and kind.
local function EntryText(e)
    return (tostring(e.title) .. " " .. tostring(e.blurb or "") .. " " .. tostring(e.category or "")
        .. " " .. (e.category and tostring(L[e.category]) or "")):lower()
end

-- Every guide that matches a search: title, blurb and category, or a step
-- (hits from D.StepHits).
function D.Search(entries, query, hits, opts)
    opts = opts or {}
    local words = Words(query)
    local out = {}
    if #words == 0 then return out end
    for _, e in ipairs(entries) do
        if HasAll(EntryText(e), words) or (hits and hits[e.id]) then out[#out + 1] = e end
    end
    SortEntries(out, opts.active or CharDB().activeGuideId, opts.level or PlayerLevel())
    -- A quest you have comes first: Enter goes straight to its step.
    local have, rest = {}, {}
    for _, e in ipairs(out) do
        local h = hits and hits[e.id]
        if type(h) == "table" and h.have and e.owned then have[#have + 1] = e else rest[#rest + 1] = e end
    end
    for _, e in ipairs(rest) do have[#have + 1] = e end
    return have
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

-- A row's button: its text and what it does ("on", "carry", "start", "pack",
-- or "step" for a search hit on a quest you have: it goes to that step).
function D.ButtonFor(e, active, stateOf, hit)
    if not e.owned then return L["In a pack"], "pack" end
    if type(hit) == "table" and hit.have then return L["Go to step"], "step" end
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

-- How long you have to play: the choices over the picks, saved per character.
D.SESSIONS = {
    { id = "30m", label = L["30 min"] },
    { id = "1h", label = L["1 hour"] },
    { id = "2h", label = L["2 hours+"] },
}
D.SHORT_STEPS = 40 -- a guide with this many steps or fewer is a short one

-- What a pick could gain you and how long it takes ("+1.1 levels", "55
-- min"). A route time model can set D.PickEstimate = function(entry,
-- session) return gain, time end, and the picks show what it returns.
-- GuideTime.lua (4.5) sets the time from real numbers; empty, the row shows
-- nothing there.
D.PickEstimate = nil

-- How big a guide is: its steps when loaded, otherwise its levels.
local function Size(e)
    if e.guide and type(e.guide.steps) == "table" then return #e.guide.steps end
    if e.minLevel and e.maxLevel then return (e.maxLevel - e.minLevel + 1) * 20 end
    return 999
end

-- The For you picks: up to four guides you have that suit your level, each
-- { entry, why, mark, gain, time } (gain and time only when D.PickEstimate
-- gives them). Each says why, from what was counted; the plain reason when
-- there's nothing to count. The order depends on how long you have:
--   1 hour (the default): the next guide in your campaign or starter chain,
--     your class guide when it has quests for you now, a dungeon for your
--     level (most quests in your quest log, then on your route, then the
--     closest fit), then the best other fits.
--   30 min: carrying on with the guide you're on (how many steps are left),
--     your class quests, then guides you've started and short ones; no
--     dungeons.
--   2 hours+: the next guide in your campaign, up to two dungeons, your
--     class guide, then the rest.
-- opts: active (guide id), state (fn like D.StateOf), classNow (fn like
-- D.ClassQuestCount: a number, or true/false), questLog (a set like
-- D.QuestLogIds; read when left out), max (default 4), session ("30m", "1h"
-- or "2h"), hidden (a set of guide ids not to pick), estimate (fn like
-- D.PickEstimate).
function D.Picks(entries, level, opts)
    opts = opts or {}
    level = level or PlayerLevel()
    local active = opts.active
    if active == nil then active = CharDB().activeGuideId end
    local classNow = opts.classNow or D.ClassQuestCount
    local questLog = opts.questLog or D.QuestLogIds()
    local max = opts.max or 4
    local session = opts.session or "1h"
    local hidden = opts.hidden or {}
    local estimate = opts.estimate or D.PickEstimate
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
        if not e or not e.owned or e.id == active or taken[e.id] or hidden[e.id] then return false end
        local _, _, finished = stateOf(e)
        return not finished
    end
    local function Add(e, why)
        if #picks >= max then return end
        taken[e.id] = true
        local p = { entry = e, why = why, mark = D.MarkOf(e) }
        if type(estimate) == "function" then
            local ok, gain, time = pcall(estimate, e, session)
            if ok then
                if type(gain) == "string" and gain ~= "" then p.gain = gain end
                if type(time) == "string" and time ~= "" then p.time = time end
            end
        end
        picks[#picks + 1] = p
    end

    -- Up next after the guide you're on.
    local function NextInChain()
        if not (cur and cur.kind == "leveling") then return end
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

    -- Your class guide, when it has quests for you now.
    local function ClassPick()
        for _, e in ipairs(entries) do
            if Open(e) and e.kind == "class" then
                local n = classNow(e, level)
                if n == true then
                    Add(e, L["Class guide for your level"])
                    return
                elseif type(n) == "number" and n > 0 then
                    Add(e, n == 1 and L["1 class quest you can take now"]
                        or (L["%d class quests you can take now"]):format(n))
                    return
                end
            end
        end
    end

    -- A dungeon for your level: most quests in your log, then on your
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
    local function DungeonPick()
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
    end

    -- The best other fits: ones you've started, then ones made for your
    -- level (short ones first, and no dungeons, when time is short).
    local function Started(e) local _, pct = stateOf(e); return (pct or 0) > 0 end
    local function Rest()
        local rest = {}
        for _, e in ipairs(entries) do
            if Open(e) and D.Fits(e, level) and not (session == "30m" and e.kind == "dungeons") then
                rest[#rest + 1] = e
            end
        end
        table.sort(rest, function(a, b)
            local sa, sb = Started(a), Started(b)
            if sa ~= sb then return sa end
            if session == "30m" then
                local za, zb = Size(a), Size(b)
                if za ~= zb then return za < zb end
            end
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
                local steps = e.guide and type(e.guide.steps) == "table" and #e.guide.steps
                if Started(e) then
                    local _, _, _, step, total = stateOf(e)
                    why = (step and total) and (L["Started: step %d of %d"]):format(step, total) or L["You've started this one"]
                elseif session == "30m" and steps and steps <= D.SHORT_STEPS then
                    why = (L["A short one: %d steps"]):format(steps)
                elseif e.kind == "leveling" then why = L["Leveling at your level"]
                elseif e.kind == "dungeons" then why = DungeonWhy(Counts(e)) end
                Add(e, why)
            end
        end
    end

    if session == "30m" then
        -- Carry on with the guide you're on: how many steps are left.
        if cur and cur.owned and not hidden[cur.id] then
            local _, _, finished, step, total = stateOf(cur)
            if not finished then
                taken[cur.id] = true
                local left = (step and total) and (total - step + 1) or nil
                Add(cur, left and (left == 1 and L["Carry on: 1 step left"] or (L["Carry on: %d steps left"]):format(left))
                    or L["Carry on where you left off"])
            else
                NextInChain()
            end
        else
            NextInChain()
        end
        ClassPick()
        Rest()
    elseif session == "2h" then
        NextInChain()
        DungeonPick()
        DungeonPick()
        ClassPick()
        Rest()
    else
        NextInChain()
        ClassPick()
        DungeonPick()
        Rest()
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

-- Dashboard 2.0 (5.0 #101): what you're doing right now, for the top of
-- the home: { kind, title, step, pct, line, actions = { { id, label, tip, run } } }.
--   "dungeon"  inside a dungeon or raid: its plan, bosses and gear
--   "endgame"  at 60: the next thing on the /ag at60 path
--   "guide"    on a guide: its step and progress; the next guide once done
--   "start"    no guide yet: start the first pick
-- At most D.ACTIONS actions; ones whose feature isn't there are left out.
D.ACTIONS = 3
local function SlashAction(id, word, label, tip, rest)
    local c = Engine.slashCommands and Engine.slashCommands[word]
    if not c then return nil end
    return { id = id, label = label, tip = tip, run = function()
        local ok, err = pcall(c.fn, rest or "", word)
        if not ok then Engine:ReportError("dashboard /ag " .. word, err) end
    end }
end
D.SlashAction = SlashAction

function D.InInstance()
    if not IsInInstance then return nil end
    local inside, kind = IsInInstance()
    inside, kind = Plain(inside), Plain(kind)
    if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
    local name = GetInstanceInfo and Plain((GetInstanceInfo()))
    return { kind = kind, name = type(name) == "string" and name ~= "" and name or nil }
end

-- The goal furthest behind (Goals.lua) as one line, or nil.
function D.GoalLine()
    local G = Engine.Goals
    if not (G and G.Plan) then return nil end
    local ok, plan = pcall(G.Plan, G)
    local top = ok and type(plan) == "table" and plan[1]
    if not (top and top.next) then return nil end
    return (L["Goal: %s, %d%%. %s"]):format(tostring(G.Name(top.goal)), math.floor((top.share or 0) * 100), top.next)
end

function D.Activity(level, place)
    level = tonumber(level) or PlayerLevel()
    if place == nil then place = D.InInstance() end
    local cur = D.Current()
    local a = { actions = {} }
    local function Add(act) if act and #a.actions < D.ACTIONS then a.actions[#a.actions + 1] = act end end
    if cur then a.step, a.pct = cur.step, cur.pct end
    if place then
        a.kind = "dungeon"
        a.title = place.name and (L["In %s"]):format(place.name) or (place.kind == "raid" and L["In a raid"] or L["In a dungeon"])
        a.line = cur and (L["Guide: %s"]):format(cur.title) or L["Its quests, the way through and the gear it has for you."]
        Add(SlashAction("plan", "dungeonplan", L["Dungeon plan"], L["Quests to take, the way through and its bosses, and gear for you, in chat."]))
        Add(SlashAction("bosses", "bosses", L["Bosses"], L["The way through and each boss, in chat."]))
        Add(SlashAction("gear", "dungeongear", L["Gear here"], L["What this dungeon drops for you, in chat."]))
        return a
    end
    if level >= 60 then
        a.kind = "endgame"
        a.title = cur and cur.title or L["Level 60"]
        local EP = Engine.EndgamePlan
        if EP and EP.Path then
            local ok, path, n = pcall(EP.Path, EP)
            if ok and type(path) == "table" and n and path[n] then a.line = (L["Next at 60: %s"]):format(path[n].text) end
        end
        a.line = a.line or D.GoalLine() or L["Your path at 60 is done. /ag ready checks your raid gear."]
        Add(SlashAction("at60", "at60", L["Path at 60"], L["What to do at 60, in order, with what's done."]))
        Add(SlashAction("ready", "ready", L["Raid ready"], L["What's left to fix before you raid."]))
        Add(SlashAction("preraid", "preraid", L["Pre-raid gear"], L["The best gear you can get before raids, and where."]))
        return a
    end
    if cur then
        a.kind = "guide"
        a.title = cur.title
        local _, _, guide = Engine:GetActiveStep()
        local nextGuide = guide and guide.nextGuideId and Engine:GetGuide(guide.nextGuideId)
        if cur.pct >= 100 and nextGuide then
            a.line = (L["Next guide: %s"]):format(tostring(nextGuide.title or nextGuide.id))
            Add({ id = "nextguide", label = L["Start the next guide"], tip = tostring(nextGuide.title or nextGuide.id),
                run = function() if Engine:SelectGuide(nextGuide.id) then D:Hide() end end })
        else
            a.line = D.GoalLine() or cur.pace
        end
        Add(SlashAction("goals", "goals", L["Goals"], L["Your goals, the one furthest behind first, in chat."]))
        Add(SlashAction("timeline", "timeline", L["Timeline"], L["What you've finished, what you're on and what's next, in chat."]))
        Add(SlashAction("me", "me", L["Your character"], L["Your level, gear, talents, training and professions, in chat."]))
        return a
    end
    a.kind = "start"
    a.title = L["No guide yet"]
    a.line = L["Start with the first pick below, or pick a kind on the left."]
    Add({ id = "pick1", label = L["Start the first pick"], tip = L["Starts the first of the picks for this session."],
        run = function() D:StartPick(1) end })
    Add(SlashAction("me", "me", L["Your character"], L["Your level, gear, talents, training and professions, in chat."]))
    return a
end

-- The quick switches (in Right now): existing settings, read and changed the
-- way their own rows in the settings do.
D.QUICK = {
    { label = L["Show the arrow"],
      get = function() return Engine:GetSetting("arrowShown") ~= false end,
      set = function(v) Engine:SetSetting("arrowShown", v) end },
    { label = L["Take and hand in quests"],
      get = function() return DB().autoInteract == true end,
      set = function(v) if AetherGuideDB then AetherGuideDB.autoInteract = v end end },
    -- StepPreview.lua's "Coming up" list under the tracker.
    { label = L["Show Coming up"], key = "stepPreview",
      get = function() return Engine:GetSetting("stepPreview") == true end,
      set = function(v) Engine:SetSetting("stepPreview", v) end },
    -- TrainerVisits.lua: the steps that send you to your class trainer.
    { label = L["Trainer visits"], key = "trainerVisits",
      get = function() return Engine:GetSetting("trainerVisits") == true end,
      set = function(v) Engine:SetSetting("trainerVisits", v) end },
}

-- A line under each settings section's card.
D.SECTION_BLURBS = {
    look = L["Theme, see-through, size and layouts."],
    travel = L["Flights, boats, Hearthstone and Hardcore paths."],
    quests = L["Taking and handing in quests, rewards, smart order."],
    safety = L["Danger warnings, deaths and Hardcore care."],
    gear = L["Upgrade tips, the equip prompt and your bags."],
    professions = L["Gathering, crafting costs and cooldowns."],
    map = L["The arrow, map pins and waypoints."],
    display = L["What the tracker shows, sounds, the minimap button."],
    party = L["Group steps and sharing."],
    other = L["Everything else."],
    commands = L["Every /ag command, ready to run with a click."],
}

-- Every setting the settings list: { label, tip, section, key }
-- (DashboardSettings.lua's rows, every section).
function D.SettingList()
    local out = {}
    local S = Engine.DashboardSettings
    for _, sec in ipairs(S and Engine.SETTING_SECTIONS or {}) do
        for _, r in ipairs(S.Rows(sec.id)) do
            out[#out + 1] = { label = r.label, tip = r.tip and L[r.tip] or nil, key = r.key, section = sec.id }
        end
    end
    return out
end

local function SectionLabel(id)
    for _, sec in ipairs(Engine.SETTING_SECTIONS or {}) do
        if sec.id == id then return L[sec.label] end
    end
    return id
end

-- The Settings view's rows: one per section, Dashboard panels, and your
-- spec when the talent order is there (Engine.TalentOrder). A click on a
-- section shows its settings right here. With a query ("Find a setting"):
-- the sections whose name or line has it, then each setting whose name,
-- line or section has it, with its own switch or buttons on the row.
D.PANELS_SECTION = "panels"
function D.SettingsCards(query)
    local cards = {}
    local words = Words(query)
    local searching = #words > 0
    for _, sec in ipairs(Engine.SETTING_SECTIONS or {}) do
        local id = sec.id
        local title, blurb = L[sec.label], D.SECTION_BLURBS[id] or ""
        if not searching or HasAll((title .. " " .. blurb):lower(), words) then
            cards[#cards + 1] = { title = title, blurb = blurb, section = id,
                click = function() D:OpenSettingsSection(id) end }
        end
    end
    if Engine.DashboardPanels then
        local title, blurb = L["Dashboard panels"], L["Pick which panels the home shows, and their order."]
        if not searching or HasAll((title .. " " .. blurb):lower(), words) then
            cards[#cards + 1] = { title = title, blurb = blurb, section = D.PANELS_SECTION,
                click = function() D:OpenSettingsSection(D.PANELS_SECTION) end }
        end
    end
    local S = Engine.DashboardSettings
    if searching and S then
        for _, r in ipairs(S.Search(query)) do
            local where = SectionLabel(r.section)
            local tip = r.tip and L[r.tip] or nil
            local id = r.section
            cards[#cards + 1] = { title = r.label, blurb = (L["In %s"]):format(where) .. (tip and ("  ·  " .. tip) or ""),
                section = id, setting = r.key or r.label, row = r,
                click = function() D:OpenSettingsSection(id) end }
        end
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
        local title = L["Your spec"]
        if not searching or HasAll((title .. " " .. blurb):lower(), words) then
            -- The spec picker (SpecPicker.lua) over the dashboard; the
            -- talent window when there's no picker.
            cards[#cards + 1] = { title = title, blurb = blurb, spec = true,
                click = function()
                    local SP = Engine.SpecPicker
                    if SP and SP:Open() then return end
                    D:Hide(); if open then pcall(open, TO) end
                end }
        end
    end
    return cards
end

-- The Your build card at the top of For you (4.5): what it shows, or nil.
--   { state = "chosen", name, next, class }  your spec and its next talent
--   { state = "pick", rows }                 no spec yet: the class's specs
--   { state = "pack", text }                 no builds: the pack adds them
-- Shown once a spec is picked, or from level 8 (talents start at 10).
D.BUILD_LEVEL = 8
function D.BuildCard(level)
    local TO = Engine.TalentOrder
    if not (TO and TO.Builds) then return nil end
    level = tonumber(level) or 1
    local builds = TO:Builds()
    local chosen = builds and TO.Chosen and TO:Chosen(true)
    if chosen then
        local u = TO:Upcoming(1, true)[1]
        local nextText = u and (L["next talent: %s (rank %d)"]):format(u.name, u.rank) or L["your build is complete."]
        -- The class guide's advice for this build, then the class's (ClassAdvice.lua).
        local CA = Engine.ClassAdvice
        local advice = CA and CA:Text(chosen.id, CA.CARD_LINES) or nil
        return { state = "chosen", name = chosen.name or chosen.id, id = chosen.id, next = nextText, class = PlayerClass(), advice = advice }
    end
    if level < D.BUILD_LEVEL then return nil end
    if not builds or #builds == 0 then
        return { state = "pack", text = D.PackNote({ title = L["Each spec's talent build"], addon = "AetherGuide_DungeonsAndClasses" }) }
    end
    local SP = Engine.SpecPicker
    local rows = SP and SP:Rows(true)
    if not rows then
        rows = {}
        for _, b in ipairs(builds) do rows[#rows + 1] = { id = b.id, name = b.name or b.id, desc = b.desc, role = TO.RoleText and TO.RoleText(b) } end
    end
    return { state = "pick", rows = rows }
end

-- Pick a spec from the card: one click (nothing picked yet, so nothing to
-- confirm). The talent window marks from it.
function D:PickSpec(id)
    local TO = Engine.TalentOrder
    if not (TO and TO:SetSpec(id)) then return false end
    return true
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
        local GE = Engine.GuideEngine
        local conf = GE and GE.ConfidenceText and GE:ConfidenceText(g)
        if conf then Add(conf, "muted") end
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
    AetherGuide.BoundedSet(D.previewCache, e.id, p, 128)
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

-- Every guide in a pack you don't have, from the catalogs (4.5): the ones for
-- this character (forYou) and the ones for other classes or the other faction,
-- each an entry like D.Collect's (owned = false), sorted: yours first, then by
-- level and title. who = { faction, class }; you when left out.
function D.PackContents(addon, who)
    local out, seen = {}, {}
    if not addon then return out end
    local faction, class
    if who then faction, class = who.faction, type(who.class) == "string" and who.class:upper() or nil
    else faction, class = PlayerFaction(), PlayerClass() end
    local experimental = Engine:GetSetting("experimentalRoutes")
    for _, catalog in ipairs({ Engine.AdaptiveCatalog or {}, Engine.GuideCatalog or {} }) do
        for _, g in pairs(catalog) do
            if g.addon == addon and type(g.title) == "string" and not seen[g.id] and not (g.experimental and not experimental) then
                seen[g.id] = true
                local kind = D.KindOf(g)
                local f = g.faction or "Both"
                local gc = kind == "class" and D.ClassOf(g)
                local mine = not (faction and f ~= "Both" and f ~= faction) and not (gc and class and gc ~= class)
                out[#out + 1] = { id = g.id, title = g.title, category = g.category, kind = kind,
                    minLevel = tonumber(g.minLevel), maxLevel = tonumber(g.maxLevel), faction = f, class = gc or nil,
                    blurb = g.description or g.summary or g.blurb, description = g.description, unloaded = true, owned = false, addon = addon,
                    shortTitle = type(g.shortTitle) == "string" and g.shortTitle or nil,
                    forYou = mine }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.forYou ~= b.forYou then return a.forYou end
        local la, lb = a.minLevel or 0, b.minLevel or 0
        if la ~= lb then return la < lb end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    return out
end

-- A pack guide's line in that list: its kind, and who it's for when not you.
function D.PackLine(e)
    local line = e.category and tostring(L[e.category]) or ""
    if not e.forYou then
        local who
        if e.class then
            local names = LOCALIZED_CLASS_NAMES_MALE
            who = (type(names) == "table" and names[e.class]) or (e.class:sub(1, 1) .. e.class:sub(2):lower())
        elseif e.faction and e.faction ~= "Both" then
            who = e.faction == "Horde" and L["Horde"] or L["Alliance"]
        end
        line = line .. "  ·  " .. (who and (L["For %s"]):format(who) or L["Not for this character"])
    end
    return line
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

-- "Level 23 Night Elf Hunter"
function D.WhoLine()
    local race = UnitRace and Plain((UnitRace("player"))) or nil
    local class = UnitClass and Plain((UnitClass("player"))) or nil
    local what = table.concat({ type(race) == "string" and race or "", type(class) == "string" and class or "" }, " ")
    what = what:gsub("^%s+", ""):gsub("%s+$", "")
    return ((L["Level %d %s"]):format(PlayerLevel(), what):gsub("%s+$", ""))
end

-- How far you are on the way to 60, 0-100, by experience.
function D.LevelProgress(level, xp, maxXP)
    local P = Engine.Pace
    level = tonumber(level) or 1
    if level >= 60 then return 100 end
    if not (P and P.XPToReach) then return math.floor((level - 1) / 59 * 100) end
    local total = P.XPToReach(1, 0, nil, 60)
    if not total or total <= 0 then return 0 end
    local left = P.XPToReach(level, tonumber(xp) or 0, tonumber(maxXP), 60)
    return math.max(0, math.min(100, math.floor((total - left) / total * 100 + 0.5)))
end

-- "about 37h 5m to 60" at your pace (Pace.lua, the same as /ag pace), or nil.
function D.ToSixtyText()
    local P = Engine.Pace
    if not (P and P.TimeToLevelText) then return nil end
    local ok, text = pcall(P.TimeToLevelText, P, 60)
    return ok and type(text) == "string" and text or nil
end

---------------------------------------------------------------------------
-- The guide you're on: its next three steps
---------------------------------------------------------------------------
D.NEXT_STEPS = 3
-- { { text, where, now } } for the next steps of the guide you're on that
-- apply to you, the current one first ("now", with its zone and how far it
-- is when that's known).
function D.NextSteps(n)
    n = n or D.NEXT_STEPS
    local out = {}
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and guide and type(guide.steps) == "table") then return out end
    for i = idx or 1, #guide.steps do
        local s = guide.steps[i]
        local okA, applies = pcall(Engine.IsStepApplicable, Engine, s)
        if okA and applies then
            local ok, text = pcall(StepText, guide, s, i)
            local where = ZoneName(tonumber(s.zoneMapId)) or ""
            if #out == 0 and Engine.GetDistanceToStep then
                local okD, d = pcall(Engine.GetDistanceToStep, Engine, s)
                d = okD and tonumber(d)
                if d then
                    local yd = (L["%d yd"]):format(math.floor(d + 0.5))
                    where = where ~= "" and (where .. ", " .. yd) or yd
                end
            end
            out[#out + 1] = { text = Short(ok and text or "", 90), where = where, now = #out == 0, idx = i }
            if #out >= n then break end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Saved per character: how long you have, picks hidden for today, stars
---------------------------------------------------------------------------
D.Now = function() return (time and time()) or os.time() end
D.Today = function() return (date and date("%Y-%m-%d")) or os.date("%Y-%m-%d") end

function D.Session()
    local v = CharDB().dashLength
    for _, s in ipairs(D.SESSIONS) do if s.id == v then return v end end
    return "1h"
end
function D:SetSession(id)
    if not AetherGuideCharDB then return end
    AetherGuideCharDB.dashLength = id
    if self:IsShown() then self:RefreshMain() end
end

-- The picks hidden for today: a set of guide ids. Another day, none.
function D.HiddenToday()
    local h = CharDB().dashHidden
    if type(h) ~= "table" or h.day ~= D.Today() or type(h.ids) ~= "table" then return {} end
    return h.ids
end
function D:HidePick(id)
    if not (AetherGuideCharDB and id) then return end
    local h = AetherGuideCharDB.dashHidden
    if type(h) ~= "table" or h.day ~= D.Today() or type(h.ids) ~= "table" then
        h = { day = D.Today(), ids = {} }
        AetherGuideCharDB.dashHidden = h
    end
    h.ids[id] = true
    if self:IsShown() then self:RefreshMain() end
end
-- "1 pick hidden for today. It comes back tomorrow."
function D.HiddenNote(n)
    if (n or 0) <= 0 then return L["Point at a pick and click its x to hide it for today."] end
    if n == 1 then return L["1 pick hidden for today. It comes back tomorrow."] end
    return (L["%d picks hidden for today. They come back tomorrow."]):format(n)
end

-- Favorites: the guide menu's own (GuideLists.lua, account-wide), so a star
-- here and a favorite there are the same thing. By title.
local function GL() return Engine.GuideLists end
function D.Stars()
    local out = {}
    for id, on in pairs(DB().favoriteGuides or {}) do if on == true then out[#out + 1] = id end end
    local byId = {}
    for _, e in ipairs(D.entries or {}) do byId[e.id] = e end
    local function T(id)
        local g = byId[id] or Engine:GetGuide(id)
        return tostring(g and g.title or id)
    end
    table.sort(out, function(a, b) return T(a) < T(b) end)
    return out
end
function D.IsStarred(id)
    if GL() then return GL():IsFavorite(id) end
    return id ~= nil and (DB().favoriteGuides or {})[id] == true
end
function D:ToggleStar(id)
    if not (AetherGuideDB and id) then return false end
    if GL() then return GL():ToggleFavorite(id) end
    AetherGuideDB.favoriteGuides = AetherGuideDB.favoriteGuides or {}
    local f = AetherGuideDB.favoriteGuides
    f[id] = not f[id] or nil
    return f[id] == true
end
-- Stars the 4.1 test builds kept per character become favorites, once.
function D.MigrateStars()
    local c = AetherGuideCharDB
    if not (c and AetherGuideDB and type(c.dashStars) == "table") then return end
    AetherGuideDB.favoriteGuides = AetherGuideDB.favoriteGuides or {}
    for _, id in ipairs(c.dashStars) do
        if type(id) == "string" then AetherGuideDB.favoriteGuides[id] = true end
    end
    c.dashStars = nil
end

-- The Favorites and recent shelf: { entry, starred } for your favorites,
-- then the last few you used (GuideLists.lua keeps them; not the one you're
-- on), up to D.SHELF.
D.SHELF, D.SHELF_RECENT = 6, 3
function D.Shelf(entries, active)
    local byId = {}
    for _, e in ipairs(entries) do byId[e.id] = byId[e.id] or e end
    if active == nil then active = CharDB().activeGuideId end
    local out, seen = {}, {}
    for _, id in ipairs(D.Stars()) do
        local e = byId[id]
        if e and not seen[id] and #out < D.SHELF then seen[id] = true; out[#out + 1] = { entry = e, starred = true } end
    end
    local recent, n = CharDB().recentGuides, 0
    for _, id in ipairs(type(recent) == "table" and recent or {}) do
        local e = byId[id]
        if e and not seen[id] and id ~= active and #out < D.SHELF and n < D.SHELF_RECENT then
            seen[id] = true
            n = n + 1
            out[#out + 1] = { entry = e, starred = false }
        end
    end
    return out
end

-- More rows of guides on For you, under Favorites and recent (4.5). Other
-- files add one with D:AddHomeSection({ id, order, head = "Heading",
-- items = function(entries) return { item, ... } end }), each item
-- { entry, text, icon, tip = function() return title, lines end,
--   click = function(), rightClick = function() }. A row shows only with
-- items, as many as fit on one line, and only while there's room.
D.homeSections = {}
function D:AddHomeSection(def)
    if type(def) ~= "table" or not def.id or type(def.items) ~= "function" then return end
    for i, old in ipairs(D.homeSections) do
        if old.id == def.id then table.remove(D.homeSections, i); break end
    end
    D.homeSections[#D.homeSections + 1] = def
    table.sort(D.homeSections, function(a, b) return (a.order or 50) < (b.order or 50) end)
end
-- Take a row off (an add-on's row while it's turned off, 9.0 9038). Your
-- place for it in Customize is kept. True when it was there.
function D:RemoveHomeSection(id)
    for i = #D.homeSections, 1, -1 do
        if D.homeSections[i].id == id then table.remove(D.homeSections, i); return true end
    end
    return false
end
-- The rows to show now: { { def, items } }, empty ones left out.
function D.HomeSections(entries)
    local out = {}
    for _, def in ipairs(D.homeSections) do
        local ok, items = pcall(def.items, entries)
        if ok and type(items) == "table" and #items > 0 then out[#out + 1] = { def = def, items = items } end
    end
    return out
end

---------------------------------------------------------------------------
-- Right now: rest, bags, gear, gold this session, Hearthstone
---------------------------------------------------------------------------
D.HEARTHSTONE = 6948
D.REPAIR_AT = 25            -- under this much durability: Repair soon
D.FEW_SLOTS = 4             -- this many free bag slots or fewer: a soft warning
D.GOLD_RATE_AFTER = 15 * 60 -- gold an hour shows after this long

-- Gold this session: your money when you logged in (not on a reload),
-- saved per character so a /reload keeps it.
local sessionNoted = false
function D.NoteSession(isLogin, isReload)
    if not AetherGuideCharDB then return end
    local money = tonumber(Plain(GetMoney and GetMoney()))
    if not money then return end
    local s = AetherGuideCharDB.dashMoney
    if isLogin == true or type(s) ~= "table" or (isLogin == nil and isReload == nil and not sessionNoted) then
        AetherGuideCharDB.dashMoney = { money = money, at = D.Now() }
    end
    sessionNoted = true
end

local function Num(v) return tonumber(Plain(v)) end

-- The values Right now shows, read from the game.
function D.ReadRightNow()
    local v = {}
    v.level = PlayerLevel()
    v.rested = Num(GetXPExhaustion and GetXPExhaustion()) or 0
    v.maxXP = Num(UnitXPMax and AetherGuide.Plain(UnitXPMax("player"))) or 0
    -- Free slots in your bags (not quivers or other special bags).
    local free, any = 0, false
    for bag = 0, tonumber(NUM_BAG_SLOTS) or 4 do
        local ok, n, kind = pcall(function()
            if C_Container and C_Container.GetContainerNumFreeSlots then return C_Container.GetContainerNumFreeSlots(bag) end
            if GetContainerNumFreeSlots then return GetContainerNumFreeSlots(bag) end
        end)
        n, kind = ok and Num(n), ok and Num(kind)
        if n then any = true; if (kind or 0) == 0 then free = free + n end end
    end
    v.free = any and free or nil
    -- The most worn piece of gear you have on.
    local lowest
    if GetInventoryItemDurability then
        for slot = 1, 18 do
            local ok, cur, max = pcall(GetInventoryItemDurability, slot)
            cur, max = ok and Num(cur), ok and Num(max)
            if cur and max and max > 0 then
                local pct = math.floor(cur / max * 100 + 0.5)
                if not lowest or pct < lowest then lowest = pct end
            end
        end
    end
    v.durability = lowest
    v.money = Num(GetMoney and GetMoney())
    local s = CharDB().dashMoney
    if type(s) == "table" then v.startMoney, v.seconds = tonumber(s.money), math.max(0, D.Now() - (tonumber(s.at) or D.Now())) end
    local bind = Plain(GetBindLocation and GetBindLocation())
    v.bind = type(bind) == "string" and bind ~= "" and bind or nil
    local okC, have = pcall(function()
        local count = (C_Item and C_Item.GetItemCount) or GetItemCount
        return count and count(D.HEARTHSTONE)
    end)
    have = okC and Num(have)
    v.hasHearth = have == nil or have > 0
    local okH, start, duration = pcall(function()
        local cd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
        if cd then return cd(D.HEARTHSTONE) end
    end)
    start, duration = okH and Num(start), okH and Num(duration)
    if start and duration and start > 0 and duration > 1.5 and GetTime then
        v.hearthLeft = math.max(0, start + duration - (Num(GetTime()) or 0))
    else
        v.hearthLeft = 0
    end
    return v
end

local function Money(c)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(c) end
    return tostring(math.floor(c))
end
local function Time(sec)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(sec) end
    return ("%dm"):format(math.ceil(sec / 60))
end

-- Right now's rows from those values: { label, value, tone } where tone is
-- "good", "warn" or nil.
function D.RightNowRows(v)
    local rows = {}
    -- Rested: as a share of a level (none at 60).
    if (v.level or 1) < 60 and (v.maxXP or 0) > 0 then
        local pct = math.min(150, math.floor((v.rested or 0) * 100 / v.maxXP + 0.5))
        rows[#rows + 1] = { id = "rested", label = L["Rested"],
            value = pct > 0 and (L["%d%% of a level"]):format(pct) or L["None"], tone = pct > 0 and "good" or nil }
    end
    if v.free then
        local value = v.free == 0 and L["No free slots"] or v.free == 1 and L["1 slot free"] or (L["%d slots free"]):format(v.free)
        rows[#rows + 1] = { id = "bags", label = L["Bags"], value = value, tone = v.free <= D.FEW_SLOTS and "warn" or nil }
    end
    if v.durability then
        local low = v.durability < D.REPAIR_AT
        rows[#rows + 1] = { id = "gear", label = L["Gear"],
            value = low and (L["Repair soon: %d%%"]):format(v.durability) or ("%d%%"):format(v.durability),
            tone = low and "warn" or nil }
    end
    if v.money and v.startMoney then
        local diff = v.money - v.startMoney
        local text = (diff < 0 and "-" or "") .. Money(math.abs(diff))
        if (v.seconds or 0) >= D.GOLD_RATE_AFTER and diff ~= 0 then
            local rate = math.abs(diff) * 3600 / v.seconds
            text = (L["%s, %s an hour"]):format(text, (diff < 0 and "-" or "") .. Money(rate))
        end
        rows[#rows + 1] = { id = "gold", label = L["Gold this session"], value = text, tone = diff < 0 and "warn" or nil }
    end
    local bind = v.bind or "?"
    local hs
    if not v.hasHearth then hs = (L["%s, not in your bags"]):format(bind)
    elseif (v.hearthLeft or 0) > 0 then hs = (L["%s, in %s"]):format(bind, Time(v.hearthLeft))
    else hs = (L["%s, ready"]):format(bind) end
    rows[#rows + 1] = { id = "hearth", label = L["Hearthstone"], value = hs }
    return rows
end

---------------------------------------------------------------------------
-- New since you last played: packs and guides with a new version
---------------------------------------------------------------------------
-- Every version there is now: { [id] = { title, version } }, packs (Packs.lua)
-- and guides that say their version.
function D.Versions()
    local out = {}
    local P = Engine.Packs
    if P and P.List then
        local ok, list = pcall(P.List, P)
        for _, p in ipairs(ok and list or {}) do
            if p.version and p.kind ~= "yours" then out["pack:" .. tostring(p.id)] = { title = p.title, version = tostring(p.version) } end
        end
    end
    for id, g in pairs(Engine:GetAllGuides()) do
        if g.version ~= nil and type(g.title) == "string" then out["guide:" .. id] = { title = g.title, version = tostring(g.version) } end
    end
    return out
end

-- What's new against what this character saw last: { title, version, new }
-- by title. The first time (nothing seen yet), nothing.
function D.NewSince(now, seen)
    local out = {}
    if type(seen) ~= "table" then return out end
    for id, v in pairs(now) do
        if seen[id] ~= v.version then out[#out + 1] = { id = id, title = v.title, version = v.version, new = seen[id] == nil } end
    end
    table.sort(out, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return out
end
function D.NewLine(n)
    if n.new then return (L["%s %s, new"]):format(n.title, n.version) end
    return (L["%s, now %s"]):format(n.title, n.version)
end

-- Once a session, on the first open: what's new since last time, then
-- remember what there is now.
function D:CheckNews()
    if self.news then return self.news end
    if not AetherGuideCharDB then return {} end
    local now = D.Versions()
    self.news = D.NewSince(now, AetherGuideCharDB.dashSeenVersions)
    local seen = {}
    for id, v in pairs(now) do seen[id] = v.version end
    AetherGuideCharDB.dashSeenVersions = seen
    return self.news
end

-- Narrower than D.NARROW: Right now folds away.
function D.IsNarrow(width) return (tonumber(width) or D.WIDTH) < D.NARROW end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local frame, parts
local GOLD = { 1, 0.85, 0.42 }
local MUTED = { 0.70, 0.67, 0.59 }
local FAINT = { 0.56, 0.53, 0.47 }
local BRIGHT = { 0.95, 0.93, 0.85 }
local SOFT = { 0.84, 0.82, 0.74 }
local TONES = { good = { 0.62, 0.82, 0.54 }, warn = { 0.91, 0.63, 0.35 } }
local PILL_H, GAP = 46, 6
local PAD = 16                     -- the main area's inner margin
local ROW_H, GROUP_H = 48, 24      -- a guide row; a group's heading
local LIST_TOP = 48                -- the list starts under the heading line
local TAGS_H = 30                  -- the tags row under it (GuideTags.lua), when there
local PICK_H, STEP_H = 44, 22      -- a pick; one of the next steps
local NOW_ROWS_Y, GOAL_LINES, GOAL_H = 50, 3, 18 -- the next steps under the bar; goals on the home
local SETTINGS_TOP, SETTINGS_H = 90, 40
local WHO_W, WHO_W_NARROW = 210, 150
local STAR_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local RECENT_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local CLOSE_ICON = "Interface\\Buttons\\UI-StopButton"

local function Text(parent, template, size)
    local fs
    if Engine.Panels and Engine.Panels.Text then fs = Engine.Panels:Text(parent, template)
    else fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall"); fs:SetJustifyH("LEFT") end
    if size and fs.SetFont then
        local font, _, flags = fs:GetFont()
        if font then fs:SetFont(font, size, flags) end
        -- The text size setting (Accessibility.lua) scales from this size.
        if Engine.Access and Engine.Access.SetBaseSize then Engine.Access:SetBaseSize(fs, size) end
    end
    return fs
end
-- High contrast: dim greys are lifted so they read on the dark glass.
local function Color(fs, c)
    local A = Engine.Access
    if A and A.HighContrast and A:HighContrast() then c = A.ContrastRGB(c) end
    fs:SetTextColor(c[1], c[2], c[3]); return fs
end
local function Muted(fs) return Color(fs, MUTED) end
local function Gold(fs) return Color(fs, GOLD) end
local function Bright(fs) return Color(fs, BRIGHT) end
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
-- "On it", and a pill button that's on: dark with gold letters.
local function SetDim(b)
    Engine.ApplyGlassStyle(b, 0.9)
    b:SetBackdropColor(0.23, 0.165, 0.05, 1)
    if b.label and b.label.SetTextColor then b.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
    b.primary = nil
end

-- A round button with a picture (the pill's close).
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
        self.pct = pct
        fill:SetWidth(math.max(1, (width or self:GetWidth() or 100) * math.max(0, math.min(100, pct or 0)) / 100))
        if (pct or 0) <= 0 then fill:Hide() else fill:Show() end
    end
    return bg
end

-- An on/off switch: a pill with a knob that sits right when on.
local function Switch(parent)
    local s = CreateFrame("Button", nil, parent, "BackdropTemplate")
    s:SetSize(30, 17)
    Engine.ApplyGlassStyle(s, 0.6)
    Engine.RoundGlass(s, "pill", true)
    local knob = CreateFrame("Frame", nil, s, "BackdropTemplate")
    knob:SetSize(11, 11)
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

-- A tooltip: a title and a body, a string or a list of { text, color } lines
-- (color "gold", "muted" or none).
local TIP_COLORS = { gold = GOLD, muted = MUTED }
local function ShowTip(owner, title, body, anchor)
    if not title then return end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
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
end
local function Tip(region, fn, anchor)
    region:SetScript("OnEnter", function(self)
        local title, body = fn(self)
        ShowTip(self, title, body, anchor)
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

-- A search field: a dark pill with a glass, an edit box and a hint.
local function SearchField(parent, height, hintText)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetHeight(height)
    Engine.ApplyGlassStyle(box, 0.85)
    Engine.RoundGlass(box, "pill")
    box:SetBackdropColor(0.09, 0.075, 0.05, 1)
    local glass = box:CreateTexture(nil, "ARTWORK")
    glass:SetSize(13, 13)
    glass:SetPoint("LEFT", box, "LEFT", 12, 0)
    glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    glass:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", box, "TOPLEFT", 30, -3)
    edit:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -12, 3)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(60)
    if edit.SetFontObject and ChatFontNormal then edit:SetFontObject(ChatFontNormal) end
    local hint = Muted(Text(box, "GameFontDisableSmall"))
    hint:SetPoint("LEFT", box, "LEFT", 30, 0)
    hint:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    hint:SetWordWrap(false)
    hint:SetText(hintText)
    local function SyncHint() if (edit:GetText() or "") == "" and not edit:HasFocus() then hint:Show() else hint:Hide() end end
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusGained", SyncHint)
    edit:SetScript("OnEditFocusLost", SyncHint)
    box.edit, box.hint, box.SyncHint = edit, hint, SyncHint
    return box
end

-- A star to put a guide on your shelf (or take it off).
local function StarButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints()
    t:SetTexture(STAR_ICON)
    b.icon = t
    function b:SetStarred(on)
        self.starred = on and true or false
        if t.SetDesaturated then t:SetDesaturated(not on) end
        t:SetAlpha(on and 1 or 0.35)
    end
    b:SetScript("OnClick", function(self)
        if not self.entryId then return end
        self:SetStarred(D:ToggleStar(self.entryId))
    end)
    Tip(b, function(self)
        if self.starred then return L["Favorite"], L["Click to take it off your favorites."] end
        return L["Make this a favorite"], L["Favorites wait for you on For you, one click to start. The guide menu lists them too."]
    end)
    return b
end

local function SavePosition(f)
    if not AetherGuideDB then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    local point, _, relPoint, x, y = f:GetPoint(1)
    AetherGuideDB.panels.dashboard = { point, relPoint, x, y }
end

-- What a row's button does: start or carry on (closes), or say which pack.
-- With a search hit on a quest you have: that guide, at that step.
function D:Press(e, note, hit)
    if not e then return end
    if not e.owned then
        if note then note:SetText(D.PackNote(e)) end
        return
    end
    if type(hit) == "table" and hit.have and hit.idx then
        if Engine:SelectGuide(e.id, hit.idx) then self:Hide()
        elseif note then note:SetText(L["That guide could not be loaded."]) end
        return
    end
    if e.id == CharDB().activeGuideId then self:Hide(); return end
    local ok, why = self:Pick(e)
    if not ok and why and note then note:SetText(why) end
end

local function SetRowButton(b, e, hit)
    local text, what = D.ButtonFor(e, nil, nil, hit)
    b.hit = hit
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
        if self.what == "step" then return e.title, L["You have this quest. One click takes the tracker to the step that covers it."] end
        return e.title, L["One click starts it. The tracker switches over."]
    end)
end

local function PreviewTip(owner, e)
    local p = D.Preview(e)
    if p then ShowTip(owner, p.title, p.lines, "ANCHOR_RIGHT") end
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
    -- Who you are, and a thin bar of your way to 60.
    local who = Bright(Text(pill, "GameFontHighlightSmall", 12.5))
    who:SetPoint("TOPLEFT", mark, "TOPRIGHT", 10, -4)
    who:SetWidth(WHO_W)
    who:SetWordWrap(false)
    local bar = Bar(pill, 4)
    bar:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -6)
    bar:SetWidth(WHO_W)
    local eta = Muted(Text(pill, "GameFontHighlightSmall", 10.5))
    eta:SetPoint("LEFT", bar, "RIGHT", 6, 0)
    eta:SetWordWrap(false)
    parts.who, parts.levelBar, parts.eta = who, bar, eta
    Tip(mark, function() return L["Your way to 60"], parts.eta:IsShown() and parts.eta:GetText() or nil end, "ANCHOR_BOTTOM")

    local close = RoundButton(pill, 30, CLOSE_ICON)
    close:SetPoint("RIGHT", pill, "RIGHT", -8, 0)
    close:SetScript("OnClick", function() D:Hide() end)
    Tip(close, function() return L["Close"], L["Escape closes it too."] end)
    parts.close = close
    -- Help about what you're looking at, with a way back (9270).
    local help = Pill(pill, 30, 30, "?")
    help:SetPoint("RIGHT", close, "LEFT", -6, 0)
    help:SetScript("OnClick", function() D:OpenHelp() end)
    Tip(help, function() return L["Help"], L["Help about this part of the dashboard. Its first line brings you back here."] end)
    parts.helpButton = help
    local settings = Pill(pill, 84, 30, L["Settings"])
    settings:SetPoint("RIGHT", help, "LEFT", -6, 0)
    settings:SetScript("OnClick", function() D:ToggleView("settings") end)
    Tip(settings, function() return L["Settings"], L["Click again to go back."] end)
    parts.settingsButton = settings
    local chars = Pill(pill, 112, 30, L["Characters"])
    chars:SetPoint("RIGHT", settings, "LEFT", -6, 0)
    chars:SetScript("OnClick", function() D:ToggleView("characters") end)
    Tip(chars, function() return L["Your characters"], L["Click again to go back."] end)
    parts.charactersButton = chars
    -- On a narrow screen: Right now, folded away behind this.
    local rightToggle = Pill(pill, 92, 30, L["Right now"])
    rightToggle:SetPoint("RIGHT", chars, "LEFT", -6, 0)
    rightToggle:SetScript("OnClick", function() D:ToggleRight() end)
    Tip(rightToggle, function() return L["Right now"], L["Rest, bags, gear, gold and your Hearthstone, and a few quick switches. The window is too narrow to show them beside your guides."] end)
    rightToggle:Hide()
    parts.rightToggle = rightToggle

    -- The search box: every guide by title, blurb or kind, and every step by
    -- its quest, NPC or zone. Enter starts the top result.
    local box = SearchField(pill, 32, L["Search guides, quests or NPCs"])
    local tag = Muted(Text(box, "GameFontHighlightSmall", 10.5))
    tag:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    tag:SetJustifyH("RIGHT")
    tag:SetText(L["Enter starts the top result"])
    local edit = box.edit
    edit:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        D:StartTop()
    end)
    edit:SetScript("OnTextChanged", function(self)
        box.SyncHint()
        D:SetQuery(self:GetText() or "")
    end)
    -- Tab in the box moves on to the next control (9261).
    edit:SetScript("OnTabPressed", function(self)
        self:ClearFocus()
        D.focusRegion = self
        D:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
    end)
    parts.search, parts.hint, parts.searchBox, parts.enterTag = edit, box.hint, box, tag
end

---------------------------------------------------------------------------
-- The rail: kinds of guide
---------------------------------------------------------------------------
-- A rail label too long for the rail (a long translation, a large text
-- size) gets a smaller font to fit, down to D.RAIL_LABEL_MIN, and only past
-- that is it cut with "..." (9054). The size it started at is kept, so a
-- shorter label goes back to it.
D.RAIL_LABEL_MIN = 9
D.RAIL_LABEL_PAD = 10 + 8 + 6    -- left inset, right inset, the gap before the count
function D.RailLabelRoom(countWidth)
    return D.RAIL - D.RAIL_LABEL_PAD - (tonumber(countWidth) or 0)
end
function D.FitRailLabel(b)
    local fs = b and b.label
    if not (fs and fs.GetFont and fs.SetFont) then return end
    local ok = pcall(function()
        local file, size, flags = fs:GetFont()
        if not file or not size then return end
        if not b.labelFit or size ~= b.labelFit then b.labelBase = size end
        local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
        local base = b.labelBase
        if size ~= base then fs:SetFont(file, base, flags) end
        local width = tonumber(Plain(measure(fs))) or 0
        local countW = b.count and tonumber(Plain(b.count:GetStringWidth())) or 0
        local want = Engine.FitFontSize(base, D.RailLabelRoom(countW), width, D.RAIL_LABEL_MIN)
        if want ~= base then fs:SetFont(file, want, flags) end
        b.labelFit = want
    end)
    return ok
end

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
        b.label = Text(b, "GameFontHighlight", 12.5)
        b.label:SetPoint("LEFT", b, "LEFT", 10, 0)
        b.label:SetText(label)
        b.count = Text(b, "GameFontHighlightSmall", 11)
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
    local footer = Muted(Text(rail, "GameFontHighlightSmall", 11))
    footer:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 12, 12)
    footer:SetPoint("RIGHT", rail, "RIGHT", -8, 0)
    footer:SetWordWrap(true)
    footer:SetText(L["Press 1-4 on For you to start a pick. Tab moves between controls, Enter uses one."])
    rail.footer = footer
    parts.rail = rail
end

---------------------------------------------------------------------------
-- Right now: your character at a glance, quick switches, what's new
---------------------------------------------------------------------------
local STATUS_ROWS = 5
local function BuildRight(panel)
    local r = CreateFrame("Frame", nil, panel)
    r:SetWidth(D.RIGHT)
    r:EnableMouse(true)
    local tint = r:CreateTexture(nil, "BACKGROUND", nil, 2)
    tint:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
    tint:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -2, 2)
    tint:SetColorTexture(1, 0.85, 0.42, 0.02)
    -- Folded and opened, it covers the guides: a solid back.
    local solid = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    solid:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
    solid:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -2, 2)
    solid:SetColorTexture(0.04, 0.04, 0.055, 0.97)
    solid:Hide()
    r.solid = solid
    local edge = r:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
    edge:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 2)
    edge:SetWidth(1)
    edge:SetColorTexture(0.66, 0.52, 0.17, 0.35)
    local head = Title(Text(r, "GameFontNormal"), 13)
    head:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -14)
    head:SetText(L["Right now"])
    r.status = {}
    for i = 1, STATUS_ROWS do
        local y = -40 - (i - 1) * 21
        local label = Muted(Text(r, "GameFontHighlightSmall", 12))
        label:SetPoint("TOPLEFT", r, "TOPLEFT", 12, y)
        label:SetWordWrap(false)
        local value = Bright(Text(r, "GameFontHighlightSmall", 12))
        value:SetPoint("TOPLEFT", label, "TOPRIGHT", 8, 0)
        value:SetPoint("RIGHT", r, "RIGHT", -12, 0)
        value:SetJustifyH("RIGHT")
        value:SetWordWrap(false)
        r.status[i] = { label = label, value = value }
    end
    local y = -40 - STATUS_ROWS * 21 - 4
    local line = Rule(r, 0.25)
    line:SetPoint("TOPLEFT", r, "TOPLEFT", 12, y)
    line:SetPoint("TOPRIGHT", r, "TOPRIGHT", -12, y)
    local qhead = Title(Text(r, "GameFontNormal"), 13)
    qhead:SetPoint("TOPLEFT", r, "TOPLEFT", 12, y - 14)
    qhead:SetText(L["Quick switches"])
    r.quick = {}
    for i, q in ipairs(D.QUICK) do
        local qy = y - 40 - (i - 1) * 26
        local sw = Switch(r)
        sw:SetPoint("TOPRIGHT", r, "TOPRIGHT", -12, qy)
        local label = Color(Text(r, "GameFontHighlightSmall", 12), SOFT)
        label:SetPoint("TOPLEFT", r, "TOPLEFT", 12, qy - 2)
        label:SetPoint("RIGHT", sw, "LEFT", -6, 0)
        label:SetWordWrap(false)
        label:SetText(q.label)
        sw:SetScript("OnClick", function(self)
            q.set(not q.get())
            self:SetOn(q.get())
        end)
        r.quick[i] = { label = label, switch = sw, def = q }
    end
    -- New since you last played, at the bottom (hidden when nothing is).
    local news = CreateFrame("Frame", nil, r, "BackdropTemplate")
    news:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10, 12)
    news:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -10, 12)
    news:SetHeight(60)
    Engine.ApplyGlassStyle(news, 0.6)
    Engine.RoundGlass(news, 10)
    news.head = Gold(Text(news, "GameFontHighlightSmall", 12))
    news.head:SetPoint("TOPLEFT", news, "TOPLEFT", 10, -9)
    news.head:SetText(L["New since you last played"])
    news.body = Muted(Text(news, "GameFontHighlightSmall", 11.5))
    news.body:SetPoint("TOPLEFT", news, "TOPLEFT", 10, -27)
    news.body:SetPoint("RIGHT", news, "RIGHT", -10, 0)
    news.body:SetJustifyV("TOP")
    news.body:SetWordWrap(true)
    news:Hide()
    r.news = news
    parts.right = r
    parts.quick = { rows = r.quick } -- older name, kept for tests and other files
end

---------------------------------------------------------------------------
-- The main area's views
---------------------------------------------------------------------------
local function View(main)
    local v = CreateFrame("Frame", nil, main)
    v:SetAllPoints(main)
    return v
end

-- A guide row: a star, title and blurb, levels and progress, the button.
local function GuideRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW_H)
    RowChrome(r)
    r.star = StarButton(r)
    r.star:SetPoint("LEFT", r, "LEFT", 8, 0)
    r.btn = Pill(r, 84, 26, "")
    r.btn:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    ButtonTip(r.btn)
    r.levels = Muted(Text(r, "GameFontHighlightSmall", 11))
    r.levels:SetPoint("BOTTOMRIGHT", r.btn, "LEFT", -10, 1)
    r.levels:SetWidth(104)
    r.levels:SetJustifyH("RIGHT")
    r.state = Muted(Text(r, "GameFontHighlightSmall", 11))
    r.state:SetPoint("TOPRIGHT", r.btn, "LEFT", -10, -1)
    r.state:SetWidth(104)
    r.state:SetJustifyH("RIGHT")
    r.state:SetWordWrap(false)
    r.title = Bright(Text(r, "GameFontHighlight", 13.5))
    r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 32, -8)
    r.title:SetPoint("RIGHT", r.btn, "LEFT", -122, 0)
    r.title:SetWordWrap(false)
    r.blurb = Muted(Text(r, "GameFontHighlightSmall", 11.5))
    r.blurb:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.blurb:SetPoint("RIGHT", r.btn, "LEFT", -122, 0)
    r.blurb:SetWordWrap(false)
    -- Hovering a row previews the guide (D.Preview).
    Tip(r, function(self)
        local KC = Engine.KnowledgeCenter
        if self.know and KC then return tostring(self.know.title), KC:Lines(self.know) end
        local p = D.Preview(self.entry)
        if not p then return nil end
        return p.title, p.lines
    end, "ANCHOR_RIGHT")
    return r
end

-- The Checked / Played badge (5.0 #30, roadmap #130): the same as the
-- website's Guides page, from the content's GuideChecks.lua.
function D.BadgeOf(e)
    local c = Engine.guideChecks
    if not (e and c) then return nil end
    if c.played and c.played[e.id] then return L["Played"], "|cffffd966" end
    if c.checked and c.checked[e.id] then return L["Checked"], "|cff66d9ff" end
    return nil
end

-- Native frames stay allocated. Drop the row's data and revoke callbacks
-- when it leaves the viewport, changes purpose or the dashboard closes.
local function ReleaseRow(r)
    r.lease,r.entry,r.know=nil,nil,nil
    r.btn.know,r.btn.hit,r.btn.entry,r.btn.what=nil,nil,nil,nil
    r.btn:SetScript("OnClick",nil)
    r.star:SetScript("OnClick",nil)
    r.star.entryId=nil
    r.star:SetStarred(false)
    r.title:SetText("");r.blurb:SetText("");r.state:SetText("");r.levels:SetText("");r.btn:SetText("")
    r:Hide()
end
local function BindRow(r)
    local lease={}
    r.lease=lease
    r.btn:SetScript("OnClick",function(self)
        if r.lease~=lease then return end
        if self.know then
            if Engine.KnowledgeCenter then Engine.KnowledgeCenter:Act(self.know) end
        elseif self.entry then D:Press(self.entry,parts.note,self.hit) end
    end)
    r.star:SetScript("OnClick",function(self)
        if r.lease==lease and self.entryId then self:SetStarred(D:ToggleStar(self.entryId)) end
    end)
end
local function ReleaseList(v)
    for _,r in ipairs(v.rows) do if r.lease then ReleaseRow(r) end end
    v.visibleRows=0
end
local function FillRow(r, e, line, hit)
    BindRow(r)
    r.know, r.btn.know = nil, nil
    r.star:Show()
    r.entry, r.btn.entry = e, e
    local badge, color = D.BadgeOf(e)
    r.title:SetText(badge and (tostring(e.title) .. "  " .. color .. badge .. "|r") or e.title)
    r.blurb:SetText(line or D.BlurbOf(e))
    r.levels:SetText(D.LevelText(e))
    local text = D.StateOf(e)
    if not e.owned then text = D.PackName(e.addon) end
    r.state:SetText(text)
    r.star.entryId = e.id
    r.star:SetStarred(D.IsStarred(e.id))
    SetRowButton(r.btn, e, hit)
end

-- A Knowledge Center result (7.0 #7092) on a search: its title, what it
-- is, a line about it and a button that does what it points to.
local function FillKnowRow(r, k)
    local KC = Engine.KnowledgeCenter
    BindRow(r)
    r.btn.what,r.star.entryId=nil,nil
    r.star:SetStarred(false)
    r.entry, r.btn.entry, r.btn.hit = nil, nil, nil
    r.know, r.btn.know = k, k
    r.star:Hide()
    r.title:SetText(tostring(k.title or ""))
    r.blurb:SetText(tostring(k.detail or ""))
    -- Its evidence (verified, uncertain, historical reference) beside its
    -- kind, filtered or not (9262).
    local SQ = Engine.SearchSyntax
    local tag = SQ and SQ.Tag and SQ.Tag(k) or ""
    r.levels:SetText((KC and KC.KindLabel(k.kind) or tostring(k.kind or "")) .. (tag ~= "" and (" " .. tag) or ""))
    r.state:SetText("")
    r.btn:SetText(KC and KC.CanAct(k) and L["Go"] or L["More"])
    SetPrimary(r.btn, false)
end
D.FillKnowRow = FillKnowRow

-- A pick on For you: its key (1-4), title and reason, what it gains you
-- (when the route says), the button and a x to hide it for today.
local function PickRow(v, i)
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(PICK_H)
    RowChrome(r)
    local key = CreateFrame("Frame", nil, r, "BackdropTemplate")
    key:SetSize(22, 22)
    key:SetPoint("LEFT", r, "LEFT", 6, 0)
    Engine.ApplyGlassStyle(key, 0.6)
    Engine.RoundGlass(key, "pill")
    key.text = Gold(Text(key, "GameFontHighlightSmall", 11))
    key.text:SetPoint("CENTER", key, "CENTER", 0, 0)
    key.text:SetText(tostring(i))
    r.key = key
    local x = CreateFrame("Button", nil, r)
    x:SetSize(16, 16)
    x:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    local xt = x:CreateTexture(nil, "ARTWORK")
    xt:SetAllPoints()
    xt:SetTexture(CLOSE_ICON)
    xt:SetVertexColor(MUTED[1], MUTED[2], MUTED[3])
    x:Hide()
    r.hide = x
    local function Leave()
        GameTooltip:Hide()
        if not (r.IsMouseOver and r:IsMouseOver()) then x:Hide() end
    end
    x:SetScript("OnClick", function() if r.entry then D:HidePick(r.entry.id) end end)
    x:SetScript("OnEnter", function(self) ShowTip(self, L["Not now"], L["Hides this pick for today. It comes back tomorrow."]) end)
    x:SetScript("OnLeave", Leave)
    r.btn = Pill(r, 84, 26, "")
    r.btn:SetPoint("RIGHT", r, "RIGHT", -28, 0)
    r.btn:SetScript("OnClick", function(self) D:Press(self.entry, parts.note) end)
    ButtonTip(r.btn)
    r.gain = Gold(Text(r, "GameFontHighlightSmall", 12))
    r.gain:SetPoint("BOTTOMRIGHT", r.btn, "LEFT", -10, 1)
    r.gain:SetWidth(104)
    r.gain:SetJustifyH("RIGHT")
    r.time = Muted(Text(r, "GameFontHighlightSmall", 11))
    r.time:SetPoint("TOPRIGHT", r.btn, "LEFT", -10, -1)
    r.time:SetWidth(104)
    r.time:SetJustifyH("RIGHT")
    r.title = Bright(Text(r, "GameFontHighlight", 13.5))
    r.title:SetWordWrap(false)
    r.blurb = Muted(Text(r, "GameFontHighlightSmall", 11.5))
    r.blurb:SetWordWrap(false)
    r:SetScript("OnEnter", function(self)
        x:Show()
        if self.entry then PreviewTip(self, self.entry) end
    end)
    r:SetScript("OnLeave", Leave)
    return r
end

local function FillPick(r, p)
    local e = p.entry
    r.entry, r.btn.entry, r.why = e, e, p.why
    r.title:SetText(e.title)
    r.blurb:SetText(p.why or D.BlurbOf(e))
    -- What it gains you and how long, only when the route gives them.
    r.gain:SetText(p.gain or "")
    r.time:SetText(p.time or "")
    local has = (p.gain or p.time) and true or false
    r.gain:SetShown(has)
    r.time:SetShown(has)
    local right = has and -124 or -10
    r.title:ClearAllPoints()
    r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -7)
    r.title:SetPoint("RIGHT", r.btn, "LEFT", right, 0)
    r.blurb:ClearAllPoints()
    r.blurb:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.blurb:SetPoint("RIGHT", r.btn, "LEFT", right, 0)
    SetRowButton(r.btn, e)
end

-- A guide on the Favorites and recent shelf: one click starts it.
local function Chip(v, i)
    if v.chips[i] then return v.chips[i] end
    local b = Pill(v, 100, 26, "")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(12, 12)
    icon:SetPoint("LEFT", b, "LEFT", 10, 0)
    b.icon = icon
    b.text = Color(Text(b, "GameFontHighlightSmall", 12), BRIGHT)
    b.text:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(self) D:Press(self.entry, parts.note) end)
    Tip(b, function(self)
        local e = self.entry
        if not e then return nil end
        local lines = { { text = self.starred and L["Favorite"] or L["You used this one lately"], color = "muted" } }
        local p = D.Preview(e)
        for _, l in ipairs(p and p.lines or {}) do lines[#lines + 1] = l end
        return e.title, lines
    end, "ANCHOR_TOP")
    v.chips[i] = b
    return b
end

-- A guide in one of the home sections (D:AddHomeSection): a click or a
-- right-click does what the section says.
local function SectionChip(v, n)
    v.sectionChips = v.sectionChips or {}
    if v.sectionChips[n] then return v.sectionChips[n] end
    local b = Pill(v, 100, 26, "")
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(12, 12)
    icon:SetPoint("LEFT", b, "LEFT", 10, 0)
    b.icon = icon
    b.text = Color(Text(b, "GameFontHighlightSmall", 12), BRIGHT)
    b.text:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", -10, 0)
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(self, button)
        local item = self.item
        if not item then return end
        local fn = (button == "RightButton" and item.rightClick) or item.click
        if fn then
            local ok, err = pcall(fn)
            if not ok then Engine:ReportError("dashboard section", err) end
        end
    end)
    Tip(b, function(self)
        local item = self.item
        if not (item and item.tip) then return nil end
        local ok, title, lines = pcall(item.tip)
        if ok then return title, lines end
    end, "ANCHOR_TOP")
    v.sectionChips[n] = b
    return b
end

-- Your build (4.5), at the top of For you: one line with your spec and its
-- next talent, and Change, Talents, Rotation and Macros; with no spec yet,
-- the class's specs as big buttons, one click to pick; without the pack, a
-- note that it adds the builds.
D.SPEC_BUTTONS = 3
local function BuildSpecCard(v)
    local card = CreateFrame("Frame", nil, v, "BackdropTemplate")
    card:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -14)
    card:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -14)
    card:SetHeight(34)
    Engine.ApplyGlassStyle(card, 0.7)
    Engine.RoundGlass(card, 12)
    card.icon = card:CreateTexture(nil, "ARTWORK")
    card.icon:SetSize(20, 20)
    card.icon:SetPoint("TOPLEFT", card, "TOPLEFT", 9, -7)
    card.name = Gold(Text(card, "GameFontNormal", 13.5))
    card.name:SetPoint("LEFT", card.icon, "RIGHT", 7, 0)
    card.name:SetWordWrap(false)
    card.next = Muted(Text(card, "GameFontHighlightSmall", 11.5))
    card.next:SetPoint("LEFT", card.name, "RIGHT", 10, 0)
    card.next:SetWordWrap(false)
    -- Change, Talents, Rotation, Macros (right to left).
    card.links = {}
    local defs = {
        { id = "macros", label = L["Macros"], w = 64,
          click = function() local CC = Engine.ClassCards; if CC then CC:Open() end end,
          tip = function() return L["Macros"], L["Ready macros for your class, to copy into a new macro."] end },
        { id = "rotation", label = L["Rotation"], w = 70,
          click = function() local f = Engine.slashCommands and Engine.slashCommands.rotation; if f then f.fn("") end end,
          tip = function() return L["Rotation"], D.RotationTip() end },
        { id = "talents", label = L["Talents"], w = 64,
          click = function() local TO = Engine.TalentOrder; if TO and TO:Open() then D:Hide() end end,
          tip = function()
              local TO = Engine.TalentOrder
              if TO and TO.MayOpen and not TO.MayOpen() then
                  return L["Talents"], L["Press N to open your talent window; the next talent of your build is marked there."]
              end
              return L["Talents"], L["Opens your talent window, with the next talent of your build marked."]
          end },
        { id = "change", label = L["Change"], w = 64,
          click = function(self) local SP = Engine.SpecPicker; if SP then SP:Open(self) end end,
          tip = function() return L["Change"], L["Pick another spec. Your talents stay as they are: the talent window marks from the new build."] end },
    }
    local prev
    for _, d in ipairs(defs) do
        local b = Pill(card, d.w, 22, d.label)
        if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6) end
        b:SetScript("OnClick", d.click)
        Tip(b, d.tip)
        card.links[d.id] = b
        prev = b
    end
    card.next:SetPoint("RIGHT", prev, "LEFT", -8, 0)
    -- A few lines of advice for your build under it (skip, group for, tip).
    card.advice = Color(Text(card, "GameFontHighlightSmall", 11), SOFT)
    card.advice:SetPoint("TOPLEFT", card, "TOPLEFT", 36, -34)
    card.advice:SetPoint("RIGHT", card, "RIGHT", -12, 0)
    card.advice:SetWordWrap(true)
    card.advice:SetJustifyV("TOP")
    card.advice:Hide()
    -- No spec yet: a heading and one big button per spec.
    card.head = Title(Text(card, "GameFontNormal"), 13.5)
    card.head:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
    card.head:SetText(L["Pick your spec"])
    card.sub = Muted(Text(card, "GameFontHighlightSmall", 11))
    card.sub:SetPoint("LEFT", card.head, "RIGHT", 10, 0)
    card.sub:SetPoint("RIGHT", card, "RIGHT", -12, 0)
    card.sub:SetWordWrap(false)
    card.sub:SetText(L["One click. Your talent window then marks the next talent to take."])
    card.specs = {}
    for i = 1, D.SPEC_BUTTONS do
        local b = CreateFrame("Button", nil, card, "BackdropTemplate")
        b:SetHeight(72)
        Engine.ApplyGlassStyle(b, 0.55)
        Engine.RoundGlass(b, 10)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.85, 0.42, 0.08)
        b.name = Gold(Text(b, "GameFontNormal", 13.5))
        b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -8)
        b.name:SetPoint("RIGHT", b, "RIGHT", -10, 0)
        b.name:SetWordWrap(false)
        b.role = Muted(Text(b, "GameFontHighlightSmall", 11))
        b.role:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
        b.role:SetPoint("RIGHT", b, "RIGHT", -10, 0)
        b.role:SetWordWrap(false)
        b.desc = Color(Text(b, "GameFontHighlightSmall", 11), SOFT)
        b.desc:SetPoint("TOPLEFT", b.role, "BOTTOMLEFT", 0, -3)
        b.desc:SetPoint("RIGHT", b, "RIGHT", -10, 0)
        b.desc:SetWordWrap(true)
        b:SetScript("OnClick", function(self) if self.specId then D:PickSpec(self.specId) end end)
        Tip(b, function(self)
            if not self.specId then return nil end
            return self.specName, L["Click to make this your spec. Your talent window marks the next talent for it; you can change it any time."]
        end)
        card.specs[i] = b
    end
    -- Without the pack.
    card.note = Muted(Text(card, "GameFontHighlightSmall", 11.5))
    card.note:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -9)
    card.note:SetPoint("RIGHT", card, "RIGHT", -12, 0)
    card.note:SetWordWrap(true)
    card:Hide()
    return card
end

-- The rotation card's lines for the Rotation button's tooltip, or a line
-- saying where it comes from.
function D.RotationTip()
    local CC = Engine.ClassCards
    local data = CC and CC:Data(false)
    local cd = data and data[PlayerClass() or ""]
    if not cd then return L["The rotation card for your spec and level. Click to see it in chat."] end
    local card = CC.Pick(cd, CC:Spec(), PlayerLevel())
    if not card then return L["The rotation card for your spec and level. Click to see it in chat."] end
    local out = {}
    for _, l in ipairs(CC:CardLines(cd, card)) do out[#out + 1] = { text = l } end
    out[#out + 1] = { text = L["Click to see it in chat."], color = "muted" }
    return out
end

-- For you: the guide you're on and its next steps, picks for this session,
-- and your starred and recent guides.
local SEGMENT_W = { 56, 56, 72 }
local function BuildHome(main)
    local v = View(main)
    local box = CreateFrame("Frame", nil, v, "BackdropTemplate")
    box:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -14)
    box:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -14)
    box:SetHeight(46 + D.NEXT_STEPS * STEP_H + 8)
    Engine.ApplyGlassStyle(box, 0.9)
    Engine.RoundGlass(box, 14)
    box:SetBackdropColor(1, 0.85, 0.42, 0.07)
    box:SetBackdropBorderColor(0.91, 0.73, 0.14, 1)
    local go = Pill(box, 104, 30, L["Carry on"])
    go:SetPoint("TOPRIGHT", box, "TOPRIGHT", -10, -9)
    go:SetScript("OnClick", function() D:Hide() end)
    SetPrimary(go, true)
    local step = Muted(Text(box, "GameFontHighlightSmall", 11.5))
    step:SetPoint("RIGHT", go, "LEFT", -12, 0)
    step:SetWidth(120)
    step:SetJustifyH("RIGHT")
    step:SetWordWrap(false)
    local title = Title(Text(box, "GameFontNormal"), 15)
    title:SetPoint("TOPLEFT", box, "TOPLEFT", 12, -16)
    title:SetPoint("RIGHT", step, "LEFT", -10, 0)
    title:SetWordWrap(false)
    -- How far along the guide (Dashboard 2.0).
    local bar = Bar(box, 4)
    bar:SetPoint("TOPLEFT", box, "TOPLEFT", 12, -40)
    bar:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    local rows = {}
    for i = 1, D.NEXT_STEPS do
        local row = CreateFrame("Frame", nil, box)
        row:SetHeight(STEP_H)
        row:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -NOW_ROWS_Y - (i - 1) * STEP_H)
        row:SetPoint("RIGHT", box, "RIGHT", -8, 0)
        row.n = Text(row, "GameFontHighlightSmall", 11)
        row.n:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.n:SetWidth(30)
        row.n:SetJustifyH("CENTER")
        row.where = Muted(Text(row, "GameFontHighlightSmall", 11))
        row.where:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.where:SetWidth(150)
        row.where:SetJustifyH("RIGHT")
        row.where:SetWordWrap(false)
        row.text = Text(row, "GameFontHighlightSmall", 12.5)
        row.text:SetPoint("LEFT", row.n, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", row.where, "LEFT", -8, 0)
        row.text:SetWordWrap(false)
        rows[i] = row
    end
    -- A line for the moment (a goal, the next guide, the path at 60) and
    -- the actions that fit it.
    local line = Color(Text(box, "GameFontHighlightSmall", 11.5), SOFT)
    line:SetPoint("TOPLEFT", box, "TOPLEFT", 12, -NOW_ROWS_Y - D.NEXT_STEPS * STEP_H - 4)
    line:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    line:SetWordWrap(false)
    local actions = {}
    for i = 1, D.ACTIONS do
        local b = Pill(box, 120, 24, "")
        b:SetScript("OnClick", function(self) if self.action then self.action.run() end end)
        Tip(b, function(self) if self.action then return self.action.label, self.action.tip end end)
        b:Hide()
        actions[i] = b
    end
    v.current = { box = box, card = box, title = title, step = step, go = go, rows = rows, bar = bar, line = line, actions = actions }
    -- Picks for this session, and how long you have.
    local head = Title(Text(v, "GameFontNormal"), 14)
    head:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -18)
    head:SetText(L["Picks for this session"])
    v.head = head
    v.lengths = {}
    local prev
    for i = #D.SESSIONS, 1, -1 do
        local s = D.SESSIONS[i]
        local b = Pill(v, SEGMENT_W[i] or 60, 22, s.label)
        if prev then b:SetPoint("RIGHT", prev, "LEFT", -2, 0)
        else b:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -14) end
        b.sessionId = s.id
        b:SetScript("OnClick", function() D:SetSession(s.id) end)
        Tip(b, function() return L["How long you have"], L["The picks change with it: short guides and carrying on for a short session, dungeons and the next part of the campaign for a long one."] end)
        v.lengths[i] = b
        prev = b
    end
    v.picks = {}
    for i = 1, 4 do
        local r = PickRow(v, i)
        r:SetPoint("TOPLEFT", head, "BOTTOMLEFT", -2, -8 - (i - 1) * PICK_H)
        r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
        v.picks[i] = r
    end
    v.none = Muted(Text(v, "GameFontHighlightSmall", 12.5))
    v.none:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 6, -14)
    v.none:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.none:SetWordWrap(true)
    v.none:SetText(L["Nothing in your guides fits your level right now. Pick a kind on the left to see them all."])
    v.hiddenNote = Muted(Text(v, "GameFontHighlightSmall", 11))
    v.hiddenNote:SetWordWrap(false)
    -- Favorites and recent.
    v.shelfHead = Title(Text(v, "GameFontNormal"), 14)
    v.shelfHead:SetText(L["Favorites and recent"])
    v.shelfEmpty = Muted(Text(v, "GameFontHighlightSmall", 11.5))
    v.shelfEmpty:SetPoint("TOPLEFT", v.shelfHead, "BOTTOMLEFT", 0, -8)
    v.shelfEmpty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.shelfEmpty:SetWordWrap(true)
    v.shelfEmpty:SetText(L["Click the star on a guide's row to make it a favorite. The guides you used last show here too."])
    v.chips = {}
    v.build = BuildSpecCard(v)
    -- Your goals (Goals.lua): the ones furthest behind, a line each.
    v.goalsHead = Title(Text(v, "GameFontNormal"), 14)
    v.goalsHead:SetText(L["Your goals"])
    v.goalLines = {}
    for i = 1, GOAL_LINES do
        local fs = Color(Text(v, "GameFontHighlightSmall", 12), SOFT)
        fs:SetWordWrap(false)
        v.goalLines[i] = fs
    end
    -- Customize (5.0 #106): which panels the home shows, and their order.
    local custom = Pill(v, 96, 22, L["Customize"])
    custom:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", -PAD, 8)
    custom:SetScript("OnClick", function() D:OpenSettings(D.PANELS_SECTION) end)
    Tip(custom, function() return L["Dashboard panels"], L["Pick which panels the home shows, and their order."] end)
    v.customize = custom
    parts.home = v
    parts.current = v.current
end

-- A kind's guides, or what a search found.
local function BuildList(main)
    local v = View(main)
    v.head = Title(Text(v, "GameFontNormal"), 15)
    v.head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    v.all = Pill(v, 130, 26, L["Show all levels"])
    v.all:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -12)
    v.all:SetScript("OnClick", function()
        -- A pack's guides: back to the packs.
        if D:View() == "pack" and not D:Searching() then D:SetView("getmore"); return end
        D.showAll = not D.showAll
        D.offset = 0
        D:RefreshList()
    end)
    v.rows, v.groups = {}, {}
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 12.5))
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -LIST_TOP - 8)
    v.empty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.empty:SetWordWrap(true)
    -- Tags (GuideTags.lua, 4.5): show only the guides with the ones picked.
    local GTags = Engine.GuideTags
    if GTags and GTags.TAGS then
        v.tagsLabel = Muted(Text(v, "GameFontHighlightSmall", 11.5))
        v.tagsLabel:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 4, -LIST_TOP - 4)
        v.tagsLabel:SetText(L["Only:"])
        v.tags = {}
        local prev
        for _, t in ipairs(GTags.TAGS) do
            local b = Pill(v, math.floor(#tostring(t.label) * 6.5 + 26), 22, t.label)
            if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
            else b:SetPoint("LEFT", v.tagsLabel, "RIGHT", 8, 0) end
            b.tagId = t.id
            b:SetScript("OnClick", function()
                GTags:Toggle(t.id)
                D.offset = 0
                D:RefreshList()
            end)
            Tip(b, function() return t.label, t.tip end)
            v.tags[#v.tags + 1] = b
            prev = b
        end
    end
    v:EnableMouseWheel(true)
    v:SetScript("OnMouseWheel", function(_, delta) D:Scroll(-(delta or 0)) end)
    parts.list = v
end

local function ListRow(v, i)
    if not v.rows[i] then v.rows[i] = GuideRow(v) end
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
local CHAR_H, CHAR_PICK_H = 44, 18
local function CharRow(v, i)
    if v.rows[i] then return v.rows[i] end
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(CHAR_H)
    RowChrome(r)
    r.name = Title(Text(r, "GameFontNormal"), 13)
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 8, -7)
    r.name:SetWidth(132)
    r.name:SetWordWrap(false)
    r.level = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.level:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
    r.guide = Bright(Text(r, "GameFontHighlightSmall", 13))
    r.guide:SetPoint("TOPLEFT", r, "TOPLEFT", 146, -7)
    r.guide:SetWidth(170)
    r.guide:SetWordWrap(false)
    r.step = Muted(Text(r, "GameFontHighlightSmall", 12))
    r.step:SetPoint("TOPLEFT", r.guide, "BOTTOMLEFT", 0, -3)
    r.chevron = r:CreateTexture(nil, "ARTWORK")
    r.chevron:SetSize(14, 14)
    r.chevron:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.chevron:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    r.chevron:SetVertexColor(0.66, 0.52, 0.17)
    r.nextHead = Muted(Text(r, "GameFontHighlightSmall", 11))
    r.nextHead:SetPoint("TOPLEFT", r, "TOPLEFT", 326, -7)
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
    local head = Title(Text(v, "GameFontNormal"), 15)
    head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    head:SetText(L["Your characters"])
    v.rows, v.lines = {}, {}
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 12.5))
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
    v.head = Title(Text(v, "GameFontNormal"), 15)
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
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 12.5))
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -LIST_TOP - 36)
    v.empty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.empty:SetWordWrap(true)
    v.empty:SetText(L["You have every guide pack."])
    v.rows = {}
    parts.getmore = v
end

local GETMORE_ROWS, GETMORE_H = 11, 42
local function PackRow(v, i)
    if v.rows[i] then return v.rows[i] end
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(GETMORE_H)
    r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -LIST_TOP - 28 - (i - 1) * GETMORE_H)
    r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    RowChrome(r)
    r.title = Bright(Text(r, "GameFontHighlight", 13.5))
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
        lines[#lines + 1] = { text = L["Click to see every guide in it."], color = "gold" }
        return p.name, lines
    end, "ANCHOR_RIGHT")
    r:SetScript("OnClick", function(self) if self.pack then D:ShowPack(self.pack.addon) end end)
    v.rows[i] = r
    return r
end

-- Settings (5.0: every setting is here; the old settings window is gone): a
-- box to find a setting, and a row per section. A click on a section shows
-- its settings with their switches, choices, sliders and buttons; Back goes
-- back to the sections.
local function BuildSettings(main)
    local v = View(main)
    local head = Title(Text(v, "GameFontNormal"), 15)
    head:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -18)
    head:SetText(L["Settings"])
    v.head = head
    local back = Pill(v, 96, 26, L["Back"])
    back:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -12)
    back:SetScript("OnClick", function() D:OpenSettingsSection(nil) end)
    Tip(back, function() return L["Back"], L["Every section of the settings."] end)
    back:Hide()
    v.back = back
    v.all = back -- older name
    local find = SearchField(v, 30, L["Find a setting: arrow, sound, auto accept..."])
    find:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -48)
    find:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -48)
    find.edit:SetScript("OnTextChanged", function(self)
        find.SyncHint()
        D:SetSettingsQuery(self:GetText() or "")
    end)
    find.edit:SetScript("OnTabPressed", function(self)
        self:ClearFocus()
        D.focusRegion = self
        D:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
    end)
    -- Enter opens the first section found (or the section of the first setting).
    find.edit:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local first = D.settingCards and D.settingCards[1]
        if first and first.click and (D.settingsQuery or ""):match("%S") then first.click() end
    end)
    v.find = find
    v.empty = Muted(Text(v, "GameFontHighlightSmall", 12.5))
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -SETTINGS_TOP - 8)
    v.empty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    v.empty:SetWordWrap(true)
    v.empty:SetText(L["No setting matches that. Try a shorter word."])
    v.more = Muted(Text(v, "GameFontHighlightSmall", 11))
    v.more:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", -PAD, 10)
    v.more:SetJustifyH("RIGHT")
    v:EnableMouseWheel(true)
    v:SetScript("OnMouseWheel", function(_, delta)
        D.settingsOffset = math.max(0, (D.settingsOffset or 0) - (delta or 0))
        D:RefreshSettings()
    end)
    v.rows = {}
    v.cards = v.rows -- older name
    parts.settings = v
end

-- After a setting changes from its row: the row and the rest of the
-- dashboard show it.
local function SettingChanged()
    D:RefreshSettings()
    D:RefreshRight()
end

local SETTING_BUTTONS = 5
local function SettingsRow(v, i)
    if v.rows[i] then return v.rows[i] end
    local r = CreateFrame("Button", nil, v)
    r:SetHeight(SETTINGS_H)
    r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -SETTINGS_TOP - (i - 1) * SETTINGS_H)
    r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    RowChrome(r)
    r.chevron = r:CreateTexture(nil, "ARTWORK")
    r.chevron:SetSize(14, 14)
    r.chevron:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.chevron:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    r.chevron:SetVertexColor(0.66, 0.52, 0.17)
    r.title = Bright(Text(r, "GameFontHighlight", 13.5))
    r.title:SetWordWrap(false)
    r.blurb = Muted(Text(r, "GameFontHighlightSmall", 11.5))
    r.blurb:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.blurb:SetWordWrap(false)
    -- The controls; a row shows the one its setting needs.
    r.switch = Switch(r)
    r.switch:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.switch:SetScript("OnClick", function(self)
        local spec = r.spec
        if not (spec and spec.set) then return end
        spec.set(not spec.get())
        self:SetOn(spec.get())
        SettingChanged()
    end)
    r.choice = Pill(r, 120, 24, "")
    r.choice:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.choice:SetScript("OnClick", function()
        local spec = r.spec
        if spec and spec.click then spec.click(); SettingChanged() end
    end)
    r.action = Pill(r, 120, 24, "")
    r.action:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.action:SetScript("OnClick", function()
        local spec = r.spec
        if not (spec and spec.run) then return end
        local ok, err = pcall(spec.run)
        if not ok then Engine:ReportError("dashboard setting", err) end
        SettingChanged()
    end)
    -- A command (the Commands section) can be pinned (9263).
    r.pin = Pill(r, 60, 22, L["Pin"])
    r.pin:SetPoint("RIGHT", r.action, "LEFT", -6, 0)
    r.pin:SetScript("OnClick", function()
        local spec = r.spec
        if not (spec and spec.pin) then return end
        local ok, why = spec.pin.toggle()
        if not ok and why == "full" and parts and parts.note then
            parts.note:SetText((L["You can pin %d commands. Unpin one first."]):format(Engine.DashboardSettings.PIN_MAX))
        end
        SettingChanged()
    end)
    Tip(r.pin, function() return L["Pin"], L["Pinned commands come first here, in the side panel and on the home, with a word on when they won't do much."] end)
    r.slider = Engine.CreateGlassSlider(r)
    r.slider:SetWidth(170)
    r.slider:SetPoint("RIGHT", r, "RIGHT", -12, 0)
    if r.slider.SetObeyStepOnDrag then r.slider:SetObeyStepOnDrag(true) end
    r.slider.Low:SetText(""); r.slider.High:SetText(""); r.slider.Text:SetText("")
    r.slider:SetScript("OnValueChanged", function(_, value)
        local spec = r.spec
        if r.filling or not (spec and spec.set) then return end
        spec.set(value)
        r.title:SetText(spec.text and spec.text(spec.get()) or spec.label)
    end)
    r.buttons = {}
    for n = 1, SETTING_BUTTONS do
        local b = Pill(r, 30, 22, "")
        local dot = b:CreateTexture(nil, "OVERLAY")
        dot:SetSize(10, 10)
        dot:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.dot = dot
        b:SetScript("OnClick", function(self)
            local item = self.item
            if not (item and item.run) then return end
            local ok, err = pcall(item.run)
            if not ok then Engine:ReportError("dashboard setting", err) end
            SettingChanged()
        end)
        Tip(b, function(self) if self.item then return self.item.tip or self.item.label end end)
        r.buttons[n] = b
    end
    -- Dashboard panels: up and down beside the switch.
    r.down = Pill(r, 52, 22, L["Down"])
    r.down:SetPoint("RIGHT", r.switch, "LEFT", -8, 0)
    r.up = Pill(r, 44, 22, L["Up"])
    r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
    -- Full or Compact, for the workspace in use (9265).
    r.density = Pill(r, 74, 22, "")
    r.density:SetPoint("RIGHT", r.up, "LEFT", -6, 0)
    r.density:SetScript("OnClick", function()
        local spec = r.spec
        if spec and spec.density then spec.density.toggle(); SettingChanged(); D:RefreshMain() end
    end)
    Tip(r.density, function() return L["Full or compact"], L["Compact shows only the first few lines of this panel. Each workspace keeps its own."] end)
    for _, pair in ipairs({ { r.up, -1 }, { r.down, 1 } }) do
        pair[1]:SetScript("OnClick", function()
            local spec = r.spec
            if spec and spec.move and spec.move(pair[2]) then SettingChanged() end
        end)
    end
    r:SetScript("OnClick", function(self)
        local def, spec = self.def, self.spec
        if spec and spec.kind == "toggle" then
            spec.set(not spec.get()); SettingChanged()
        elseif spec and spec.kind == "choice" then
            spec.click(); SettingChanged()
        elseif def and def.click and not spec then
            def.click()
        end
    end)
    Tip(r, function(self)
        local spec = self.spec
        if spec and spec.tip then return spec.label, L[spec.tip] end
    end)
    v.rows[i] = r
    return r
end

-- How wide a row's control is, after placing it.
local function FillControl(r, spec)
    r.chevron:Hide(); r.switch:Hide(); r.choice:Hide(); r.action:Hide(); r.slider:Hide(); r.pin:Hide()
    r.up:Hide(); r.down:Hide(); r.density:Hide()
    for _, b in ipairs(r.buttons) do b.item = nil; b:Hide() end
    if not spec then r.chevron:Show(); return 14 end
    local kind = spec.kind
    if kind == "toggle" or kind == "panel" then
        r.switch:SetOn(spec.get())
        r.switch:Show()
        if kind == "panel" then
            r.up:SetShown(not spec.first)
            r.down:SetShown(not spec.last)
            if spec.density then
                r.density:SetText(spec.density.text() or "")
                r.density:Show()
                return 30 + 8 + 52 + 4 + 44 + 6 + 74
            end
            return 30 + 8 + 52 + 4 + 44
        end
        return 30
    elseif kind == "choice" then
        local text = spec.text() or ""
        r.choice:SetText(text)
        r.choice:SetWidth(math.max(80, math.floor(#tostring(text) * 6.4 + 28)))
        r.choice:Show()
        return r.choice:GetWidth() or 120
    elseif kind == "action" then
        r.action:SetText(spec.button or "")
        r.action:SetWidth(math.max(80, math.floor(#tostring(spec.button or "") * 6.4 + 28)))
        r.action:Show()
        if spec.pin then
            r.pin:SetText(spec.pin.get() and L["Unpin"] or L["Pin"])
            r.pin:Show()
            return (r.action:GetWidth() or 120) + 6 + 60
        end
        return r.action:GetWidth() or 120
    elseif kind == "slider" then
        r.filling = true
        r.slider:SetMinMaxValues(spec.min, spec.max)
        r.slider:SetValueStep(spec.step)
        r.slider:SetValue(spec.get())
        r.filling = nil
        r.slider:Show()
        return 170 + 4
    elseif kind == "buttons" then
        local x, prev = 0, nil
        for n = #spec.items, 1, -1 do
            local item, b = spec.items[n], r.buttons[n]
            if b then
                b.item = item
                local w = item.color and 30 or math.max(60, math.floor(#tostring(item.label or "") * 6.4 + 24))
                b:SetWidth(w)
                b:SetText(item.color and "" or (item.label or ""))
                if item.color then
                    b.dot:SetColorTexture(item.color[1], item.color[2], item.color[3], 1)
                    b.dot:Show()
                else
                    b.dot:Hide()
                end
                b:ClearAllPoints()
                if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("RIGHT", r, "RIGHT", -8, 0) end
                b:Show()
                prev = b
                x = x + w + 4
            end
        end
        return x
    end
    return 0
end

local function Build()
    if frame then return frame end
    parts = {}
    frame = CreateFrame("Frame", "AetherGuideDashboard", UIParent)
    frame:SetSize(D.WIDTH, D.HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(D.MIN_WIDTH, D.HEIGHT, D.WIDTH, D.HEIGHT)
    else
        if frame.SetMinResize then frame:SetMinResize(D.MIN_WIDTH, D.HEIGHT) end
        if frame.SetMaxResize then frame:SetMaxResize(D.WIDTH, D.HEIGHT) end
    end
    frame:EnableMouse(true)
    local saved = DB().panels and DB().panels.dashboard
    if type(saved) == "table" and saved[1] then
        frame:SetPoint(saved[1], UIParent, saved[2] or saved[1], tonumber(saved[3]) or 0, tonumber(saved[4]) or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "AetherGuideDashboard") end
    BuildPill()
    -- One glass panel under the pill: the rail, the main area and Right now.
    local panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(PILL_H + GAP))
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    Engine.ApplyGlassStyle(panel, 0.92)
    Engine.RoundGlass(panel, 16)
    parts.panel = panel
    BuildRail(panel)
    local main = CreateFrame("Frame", nil, panel)
    parts.main = main
    BuildRight(panel)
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
    -- Drag the bottom right corner to make it narrower (Right now folds away).
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() if not DB().locked then frame:StartSizing("RIGHT") end end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        D:SaveWidth(frame:GetWidth())
        SavePosition(frame)
        if frame:IsShown() then D:RefreshMain() end
    end)
    parts.grip = grip
    frame:SetScript("OnSizeChanged", function(self, w) D:ApplyLayout(w) end)
    -- Keys while it's open: 1-4 start a pick on For you, Escape closes.
    -- Other keys go on to the game. In combat the game won't let the window
    -- hold keys back, so they all go on.
    frame:SetScript("OnKeyDown", function(self, key)
        local handled = D:Key(key)
        if self.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then
            self:SetPropagateKeyboardInput(not handled)
        end
    end)
    frame:SetScript("OnHide", function()
        if parts.list then ReleaseList(parts.list) end
        if Engine.Atlas and Engine.Atlas.Forget then Engine.Atlas:Forget() end
        if parts.focusRing then parts.focusRing:Hide() end
        D.focusRegion = nil
        if parts.search then parts.search:ClearFocus() end
        if parts.settings and parts.settings.find then parts.settings.find.edit:ClearFocus() end
    end)
    -- Hearthstone and the rest change while it's open.
    local since = 0
    -- Guarded: a broken card is reported once, not every 5 seconds.
    local refresh = Engine:Guard("dashboard refresh", function() D:RefreshRight() end)
    frame:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 5 then since = 0; refresh() end
    end)
    frame:Hide()
    return frame
end

---------------------------------------------------------------------------
-- Layout: the width, and folding Right now away when it's narrow
---------------------------------------------------------------------------
-- The width to open at: yours if you made it narrower, and never wider than
-- the screen (after the window's scale).
function D:FitWidth()
    local saved = tonumber(DB().panels and DB().panels.dashboardWidth)
    local w = math.max(D.MIN_WIDTH, math.min(D.WIDTH, saved or D.WIDTH))
    local screen = tonumber(GetScreenWidth and GetScreenWidth())
    local scale = frame and frame.GetScale and tonumber(frame:GetScale()) or 1
    if screen and screen > 0 and scale and scale > 0 then w = math.min(w, (screen - 40) / scale) end
    return math.floor(w)
end

-- The window's scale for a screen height (in UI units, after the game's UI
-- scale): whole when the window fits with a margin, smaller when a large UI
-- scale leaves less room (9051), never under D.MIN_SCALE. Pure.
D.MIN_SCALE = 0.6
function D.ScaleFor(screenH, height)
    screenH, height = tonumber(screenH), tonumber(height) or D.HEIGHT
    if not screenH or screenH <= 0 then return 1 end
    local room = screenH - 40
    if room >= height then return 1 end
    return math.max(D.MIN_SCALE, math.floor(room / height * 100) / 100)
end

-- Fit the open window to the screen: its scale, then its width.
function D:FitToScreen()
    if not frame then return end
    local screenH = tonumber(Plain(GetScreenHeight and GetScreenHeight()))
    if frame.SetScale then frame:SetScale(D.ScaleFor(screenH)) end
    frame:SetWidth(self:FitWidth())
    self:ApplyLayout(frame:GetWidth())
end

function D:SaveWidth(w)
    if not (AetherGuideDB and tonumber(w)) then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    AetherGuideDB.panels.dashboardWidth = math.floor(tonumber(w))
end

-- Lays the columns out for a width: Right now beside the guides, or folded
-- behind the pill's Right now button when the window is narrow.
function D:ApplyLayout(w)
    if not parts then return end
    w = tonumber(w) or (frame and tonumber(frame:GetWidth())) or D.WIDTH
    if w <= 0 then w = D.WIDTH end
    self.width = w
    local narrow = D.IsNarrow(w)
    local changed = narrow ~= self.narrow
    self.narrow = narrow
    if not narrow then self.rightOpen = false end
    local main, right, panel = parts.main, parts.right, parts.panel
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", panel, "TOPLEFT", D.RAIL + 1, 0)
    main:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", narrow and 0 or -D.RIGHT, 0)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(D.RIGHT)
    if narrow then
        right.solid:Show()
        right:SetFrameLevel((main:GetFrameLevel() or 1) + 20)
        right:SetShown(self.rightOpen and true or false)
    else
        right.solid:Hide()
        right:Show()
    end
    parts.rightToggle:SetShown(narrow)
    -- The pill: who you are gets narrower, the search box takes what's left.
    local whoW = narrow and WHO_W_NARROW or WHO_W
    parts.who:SetWidth(whoW)
    local box = parts.searchBox
    box:ClearAllPoints()
    box:SetPoint("LEFT", parts.pill, "LEFT", 50 + whoW + 12, 0)
    box:SetPoint("RIGHT", narrow and parts.rightToggle or parts.charactersButton, "LEFT", -10, 0)
    local buttons = 8 + 30 + 6 + 30 + 6 + 84 + 6 + 112 + (narrow and (6 + 92) or 0)
    local searchW = w - (50 + whoW + 12) - buttons - 10
    local tag = searchW >= 320
    parts.enterTag:SetShown(tag)
    parts.hint:ClearAllPoints()
    parts.hint:SetPoint("LEFT", box, "LEFT", 30, 0)
    if tag then parts.hint:SetPoint("RIGHT", parts.enterTag, "LEFT", -8, 0)
    else parts.hint:SetPoint("RIGHT", box, "RIGHT", -12, 0) end
    -- While the corner is dragged, only folding or unfolding redraws.
    if changed and frame and frame:IsShown() then self:RefreshMain() end
end

-- The main area's width now.
function D:MainWidth()
    return (self.width or D.WIDTH) - D.RAIL - 1 - (self.narrow and 0 or D.RIGHT)
end

-- Folded: the pill's Right now button shows it over the guides, or hides it.
function D:ToggleRight()
    if not (parts and self.narrow) then return end
    self.rightOpen = not self.rightOpen
    parts.right:SetShown(self.rightOpen)
    if self.rightOpen then self:RefreshRight() end
    self:RefreshPill()
end

---------------------------------------------------------------------------
-- Filling it in
---------------------------------------------------------------------------
-- What the main area shows: "foryou", a kind, "characters", "settings" or
-- "getmore" (the packs you don't have).
-- A search with text shows what it found, whatever the view.
D.view = "foryou"
local function KnownView(id)
    if id == "characters" or id == "settings" or id == "getmore" or id == "pack" then return true end
    for _, def in ipairs(D.KINDS) do if def.id == id then return true end end
    return false
end
function D:View() return self.view or "foryou" end
function D:Kind()
    local v = self:View()
    if v == "characters" or v == "settings" or v == "getmore" or v == "pack" then return nil end
    return v
end
function D:Searching() return (self.query or ""):match("%S") ~= nil end

function D:Entries()
    self.entries = self.entries or D.Collect()
    return self.entries
end

-- Changes the view; the search boxes empty.
function D:SetView(id)
    if not KnownView(id) then id = "foryou" end
    self.view = id
    self.showAll = false
    self.offset, self.charOffset, self.settingsOffset = 0, 0, 0
    if id ~= "characters" then self.openChar = nil end
    if parts and parts.note then parts.note:SetText("") end
    if parts and parts.search and (parts.search:GetText() or "") ~= "" then
        parts.search:SetText("") -- calls SetQuery("") and refreshes
    end
    self.query = ""
    self.hits = nil
    self.know = nil
    if parts and parts.settings and (parts.settings.find.edit:GetText() or "") ~= "" then
        parts.settings.find.edit:SetText("")
    end
    self.settingsQuery = ""
    self.settingsSection = nil
    self:RefreshMain()
end

-- Characters and Settings: a click opens it, a second goes back home.
function D:ToggleView(id)
    if self:View() == id and not self:Searching() then self:SetView("foryou") else self:SetView(id) end
end

-- Titles, blurbs and kinds match at once; steps (quests, NPCs, zones) a
-- moment after typing stops, since that looks through every loaded guide.
function D:SetQuery(q)
    q = q or ""
    if q == (self.query or "") then return end
    self.query = q
    self.offset = 0
    self.hits = nil
    self.know = nil
    if parts and parts.note then parts.note:SetText("") end
    self:RefreshMain()
    if #q < 3 then return end
    local function Look()
        if self.query ~= q then return end
        self.hits = D.StepHits(q)
        local KC = Engine.KnowledgeCenter
        if KC and KC.ForDashboardAsync then
            -- A provider a frame (9043); a newer query cancels this one.
            pcall(KC.ForDashboardAsync, KC, q, function(found)
                if self.query ~= q then return end
                self.know = found
                self:RefreshMain()
            end)
        elseif KC then
            local ok, found = pcall(KC.ForDashboard, KC, q)
            self.know = ok and found or nil
        end
        self:RefreshMain()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.3, Look) else Look() end
end

-- Enter in the search box: starts the top result (or goes back to the guide
-- you're on when that's it). True when something was started.
function D:StartTop()
    if not self:Searching() then return false end
    if self.hits == nil and #(self.query or "") >= 3 then self.hits = D.StepHits(self.query) end
    local top = D.Search(self:Entries(), self.query, self.hits)[1]
    if not top then
        -- No guide: the Knowledge Center's top result, when it can do something.
        local KC = Engine.KnowledgeCenter
        if KC and self.know == nil and #(self.query or "") >= 3 then self.know = KC:ForDashboard(self.query) end
        local k = self.know and self.know[1]
        if KC and k and KC.CanAct(k) then return KC:Act(k) end
        return false
    end
    local h = self.hits and self.hits[top.id]
    self:Press(top, parts and parts.note, type(h) == "table" and h.have and h or nil)
    return true
end

-- A pick by its number on For you (the keys 1-4).
function D:StartPick(n)
    local p = self.picks and self.picks[n]
    if not p then return false end
    self:Press(p.entry, parts and parts.note)
    return true
end

---------------------------------------------------------------------------
-- Keyboard navigation (9.0 9261): Tab and Shift-Tab move between the
-- dashboard's controls in a fixed order (the search box and the pill's
-- buttons, the rail, the view's own controls top to bottom, then Right
-- now's switches); a bright frame shows which one has the focus, with its
-- tooltip; Enter or Space uses it. In a text box Tab moves on too. In
-- combat every key goes to the game, as before.
---------------------------------------------------------------------------
local function Shown(r) return r ~= nil and r.IsShown ~= nil and r:IsShown() == true end
local function Click(b)
    local fn = b and b.GetScript and b:GetScript("OnClick")
    if fn then fn(b, "LeftButton") elseif b and b.Click then b:Click() end
end
local function Label(r)
    local t = r and ((r.label and r.label.GetText and r.label:GetText()) or (r.title and r.title.GetText and r.title:GetText())
        or (r.text and type(r.text) == "table" and r.text.GetText and r.text:GetText()) or (r.GetText and r:GetText()))
    return type(t) == "string" and t or ""
end

-- The controls Tab goes through now, in order: { { region, label, edit, use } }.
function D:FocusList()
    local out = {}
    if not (parts and frame and frame:IsShown()) then return out end
    local function Add(r, opts)
        if not Shown(r) then return end
        opts = opts or {}
        out[#out + 1] = { region = r, label = opts.label or Label(r), edit = opts.edit, use = opts.use or function() Click(r) end }
    end
    Add(parts.search, { edit = true, label = L["Search guides, quests or NPCs"] })
    Add(parts.helpButton, { label = L["Help"] })
    Add(parts.rightToggle); Add(parts.charactersButton); Add(parts.settingsButton); Add(parts.close, { label = L["Close"] })
    local rail = parts.rail
    for _, b in ipairs(rail and rail.kinds or {}) do Add(b) end
    if rail then Add(rail.more) end
    local view = self:Searching() and "list" or self:View()
    if view ~= "foryou" and view ~= "characters" and view ~= "settings" and view ~= "getmore" then view = "list" end
    if view == "foryou" then
        local v = parts.home
        if Shown(v.current.box) then
            Add(v.current.go)
            for _, b in ipairs(v.current.actions) do Add(b) end
        end
        for _, b in ipairs(v.lengths) do Add(b) end
        for _, r in ipairs(v.picks) do if Shown(r) then Add(r.btn, { label = Label(r) }) end end
        for _, b in ipairs(v.chips) do Add(b) end
        for _, b in ipairs(v.sectionChips or {}) do Add(b) end
        Add(v.customize)
    elseif view == "list" then
        local v = parts.list
        Add(v.all)
        for _, b in ipairs(v.tags or {}) do Add(b) end
        for _, r in ipairs(v.rows) do if Shown(r) then Add(r.btn, { label = Label(r) }) end end
    elseif view == "settings" then
        local v = parts.settings
        Add(v.back)
        Add(v.find.edit, { edit = true, label = L["Find a setting"] })
        for _, r in ipairs(v.rows) do
            if Shown(r) then
                local spec = r.spec
                local use
                if spec and (spec.kind == "toggle" or spec.kind == "panel") then use = function() Click(r.switch) end
                elseif spec and spec.kind == "choice" then use = function() Click(r.choice) end
                elseif spec and spec.kind == "action" then use = function() Click(r.action) end
                elseif spec and spec.kind == "buttons" then use = function() Click(r.buttons[1]) end
                elseif spec and spec.kind == "slider" then use = function() end end
                Add(r, { label = Label(r), use = use })
            end
        end
    else
        local v = parts[view]
        for _, r in ipairs(v and v.rows or {}) do Add(r) end
    end
    local right = parts.right
    if Shown(right) and not (self.narrow and not self.rightOpen) then
        for _, q in ipairs(right.quick or {}) do Add(q.switch, { label = Label(q) }) end
    end
    return out
end

local function Ring()
    if parts.focusRing then return parts.focusRing end
    local ring = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    if ring.SetBackdrop then ring:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 }) end
    ring:SetFrameStrata("TOOLTIP")
    ring:EnableMouse(false)
    ring:Hide()
    parts.focusRing = ring
    return ring
end

-- Draw the focus frame round a control (bright: yellow with high contrast).
function D:ShowFocus(item)
    local ring = Ring()
    if not item then
        ring:Hide()
        self.focusRegion = nil
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
        return
    end
    local r = item.region
    local A = Engine.Access
    local c = (A and A.HighContrast and A:HighContrast()) and A.HIGH_CONTRAST.arrow or { 1, 0.85, 0.3, 1 }
    if ring.SetBackdropBorderColor then ring:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", r, "TOPLEFT", -3, 3)
    ring:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 3, -3)
    ring:Show()
    self.focusRegion, self.focusLabel = r, item.label
    -- Its tooltip, as if the mouse were on it.
    local enter = r.GetScript and r:GetScript("OnEnter")
    if enter then pcall(enter, r) end
    if item.edit then r:SetFocus() end
end

-- Move the focus: +1 next, -1 back. Returns the control now in focus.
function D:FocusMove(delta)
    local list = self:FocusList()
    if #list == 0 then self:ShowFocus(nil); return nil end
    local at = 0
    for i, item in ipairs(list) do if item.region == self.focusRegion then at = i end end
    local i
    if at == 0 then i = (delta or 1) >= 0 and 1 or #list
    else i = (at - 1 + (delta or 1)) % #list + 1 end
    local was = self.focusRegion
    if was and was.ClearFocus and was ~= list[i].region then was:ClearFocus() end
    self:ShowFocus(list[i])
    return list[i]
end

-- Use the control in focus (Enter or Space). True when there was one.
function D:FocusActivate()
    for _, item in ipairs(self:FocusList()) do
        if item.region == self.focusRegion then
            if item.edit then item.region:SetFocus(); return true end
            local ok, err = pcall(item.use)
            if not ok then Engine:ReportError("dashboard key", err) end
            -- The control may have gone (a view changed): keep the frame on what's there.
            local still = false
            for _, it in ipairs(self:FocusList()) do if it.region == self.focusRegion then still = true; self:ShowFocus(it) end end
            if not still then self:ShowFocus(nil) end
            return true
        end
    end
    return false
end

-- A key while the window is open: true when the dashboard used it.
function D:Key(key)
    key = tostring(key or "")
    -- In combat every key goes on to the game (Escape still closes it, as
    -- one of the game's own windows).
    if InCombatLockdown and InCombatLockdown() then return false end
    if key == "ESCAPE" then self:Hide(); return true end
    if key == "TAB" then
        self:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
        return true
    end
    if (key == "ENTER" or key == "SPACE") and self.focusRegion then return self:FocusActivate() end
    local n = tonumber(key:match("^NUMPAD(%d)$") or key:match("^(%d)$"))
    if n and n >= 1 and n <= 4 and self:View() == "foryou" and not self:Searching() then
        return self:StartPick(n)
    end
    return false
end

-- Every guide in a pack you don't have (from Get more guides).
function D:ShowPack(addon)
    if not addon then return end
    self:SetView("pack")
    self.packAddon = addon
    self:RefreshMain()
end

function D:SetSettingsQuery(q)
    q = q or ""
    if q == (self.settingsQuery or "") then return end
    self.settingsQuery = q
    self.settingsOffset = 0
    self:RefreshSettings()
end

function D:Scroll(rows)
    self.offset = math.max(0, (self.offset or 0) + (rows or 0))
    self:RefreshList()
end

-- The guides a list shows now, in order (for tests too): the search's, or
-- the kind's (at your level, then the rest when Show all levels is on).
function D:Shown()
    local entries = self:Entries()
    local kind = self:Kind()
    if not self:Searching() then
        if self:View() == "pack" then return D.PackContents(self.packAddon) end
        if not kind or kind == "foryou" then
            local out = {}
            for _, p in ipairs(self.picks or D.Picks(entries)) do out[#out + 1] = p.entry end
            return out
        end
    end
    -- The list's own rows, in order (tags picked included).
    local out = {}
    for _, l in ipairs(self:Lines()) do if l.entry then out[#out + 1] = l.entry end end
    return out
end

-- The list's lines: group headings, rows and an empty note. A guide found
-- by one of its steps says which step ({ entry, line }).
function D:Lines()
    local lines = {}
    local entries = self:Entries()
    -- Tags picked (GuideTags.lua): only the guides with all of them.
    local GTags = Engine.GuideTags
    local tagged = GTags and GTags.AnyPicked() and (self:Searching() or self:View() ~= "pack")
    local function Tagged(list)
        if not tagged then return list end
        local out = {}
        for _, e in ipairs(list) do if GTags.Passes(e) then out[#out + 1] = e end end
        return out
    end
    local noneTagged = L["No guide here has all the tags you picked. A guide that isn't loaded yet only has the tags its kind gives."]
    if self:Searching() then
        local found = Tagged(D.Search(entries, self.query, self.hits))
        local words = Words(self.query)
        lines[#lines + 1] = { group = (L["%d found"]):format(#found) }
        for _, e in ipairs(found) do
            local h = self.hits and self.hits[e.id]
            h = type(h) == "table" and h or nil
            local line = h and (h.have or not HasAll(EntryText(e), words)) and h.line or nil
            lines[#lines + 1] = { entry = e, line = line, hit = h and h.have and e.owned and h or nil }
        end
        -- Everything else the Knowledge Center found (NPCs, vendors, recipes,
        -- settings, commands...), under the guides.
        local know = self.know or {}
        if #found == 0 then
            lines = #know > 0 and {} or { { empty = tagged and noneTagged or L["No guide matches that. Try a zone, quest or NPC name."] } }
        end
        if #know > 0 then
            lines[#lines + 1] = { group = (L["Also found (%d)"]):format(#know) }
            for _, k in ipairs(know) do lines[#lines + 1] = { know = k } end
        end
        return lines
    end
    if self:View() == "pack" then
        local all = D.PackContents(self.packAddon)
        local mine, other = 0, 0
        for _, e in ipairs(all) do if e.forYou then mine = mine + 1 else other = other + 1 end end
        if mine > 0 then lines[#lines + 1] = { group = (L["For this character (%d)"]):format(mine) } end
        for _, e in ipairs(all) do
            if e.forYou then lines[#lines + 1] = { entry = e, line = D.PackLine(e) } end
        end
        if other > 0 then lines[#lines + 1] = { group = (L["For other classes or the other faction (%d)"]):format(other) } end
        for _, e in ipairs(all) do
            if not e.forYou then lines[#lines + 1] = { entry = e, line = D.PackLine(e), dim = true } end
        end
        if #all == 0 then lines[1] = { empty = L["No guides listed for this pack."] } end
        return lines
    end
    local near, rest = D.Groups(entries, self:Kind())
    near, rest = Tagged(near), Tagged(rest)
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
            or (tagged and noneTagged) or L["No guides of this kind in your packs yet."] }
    end
    return lines
end

function D:RefreshPill()
    if not parts then return end
    parts.who:SetText(D.WhoLine())
    local level = PlayerLevel()
    local pct = D.LevelProgress(level, Plain(UnitXP and UnitXP("player")), Plain(UnitXPMax and UnitXPMax("player")))
    local eta = level < 60 and D.ToSixtyText() or nil
    local whoW = self.narrow and WHO_W_NARROW or WHO_W
    local barW = eta and math.max(30, whoW - 112) or whoW
    parts.levelBar:SetWidth(barW)
    parts.levelBar:SetPercent(pct, barW)
    parts.eta:SetText(eta or "")
    parts.eta:SetShown(eta ~= nil)
    -- Characters, with how many there are.
    local n = 0
    local P = Engine.Packs
    if P and P.Characters then
        local ok, list = pcall(P.Characters, P)
        n = ok and type(list) == "table" and #list or 0
    end
    parts.charactersButton.badge = n
    parts.charactersButton:SetText(n > 0 and ("%s  |cffe8b923%d|r"):format(L["Characters"], n) or L["Characters"])
    local v = self:Searching() and "" or self:View()
    for _, b in ipairs({ { parts.charactersButton, "characters" }, { parts.settingsButton, "settings" } }) do
        if v == b[2] then SetDim(b[1]); b[1].on = true
        else SetPrimary(b[1], false); b[1].on = nil end
    end
    if self.rightOpen then SetDim(parts.rightToggle); parts.rightToggle.on = true
    else SetPrimary(parts.rightToggle, false); parts.rightToggle.on = nil end
end

function D:RefreshRail()
    if not parts then return end
    local entries = self:Entries()
    local counts = D.Counts(entries)
    local current = (not self:Searching()) and self:View() or nil
    local rail, slot = parts.rail, 0
    local function Place(b, on)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", rail, "TOPLEFT", 6, -10 - slot * 31)
        b:SetPoint("RIGHT", rail, "RIGHT", -6, 0)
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
        D.FitRailLabel(b)
        local on = b.kindId == current
        b.hidden = (n == 0 and not on) or nil
        if b.hidden then b.selected = false; b:Hide() else Place(b, on) end
    end
    rail.more.wanted = D.WantsMore(entries, counts)
    local inMore = current == "getmore" or current == "pack"
    if rail.more.wanted or inMore then Place(rail.more, inMore) else rail.more:Hide() end
end
D.RefreshLeft = D.RefreshRail -- older name

-- Right now: the rows, the switches and what's new.
function D:RefreshRight()
    if not (parts and parts.right) then return end
    local r = parts.right
    local rows = D.RightNowRows(D.ReadRightNow())
    self.rightRows = rows
    for i, slot in ipairs(r.status) do
        local row = rows[i]
        if row then
            slot.id, slot.tone = row.id, row.tone
            slot.label:SetText(row.label)
            -- A warning gets "!" as well as its colour.
            local value = row.value
            if row.tone == "warn" and Engine.Access and Engine.Access.Mark then value = Engine.Access:Mark(value, "warn") end
            slot.value:SetText(value)
            Color(slot.value, TONES[row.tone] or BRIGHT)
            slot.label:Show(); slot.value:Show()
        else
            slot.id, slot.tone = nil, nil
            slot.label:Hide(); slot.value:Hide()
        end
    end
    for _, q in ipairs(r.quick) do q.switch:SetOn(q.def.get()) end
    local news = self.news or {}
    if #news == 0 then
        r.news:Hide()
    else
        local lines, height = {}, 0
        for i, n in ipairs(news) do
            if i > 4 then lines[#lines + 1] = (L["and %d more"]):format(#news - 4); break end
            lines[#lines + 1] = D.NewLine(n)
        end
        for _, l in ipairs(lines) do height = height + 14 * math.max(1, math.ceil(#l / 32)) end
        r.news.body:SetText(table.concat(lines, "\n"))
        r.news:SetHeight(36 + height)
        r.news:Show()
    end
end

-- Fills the Your build card; returns the room it takes at the top (0 when
-- it's hidden).
function D:RefreshBuildCard(v)
    local card = v.build
    if not card then return 0 end
    local ok, info = pcall(D.BuildCard, PlayerLevel())
    if not ok then info = nil end
    self.buildCard = info
    local chosen, pick, pack = info and info.state == "chosen", info and info.state == "pick", info and info.state == "pack"
    card.icon:SetShown(chosen); card.name:SetShown(chosen); card.next:SetShown(chosen)
    card.advice:SetShown(chosen and info.advice ~= nil or false)
    for _, b in pairs(card.links) do b:SetShown(chosen) end
    card.head:SetShown(pick); card.sub:SetShown(pick)
    card.note:SetShown(pack)
    for _, b in ipairs(card.specs) do b:Hide(); b.specId = nil end
    if not info then card:Hide(); return 0 end
    local h
    if chosen then
        local coords = CLASS_ICON_TCOORDS and info.class and CLASS_ICON_TCOORDS[info.class]
        if coords then
            card.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            card.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        else
            card.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_11")
            card.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
        end
        card.name:SetText(info.name)
        card.next:SetText(info.next)
        -- Rotation and Macros only when the pack has cards for your class.
        local CC = Engine.ClassCards
        local data = CC and CC:Data(false)
        local has = data and data[info.class or ""] ~= nil
        card.links.rotation:SetShown(has and true or false)
        card.links.macros:SetShown(has and true or false)
        h = 34
        if info.advice then
            card.advice:SetText(info.advice)
            local _, lines = info.advice:gsub("\n", "")
            local measured = tonumber((card.advice:GetStringHeight())) or 0
            h = h + math.max((lines + 1) * 14, measured) + 8
        else
            card.advice:SetText("")
        end
    elseif pick then
        local n = math.min(#info.rows, D.SPEC_BUTTONS)
        local avail = self:MainWidth() - 2 * PAD - 16
        local w = math.floor((avail - (n - 1) * 8) / math.max(n, 1))
        for i = 1, n do
            local r, b = info.rows[i], card.specs[i]
            b.specId, b.specName = r.id, r.name
            b.name:SetText(r.name)
            b.role:SetText(r.role or "")
            b.desc:SetText(r.desc or "")
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", card, "TOPLEFT", 8 + (i - 1) * (w + 8), -32)
            b:Show()
        end
        h = 32 + 72 + 8
    else
        card.note:SetText(info.text)
        h = 46
    end
    card:SetHeight(h)
    card:Show()
    return h + 10
end

-- The now card (Dashboard 2.0): what you're doing, the guide's progress and
-- next steps, a line for the moment and its actions. Returns its height.
function D:RefreshNow(v)
    local c = v.current
    local a = D.Activity()
    self.activity = a
    local cur = a.kind ~= "start" and a.step ~= nil
    local steps = cur and D.NextSteps() or {}
    c.title:SetText(a.title or "")
    c.step:SetText(a.step or "")
    c.go:SetShown(cur)
    local barW = self:MainWidth() - 2 * PAD - 24
    if cur then c.bar:Show(); c.bar.fill:Show(); c.bar:SetPercent(a.pct or 0, barW) else c.bar:Hide(); c.bar.fill:Hide() end
    for i, row in ipairs(c.rows) do
        local s = steps[i]
        if s then
            row.n:SetText(s.now and L["now"] or tostring(i))
            row.text:SetText(s.text)
            row.where:SetText(s.where or "")
            if s.now then Color(row.n, { 0.91, 0.73, 0.14 }); Bright(row.text) else Color(row.n, FAINT); Color(row.text, SOFT) end
            row:Show()
        elseif i == 1 and not cur then
            row.n:SetText("")
            row.text:SetText(L["Pick one below, or a kind on the left."])
            row.where:SetText("")
            Muted(row.text)
            row:Show()
        else
            row:Hide()
        end
    end
    local shownRows = 0
    for _, row in ipairs(c.rows) do if row:IsShown() then shownRows = shownRows + 1 end end
    local y = NOW_ROWS_Y + math.max(shownRows, 1) * STEP_H
    c.line:ClearAllPoints()
    c.line:SetPoint("TOPLEFT", c.box, "TOPLEFT", 12, -y - 2)
    c.line:SetPoint("RIGHT", c.box, "RIGHT", -12, 0)
    c.line:SetText(a.line or "")
    c.line:SetShown(a.line ~= nil and a.line ~= "")
    if c.line:IsShown() then y = y + 20 end
    local x = 12
    for i, b in ipairs(c.actions) do
        local act = a.actions[i]
        b.action = act
        if act then
            b:SetText(act.label)
            local w = math.floor(#tostring(act.label) * 6.4 + 28)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", c.box, "TOPLEFT", x, -y - 4)
            SetPrimary(b, i == 1 and not cur)
            b:Show()
            x = x + w + 6
        else
            b:Hide()
        end
    end
    if #a.actions > 0 then y = y + 32 end
    local h = y + 8
    c.box:SetHeight(h)
    return h
end

-- The home: the panels you picked (DashboardPanels.lua), in your order,
-- while there's room.
function D:RefreshHome()
    local v = parts.home
    local DP = Engine.DashboardPanels
    local order = DP and DP:Get() or {}
    if #order == 0 then
        for _, id in ipairs({ "now", "build", "picks", "goals", "shelf" }) do order[#order + 1] = { id = id, shown = true } end
        for _, sec in ipairs(D.homeSections) do order[#order + 1] = { id = sec.id, shown = true } end
    end
    -- Everything hidden first; each panel shows its own.
    v.current.box:Hide()
    v.build:Hide()
    v.head:Hide(); v.none:Hide(); v.hiddenNote:Hide()
    for _, b in ipairs(v.lengths) do b:Hide() end
    for _, r in ipairs(v.picks) do r.entry, r.btn.entry, r.why = nil, nil, nil; r.hide:Hide(); r:Hide() end
    v.goalsHead:Hide()
    for _, fs in ipairs(v.goalLines) do fs:Hide() end
    v.shelfHead:Hide(); v.shelfEmpty:Hide()
    for _, b in ipairs(v.chips) do b.entry = nil; b:Hide() end
    for _, h in ipairs(v.sectionHeads or {}) do h:Hide() end
    for _, b in ipairs(v.sectionChips or {}) do b.item = nil; b:Hide() end
    self.picks, self.shelf, self.homeRows, self.homePanels = {}, {}, {}, {}

    local room = D.HEIGHT - PILL_H - GAP - 34 -- the Customize button and note sit under it
    local avail = self:MainWidth() - 2 * PAD
    local y = 14
    local function At(region, x, dy)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + (x or 0), -(y + (dy or 0)))
    end
    local function Placed(id) self.homePanels[#self.homePanels + 1] = id end

    local sections = {}
    for _, sec in ipairs(D.HomeSections(self:Entries())) do sections[sec.def.id] = sec end
    local nHead, nChip = 0, 0
    local panel = {}

    function panel.now()
        local h = self:RefreshNow(v)
        if y + h > room then return end
        local box = v.current.box
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -y)
        box:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -y)
        box:Show()
        y = y + h + 12
        return true
    end

    function panel.build()
        local h = self:RefreshBuildCard(v)
        if h == 0 then return end
        if y + h > room then v.build:Hide(); return end
        local card = v.build
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, -y)
        card:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -y)
        y = y + h + 4
        return true
    end

    function panel.picks()
        if y + 26 + PICK_H > room then return end
        At(v.head, 2, 4)
        v.head:Show()
        local session = D.Session()
        local prev
        for i = #v.lengths, 1, -1 do
            local b = v.lengths[i]
            b:ClearAllPoints()
            if prev then b:SetPoint("RIGHT", prev, "LEFT", -2, 0)
            else b:SetPoint("TOPRIGHT", v, "TOPRIGHT", -PAD, -y) end
            local on = b.sessionId == session
            SetPrimary(b, on)
            b.on = on or nil
            b:Show()
            prev = b
        end
        local hidden = D.HiddenToday()
        local nHidden = 0
        for _ in pairs(hidden) do nHidden = nHidden + 1 end
        local picks = D.Picks(self:Entries(), PlayerLevel(), { session = session, hidden = hidden })
        -- As many as fit (the keys 1-4 start the ones shown).
        local fit = math.max(1, math.floor((room - y - 26 - 26) / PICK_H))
        if DP then fit = DP:Limit("picks", "picks", fit) end
        while #picks > fit do table.remove(picks) end
        self.picks = picks
        for i, r in ipairs(v.picks) do
            local p = picks[i]
            if p then FillPick(r, p); r:Show() end
        end
        if #picks == 0 then v.none:Show() end
        y = y + 4 + 16 + 8 + math.max(#picks, 1) * PICK_H
        local note = D.HiddenNote(nHidden)
        v.hiddenNote:SetText(note)
        if note ~= "" then
            At(v.hiddenNote, 4, 6)
            v.hiddenNote:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
            v.hiddenNote:Show()
            y = y + 20
        end
        y = y + 14
        return true
    end

    function panel.goals()
        local G = Engine.Goals
        if not (G and G.Plan) then return end
        local ok, plan = pcall(G.Plan, G)
        if not ok or type(plan) ~= "table" or #plan == 0 then return end
        local n = math.min(#plan, GOAL_LINES)
        if DP then n = DP:Limit("goals", "goals", n) end
        if y + 24 + n * GOAL_H > room then n = math.floor((room - y - 24) / GOAL_H) end
        if n < 1 then return end
        At(v.goalsHead)
        v.goalsHead:Show()
        for i = 1, n do
            local r, fs = plan[i], v.goalLines[i]
            local text = ("%s  %d%%"):format(tostring(G.Name(r.goal)), math.floor((r.share or 0) * 100))
            if r.next then text = text .. "  ·  " .. r.next end
            fs:SetText(text)
            At(fs, 4, 24 + (i - 1) * GOAL_H)
            fs:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
            fs:Show()
        end
        y = y + 24 + n * GOAL_H + 14
        return true
    end

    function panel.shelf()
        if y + 24 + 26 > room then return end
        At(v.shelfHead)
        v.shelfHead:Show()
        local shelf = D.Shelf(self:Entries())
        self.shelf = shelf
        local shelfRows = DP and DP:Density("shelf") == "compact" and DP.COMPACT.shelf or nil
        local x, dy = 0, 0
        for i, s in ipairs(shelf) do
            local w = math.min(avail, math.floor((#tostring(s.entry.title) * 6) + 40))
            local b = Chip(v, i)
            b.text:SetText(s.entry.title)
            local sw = tonumber((b.text:GetStringWidth()))
            if sw and sw > 0 then w = math.min(avail, math.floor(sw + 40)) end
            if x > 0 and x + w > avail then x, dy = 0, dy + 32 end
            if y + 24 + dy + 26 > room or (shelfRows and dy >= shelfRows * 32) then b:Hide(); dy = dy - 32; break end
            b.entry, b.starred = s.entry, s.starred
            b.icon:SetTexture(s.starred and STAR_ICON or RECENT_ICON)
            b.icon:SetTexCoord(s.starred and 0 or 0.1, s.starred and 1 or 0.9, s.starred and 0 or 0.1, s.starred and 1 or 0.9)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", v.shelfHead, "BOTTOMLEFT", x, -8 + -dy)
            b:Show()
            x = x + w + 6
        end
        if #shelf == 0 then
            v.shelfEmpty:Show()
            y = y + 24 + 30 + 14
        else
            y = y + 24 + dy + 26 + 14
        end
        return true
    end

    -- A home section (D:AddHomeSection): its heading and one row of chips.
    local function Section(sec)
        if y + 24 + 26 > room then return end
        nHead = nHead + 1
        local head = v.sectionHeads[nHead]
        if not head then
            head = Title(Text(v, "GameFontNormal"), 14)
            v.sectionHeads[nHead] = head
        end
        At(head)
        head:SetText(sec.def.head or "")
        head:Show()
        local row = { id = sec.def.id, head = head, chips = {} }
        local cx = 0
        local most = DP and DP:Limit(sec.def.id, "section", #sec.items) or #sec.items
        for n, item in ipairs(sec.items) do
            if n > most then break end
            local label = tostring(item.text or (item.entry and item.entry.title) or "")
            local w = math.min(math.floor(avail / 2), math.floor(#label * 6.2 + 40))
            if cx > 0 and cx + w > avail then break end
            nChip = nChip + 1
            local b = SectionChip(v, nChip)
            b.item, b.entry = item, item.entry
            b.icon:SetTexture(item.icon or RECENT_ICON)
            b.text:SetText(label)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", head, "BOTTOMLEFT", cx, -8)
            b:Show()
            row.chips[#row.chips + 1] = b
            cx = cx + w + 6
        end
        self.homeRows[#self.homeRows + 1] = row
        y = y + 24 + 26 + 14
        return true
    end

    v.sectionHeads = v.sectionHeads or {}
    for _, p in ipairs(order) do
        if p.shown and not p.missing then
            local fn = panel[p.id]
            local ok
            if fn then ok = fn()
            elseif sections[p.id] then ok = Section(sections[p.id]) end
            if ok then Placed(p.id) end
        end
    end
    v.customize:SetShown(DP ~= nil)
end

function D:RefreshList()
    if not (parts and parts.list) then return end
    local v = parts.list
    local searching = self:Searching()
    if searching then
        v.head:SetText(L["Search"])
        v.all:Hide()
    elseif self:View() == "pack" then
        v.head:SetText(D.PackName(self.packAddon))
        v.all:SetText(L["Back to packs"])
        v.all:Show()
    else
        local label = ""
        for _, def in ipairs(D.KINDS) do if def.id == self:Kind() then label = def.label end end
        v.head:SetText(label)
        v.all:SetText(self.showAll and L["Only my level"] or L["Show all levels"])
        v.all:Show()
    end
    -- The tags row, for a kind's list and a search (not a pack's guides).
    local listTop = LIST_TOP
    if v.tags then
        local on = searching or self:View() ~= "pack"
        v.tagsLabel:SetShown(on)
        local picked = Engine.GuideTags.Picked()
        for _, b in ipairs(v.tags) do
            b:SetShown(on)
            SetPrimary(b, picked[b.tagId] == true)
            b.on = picked[b.tagId] == true or nil
        end
        if on then listTop = LIST_TOP + TAGS_H end
    end
    v.empty:ClearAllPoints()
    v.empty:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 8, -listTop - 8)
    v.empty:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
    local lines = self:Lines()
    self.lines = lines
    -- Scrolled a line at a time; the last offset still fills the area.
    local area = D.HEIGHT - PILL_H - GAP - listTop - 30
    local function H(l) return l.group and GROUP_H or (l.empty and 40 or ROW_H) end
    local maxOffset, used = 0, 0
    for i = #lines, 1, -1 do
        used = used + H(lines[i])
        if used > area then maxOffset = i; break end
    end
    self.offset = math.max(0, math.min(self.offset or 0, maxOffset))
    local y, nr, ng = -listTop, 0, 0
    local firstRow, lastRow, totalRows, rowNo = nil, nil, 0, 0
    for _, l in ipairs(lines) do if l.entry then totalRows = totalRows + 1 end end
    v.empty:Hide()
    local full = false
    for i, l in ipairs(lines) do
        if l.entry then rowNo = rowNo + 1 end
        if i > self.offset and not full and (-y - listTop) + H(l) > area then full = true end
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
            elseif l.know then
                nr = nr + 1
                local r = ListRow(v, nr)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, y)
                r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
                FillKnowRow(r, l.know)
                r.dim = nil
                r:SetAlpha(1)
                r:Show()
            else
                nr = nr + 1
                local r = ListRow(v, nr)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", v, "TOPLEFT", PAD, y)
                r:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
                FillRow(r, l.entry, l.line, l.hit)
                r.dim = l.dim and true or nil
                r:SetAlpha(l.dim and 0.6 or 1)
                r:Show()
                firstRow = firstRow or rowNo
                lastRow = rowNo
            end
            y = y - H(l)
        end
    end
    for i = nr + 1, #v.rows do if v.rows[i].lease then ReleaseRow(v.rows[i]) end end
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
                if -y - LIST_TOP + CHAR_PICK_H > area then return end
                nl = nl + 1
                local fs = PickLine(v, nl)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", v, "TOPLEFT", PAD + 24, y - 3)
                fs:SetPoint("RIGHT", v, "RIGHT", -PAD, 0)
                fs:SetText(text)
                if color == "gold" then Gold(fs) elseif color == "muted" then Muted(fs) else Bright(fs) end
                fs:Show()
                y = y - CHAR_PICK_H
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
    v.how:SetText((L["Every guide pack is free and comes in the AetherGuide download from %s. Update AetherGuide and their guides show here like the others."]):format(D.PACK_SITE))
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

-- What the Settings view lists now: { { title, blurb, click } or { row } }.
-- A search lists sections and settings; a section its settings; otherwise
-- the sections.
function D:SettingsLines()
    local q = self.settingsQuery or ""
    if q:match("%S") or not self.settingsSection then return D.SettingsCards(q) end
    local rows
    if self.settingsSection == D.PANELS_SECTION then
        rows = Engine.DashboardPanels and Engine.DashboardPanels:Rows() or {}
    else
        local S = Engine.DashboardSettings
        rows = S and S.Rows(self.settingsSection) or {}
    end
    local out = {}
    for _, r in ipairs(rows) do out[#out + 1] = { title = r.label, row = r } end
    return out
end

function D:RefreshSettings()
    if not (parts and parts.settings) then return end
    local v = parts.settings
    local searching = (self.settingsQuery or ""):match("%S") ~= nil
    local section = self.settingsSection
    if section and not searching then
        v.head:SetText(section == D.PANELS_SECTION and L["Dashboard panels"] or SectionLabel(section))
        v.back:Show()
    else
        v.head:SetText(L["Settings"])
        v.back:Hide()
    end
    local cards = self:SettingsLines()
    self.settingCards = cards
    local fit = math.floor((D.HEIGHT - PILL_H - GAP - SETTINGS_TOP - 30) / SETTINGS_H)
    self.settingsOffset = math.max(0, math.min(self.settingsOffset or 0, #cards - fit))
    local shown = 0
    for i = 1, fit do
        local def = cards[self.settingsOffset + i]
        if def then
            local r = SettingsRow(v, i)
            local spec = def.row
            r.def, r.spec = def, spec
            local w = FillControl(r, spec)
            local title = def.title
            if spec and spec.kind == "slider" and spec.text then title = spec.text(spec.get()) end
            r.title:SetText(title)
            r.title:ClearAllPoints()
            r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 8, (def.blurb or (spec and spec.tip)) and -7 or -13)
            r.title:SetPoint("RIGHT", r, "RIGHT", -(w + 18), 0)
            r.blurb:SetPoint("RIGHT", r, "RIGHT", -(w + 18), 0)
            r.blurb:SetText(def.blurb or (spec and spec.tip and L[spec.tip]) or "")
            r:Show()
            shown = i
        end
    end
    for i = shown + 1, #v.rows do v.rows[i].def, v.rows[i].spec = nil, nil; v.rows[i]:Hide() end
    v.visibleRows = shown
    if #cards > fit then
        v.more:SetText((L["Scroll for more (%d of %d)"]):format(math.min(#cards, self.settingsOffset + fit), #cards))
    else
        v.more:SetText("")
    end
    if #cards == 0 then v.empty:Show() else v.empty:Hide() end
end

-- One section of the settings ("look", "quests", ..., "panels"), or the
-- list of sections (nil). The search box empties.
function D:OpenSettingsSection(id)
    self.settingsSection = id
    self.settingsOffset = 0
    if parts and parts.settings and (parts.settings.find.edit:GetText() or "") ~= "" then
        parts.settings.find.edit:SetText("")
    end
    self.settingsQuery = ""
    if self:View() ~= "settings" or self:Searching() then
        self:SetView("settings")
        self.settingsSection = id
    end
    self:RefreshMain()
end

-- Open the dashboard on its settings (a section, or the list of them).
-- /ag settings, the gear (with Gear button opens settings on), the minimap
-- menu and the add-on compartment come here.
function D:OpenSettings(id)
    if not self:IsShown() then self:Show() end
    self:SetView("settings")
    self:OpenSettingsSection(id)
    return true
end

-- What the settings show now, for tests: the section (nil for the list of
-- sections) and the names on the rows shown (all: on every row of the list,
-- scrolled to or not).
function D:ShownSettings(all)
    local labels = {}
    local v = parts and parts.settings
    if not (v and v:IsShown()) then return self.settingsSection, labels end
    if all then
        for _, c in ipairs(self.settingCards or {}) do labels[#labels + 1] = c.row and c.row.label or c.title end
        return self.settingsSection, labels
    end
    for _, r in ipairs(v.rows) do
        if r:IsShown() and r.def then labels[#labels + 1] = r.spec and r.spec.label or r.def.title end
    end
    return self.settingsSection, labels
end

-- Shows the right view and fills it.
function D:RefreshMain()
    if not parts then return end
    local view = self:Searching() and "list" or self:View()
    if view ~= "foryou" and view ~= "characters" and view ~= "settings" and view ~= "getmore" then view = "list" end -- a kind, a search or a pack's guides
    parts.home:SetShown(view == "foryou")
    if view~="list" then ReleaseList(parts.list) end
    parts.list:SetShown(view == "list")
    parts.characters:SetShown(view == "characters")
    parts.getmore:SetShown(view == "getmore")
    parts.settings:SetShown(view == "settings")
    -- On the home the note leaves room for Customize.
    parts.note:SetPoint("RIGHT", parts.main, "RIGHT", view == "foryou" and -(PAD + 104) or -PAD, 0)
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
    self:RefreshRight()
end

function D:Refresh()
    if not (frame and frame:IsShown()) then return end
    self:RefreshMain()
    self:ApplyContrast()
end

-- High contrast (Accessibility.lua): solid dark glass with a white edge on
-- the pill and the panel; off, the theme's glass again.
function D:ApplyContrast()
    if not parts then return end
    local A = Engine.Access
    local on = A and A.HighContrast and A:HighContrast()
    for _, f in ipairs({ parts.pill, parts.panel }) do
        if f and f.SetBackdropColor then
            if on then
                local hc = A.HIGH_CONTRAST
                f:SetBackdropColor(hc.bg[1], hc.bg[2], hc.bg[3], hc.bg[4])
                f:SetBackdropBorderColor(hc.border[1], hc.border[2], hc.border[3], hc.border[4])
            elseif self.contrastShown then
                Engine.ApplyGlassStyle(f, 0.92)
            end
        end
    end
    self.contrastShown = on and true or nil
end

function D:IsShown() return frame ~= nil and frame:IsShown() end

-- Opens on For you, with an empty search.
function D:Show()
    Build()
    self.entries = nil -- packs may have loaded since
    D.previewCache, D.altPicks = {}, {}
    D.MigrateStars()
    self:CheckNews()
    self:FitToScreen()
    frame:Show()
    if frame.EnableKeyboard then frame:EnableKeyboard(true) end
    if frame.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then
        frame:SetPropagateKeyboardInput(true)
    end
    self:SetView("foryou")
    self:ApplyContrast()
    return true
end

function D:Hide()
    if frame then frame:Hide() end
    if parts and parts.focusRing then parts.focusRing:Hide() end
    self.focusRegion = nil
end

-- The dashboard's key (Bindings.xml, 4.5): opens it with the cursor in the
-- search box, ready to type. Already open, it puts the cursor there. The
-- cursor goes in a moment later, so the key itself isn't typed into it.
function D:OpenSearch()
    if not self:IsShown() then self:Show() end
    local function Focus()
        if parts and parts.search and frame and frame:IsShown() then
            parts.search:SetFocus()
            if parts.hint then parts.hint:Hide() end
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, Focus) else Focus() end
    return true
end

function D:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
    return true
end

-- The game's UI scale or the screen changed while it's open: fit it again.
local function Refit()
    if frame and frame:IsShown() then
        D:FitToScreen()
        D:RefreshMain()
    end
end
Engine:OnGameEvent("UI_SCALE_CHANGED", "Dashboard", Refit)
Engine:OnGameEvent("DISPLAY_SIZE_CHANGED", "Dashboard", Refit)

D.Frame = function() return frame end
D.Parts = function() return parts end

---------------------------------------------------------------------------
-- Context help (9.0 9270): the ? on the pill opens the help center's entry
-- for what you're looking at (a kind of guide, a settings section, your
-- characters...). The dashboard steps aside; the entry's first line
-- ("Back to Settings: Travel") opens it again where you were.
---------------------------------------------------------------------------
D.HELP_FOR_VIEW = { foryou = "dashboard", characters = "story", settings = "settings", getmore = "dashboard", pack = "dashboard",
    leveling = "leveling", class = "character", dungeons = "dungeons", professions = "professions", endgame = "dungeons",
    exploring = "travel", gold = "gold", collecting = "events", pvp = "events", events = "events", more = "dashboard" }
D.HELP_FOR_SECTION = { look = "settings", display = "tracker", travel = "travel", quests = "quests", safety = "safety",
    gear = "gold", professions = "professions", map = "arrow", party = "group", other = "settings", commands = "settings",
    panels = "dashboard" }

-- The help entry for a view and settings section, and the name of the
-- place to come back to. Pure but for the help center's entries.
function D.HelpEntry(view, section)
    local id
    if view == "settings" and section then id = D.HELP_FOR_SECTION[section] end
    id = id or D.HELP_FOR_VIEW[view] or "dashboard"
    local PH = Engine.ProductHelp
    if PH and PH.Exists and not PH:Exists(id) then id = "dashboard" end
    local label
    if view == "settings" then
        label = section and ((section == D.PANELS_SECTION and L["Dashboard panels"] or SectionLabel(section))) or nil
        label = label and (L["Settings"] .. ": " .. label) or L["Settings"]
    elseif view == "characters" then label = L["Characters"]
    else
        label = L["For you"]
        for _, k in ipairs(D.KINDS) do if k.id == view then label = k.label end end
        if view == "getmore" then label = L["Get more guides"] end
    end
    return id, label
end

function D:OpenHelp()
    local view, section, query = self:View(), self.settingsSection, self.query
    if self:Searching() then view = "foryou" end
    local id, label = D.HelpEntry(view, view == "settings" and section or nil)
    local PH = Engine.ProductHelp
    if not PH then return false end
    local back = { label = label, view = view, section = section, run = function()
        if not D:IsShown() then D:Show() end
        D:SetView(view)
        if view == "settings" and section then D:OpenSettingsSection(section) end
    end }
    local ok = PH:OpenFrom(id, back)
    if ok then self:Hide() end
    return ok, id
end

---------------------------------------------------------------------------
-- The gear, /ag dashboard, and keeping it current
---------------------------------------------------------------------------
-- UI.lua's gear asks this first: true when the dashboard took the click.
function Engine.OnGearClick()
    if Engine:GetSetting("gearOpensSettings") == true then
        if D:IsShown() and D:View() == "settings" then D:Hide() else D:OpenSettings() end
        return true
    end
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
-- A guide's preview lists the steps that apply to you, your progress and the
-- guide's zones: built again when a pack loads, the guide list or a route
-- setting changes, or you level (6.0 final #03).
Engine:RegisterCallback("ROUTE_CACHES_STALE", function(reason)
    if reason ~= "zone" then D.previewCache = {} end
end)
Engine:RegisterCallback("SETTING_CHANGED", function()
    if not D:IsShown() then return end
    D:RefreshRight()
    if D:View() == "settings" then D:RefreshSettings() end
end)
Engine:RegisterCallback("GUIDE_REGISTERED", function() D.entries = nil; D.previewCache, D.altPicks = {}, {} end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() if D:IsShown() then D:Refresh() end end)
Engine:RegisterCallback("TALENT_SPEC_CHANGED", function() if D:IsShown() then D:Refresh() end end)

-- Gold this session starts at login; Right now follows your money, bags,
-- gear and rest while it's open. Entering combat lets every key through.
local events = AetherGuide:EventFrame("Dashboard")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_MONEY", "BAG_UPDATE_DELAYED",
    "UPDATE_INVENTORY_DURABILITY", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "PLAYER_REGEN_DISABLED" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("dashboard", function(_, event, a, b)
    if event == "PLAYER_LOGIN" then
        D.MigrateStars()
        if AetherGuideCharDB and type(AetherGuideCharDB.dashMoney) ~= "table" then
            local money = tonumber(Plain(GetMoney and GetMoney()))
            if money then AetherGuideCharDB.dashMoney = { money = money, at = D.Now() } end
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        D.NoteSession(a, b)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if frame and frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(true) end
    elseif D:IsShown() then
        D:RefreshRight()
        if event == "PLAYER_XP_UPDATE" then D:RefreshPill() end
    end
end))
