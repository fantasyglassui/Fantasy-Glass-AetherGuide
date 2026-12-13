-- AetherGuide/ConceptAGuided.lua
-- Concept A: guided mode (development overlay 11). With "Concept A mode"
-- on Guided (the default; Advanced is the full workspace as before):
--   * goals first: level up, train professions, make gold, run a dungeon,
--     collect, explore, learn your class, endgame
--   * the guide wizard: a goal, then the installed guides for it that fit
--     your faction, class and level (the dashboard's catalog; these are
--     catalog facts, not a promise of a safe or fast route), a preview that
--     changes nothing, then Select (Engine:SelectGuide keeps your place)
--   * a welcome page once, the first time the dashboard opens without a
--     guide; Back through the pages you opened (12, this session); Help
--   * search results from the Knowledge Center inside the window
--   * the home view with Continue adventure and your goals; the Guides
--     view with goals and the guides you used last (GuideLists' list)
--   * the quest log and a quest's details, the loaded dungeon walkthroughs,
--     the collection entries, a session planner (the Adventure Director's
--     own times), the creator tools together
--   * a skill plan from recipes the game says you know, up to your trained
--     cap; observed gold income by source
--   * (overlay 12) setup that saves only when you confirm, recent
--     workspaces this session, the next training from the profession guides,
--     timed alternatives from the Director with their estimates, and Back
--     that restores the browser's filters, page and search words
--   * in the tracker: one row per quest objective with its count, two next
--     steps with Standard detail, and the danger details open for Hardcore
-- Nothing new is saved but the mode, the next-step count and "welcome seen"
-- (settings). The history lasts for the session.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting
local Card = C.Card

local function Act(label, fn) return { label = label, run = fn } end
local function Page(label, key) return Act(label, function() C:OpenEmbedded(key, label) end) end

C.GOALS = {
    { id = "leveling", label = L["Level up"], icon = "guides", about = L["A leveling guide for your character"] },
    { id = "professions", label = L["Train professions"], icon = "professions", about = L["Training, recipes and materials"] },
    { id = "gold", label = L["Make gold"], icon = "gold", about = L["Your gold, prices you've seen and gold guides"] },
    { id = "dungeons", label = L["Run a dungeon"], icon = "dungeons", about = L["A walkthrough and getting ready"] },
    { id = "collecting", label = L["Collect mounts and pets"], icon = "collections", about = L["Guides to mounts and pets"] },
    { id = "exploring", label = L["Explore the world"], icon = "routes", about = L["Places to find and travel"] },
    { id = "class", label = L["Learn my class"], icon = "settings", about = L["Guides for your class"] },
    { id = "endgame", label = L["Endgame activities"], icon = "director", about = L["What to do at the level cap"] },
}
C.HISTORY_MAX = 12

local function Goal(id)
    for _, g in ipairs(C.GOALS) do if g.id == id then return g end end
    return nil
end

---------------------------------------------------------------------------
-- The guide wizard
---------------------------------------------------------------------------

function C:ChooseGoal(id)
    if not (U.NotInFight() and Goal(id)) then return false end
    self.uxGoal = id
    return self:OpenEmbedded("@uxresults")
end

-- The installed guides for a goal that fit you: the browser's own
-- results for that kind (leveling ones near your level), best first.
function C:GoalResults(id)
    id = id or self.uxGoal
    if not Goal(id) then return {} end
    local f = { mode = "all", kind = id, owned = true, level = id == "leveling", query = "", pack = "all" }
    local out = {}
    for _, r in ipairs(C.GuideResults(self:GuideCatalog(), f, self:GuideOpts())) do
        if r.rank ~= 5 then out[#out + 1] = r end -- finished ones aren't suggested
    end
    return out
end

-- A goal tile: the goal, what it's about, and where it leads.
local function GoalRow(g, run)
    return { label = g.label, subtitle = g.about, icon = g.icon, run = run }
end

function C:GoalRows(max)
    local out = {}
    for _, g in ipairs(C.GOALS) do
        if #out < (max or #C.GOALS) then
            local id = g.id
            out[#out + 1] = GoalRow(g, function()
                -- Professions and gold have their own views; the rest go to guides.
                if id == "professions" or id == "gold" then C:SetTab(id) else C:OpenGoalWizard(id) end
            end)
        end
    end
    return out
end

C.CARD_PAGES = C.CARD_PAGES or {}
C.EMBED_TITLES["@uxgoals"] = L["Find my next guide"]
C.EMBED_TITLES["@uxresults"] = L["Find my next guide"]

C.CARD_PAGES["@uxgoals"] = function()
    local rows = {}
    for _, g in ipairs(C.GOALS) do
        local id = g.id
        rows[#rows + 1] = GoalRow(g, function() C:ChooseGoal(id) end)
    end
    local grid = Card(L["What would you like to do?"], rows, {}, nil, nil, nil, "star")
    grid.presentation = "goalgrid"
    return {
        Card(L["Find my next guide"], { L["Pick a goal. Only guides for your faction and class are listed."] },
            { C.BrowseAction(L["All guides"], "all"), Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "guide"),
        grid,
    }
end

C.CARD_PAGES["@uxresults"] = function()
    local g = Goal(C.uxGoal)
    if not g then return C.CARD_PAGES["@uxgoals"]() end
    local results = C:GoalResults()
    local out = { Card(g.label, {
        (L["%d installed guides for this goal"]):format(#results),
        L["Suggested from the guide catalog (kind, level, faction and class), not a promise of a safe or fast route."],
        L["Preview a guide before you switch to it."],
    }, { C.BrowseAction(L["All guides of this kind"], "all", g.id), Act(L["Other goals"], function() C:OpenEmbedded("@uxgoals") end) },
        nil, nil, nil, "guide") }
    for j = 1, math.min(4, #results) do
        local e = results[j].entry
        local id = e.id
        local d = Card(e.title, { C.GuideStatus(e) }, { Act(L["Preview"], function()
            C.guideBackTo = "@uxresults"
            C:GuidePreview(id)
        end) }, nil, nil, nil, "guide")
        d.presentation, d.kind = "catalog", e.kind
        out[#out + 1] = d
    end
    if #results == 0 then
        out[2] = Card(L["No installed guide for this goal yet"], { L["Browse all guides to see other levels and packs."] },
            { C.BrowseAction(L["All guides of this kind"], "all", g.id) })
    end
    return out
end

---------------------------------------------------------------------------
-- Welcome (once) and help
---------------------------------------------------------------------------
C.EMBED_TITLES["@uxwelcome"] = L["Welcome"]
C.EMBED_TITLES["@uxhelp"] = L["Help"]
C.CARD_PAGES["@uxwelcome"] = function()
    return { Card(L["Welcome to AetherGuide"], {
        L["Choose a guide for your character, then follow its steps at your own pace. Nothing here plays for you."],
        L["You can switch to the full workspace any time: Settings, Concept A mode."],
    }, {
        Act(L["Set up AetherGuide"], function() C:StartSetup() end),
        Act(L["Find my first guide"], function() C:OpenGoalWizard() end),
        Act(L["Explore the dashboard"], function() C:SetTab("home") end),
        Act(L["Advanced mode"], function() E:SetSetting("conceptAUXMode", "advanced"); C:SetTab("home") end),
    }, nil, nil, nil, "home") }
end

C.CARD_PAGES["@uxhelp"] = function()
    local rows = {
        { label = L["Choose a goal"], subtitle = L["Find guides for it, preview one, then select it."], icon = "guides", run = function() C:OpenGoalWizard() end },
        { label = L["Carry on with your guide"], subtitle = L["Close the dashboard and follow the tracker."], icon = "home", run = function() C:Hide() end },
        { label = L["All the tools"], subtitle = L["The creator tools and specialist pages are under Tools."], icon = "tools", run = function() C:SetTab("tools") end },
        { label = L["Change how it looks"], subtitle = L["Guided or advanced mode, size and the tracker."], icon = "settings", run = function() C:SetTab("settings") end },
    }
    local d = Card(L["How to use AetherGuide"], rows, {}, nil, nil, nil, "star")
    d.presentation = "directory"
    return { d, Card(L["More help"], { L["The search box finds guides and what the add-on knows. The ? opens the help for each view."] },
        { Act(L["Back"], function() C:GoBack() end) }) }
end

---------------------------------------------------------------------------
-- Back: the pages you opened this session (only in guided mode)
---------------------------------------------------------------------------
-- What a page shows (never your progress): the view, the page, the browser's
-- filters, page and search words, and how far it was scrolled.
C.NAV_FIELDS = { "tab", "embedded", "embedTitle", "profTab", "embedPage", "guidePage", "guidePreview", "guideBackTo",
    "uxGoal", "uxQuest", "uxQuery", "uxHit", "uxCollectionKind", "uxCollectionPage", "uxAllDungeons", "uxSession",
    "uxSessionChoice", "uxSkillTarget", "uxSkillPlan", "prof", "instance" }
local FILTER_KEYS = { "mode", "kind", "level", "owned", "query", "pack" }

local function CopyFilters(f)
    if type(f) ~= "table" then return nil end
    local out = {}
    for _, k in ipairs(FILTER_KEYS) do out[k] = f[k] end
    return out
end

local function Snapshot()
    local out = {}
    for _, k in ipairs(C.NAV_FIELDS) do out[k] = C[k] end
    out.filters = CopyFilters(C.guideFilter)
    out.scroll = C.scroll and Finite(Safe(C.scroll.GetVerticalScroll, C.scroll)) or 0
    out.search = C.search and Str(Safe(C.search.GetText, C.search)):sub(1, 80) or ""
    return out
end
C.NavSnapshot = Snapshot

-- Did the page change from that snapshot?
local function Changed(state)
    for _, k in ipairs(C.NAV_FIELDS) do
        if k ~= "embedTitle" and k ~= "uxSkillPlan" and state[k] ~= C[k] then return true end
    end
    local a, b = state.filters or {}, C.guideFilter or {}
    for _, k in ipairs(FILTER_KEYS) do if a[k] ~= b[k] then return true end end
    return false
end

local function Push(state)
    if not C.Guided() or C.goingBack then return end
    local h = C.history or {}
    C.history = h
    h[#h + 1] = state
    while #h > C.HISTORY_MAX do table.remove(h, 1) end
end

-- Recent workspaces (overlay 12): the pages from this list you opened this
-- session, newest first, at most 12. Nothing is saved.
C.RECENT_MAX = 12
C.RECENT_PAGES = {
    ["@guides"] = { L["All guides"], "guides" }, ["@uxgoals"] = { L["Find my next guide"], "guides" },
    ["@uxquestlog"] = { L["Your quest log"], "quests" }, ["@uxinstances"] = { L["Dungeon guides"], "dungeons" },
    ["@recipes"] = { L["Your recipes"], "professions" }, ["@materials"] = { L["Materials needed"], "professions" },
    ["@projects"] = { L["Crafting projects"], "professions" }, ["@market"] = { L["Trading desk"], "gold" },
    ["@goldgoal"] = { L["Set a gold goal"], "gold" }, ["@factory"] = { L["Guide Factory"], "tools" },
    ["@studio"] = { L["Studio"], "tools" }, ["@routeeditor"] = { L["Route editor"], "tools" },
    ["@imports"] = { L["Your imported routes"], "tools" }, ["@settings"] = { L["Tracker layout"], "settings" },
    ["@uxtraining"] = { L["Training"], "professions" },
}
function C:RememberPage(key)
    if not C.RECENT_PAGES[key] then return end
    local list = self.recentPages or {}
    self.recentPages = list
    for j = #list, 1, -1 do if list[j] == key then table.remove(list, j) end end
    table.insert(list, 1, key)
    while #list > C.RECENT_MAX do table.remove(list) end
end

-- A snapshot taken before an entry point changes filters or the preview,
-- so Back returns to the page as it was.
local before

local baseOpen = C.OpenEmbedded
function C:OpenEmbedded(key, title)
    local state = before or Snapshot()
    local ok = baseOpen(self, key, title)
    if ok and not self.inAction then
        if Changed(state) then Push(state) end
        if C.Guided() then self:RememberPage(self.embedded) end
    end
    return ok
end

local baseTab = C.SetTab
function C:SetTab(id)
    local state = Snapshot()
    local ok = baseTab(self, id)
    if ok and Changed(state) then Push(state) end
    return ok
end

for _, name in ipairs({ "OpenGuideBrowser", "GuideSearch", "GuideFilter", "GuidePreview" }) do
    local original = C[name]
    C[name] = function(self, ...)
        local own = before == nil and C.Guided() and not self.goingBack
        if own then before = Snapshot() end
        local ok, a, b = pcall(original, self, ...)
        if own then before = nil end
        if not ok then U.Report("navigation " .. name, a); return false end
        return a, b
    end
end

function C:GoBack()
    if not U.NotInFight() then return false end
    local s = self.history and table.remove(self.history)
    if not s then
        if self.embedded then self:CloseEmbedded() end
        return false
    end
    self.goingBack = true
    for _, k in ipairs(C.NAV_FIELDS) do self[k] = s[k] end
    self.profTab, self.embedPage, self.guidePage = self.profTab or "overview", self.embedPage or 1, self.guidePage or 1
    if s.filters then self.guideFilter = CopyFilters(s.filters) end
    if self.search then self.search:ClearFocus(); self.search:SetText(s.search or "") end
    self.embedRows, self.cardCache = nil, nil
    self:Render()
    if self.scroll then
        self.scroll:SetVerticalScroll(Clamp(s.scroll or 0, 0, Finite(Safe(self.scroll.GetVerticalScrollRange, self.scroll)) or 0))
    end
    self.goingBack = false
    return true
end

-- The wizard opens on the Guides view; Back returns to where you were.
function C:OpenGoalWizard(goal)
    if not U.NotInFight() then return false end
    local before = Snapshot()
    self.goingBack = true
    self.tab = "guides"
    if not self:IsShown() then self:Show() end
    local ok
    if Goal(goal) then
        ok = self:ChooseGoal(goal)
    else
        ok = self:OpenEmbedded("@uxgoals")
    end
    self.goingBack = false
    Push(before)
    return ok
end

---------------------------------------------------------------------------
-- Search: the Knowledge Center's results inside the window
---------------------------------------------------------------------------
C.SEARCH_MAX = 24
C.EMBED_TITLES["@uxsearch"] = L["Search"]
C.EMBED_TITLES["@uxknowledge"] = L["Search"]

function C:SearchRows(q)
    local KC = E.KnowledgeCenter
    local rows = {}
    local found = KC and KC.Search and Safe(KC.Search, KC, q, C.SEARCH_MAX)
    for _, r in ipairs(type(found) == "table" and found or {}) do
        if type(r) == "table" and Str(r.title) ~= "" and #rows < C.SEARCH_MAX then
            local hit = r
            local detail = Str(r.detail)
            rows[#rows + 1] = { label = Str(r.title), subtitle = Str(r.kind) .. (detail ~= "" and ("  ·  " .. detail) or ""), icon = "search",
                run = function()
                    -- A guide opens its preview; anything else its details.
                    if hit.kind == "guide" and type(hit.id) == "string" and C:FindGuideEntry(hit.id) then
                        C.guideBackTo = "@uxsearch"
                        return C:GuidePreview(hit.id)
                    end
                    C.uxHit = hit
                    C:OpenEmbedded("@uxknowledge")
                end }
        end
    end
    return rows
end

local baseSearch = C.Search
function C:Search()
    local q = self.search and Str(self.search:GetText()) or ""
    local guides = self.tab == "guides" or (C.GUIDE_PAGES and C.GUIDE_PAGES[self.embedded])
    if C.Guided() and not guides and q:match("%S") then
        self.uxQuery = q:sub(1, 80)
        self.embedRows = nil
        return self:OpenEmbedded("@uxsearch")
    end
    return baseSearch(self)
end

local function Chunks(out, title, rows, role)
    for i = 1, #rows, C.MAX_ROWS do
        local part = {}
        for j = i, math.min(i + C.MAX_ROWS - 1, #rows) do part[#part + 1] = rows[j] end
        local d = Card(title, part, {})
        d.presentation = role
        out[#out + 1] = d
    end
end

C.CARD_PAGES["@uxsearch"] = function()
    local rows = C:SearchRows(C.uxQuery)
    local out = { Card(L["Search"], { (L["Search: %s"]):format(Str(C.uxQuery)), (L["%d results (up to %d)"]):format(#rows, C.SEARCH_MAX) },
        { Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "search") }
    if #rows == 0 then
        out[2] = Card(L["Nothing found"], { L["Try other words, or load the guide pack it belongs to."] }, { C.BrowseAction(L["All guides"], "all") })
    end
    Chunks(out, L["Results"], rows, "directory")
    return out
end

C.CARD_PAGES["@uxknowledge"] = function()
    local r = C.uxHit
    if type(r) ~= "table" then return { Card(L["Nothing found"], {}, { Page(L["Back"], "@uxsearch") }) } end
    local KC = E.KnowledgeCenter
    local lines = {}
    for _, l in ipairs(KC and KC.Lines and Safe(KC.Lines, KC, r) or {}) do
        if type(l) == "string" and l ~= "" and #lines < 36 then lines[#lines + 1] = Str(l) end
    end
    local out = { Card(Str(r.title), { Str(r.kind), Str(r.detail) }, { Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "search") }
    Chunks(out, L["Details"], lines, "detail")
    return out
end

---------------------------------------------------------------------------
-- Quest log and quest details
---------------------------------------------------------------------------
C.QUEST_LOG_MAX = 60
C.EMBED_TITLES["@uxquestlog"] = L["Your quest log"]
C.EMBED_TITLES["@uxquest"] = L["Quest details"]

-- The quests in your log: { id, title, complete }, from the game.
function C.QuestLog()
    local out = {}
    local api = C_QuestLog
    if api and api.GetNumQuestLogEntries and api.GetInfo then
        local n = Finite(U.Plain(Safe(api.GetNumQuestLogEntries))) or 0
        for i = 1, math.min(n, 200) do
            local q = Safe(api.GetInfo, i)
            if type(q) == "table" and not q.isHeader and Finite(q.questID) and type(q.title) == "string" and #out < C.QUEST_LOG_MAX then
                out[#out + 1] = { id = q.questID, title = Str(q.title), complete = api.IsComplete and Safe(api.IsComplete, q.questID) == true }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local n = Finite(U.Plain(Safe(GetNumQuestLogEntries))) or 0
        for i = 1, math.min(n, 200) do
            local title, _, _, header, _, complete, _, id = Safe(GetQuestLogTitle, i)
            if not header and Finite(id) and type(title) == "string" and #out < C.QUEST_LOG_MAX then
                out[#out + 1] = { id = id, title = Str(title), complete = complete == 1 or complete == true }
            end
        end
    end
    return out
end

function C:OpenQuestDetail(id)
    id = Finite(id)
    if not (U.NotInFight() and id and id > 0 and id % 1 == 0) then return false end
    self.uxQuest = id
    return self:OpenEmbedded("@uxquest")
end

local function QuestRows()
    local rows = {}
    for _, q in ipairs(C.QuestLog()) do
        local id = q.id
        rows[#rows + 1] = { label = q.title, subtitle = q.complete and L["Ready to turn in"] or L["In your quest log"], icon = "quests",
            run = function() C:OpenQuestDetail(id) end }
    end
    return rows
end

C.CARD_PAGES["@uxquestlog"] = function()
    local rows = QuestRows()
    local out = { Card(L["Your quest log"], { (L["%d quests"]):format(#rows) }, { Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "quest") }
    if #rows == 0 then out[2] = Card(L["Your quest log"], { L["Your quest log is empty, or the game didn't say."] }, {}) end
    Chunks(out, L["Quests"], rows, "directory")
    return out
end

C.CARD_PAGES["@uxquest"] = function()
    local QK = E.QuestKnowledge
    local lines = {}
    for _, l in ipairs(QK and QK.Lines and Safe(QK.Lines, QK, C.uxQuest) or {}) do
        if type(l) == "string" and l ~= "" and #lines < 36 then lines[#lines + 1] = Str(l) end
    end
    if #lines == 0 then lines[1] = L["The add-on knows nothing more about this quest."] end
    local out = { Card(L["Quest details"], { (L["Quest %d"]):format(C.uxQuest or 0) }, { Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "quest") }
    Chunks(out, L["Details"], lines, "detail")
    return out
end

---------------------------------------------------------------------------
-- Loaded dungeon walkthroughs, collection entries, a session plan
---------------------------------------------------------------------------
C.EMBED_TITLES["@uxinstances"] = L["Dungeon guides"]
C.EMBED_TITLES["@uxcollection"] = L["Your collection"]
C.EMBED_TITLES["@uxsession"] = L["Plan a session"]

C.CARD_PAGES["@uxinstances"] = function()
    local DI = E.DungeonIntel
    local list = DI and DI.Dungeons and Safe(DI.Dungeons, DI)
    local level = Finite(UnitLevel and Safe(UnitLevel, "player")) or 1
    local near = C.uxAllDungeons ~= true
    local rows = {}
    for _, r in ipairs(type(list) == "table" and list or {}) do
        local g = type(r) == "table" and r.guide
        if type(g) == "table" and (not near or (level >= (Finite(g.minLevel) or 1) - 2 and level <= (Finite(g.maxLevel) or 1000) + 3)) then
            local chosen = g
            rows[#rows + 1] = { label = Str(g.title or g.dungeon), subtitle = (g.minLevel or "?") .. "-" .. (g.maxLevel or "?"), icon = "dungeons",
                run = function() C.instance = chosen; C:SetTab("dungeons") end }
        end
    end
    local out = { Card(L["Dungeon guides"], { near and L["Near your level"] or L["Any level"], (L["%d guides"]):format(#rows) }, {
        Act(near and L["Any level"] or L["Near your level"], function() C.uxAllDungeons = near; C.embedRows = nil; C:Render() end),
        Act(L["Load dungeon guides"], function() C:LoadPack("AetherGuide_DungeonsAndClasses", L["Dungeon guides loaded."]) end),
        Act(L["Back"], function() C:GoBack() end),
    }, nil, nil, nil, "dungeons") }
    if #rows == 0 then out[2] = Card(L["No dungeon walkthroughs are loaded."], { L["Try any level, or load your installed dungeon guides."] }, {}) end
    Chunks(out, L["Dungeon guides"], rows, "directory")
    return out
end

C.CARD_PAGES["@uxcollection"] = function()
    local CO = E.Collections
    local list = CO and CO.List and Safe(CO.List, CO, C.uxCollectionKind)
    local rows = {}
    for _, r in ipairs(type(list) == "table" and list or {}) do
        if type(r) == "table" and type(r.e) == "table" and #rows < 120 then
            rows[#rows + 1] = { label = Str(r.e.name or r.e.key), subtitle = r.have and L["Collected"] or Str(CO.Line and Safe(CO.Line, r)), icon = "collections" }
        end
    end
    local per = C.MAX_ROWS * 4
    local pages = math.max(1, math.ceil(#rows / per))
    C.uxCollectionPage = math.floor(Clamp(C.uxCollectionPage or 1, 1, pages))
    local first = (C.uxCollectionPage - 1) * per + 1
    local out = { Card(L["Your collection"], { (L["Page %d of %d"]):format(C.uxCollectionPage, pages) }, {
        Act(L["Previous page"], function() C.uxCollectionPage = C.uxCollectionPage - 1; C:Render() end),
        Act(L["Next page"], function() C.uxCollectionPage = C.uxCollectionPage + 1; C:Render() end),
        Act(L["Back"], function() C:GoBack() end),
    }, nil, nil, nil, "collection") }
    if #rows == 0 then out[2] = Card(L["Collection data isn't loaded."], {}, {}) end
    local part = {}
    for j = first, math.min(#rows, first + per - 1) do part[#part + 1] = rows[j] end
    Chunks(out, L["Collections"], part, "directory")
    return out
end

C.SESSIONS = { 30, 60, 120 }
-- The Director's ideas that fit the time and have an estimate of their
-- own (overlay 12): alternatives to pick from, not a plan to do them all.
-- Ideas without an estimate are counted, not listed.
C.SESSION_MAX = 12
function C:SessionOptions(minutes, fresh)
    local AD = E.AdventureDirector
    local n = math.floor(Clamp(Finite(minutes) or 60, 15, 240))
    local list = AD and AD.List and Safe(AD.List, AD, n, fresh == true)
    local rows, unknown, seen = {}, 0, {}
    for i, o in ipairs(type(list) == "table" and list or {}) do
        if i > 250 then break end
        if type(o) == "table" and Str(o.title) ~= "" then
            local m = Finite(o.minutes)
            if not m or m <= 0 then
                unknown = unknown + 1
            elseif m <= n and type(o.id) == "string" and not seen[o.id] and #rows < C.SESSION_MAX then
                seen[o.id] = true
                rows[#rows + 1] = o
            end
        end
    end
    return rows, unknown, n
end

-- "25 min (estimate)": the Director's own words for the time.
function C.EstimateText(o)
    local AD = E.AdventureDirector
    local m = Finite(o.minutes) or 0
    local t = AD and AD.MinutesText and Str(Safe(AD.MinutesText, m, o.timeSure)) or ""
    if t == "" then t = (L["%d min"]):format(math.floor(m + 0.5)) end
    return (L["%s (estimate)"]):format(t)
end

function C:OpenSession(minutes)
    if not U.NotInFight() then return false end
    before = Snapshot()
    self.uxSession, self.uxSessionChoice = math.floor(Clamp(Finite(minutes) or 60, 15, 240)), nil
    local ok = self:OpenEmbedded("@uxsession")
    before = nil
    return ok
end

function C:PreviewSession(id)
    if not U.NotInFight() or self.embedded ~= "@uxsession" then return false end
    for _, o in ipairs((self:SessionOptions(self.uxSession))) do
        if o.id == id then
            before = Snapshot()
            self.uxSessionChoice = id
            local ok = self:OpenEmbedded("@uxsessiondetail")
            before = nil
            return ok
        end
    end
    return false
end

-- Start it: only from its preview, and only if the Director still offers it.
function C:StartSession(id)
    if not U.NotInFight() or self.embedded ~= "@uxsessiondetail" or self.uxSessionChoice ~= id then return false end
    local AD = E.AdventureDirector
    for _, o in ipairs((self:SessionOptions(self.uxSession, true))) do
        if o.id == id then
            self:Hide()
            return Safe(AD.Act, AD, o) == true
        end
    end
    self:Notify(L["That idea isn't offered any more. Look at the list again."])
    return false
end

C.EMBED_TITLES["@uxsessiondetail"] = L["Plan a session"]
C.CARD_PAGES["@uxsession"] = function()
    local rows, unknown, n = C:SessionOptions(C.uxSession)
    local items = {}
    for _, o in ipairs(rows) do
        local id = o.id
        items[#items + 1] = { label = Str(o.title), subtitle = C.EstimateText(o), icon = "director", run = function() C:PreviewSession(id) end }
    end
    if #items == 0 then items[1] = L["No ideas with an estimate fit this time."] end
    local out = { Card((L["About %d minutes"]):format(n), {
        L["Pick one idea to look at. These are alternatives, not a plan to do them all."],
        unknown > 0 and (L["%d ideas have no time estimate and aren't listed."]):format(unknown) or L["Only ideas with a time estimate are listed."],
    }, { Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "director") }
    Chunks(out, L["Ideas"], items, "recommend")
    return out
end

C.CARD_PAGES["@uxsessiondetail"] = function()
    local back = Act(L["Back"], function() C:GoBack() end)
    for _, o in ipairs((C:SessionOptions(C.uxSession))) do
        if o.id == C.uxSessionChoice then
            local id = o.id
            local lines = { { label = Str(o.title), subtitle = C.EstimateText(o), icon = "director" } }
            if Str(o.why) ~= "" then lines[#lines + 1] = Str(o.why) end
            lines[#lines + 1] = L["Check what it needs before you start. The time isn't promised."]
            return { Card(L["Plan a session"], lines, { Act(L["Start this"], function() C:StartSession(id) end), back }, nil, nil, nil, "director") }
        end
    end
    return { Card(L["That idea isn't offered any more. Look at the list again."], {}, { back }) }
end

---------------------------------------------------------------------------
-- Training (overlay 12): the next training in the loaded profession guides
-- (a TRAIN_RANK step, ProfessionSnapshot), where it is and a preview of
-- that guide. When the guides have none, it says so.
---------------------------------------------------------------------------
C.EMBED_TITLES["@uxtraining"] = L["Training"]
function C:TrainingInfo()
    local B = E.Branches
    local name = self.prof
    local skill = name and B and Finite(Safe(B.GetProfessionSkill, B, name))
    if not (name and skill) then return nil end
    local p = { name = name, skill = skill, cap = Finite(Safe(B.GetProfessionCap, B, name)) }
    return p, self:ProfessionSnapshot(p).training
end

C.CARD_PAGES["@uxtraining"] = function()
    local back = Act(L["Back"], function() C:GoBack() end)
    local p, t = C:TrainingInfo()
    if not p then return { Card(L["Training"], { L["Pick one of your professions first."] }, { back }) } end
    local out = { Card(L[p.name] .. "  " .. p.skill .. " / " .. tostring(p.cap or "?"), {
        { label = L["Trained skill"], subtitle = p.skill .. " / " .. tostring(p.cap or "?"), icon = p.name,
            progress = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil },
    }, { Page(L["Skill plan"], "@uxskilltargets"), back }, nil, nil, nil, "profession") }
    if t and type(t.guide) == "table" and type(t.guide.id) == "string" then
        local id = t.guide.id
        local lines = {
            { label = (L["Next training: cap %d"]):format(t.target), icon = p.name },
            { label = C.Describe(t.step), subtitle = L["From a profession guide. Check with the trainer what you can learn."], icon = "guides" },
        }
        if Finite(t.step.minLevel) then lines[#lines + 1] = (L["Guide says from level %d"]):format(t.step.minLevel) end
        local map = C:RoutePoints(t.guide, t.index)
        local actions = {}
        if C:FindGuideEntry(id) then actions[1] = Act(L["Preview"], function() C.guideBackTo = "@uxtraining"; C:GuidePreview(id) end) end
        local d = Card(L["Next training"], lines, actions, nil, #map.points > 0 and map or nil, nil, "profession")
        d.presentation = "detail"
        out[#out + 1] = d
    else
        out[#out + 1] = Card(L["No next training in the loaded profession guides"], {
            L["Your trained cap doesn't say how far the profession goes. Load the profession guides or ask the trainer."],
        }, { Act(L["Load profession guides"], function() C:LoadProfessionGuides() end),
            Act(L["All guides of this kind"], function() C:OpenGuideBrowser("all", "professions") end) })
    end
    return out
end

---------------------------------------------------------------------------
-- Setup (overlay 12): the mode, the tracker's detail and the route
-- preview, kept aside until you save; Cancel changes nothing.
---------------------------------------------------------------------------
C.EMBED_TITLES["@uxsetup"] = L["Set up AetherGuide"]
C.EMBED_TITLES["@uxsetuptracker"] = L["Set up AetherGuide"]
C.EMBED_TITLES["@uxsetupreview"] = L["Set up AetherGuide"]
C.SETUP_PAGES = { ["@uxsetup"] = true, ["@uxsetuptracker"] = true, ["@uxsetupreview"] = true }

function C:StartSetup()
    if not U.NotInFight() then return false end
    if not self:IsShown() then self:Show() end
    self.setupFrom = Snapshot()
    self.setup = { mode = C.Guided() and "guided" or "advanced", density = C.Density(), route = Setting("conceptARoutePreview") == true }
    return self:OpenEmbedded("@uxsetup")
end

function C:CancelSetup()
    self.setup = nil
    local from = self.setupFrom
    self.setupFrom = nil
    if from then
        self.goingBack = true
        self.tab, self.embedded, self.embedTitle, self.embedRows = from.tab, from.embedded, from.embedTitle, nil
        self.goingBack = false
        self:Render()
    else
        self:SetTab("home")
    end
    return true
end

function C:FinishSetup(findGuide)
    local s = self.setup
    if not (s and U.NotInFight() and self.embedded == "@uxsetupreview") then return false end
    local mode = s.mode == "advanced" and "advanced" or "guided"
    local density = C.DENSITIES[s.density] and s.density or "standard"
    E:SetSetting("conceptAUXMode", mode)
    E:SetSetting("conceptATrackerDensity", density)
    E:SetSetting("conceptARoutePreview", s.route == true)
    E:SetSetting("conceptAWelcomeSeen", true)
    self.setup, self.setupFrom, self.history = nil, nil, nil
    self.goingBack = true
    self:SetTab("home")
    self.goingBack = false
    if findGuide then
        if mode == "advanced" then self:OpenGuideBrowser("recommended") else self:OpenGoalWizard() end
    end
    self:Notify(L["Setup saved."])
    return true
end

local function SetupCancel() return Act(L["Cancel"], function() C:CancelSetup() end) end
local function Choice(label, about, on, run) return { label = label, subtitle = about, icon = "settings", selected = on, run = run } end

C.CARD_PAGES["@uxsetup"] = function()
    local s = C.setup
    if not s then return { Card(L["Set up AetherGuide"], {}, { Act(L["Set up AetherGuide"], function() C:StartSetup() end) }) } end
    local d = Card(L["How do you want to start?"], {
        Choice(L["Guided"], L["Start from your goals and get a few clear next actions."], s.mode == "guided", function() s.mode = "guided"; C:OpenEmbedded("@uxsetuptracker") end),
        Choice(L["Advanced"], L["Every tool at once, as in the full workspace."], s.mode == "advanced", function() s.mode = "advanced"; C:OpenEmbedded("@uxsetuptracker") end),
    }, {})
    d.presentation = "goalgrid"
    return { Card(L["Set up AetherGuide"] .. "  ·  1 / 3", { L["Nothing changes until you save. You can change it all later in Settings."] }, { SetupCancel() }, nil, nil, nil, "settings"), d }
end

C.CARD_PAGES["@uxsetuptracker"] = function()
    local s = C.setup
    if not s then return C.CARD_PAGES["@uxsetup"]() end
    local function Pick(v, label, about)
        return Choice(label, about, s.density == v, function() s.density = v; C:OpenEmbedded("@uxsetupreview") end)
    end
    local d = Card(L["Concept A tracker detail"], {
        Pick("minimal", L["Minimal"], L["The step and the warnings."]),
        Pick("standard", L["Standard"], L["The step, a few next steps and the warnings."]),
        Pick("detailed", L["Detailed"], L["Also the route preview and the progress line, with room."]),
    }, {})
    d.presentation = "goalgrid"
    return { Card(L["Set up AetherGuide"] .. "  ·  2 / 3", { L["Danger warnings always stay in view."] },
        { Act(L["Back"], function() C:GoBack() end), SetupCancel() }, nil, nil, nil, "settings"), d }
end

C.CARD_PAGES["@uxsetupreview"] = function()
    local s = C.setup
    if not s then return C.CARD_PAGES["@uxsetup"]() end
    local function DensityName(v) return v == "minimal" and L["Minimal"] or v == "detailed" and L["Detailed"] or L["Standard"] end
    local d = Card(L["Set up AetherGuide"] .. "  ·  3 / 3", {
        { label = L["Concept A mode"], subtitle = s.mode == "advanced" and L["Advanced"] or L["Guided"], icon = "settings" },
        { label = L["Concept A tracker detail"], subtitle = DensityName(s.density), icon = "settings" },
        { label = L["Concept A route preview"], subtitle = U.OnOff(s.route), icon = "routes", run = function() s.route = not s.route; C:Render() end },
    }, {
        Act(L["Save and find a guide"], function() C:FinishSetup(true) end),
        Act(L["Save"], function() C:FinishSetup(false) end),
        Act(L["Back"], function() C:GoBack() end), SetupCancel(),
    }, nil, nil, nil, "settings")
    d.presentation = "settings"
    return { d }
end

---------------------------------------------------------------------------
-- Recent workspaces (Tools)
---------------------------------------------------------------------------
C.EMBED_TITLES["@uxrecent"] = L["Recent workspaces"]
C.CARD_PAGES["@uxrecent"] = function()
    local rows = {}
    for _, key in ipairs(C.recentPages or {}) do
        local info, dest = C.RECENT_PAGES[key], key
        rows[#rows + 1] = { label = info[1], icon = info[2], run = function()
            if dest == "@guides" then C:OpenGuideBrowser("all")
            elseif dest == "@uxgoals" then C:OpenGoalWizard()
            else C:OpenEmbedded(dest) end
        end }
    end
    if #rows == 0 then rows[1] = L["Pages you open show here, for this session."] end
    local out = { Card(L["Recent workspaces"], { L["Go back to a page without looking for it again."] }, {
        Act(L["Clear"], function() C.recentPages = nil; C:Render() end), Act(L["Back"], function() C:GoBack() end),
    }, nil, nil, nil, "tools") }
    Chunks(out, L["Pages"], rows, "directory")
    return out
end

---------------------------------------------------------------------------
-- A skill plan from recipes the game says you know (ProfessionPlan.lua's
-- choices), up to the target or your trained cap. Estimates.
---------------------------------------------------------------------------
C.EMBED_TITLES["@uxskilltargets"] = L["Skill plan"]
C.EMBED_TITLES["@uxskillplan"] = L["Skill plan"]
C.SKILL_STEPS_MAX = 300

function C:KnownSkillPlan(prof, goal)
    local plan = { rows = {}, materials = {}, complete = false, reason = L["Recipe data isn't loaded."] }
    local PP, A = E.ProfessionPlan, E.Adaptive
    if not (PP and PP.Options and PP.Skill and A and A.KnowsRecipe) then return plan end
    local skill, cap = Safe(PP.Skill, PP, prof)
    skill, cap, goal = Finite(skill), Finite(cap), Finite(goal)
    plan.skill, plan.cap = skill, cap
    if not (skill and cap and goal) or goal <= skill or goal > cap then
        plan.reason = L["Pick a target above your skill and within your trained cap."]
        return plan
    end
    local data = E.ProfData and E.ProfData.data
    local known = {}
    for id, r in pairs(type(data) == "table" and type(data.recipes) == "table" and data.recipes or {}) do
        if type(r) == "table" and r.profession == prof and Safe(A.KnowsRecipe, A, id) == true then known[id] = r end
    end
    if next(known) == nil then
        plan.reason = L["No recipes the game says you know. Open your profession window first."]
        return plan
    end
    local current, need, steps = skill, {}, 0
    while current < goal and steps < C.SKILL_STEPS_MAX do
        local options = Safe(PP.Options, PP, prof, current, function() return 0 end, function() return nil end, known,
            function(id) return known[id] ~= nil end)
        local o = type(options) == "table" and options[1]
        local points = type(o) == "table" and Finite(o.points)
        local r = type(o) == "table" and known[o.id]
        if not (r and points and points > 0 and type(r.reagents) == "table") then break end
        local valid = true
        for _, it in ipairs(r.reagents) do
            if type(it) ~= "table" or not Finite(it[1]) or not Finite(it[2]) or it[2] <= 0 then valid = false; break end
        end
        if not valid then break end
        steps = steps + 1
        local last = plan.rows[#plan.rows]
        if last and last.id == o.id then last.count = last.count + 1
        else plan.rows[#plan.rows + 1] = { id = o.id, name = Str(r.name), count = 1 } end
        for _, it in ipairs(r.reagents) do need[it[1]] = (need[it[1]] or 0) + it[2] end
        current = current + points
    end
    plan.estimatedSkill, plan.complete = current, current >= goal
    plan.reason = plan.complete and L["Estimated skill-ups; real ones vary."] or L["The recipes you know don't reach the whole target."]
    for id, n in pairs(need) do
        local have = PP.Have and Finite(Safe(PP.Have, id))
        plan.materials[#plan.materials + 1] = { id = id, name = Str(Safe(E.ItemName, E, id)) ~= "" and Str(Safe(E.ItemName, E, id)) or ("#" .. id), need = n, have = have }
    end
    table.sort(plan.materials, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.id < b.id end)
    return plan
end

function C:SkillPlanFor(goal)
    if not (U.NotInFight() and self.prof) then return false end
    self.uxSkillTarget = goal
    self.uxSkillPlan = self:KnownSkillPlan(self.prof, goal)
    return self:OpenEmbedded("@uxskillplan")
end

C.CARD_PAGES["@uxskilltargets"] = function()
    local B = E.Branches
    local name = C.prof
    local skill = name and B and Finite(Safe(B.GetProfessionSkill, B, name))
    local cap = name and B and Finite(Safe(B.GetProfessionCap, B, name))
    local back = Act(L["Back"], function() C:GoBack() end)
    if not (skill and cap) then return { Card(L["Skill plan"], { L["Pick one of your professions first."] }, { back }) } end
    local rows, seen = {}, {}
    for _, delta in ipairs({ 5, 10, 25, 50, 75 }) do
        local t = math.min(cap, skill + delta)
        if t > skill and not seen[t] then
            seen[t] = true
            rows[#rows + 1] = { label = (L["Reach skill %d"]):format(t), icon = name, run = function() C:SkillPlanFor(t) end }
        end
    end
    if #rows == 0 then rows[1] = L["You're at your trained cap. Train to go further."] end
    local d = Card(L["Choose a target"], rows, {})
    d.presentation = "directory"
    return { Card(L[name] .. "  " .. skill .. " / " .. cap, { L["Plans use only recipes the game says you know."] }, { back }, nil, nil, nil, "profession"), d }
end

C.CARD_PAGES["@uxskillplan"] = function()
    local p = C.uxSkillPlan or {}
    local out = { Card(L["Skill plan"], {
        Str(C.prof and L[C.prof] or "") .. "  " .. tostring(p.skill or "?") .. " > " .. tostring(C.uxSkillTarget or "?"),
        p.reason or L["Recipe data isn't loaded."],
    }, { Page(L["Choose a target"], "@uxskilltargets"), Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "profession") }
    local rows = {}
    for _, r in ipairs(p.rows or {}) do rows[#rows + 1] = { label = r.name, subtitle = (L["About %d crafts"]):format(r.count), icon = C.prof } end
    local mats = {}
    for _, m in ipairs(p.materials or {}) do
        mats[#mats + 1] = { label = m.name, subtitle = (m.have and tostring(m.have) or "?") .. " / " .. m.need, icon = "bag",
            progress = m.have and m.need > 0 and Clamp(m.have / m.need, 0, 1) or nil }
    end
    local function First(list, n) local t = {}; for j = 1, math.min(n, #list) do t[j] = list[j] end; return t end
    Chunks(out, L["What to make"], First(rows, 12), "timeline")
    Chunks(out, L["Materials: have / need"], First(mats, 12), "materials")
    return out
end

---------------------------------------------------------------------------
-- The views in guided mode (Advanced keeps them as they were)
---------------------------------------------------------------------------
local function RecentRows()
    local ids = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.recentGuides) == "table" and AetherGuideCharDB.recentGuides or {}
    local rows = {}
    for _, id in ipairs(ids) do
        local e = type(id) == "string" and C:FindGuideEntry(id)
        if e and #rows < 5 then
            local chosen = id
            rows[#rows + 1] = { label = e.title, subtitle = C.GuideStatus(e), icon = "guides", run = function() C:GuidePreview(chosen) end }
        end
    end
    if #rows == 0 then rows[1] = L["Guides you pick show here."] end
    return rows
end

local function Income()
    -- Income by source over 30 days, only what "Record where your gold goes" recorded.
    if Setting("recordSpending") ~= true then return nil end
    local SP = E.Spending
    local days = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.spending
    local now = Finite(Safe(E.Now))
    local t = SP and SP.Totals and type(days) == "table" and now and Safe(SP.Totals, days, math.floor(now / 86400), 30)
    if type(t) ~= "table" or (Finite(t.days) or 0) == 0 then return nil end
    local rows = {
        { label = L["Earned"], subtitle = C.GoldText(t.earned), icon = "gold" },
        { label = L["Spent"], subtitle = C.GoldText(t.spent), icon = "gold" },
        { label = L["Overall"], subtitle = C.GoldText((t.earned or 0) - (t.spent or 0)), icon = "gold" },
    }
    local shares = {}
    for k, v in pairs(type(t.e) == "table" and t.e or {}) do if Finite(v) and v > 0 then shares[#shares + 1] = { k = k, v = v } end end
    table.sort(shares, function(a, b) if a.v ~= b.v then return a.v > b.v end return tostring(a.k) < tostring(b.k) end)
    for j = 1, math.min(3, #shares) do
        local s = shares[j]
        rows[#rows + 1] = { label = Str(SP.NAMES and SP.NAMES[s.k] or s.k), subtitle = C.GoldText(s.v), icon = "gold",
            progress = (t.earned or 0) > 0 and Clamp(s.v / t.earned, 0, 1) or nil }
    end
    return rows
end

local baseCards = C.Cards
function C:Cards()
    local out = baseCards(self)
    local tab = self.tab
    if tab == "settings" and out[2] then
        -- The mode, in both modes, so you can always switch back.
        out[2].lines[#out[2].lines + 1] = { label = L["Concept A mode"] .. ": " .. (C.Guided() and L["Guided"] or L["Advanced"]),
            run = function() E:SetSetting("conceptAUXMode", C.Guided() and "advanced" or "guided") end }
        out[2].lines[#out[2].lines + 1] = { label = L["Set up AetherGuide"], run = function() C:StartSetup() end }
        if C.Guided() then
            out[2].lines[#out[2].lines + 1] = { label = L["Concept A next steps in guided mode"] .. ": " .. tostring(Setting("conceptAUXUpcoming") or 2),
                run = function()
                    local v = Setting("conceptAUXUpcoming")
                    E:SetSetting("conceptAUXUpcoming", v == 1 and 2 or v == 2 and 3 or v == 3 and 5 or 1)
                    C:Render()
                end }
        end
    end
    if not C.Guided() then return out end
    local _, _, g = self:Active()
    if tab == "home" then
        if out[1] then
            out[1].actions = { Act(g and L["Continue adventure"] or L["Choose an adventure"], function()
                if g then C:Hide() else C:OpenGoalWizard() end
            end), Act(L["Find my next guide"], function() C:OpenGoalWizard() end) }
        end
        -- The goals take the pinned commands' place (they stay in Advanced
        -- mode and in Settings, Commands).
        for _, d in ipairs(out) do
            if d.key == "pinned" then
                d.title = L["Choose your goal"]
                d.lines = self:GoalRows(4)
                d.actions = { Act(L["All goals"], function() C:OpenGoalWizard() end) }
                d.presentation = "goalgrid"
            end
        end
    elseif tab == "guides" then
        if out[3] then
            local rows = {}
            for _, x in ipairs(C.GOALS) do
                local id = x.id
                if #rows < 6 then rows[#rows + 1] = GoalRow(x, function() C:OpenGoalWizard(id) end) end
            end
            out[3] = Card(L["Find guides by goal"], rows, { Act(L["Find my next guide"], function() C:OpenGoalWizard() end) }, nil, nil, nil, "guide")
            out[3].presentation = "goalgrid"
        end
        if out[4] then
            out[4] = Card(L["Guides you used lately"], RecentRows(), { C.BrowseAction(L["All guides"], "all"),
                C.BrowseAction(L["Favorites"], "favorites"), Act(L["Creator tools"], function() C:SetTab("tools") end) }, nil, nil, nil, "guide")
            out[4].presentation = "directory"
        end
    elseif tab == "quests" then
        local log = QuestRows()
        if out[3] then
            local part = {}
            for j = 1, math.min(5, #log) do part[j] = log[j] end
            if #part == 0 then part[1] = L["Your quest log is empty, or the game didn't say."] end
            out[3] = Card(L["Your quest log"], part, { Page(L["Your quest log"], "@uxquestlog") }, nil, nil, nil, "quest")
            out[3].presentation = "directory"
        end
    elseif tab == "dungeons" and out[1] then
        out[1].actions[1] = Page(L["Choose a dungeon"], "@uxinstances")
    elseif tab == "collections" and out[2] then
        out[2].lines = {
            { label = L["Mounts"], icon = "collections", run = function() C.uxCollectionKind, C.uxCollectionPage = "mount", 1; C:OpenEmbedded("@uxcollection") end },
            { label = L["Pets"], icon = "collections", run = function() C.uxCollectionKind, C.uxCollectionPage = "pet", 1; C:OpenEmbedded("@uxcollection") end },
        }
    elseif tab == "director" and out[4] then
        out[4].actions = {}
        for _, n in ipairs(C.SESSIONS) do
            local m = n
            out[4].actions[#out[4].actions + 1] = Act((L["About %d minutes"]):format(m), function() C:OpenSession(m) end)
        end
    elseif tab == "tools" and out[2] then
        if out[1] then table.insert(out[1].actions, 1, Page(L["Recent workspaces"], "@uxrecent")) end
        -- The creator tools in one place.
        out[2] = Card(L["Creator tools"], {
            { label = L["Route editor"], subtitle = L["Make or change a guide draft. Your guide stays as it is."], icon = "guides", run = function() C:OpenEmbedded("@routeeditor") end },
            { label = L["Guide Factory"], subtitle = L["Make a draft from what the add-on knows, then review it."], icon = "star", run = function() C:OpenEmbedded("@factory") end },
            { label = L["Studio"], subtitle = L["Check a guide and compare versions."], icon = "tools", run = function() C:OpenEmbedded("@studio") end },
        }, { Page(L["Your imported routes"], "@imports"), Page(L["Help"], "@uxhelp") }, nil, nil, nil, "tools")
        out[2].presentation = "directory"
    elseif tab == "gold" and out[2] then
        local rows = Income()
        if rows then out[2].lines = rows; out[2].presentation = "materials" end
    elseif tab == "professions" and self.profTab == "overview" and out[2] and self.prof then
        out[2].actions[#out[2].actions + 1] = Page(L["Skill plan"], "@uxskilltargets")
        out[2].actions[#out[2].actions + 1] = Page(L["Training"], "@uxtraining")
    end
    return out
end

---------------------------------------------------------------------------
-- The window in guided mode: Back and Help at the bottom; the welcome once
---------------------------------------------------------------------------
local baseBuild = C.Build
function C:Build()
    local had = self.frame
    baseBuild(self)
    if had or not self.frame then return end
    local back = U.Button(self.frame, L["Back"], function() C:GoBack() end)
    back:SetSize(64, 22)
    back:SetPoint("BOTTOMLEFT", 10, 8)
    back:Hide()
    self.backButton = back
    local help = U.Button(self.frame, L["Help"], function() C:OpenEmbedded("@uxhelp") end)
    help:SetSize(64, 22)
    help:SetPoint("LEFT", back, "RIGHT", 6, 0)
    help:Hide()
    self.guideHelpButton = help
end

local baseRender = C.Render
function C:Render(reuse)
    baseRender(self, reuse)
    if not (self.frame and self.backButton) then return end
    local guided = C.Guided()
    self.backButton:SetShown(guided and ((self.history and #self.history > 0) or self.embedded ~= nil))
    self.guideHelpButton:SetShown(guided and self.embedded ~= "@uxhelp")
    -- Where you are: the view, then the page (guided mode).
    if guided and self.embedded and self.pageSubtitle then
        local view = ""
        for _, t in ipairs(C.TABS) do if t[1] == self.tab then view = t[2] end end
        self.pageSubtitle:SetText(view .. "  >  " .. (self.embedTitle or C.EMBED_TITLES[self.embedded] or ""))
    end
    if guided then
        self.status:ClearAllPoints()
        self.status:SetPoint("BOTTOMLEFT", 152, 10)
        self.status:SetPoint("BOTTOMRIGHT", self.embedded and -120 or -240, 10)
    end
end

local baseShow = C.Show
function C:Show()
    local r = baseShow(self)
    local _, _, g = self:Active()
    -- The welcome, once: guided, no guide yet, never seen.
    if C.Guided() and not g and Setting("conceptAWelcomeSeen") ~= true and not U.Fighting() then
        E:SetSetting("conceptAWelcomeSeen", true)
        self:OpenEmbedded("@uxwelcome")
    end
    return r
end

-- The pages above lay out as their own compositions.
C.VIEW_SHARES["@uxgoals"] = { { 1 } }
C.VIEW_SHARES["@uxresults"] = { { 1 }, { .5, .5 } }
C.VIEW_SHARES["@uxwelcome"] = { { 1 } }
C.VIEW_SHARES["@uxhelp"] = { { .6, .4 } }
