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
local function Snapshot()
    return { tab = C.tab, embedded = C.embedded, embedTitle = C.embedTitle, profTab = C.profTab,
        guidePreview = C.guidePreview, guideBackTo = C.guideBackTo, uxGoal = C.uxGoal, uxQuest = C.uxQuest }
end

local function Push(state)
    if not C.Guided() or C.goingBack then return end
    local h = C.history or {}
    C.history = h
    local last = h[#h]
    if last and last.tab == state.tab and last.embedded == state.embedded then return end
    h[#h + 1] = state
    while #h > C.HISTORY_MAX do table.remove(h, 1) end
end

local baseOpen = C.OpenEmbedded
function C:OpenEmbedded(key, title)
    local before = Snapshot()
    local ok = baseOpen(self, key, title)
    if ok and not self.inAction and self.embedded ~= before.embedded then Push(before) end
    return ok
end

local baseTab = C.SetTab
function C:SetTab(id)
    local before = Snapshot()
    local ok = baseTab(self, id)
    if ok and (before.tab ~= id or before.embedded) then Push(before) end
    return ok
end

function C:GoBack()
    if not U.NotInFight() then return false end
    local s = self.history and table.remove(self.history)
    if not s then
        if self.embedded then self:CloseEmbedded() end
        return false
    end
    self.goingBack = true
    self.tab, self.profTab = s.tab, s.profTab or "overview"
    self.embedded, self.embedTitle, self.embedRows, self.embedPage = s.embedded, s.embedTitle, nil, 1
    self.guidePreview, self.guideBackTo, self.uxGoal, self.uxQuest = s.guidePreview, s.guideBackTo, s.uxGoal, s.uxQuest
    self.cardCache = nil
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    self:Render()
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
C.CARD_PAGES["@uxsession"] = function()
    local n = Clamp(C.uxSession or 60, 15, 240)
    local AD = E.AdventureDirector
    local rows = {}
    for _, o in ipairs(AD and AD.List and Safe(AD.List, AD, n) or {}) do
        local m = type(o) == "table" and Finite(o.minutes)
        if type(o) == "table" and Str(o.title) ~= "" and #rows < C.MAX_ROWS and (not m or m <= n) then
            local item = o
            local time = m and AD.MinutesText and Str(Safe(AD.MinutesText, m, o.timeSure)) or ""
            rows[#rows + 1] = { label = Str(o.title), subtitle = time ~= "" and time or L["How long isn't known"], icon = "director",
                run = function() C:Hide(); Safe(AD.Act, AD, item) end }
        end
    end
    if #rows == 0 then rows[1] = L["No suggestions right now."] end
    local d = Card((L["About %d minutes"]):format(n), rows, {}, nil, nil, nil, "director")
    d.presentation = "recommend"
    return { Card(L["Plan a session"], { L["Ideas from the Adventure Director that fit the time, with its own estimates. Not a fixed plan."] },
        { Act(L["Back"], function() C:GoBack() end) }, nil, nil, nil, "director"), d }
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
            out[4].actions[#out[4].actions + 1] = Act((L["About %d minutes"]):format(m), function() C.uxSession = m; C:OpenEmbedded("@uxsession") end)
        end
    elseif tab == "tools" and out[2] then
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
