-- AetherGuide/ConceptACards.lua
-- Concept A: what each view and each inside page shows (ConceptA.lua has the
-- overview). Everything is read from other modules and never made up: an
-- empty card says what it's missing.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Plain, Str, Finite, Clamp, Setting = U.Safe, U.Plain, U.Str, U.Finite, U.Clamp, U.Setting

---------------------------------------------------------------------------
-- Card and button makers
---------------------------------------------------------------------------
local function Action(label, word, arg) return { label = label, run = function() C:Launch(word, arg) end } end
-- An activity center page, shown inside the window.
local function Page(label, key) return { label = label, run = function() C:OpenEmbedded(key, label) end } end
local function Classic(label, view, section) return { label = label, run = function() C:Classic(view, section) end } end
local function Row(label, run, tip) return { label = label, run = run, tip = tip } end
local function Card(title, lines, actions, progress, map, key, icon)
    return { title = title, lines = lines or {}, actions = actions or {}, progress = progress, map = map, key = key, icon = icon }
end
local function ToolCard(title, description, actions, icon) return Card(title, { description }, actions, nil, nil, nil, icon) end
C.Card = Card

---------------------------------------------------------------------------
-- Reading the guide
---------------------------------------------------------------------------
local function Describe(s)
    local v = Str(Safe(E.DescribeStep, E, s))
    if v ~= "" then return v end
    return Str(s and (s.note or s.action))
end
C.Describe = Describe

function C:Active()
    local s, i, g = Safe(E.GetActiveStep, E)
    return s, i or 1, g
end

-- Progress through a guide: share (0..1) and "done / total", or nil.
function C:Progress(g)
    if not g then return nil end
    local a, b = Safe(E.GetApplicableProgress, E, g)
    a, b = Finite(a), Finite(b)
    if a and b and b > 0 then return Clamp(a / b, 0, 1), ("%d / %d"):format(a, b) end
    return nil
end

-- The next few steps that apply to you, from step i on.
function C:Steps(g, i, max)
    local out = {}
    if not (g and type(g.steps) == "table") then return out end
    i = i or 1
    local stop = math.min(#g.steps, i + 250)
    for j = i, stop do
        local s = g.steps[j]
        if type(s) == "table" and Safe(E.IsStepApplicable, E, s) ~= false and not Safe(E.IsStepSkipped, E, g.id, j) then
            out[#out + 1] = { step = s, index = j }
            if #out >= max then break end
        end
    end
    return out
end

-- Up to five upcoming guide points on the first one's map: where each step
-- is, nothing in between. A picture of where, not a path to walk.
function C:RoutePoints(g, i)
    local map, points = nil, {}
    for _, r in ipairs(self:Steps(g, i, 5)) do
        local m, x, y = Safe(E.GetStepPoint, E, r.step)
        m, x, y = Finite(m), Finite(x), Finite(y)
        if m and m > 0 and m % 1 == 0 and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            if not map then map = m end
            if m ~= map then break end
            points[#points + 1] = { x = x, y = y, index = r.index, step = r.step }
        end
    end
    local info = map and C_Map and C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, map)
    local name = type(info) == "table" and Str(info.name) or ""
    if name == "" then name = L["Reference locations"] end
    return { mapID = map, points = points, name = name }
end

---------------------------------------------------------------------------
-- Professions (Branches.lua: what the game shows)
---------------------------------------------------------------------------
C.PROFESSIONS = { "Herbalism", "Mining", "Skinning", "Alchemy", "Blacksmithing", "Enchanting", "Engineering",
    "Leatherworking", "Tailoring", "Cooking", "Fishing", "First Aid", "Jewelcrafting", "Inscription" }

local function Professions()
    local out = {}
    local b = E.Branches
    if not b then return out end
    for _, n in ipairs(C.PROFESSIONS) do
        local s = Finite(Safe(b.GetProfessionSkill, b, n))
        local cap = Finite(Safe(b.GetProfessionCap, b, n))
        if s and s > 0 then out[#out + 1] = { name = n, skill = s, cap = cap } end
    end
    return out
end

local function SkillText(p)
    return ("%d / %s"):format(p.skill, p.cap and tostring(p.cap) or "?")
end

function C:ProfessionRows()
    local out = {}
    for _, p in ipairs(Professions()) do
        local n = p.name
        local r = Row(L[n] .. "  " .. SkillText(p), function()
            C.prof = n
            C.profTab = "overview"
            C:Render()
        end)
        -- For the profession list: its icon, a skill meter, the one picked.
        r.icon, r.selected = n, C.prof == n
        r.progress = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil
        out[#out + 1] = r
    end
    if #out == 0 then out[1] = L["No professions seen yet. Open your profession window or skills."] end
    return out
end

---------------------------------------------------------------------------
-- The cards
---------------------------------------------------------------------------
local function SkillCard()
    local list = Professions()
    local selected
    for _, p in ipairs(list) do if p.name == C.prof then selected = p end end
    selected = selected or list[1]
    if not selected then
        return Card(L["Profession progress"], { L["No professions seen yet."] }, { Page(L["Open professions"], "professions") },
            nil, nil, "profession")
    end
    C.prof = selected.name
    local p = selected
    local share = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil
    return Card(L[p.name], { SkillText(p), L["Skill as the game shows it. A profession guide has the next checked step."] },
        { Page(L["Profession guide"], "skill:" .. p.name) }, share, nil, "profession")
end

local function GuideCard(g, s)
    if not g then
        return Card(L["Current guide"], { L["No guide is selected."] },
            { C.BrowseAction(L["Choose a guide"], "recommended"), Classic(L["Browse guides"], "leveling") }, nil, nil, "guide")
    end
    local share, counts = C:Progress(g)
    local progressLine = counts and (L["Steps: %s"]):format(counts) or L["Progress isn't known yet."]
    return Card(L["Current guide"], { Str(g.title), progressLine, Describe(s) },
        { { label = L["Continue guide"], run = function() C:Hide() end }, C.BrowseAction(L["Choose a guide"], "recommended") },
        share, nil, "guide")
end

local function RouteCard(g, i)
    local d = Card(L["Route preview"], { L["Where the next steps are. Not a checked walking path."] },
        { Action(L["Route tools"], "route", ""), Page(L["Route shape"], "routeopt") }, nil, C:RoutePoints(g, i), "route")
    -- The Routes view gives the map more room.
    d.mapHeight = C.tab == "routes" and 220 or 134
    return d
end

local function QuestCard(g, i)
    local lines = {}
    -- Numbered with the guide's own step numbers; the one you're on marked.
    for _, r in ipairs(C:Steps(g, i, 4)) do lines[#lines + 1] = { label = Describe(r.step), number = r.index, selected = r.index == i } end
    if #lines == 0 then lines[1] = L["No steps ahead."] end
    return Card(L["Next steps"], lines, { Page(L["Quest details"], "@quest"), Action(L["Review guide"], "review", "") },
        nil, nil, "quest")
end

C.RISK_WORDS = { high = L["High risk"], medium = L["Some risk"] }
function C:Risks(g, i, max)
    local h = E.HardcoreGuardian
    local risks = h and g and Safe(h.RiskyAhead, h, g, (i or 1) - 1, 12, max or 3)
    return type(risks) == "table" and risks or {}
end

local function RiskCard(g, i)
    local lines = {}
    for _, r in ipairs(C:Risks(g, i, 3)) do
        local word = C.RISK_WORDS[r.rating] or L["Risk"]
        lines[#lines + 1] = word .. ": " .. Describe(r.step)
    end
    if #lines == 0 then lines[1] = L["No risky steps noted ahead. The data isn't complete."] end
    return Card(L["Danger ahead"], lines, { Page(L["Preparation"], "prep") }, nil, nil, "risk")
end

local function DirectorCard()
    local lines = {}
    local d = E.AdventureDirector
    if d and Setting("adventureDirector") ~= false then
        local list = Safe(d.List, d)
        if type(list) == "table" then
            for n = 1, math.min(3, #list) do
                local o = list[n]
                if type(o) == "table" and Str(o.title) ~= "" then
                    local r = Row(Str(o.title), function() C:Hide(); Safe(d.Act, d, o) end)
                    -- Where the idea comes from and how long it takes, as the Director says.
                    local parts = {}
                    local from = type(d.SOURCE_NAMES) == "table" and Str(d.SOURCE_NAMES[o.source or ""]) or ""
                    if from ~= "" then parts[#parts + 1] = from end
                    local time = Finite(o.minutes) and d.MinutesText and Str(Safe(d.MinutesText, o.minutes, o.timeSure)) or ""
                    if time ~= "" then parts[#parts + 1] = time end
                    r.subtitle = table.concat(parts, "  ·  ")
                    r.icon = o.source == "training" and "professions" or o.source == "handin" and "quests" or o.source == "farm" and "gold" or "star"
                    lines[#lines + 1] = r
                end
            end
        end
    end
    if #lines == 0 and d and Setting("adventureDirector") ~= false then
        -- What fits the next hour, when there is nothing to click.
        for _, line in ipairs(Safe(d.NowLines, d, 60, 3) or {}) do
            if type(line) == "string" and line ~= "" and #lines < 3 then lines[#lines + 1] = line end
        end
    end
    if #lines == 0 then lines[1] = L["No suggestions right now."] end
    return Card(L["What to do next"], lines, { Action(L["Adventure Director"], "next", "") }, nil, nil, "director")
end

-- Mounts and pets for you (Collections.lua), had and in all, by kind.
local function CollectionCounts()
    local co = E.Collections
    if not (co and co.List) or (co.Loaded and not Safe(co.Loaded, co)) then return nil end
    local list = Safe(co.List, co)
    if type(list) ~= "table" then return nil end
    local done, kinds = 0, {}
    for _, r in ipairs(list) do
        if type(r) == "table" then
            if r.have then done = done + 1 end
            local k = type(r.e) == "table" and r.e.kind
            if k == "mount" or k == "pet" then
                local v = kinds[k] or { 0, 0 }
                v[2] = v[2] + 1
                if r.have then v[1] = v[1] + 1 end
                kinds[k] = v
            end
        end
    end
    return done, #list, kinds
end

local function CollectionCard()
    local done, total, kinds = CollectionCounts()
    local actions = { Page(L["Your collection"], "@collections"), Page(L["Collection goals"], "collectgoals") }
    if not done then
        return Card(L["Collections"], { L["Collection data isn't loaded."] }, actions, nil, nil, "collection")
    end
    local lines = { (L["%d of %d mounts and pets for you collected"]):format(done, total) }
    if kinds.mount then lines[#lines + 1] = (L["Mounts: %d of %d"]):format(kinds.mount[1], kinds.mount[2]) end
    if kinds.pet then lines[#lines + 1] = (L["Pets: %d of %d"]):format(kinds.pet[1], kinds.pet[2]) end
    local d = Card(L["Collections"], lines, actions, total > 0 and done / total or nil, nil, "collection")
    -- The rings: only kinds that have entries, counted as the collection says.
    d.metrics = {}
    if kinds.mount then d.metrics[#d.metrics + 1] = { label = L["Mounts"], done = kinds.mount[1], total = kinds.mount[2] } end
    if kinds.pet then d.metrics[#d.metrics + 1] = { label = L["Pets"], done = kinds.pet[1], total = kinds.pet[2] } end
    return d
end

-- Lines from a provider that returns a list of text (the activity log's).
local function Lines(fn, owner, max, ...)
    local raw = Safe(fn, owner, ...)
    local out = {}
    if type(raw) == "table" then
        for n = 1, math.min(max or 6, #raw) do
            if type(raw[n]) == "string" and raw[n] ~= "" then out[#out + 1] = raw[n] end
        end
    end
    if #out == 0 then out[1] = L["No activity recorded."] end
    return out
end

local function ActivityCard()
    local s = E.AdventureStats
    return Card(L["Recent activity"], Lines(s and s.TimelineLines, s, 6, 1),
        { Action(L["Activity"], "activity", ""), Action(L["Records"], "records", "") }, nil, nil, "activity")
end

-- Pinned commands (9263): the same list as the dashboard's home and the
-- side panel, with the same word on when one won't do much now.
local function PinnedCard()
    local S = E.DashboardSettings
    local lines = {}
    local list = S and S.Palette and Safe(S.Palette) or {}
    for _, p in ipairs(type(list) == "table" and list or {}) do
        local word = p.word
        local label = Str(p.label)
        if p.hint then label = label .. "  *" end
        lines[#lines + 1] = Row(label, function()
            C:Hide()
            if S.RunCommand then S.RunCommand(word) end
        end)
    end
    if #lines == 0 then lines[1] = L["Nothing pinned. Pin commands in Settings, Commands."] end
    return Card(L["Pinned commands"], lines, { Page(L["Knowledge Center"], "knowledge"), Classic(L["Commands"], "settings", "commands") },
        nil, nil, "pinned")
end

-- The guides that fit your faction, in the usual order (at most max).
local function FittingGuides(max)
    local out = {}
    local list = Safe(E.GetOrderedGuides, E) or {}
    local faction = UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil
    for _, q in ipairs(list) do
        if type(q) == "table" and q.id and (not faction or not q.faction or q.faction == "Both" or q.faction == faction) then
            out[#out + 1] = q
            if #out >= max then break end
        end
    end
    return out
end

local function PickGuideRow(q)
    local id = q.id
    local tip = type(q.category) == "string" and q.category or nil
    -- A look first (the guide browser); switching is a separate click there.
    return Row(Str(q.title), function()
        if C.GuidePreview then C.guidePreview = nil; C:GuidePreview(id); return end
        if Safe(E.SelectGuide, E, id) then C:Hide() end
    end, tip)
end

local function GuideLibrary()
    local lines = {}
    for _, q in ipairs(FittingGuides(6)) do lines[#lines + 1] = PickGuideRow(q) end
    if #lines == 0 then lines[1] = L["No guides are loaded."] end
    return lines
end

-- Dungeons the add-on has walkthroughs for (DungeonIntel.lua); a click
-- shows its overview in the next card.
local function DungeonCard()
    local d = E.DungeonIntel
    local rows = {}
    local list = d and Safe(d.Dungeons, d)
    if type(list) == "table" then
        for j = 1, math.min(C.MAX_ROWS, #list) do
            local r = list[j]
            if type(r) == "table" and type(r.guide) == "table" then
                local g = r.guide
                rows[#rows + 1] = Row(Str(g.title or g.dungeon), function() C.instance = g; C:Render() end)
            end
        end
    end
    if #rows == 0 then rows[1] = L["No dungeon walkthroughs are loaded."] end
    return Card(L["Dungeon guides"], rows,
        { Page(L["Instances"], "@instances"), Page(L["Dungeon walkthroughs"], "dungeons"), Page(L["Raid journal"], "raidj") })
end

local function DungeonDetail()
    local d = E.DungeonIntel
    local g = C.instance
    if not g then
        local _, _, active = C:Active()
        if active and active.kind == "walkthrough" then g = active end
    end
    local actions = { Action(L["Dungeon atlas"], "dungeonatlas", ""), Page(L["Boss mechanics"], "mechanics") }
    if not (d and d.Overview and g) then
        return ToolCard(L["Dungeon maps"], L["Pick a dungeon to see what the add-on knows about it."], actions)
    end
    local lines = {}
    for _, line in ipairs(Safe(d.Overview, d, g) or {}) do
        if type(line) == "string" and #lines < C.MAX_ROWS then lines[#lines + 1] = line end
    end
    if #lines == 0 then lines[1] = L["The add-on has no overview for this one."] end
    local picked = g
    table.insert(actions, 1, { label = L["Instances"], run = function() C.instance = picked; C:OpenEmbedded("@instance", Str(picked.title or picked.dungeon)) end })
    return Card(Str(g.title or g.dungeon), lines, actions)
end

C.TABS = {
    { "home", L["Dashboard"] }, { "guides", L["Guides"] }, { "routes", L["Routes"] }, { "quests", L["Quests"] },
    { "director", L["Adventure Director"] }, { "dungeons", L["Dungeons"] }, { "professions", L["Professions"] }, { "gold", L["Gold"] },
    { "collections", L["Collections"] }, { "tools", L["Tools"] }, { "analytics", L["Analytics"] }, { "settings", L["Settings"] },
}
C.PROF_TABS = {
    { "overview", L["Professions"] }, { "planner", L["Planner"] }, { "recipes", L["Recipes"] },
    { "materials", L["Materials"] }, { "markets", L["Markets"] }, { "custom", L["Custom routes"] },
}

-- What the profession guides say about one profession: the milestones
-- ahead of your skill (a training step that raises your cap past it, or a
-- step with a skill target above your skill), lowest first, at most four;
-- the next training and the next skill milestone; the guide points of the
-- first gathering loop (else of the training step) as a reference map;
-- and, when you picked one of this profession's recipes, what one craft
-- needs against your bags. Read from the loaded guides; never guessed.
C.MAX_MILESTONES = 4
function C:ProfessionSnapshot(p)
    local out = { steps = {}, materials = {} }
    if type(p) ~= "table" or not p.name then return out end
    local A = E.Adaptive
    local index = A and A.Index and Safe(A.Index, A)
    local faction = UnitFactionGroup and Safe(UnitFactionGroup, "player")
    local found = {}
    for _, g in ipairs(type(index) == "table" and type(index.professions) == "table" and index.professions or {}) do
        local fits = type(g) == "table" and type(g.steps) == "table"
            and (not g.faction or not faction or g.faction == faction or g.faction == "Both" or g.faction == "Neutral")
        for i = 1, fits and math.min(#g.steps, C.MAX_RETAINED) or 0 do
            local step = g.steps[i]
            if type(step) == "table" and step.skillName == p.name and Safe(E.IsStepApplicable, E, step) ~= false then
                local cap, target = Finite(step.skillCap), Finite(step.skillTarget)
                local training = step.action == "TRAIN_RANK" and cap ~= nil
                if (training and p.cap and cap > p.cap) or (not training and target and target > p.skill) then
                    found[#found + 1] = { guide = g, index = i, step = step, target = training and cap or target, training = training }
                end
            end
        end
    end
    table.sort(found, function(x, y)
        if x.target ~= y.target then return x.target < y.target end
        if x.training ~= y.training then return x.training end
        if x.guide.id ~= y.guide.id then return tostring(x.guide.id) < tostring(y.guide.id) end
        return x.index < y.index
    end)
    local seen = {}
    for _, r in ipairs(found) do
        if r.training and not out.training then out.training = r end
        if not r.training and not out.nextStep then out.nextStep = r end
        local key = tostring(r.target) .. (r.training and "t" or "s")
        if not seen[key] and #out.steps < C.MAX_MILESTONES then
            seen[key] = true
            out.steps[#out.steps + 1] = r
        end
        if not out.route and r.step.action == "GATHER_LOOP" then
            local m = self:RoutePoints(r.guide, r.index)
            if #m.points > 0 then out.route = m end
        end
    end
    if not out.route and out.training then
        local m = self:RoutePoints(out.training.guide, out.training.index)
        if #m.points > 0 then out.route, out.trainerRoute = m, true end
    end
    -- The recipe you picked, if it's from this profession's window.
    local r = self.selectedRecipe
    local from = self.selectedRecipeProfession
    if A and A.MaterialPlan and type(r) == "table" and type(r.items) == "table" and from ~= nil
        and (from == p.name or from == L[p.name]) then
        out.recipe = r
        out.materials = Safe(A.MaterialPlan, A, 1, r.items) or {}
    end
    return out
end

-- The current crafting project in one line, or nil (read only).
function C:ProjectSummary()
    local CPJ = E.CraftProjects
    if type(AetherGuideCharDB) ~= "table" or not (CPJ and CPJ.Current) then return nil end
    local p = Safe(CPJ.Current, CPJ)
    if type(p) ~= "table" or Str(p.name) == "" then return nil end
    local total = 0
    for _, it in ipairs(type(p.items) == "table" and p.items or {}) do total = total + (Finite(it.count) or 0) end
    return (L["Crafting project: %s, %d to make"]):format(Str(p.name), total)
end

-- Loads an installed guide pack (the pack loader in AdaptiveProgress.lua),
-- only on a click and not in a fight. Nothing is downloaded.
function C:LoadPack(name, done)
    if not U.NotInFight() then return false end
    if not E.LoadAdaptivePack then self:Notify(L["That tool isn't in this version."]); return false end
    local ok, why = Safe(E.LoadAdaptivePack, E, name)
    self.cardCache, self.guideCatalog = nil, nil
    if self:IsShown() then self:Render() end
    if ok then
        self:Notify(done)
    else
        why = Str(why)
        self:Notify(why ~= "" and why or L["That pack couldn't load. It may not be installed."])
    end
    return ok == true
end

function C:LoadProfessionGuides()
    return self:LoadPack("AetherGuide_Professions", L["Profession guides loaded."])
end

local function Milestone(r)
    local head = r.training and (L["Next training: cap %d"]):format(r.target) or (L["Next milestone: skill %d"]):format(r.target)
    return head .. "  ·  " .. Describe(r.step)
end

local function ProfessionOverview()
    local list = Professions()
    local selected
    for _, p in ipairs(list) do if p.name == C.prof then selected = p end end
    selected = selected or list[1]
    local data = C:ProfessionSnapshot(selected)
    local hero = SkillCard()
    hero.hero, hero.weight = true, 1.94
    if selected then
        hero.iconKey = selected.name
        hero.lines = { (L["Skill %s"]):format(SkillText(selected)) }
        if data.training then
            hero.lines[#hero.lines + 1] = (L["Next training: cap %d"]):format(data.training.target)
        end
        if data.nextStep then
            hero.lines[#hero.lines + 1] = (L["Next milestone: skill %d"]):format(data.nextStep.target)
        end
        if not data.training and not data.nextStep then
            hero.lines[#hero.lines + 1] = L["No milestones ahead in the loaded profession guides."]
        end
    end
    local steps = {}
    for _, r in ipairs(data.steps) do
        local v = r
        steps[#steps + 1] = Row(Milestone(v), function()
            if not U.NotInFight() then return end
            if Safe(E.SelectGuide, E, v.guide.id, v.index) then C:Hide() end
        end, Describe(v.step))
    end
    if #steps == 0 then steps[1] = L["No profession guide steps for this skill. Load the profession guides first."] end
    local mats = {}
    if data.recipe then
        mats[1] = (L["%s × %d"]):format(Str(data.recipe.name), 1)
        for j = 1, math.min(4, #data.materials) do
            local m = data.materials[j]
            local name = Str(Safe(E.ItemName, E, m.itemId))
            if name == "" then name = "#" .. tostring(m.itemId) end
            local have, need = Finite(m.have), Finite(m.need)
            mats[#mats + 1] = { label = (L["%s: need %d, have %s, missing %s"]):format(name, m.need or 0, tostring(m.have or "?"), tostring(m.missing or "?")),
                icon = "bag", progress = have and need and need > 0 and Clamp(have / need, 0, 1) or nil }
        end
    else
        mats[1] = L["Pick one of this profession's recipes to see what one craft needs."]
    end
    local overview = {}
    for _, p in ipairs(list) do
        overview[#overview + 1] = { label = L[p.name] .. "  " .. SkillText(p), icon = p.name,
            progress = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil }
    end
    if #overview == 0 then overview[1] = L["No professions seen yet."] end
    local project = C:ProjectSummary()
    if project then overview[#overview + 1] = project end
    local advice = {}
    if data.training then advice[#advice + 1] = Describe(data.training.step) end
    if data.nextStep then advice[#advice + 1] = Describe(data.nextStep.step) end
    if #advice == 0 then advice[1] = L["No profession guide steps for this skill. Load the profession guides first."] end
    -- A reference map: where the guide's points are, not a path to walk.
    local route = Card(data.trainerRoute and L["Training reference map"] or L["Gathering reference map"],
        data.route and {} or { L["No guide points for this profession yet."] },
        { Action(L["Gathering routes"], "gatherroute", ""), Page(L["Profession guides"], "professions") },
        nil, data.route, nil, "gathering")
    route.mapHeight, route.weight = 132, 1.23
    return {
        Card(L["My professions"], C:ProfessionRows(), { Page(L["All professions"], "professions") }),
        hero,
        Card(L["Leveling plan"], steps, { { label = L["Load profession guides"], run = function() C:LoadProfessionGuides() end },
            Page(L["Skill-up planner"], "recipeplan") }),
        Card(L["Material tracker"], mats, { Page(L["Your recipes"], "@recipes"), Page(L["Materials needed"], "@materials") },
            nil, nil, nil, "materials"),
        route,
        Card(L["Profession overview"], overview, { Page(L["Crafting projects"], "@projects") }),
        Card(L["Recommendations"], advice, { Page(L["Workshop"], "workshop") }),
        ToolCard(L["Quick actions"], L["Recipe and market tools."],
            { Page(L["Your recipes"], "@recipes"), Page(L["Market"], "@market") }),
    }
end

local function ProfessionCards()
    local p = C.profTab
    if p == "overview" then return ProfessionOverview() end
    local spec = {
        planner = {
            { L["Skill progression"], L["Plan training and skill targets."],
                { Page(L["Profession guides"], "professions"), Page(L["Skill-up planner"], "recipeplan") } },
            { L["Crafting projects"], L["What your crafting projects need."],
                { Page(L["Crafting projects"], "@projects"), Page(L["Recipe tree"], "@crafttree"), Page(L["Workshop"], "workshop") } },
        },
        recipes = {
            { L["Your recipes"], L["Open your profession window to read your recipes."],
                { Page(L["Your recipes"], "@recipes"), Page(L["Recipe atlas"], "recipeatlas") } },
            { L["Recipe tree"], L["What a recipe needs and where else it comes from."],
                { Page(L["Recipe tree"], "@crafttree"), Page(L["Workshop"], "workshop") } },
        },
        materials = {
            { L["Materials needed"], L["Pick one of your recipes and how many to make; your bags are counted."],
                { Page(L["Materials needed"], "@materials"), Action(L["Shopping list"], "shop", "") } },
            { L["Your other characters"], L["Materials your other characters were seen with."],
                { Page(L["Other characters"], "altmats"), Page(L["Spare materials"], "surplus") } },
        },
        markets = {
            { L["Market"], L["Prices you've seen, not promised sale prices."],
                { Page(L["Market"], "@market"), Action(L["Gold goals"], "goldplan", "") } },
            { L["Farming returns"], L["Compare what your farming brought in."], { Action(L["Route gold"], "routegold", "") } },
        },
        custom = {
            { L["Custom routes"], L["Make and edit guide drafts in the Studio."],
                { Page(L["Route editor"], "@routeeditor"), Page(L["Studio"], "@studio") } },
            { L["Route review"], L["Check the guide you're on before you follow it."],
                { Action(L["Review guide"], "review", ""), Page(L["Route shape"], "routeopt") } },
        },
    }
    local out = { SkillCard() }
    for _, r in ipairs(spec[p] or {}) do out[#out + 1] = ToolCard(r[1], r[2], r[3]) end
    return out
end

local function SettingsCards()
    return {
        ToolCard(L["Look"], L["Concept A's window and the tracker's look."], {
            { label = L["Window size"], run = function() C:CycleScale() end },
            { label = L["See-through"], run = function() C:CycleAlpha() end },
            { label = L["Tracker look"], run = function() E:SetSetting("conceptATracker", not C.TrackerEnabled()); C:Render() end },
            { label = L["Route preview"], run = function() E:SetSetting("conceptARoutePreview", not C.RouteEnabled()); C:Render() end },
        }),
        Card(L["Concept A now"], {
            (L["Window size: %d%%"]):format(math.floor(Clamp(Setting("conceptAScale") or 1, 0.70, 1.20) * 100 + 0.5)),
            (L["See-through: %d%%"]):format(math.floor(Clamp(Setting("conceptAAlpha") or 0.96, 0.70, 1) * 100 + 0.5)),
            L["Tracker look"] .. ": " .. U.OnOff(C.TrackerEnabled()),
            L["Route preview"] .. ": " .. U.OnOff(C.RouteEnabled()),
            L["Concept A progress line"] .. ": " .. U.OnOff(C.ContextEnabled()),
            L["Layout"] .. ": " .. C.SettingLabel("conceptALayoutPreset"),
            L["Tracker detail"] .. ": " .. C.SettingLabel("conceptATrackerDensity"),
        }, { Page(L["Tracker layout"], "@settings"), { label = L["Reset the home cards"], run = function() C:ResetLayout() end },
            Classic(L["All settings"], "settings"), Classic(L["Commands"], "settings", "commands") }),
        ToolCard(L["Tracker layout"], L["The tracker's own layouts and accessibility settings."], {
            Action(L["Compact"], "tracker", "compact"), Action(L["Standard"], "tracker", "standard"),
            Action(L["Detailed"], "tracker", "detailed"), Page(L["Tracker layout"], "@settings"),
        }),
        ToolCard(L["Usual dashboard"], L["The usual dashboard and Fantasy Glass UI stay as they are."], {
            { label = L["Turn off Concept A"], run = function()
                E:SetSetting("conceptADashboard", false)
                E:SetSetting("conceptATracker", false)
                C:Classic("foryou")
            end },
            Classic(L["Usual dashboard"], "foryou"),
            Classic(L["Dashboard panels"], "settings", E.Dashboard and E.Dashboard.PANELS_SECTION or "panels"),
        }),
    }
end

-- The cards of the view you're on.
function C:Cards()
    local s, i, g = self:Active()
    local t = self.tab
    if t == "home" then
        return { GuideCard(g, s), DirectorCard(), RouteCard(g, i), QuestCard(g, i), SkillCard(), RiskCard(g, i),
            CollectionCard(), ActivityCard(), PinnedCard() }
    elseif t == "professions" then
        return ProfessionCards()
    elseif t == "gold" then
        return C.GoldCards and C:GoldCards() or {}
    elseif t == "guides" then
        return {
            GuideCard(g, s),
            C.RecommendedCard and C:RecommendedCard()
                or Card(L["Loaded guides"], GuideLibrary(), { Page(L["Pick a guide"], "@guides"), Classic(L["Class guides"], "class") }),
            C.KindsCard and C:KindsCard() or ToolCard(L["Kinds of guide"], L["Browse the packs you have and the ones you can add."], {
                Classic(L["Endgame"], "endgame"), Classic(L["Exploring"], "exploring"),
                Classic(L["Battlegrounds"], "pvp"), Classic(L["World events"], "events"),
            }),
            ToolCard(L["Make a guide"], L["Write, check and share guide drafts."],
                { Page(L["Studio"], "@studio"), Page(L["Guide Factory"], "@factory"), Action(L["Review guide"], "review", "") }),
            ToolCard(L["Guide exchange"], L["Bring routes in, write them out, and pick your path."], {
                { label = L["Import"], run = function() C:ShowExchange("import", L["Import"], "") end },
                { label = L["Export"], run = function() C:OpenExport() end },
                Page(L["Your imported routes"], "@imports"), Page(L["Route choices"], "@choices"),
            }),
            ToolCard(L["Class guides"], L["Your talent window marks the next talent for the spec you pick. It never spends points for you."],
                { Page(L["Pick your spec"], "@specs") }),
        }
    elseif t == "routes" then
        return {
            RouteCard(g, i), QuestCard(g, i),
            ToolCard(L["Travel planning"], L["Compare route options and see the guide's points."],
                { Action(L["Route tools"], "route", ""), Page(L["Route shape"], "routeopt") }),
            ToolCard(L["Exploring"], L["Places and routes the add-on knows."],
                { Action(L["Atlas"], "atlas", ""), Action(L["Gathering routes"], "gatherroute", ""),
                    C.BrowseAction(L["Find a guide"], "all", "exploring") }),
        }
    elseif t == "quests" then
        return {
            QuestCard(g, i), GuideCard(g, s),
            ToolCard(L["Quest details"], L["What a quest needs and what it leads to."],
                { Page(L["Quest details"], "@quest"), Page(L["Knowledge Center"], "knowledge") }),
            RiskCard(g, i),
            ToolCard(L["Report this step"], L["What's wrong? Saved on this computer. Nothing is sent."], {
                { label = L["Report this step"], run = function() C:OpenNotes("report") end },
                { label = L["How was this step?"], run = function() C:OpenNotes("feedback") end },
            }),
        }
    elseif t == "director" then
        return {
            DirectorCard(), GuideCard(g, s), RiskCard(g, i),
            ToolCard(L["Plan ahead"], L["Goals, suggestions and getting ready."],
                { Page(L["Activity center"], "home"), Page(L["Preparation"], "prep") }),
        }
    elseif t == "dungeons" then
        local list = DungeonCard()
        -- No walkthroughs loaded: load the installed pack, or find one.
        local DI = E.DungeonIntel
        local known = DI and Safe(DI.Dungeons, DI)
        if type(known) ~= "table" or #known == 0 then
            list.actions[2] = { label = L["Load dungeon guides"],
                run = function() C:LoadPack("AetherGuide_DungeonsAndClasses", L["Dungeon guides loaded."]) end }
        end
        list.actions[4] = C.BrowseAction(L["Browse dungeon guides"], "all", "dungeons")
        return {
            list, DungeonDetail(),
            ToolCard(L["Getting ready and loot"], L["Gear, consumables and your role."],
                { Page(L["Role check"], "roleready"), Page(L["Loot plan"], "lootplan") }),
            ToolCard(L["Your runs"], L["How your runs went."], { Page(L["Dungeon numbers"], "dstats"), Page(L["Runs"], "runs") }),
        }
    elseif t == "collections" then
        return {
            CollectionCard(),
            ToolCard(L["Mounts and pets"], L["What each one needs."],
                { Page(L["Your collection"], "@collectionlist"), Page(L["Mounts"], "collectmounts"), Page(L["Pets"], "collectpets") }),
            ToolCard(L["Reputation"], L["Your standing and its rewards."],
                { Page(L["Reputation"], "reputation"), Page(L["Collection goals"], "collectgoals") }),
            ToolCard(L["Exploring"], L["Zones to find and rare creatures."], { Page(L["Rares"], "collectrare"), Action(L["Atlas"], "atlas", "") }),
        }
    elseif t == "tools" then
        return {
            ToolCard(L["Knowledge Center"], L["Search everything the add-on knows and its tools."],
                { Page(L["Knowledge Center"], "knowledge"), Page(L["Tools"], "tools") }),
            ToolCard(L["Studio"], L["Check a guide's steps and edit guides."],
                { Page(L["Studio"], "@studio"), Page(L["Guide Factory"], "@factory"), Action(L["Review guide"], "review", "") }),
            ToolCard(L["Workspaces and extensions"], L["Your workspaces and the add-ons that extend AetherGuide."],
                { Page(L["Workspaces"], "workspaces"), Page(L["Extensions"], "extensions") }),
            ToolCard(L["Usual dashboard"], L["Every part of the usual dashboard is still there."], {
                Classic(L["Usual dashboard"], "foryou"), Classic(L["Get more guides"], "getmore"),
                Classic(L["Characters"], "characters"),
            }),
        }
    elseif t == "analytics" then
        local S = E.AdventureStats
        return {
            ActivityCard(),
            Card(L["Leveling numbers"], Lines(S and S.XPLines, S, 6),
                { Action(L["Activity"], "activity", ""), Action(L["Forecast"], "forecast", "") }),
            ToolCard(L["Gold numbers"], L["Prices and farming you've recorded."],
                { Page(L["Market"], "@market"), Action(L["Route gold"], "routegold", "") }),
            Card(L["Your records"], Lines(S and S.RecordLines, S, 6),
                { Action(L["Records"], "records", ""), Page(L["Dungeon numbers"], "dstats") }),
        }
    elseif t == "settings" then
        return SettingsCards()
    end
    return {}
end

---------------------------------------------------------------------------
-- Inside pages: rows { text, onClick, tooltip }, like the activity center's
---------------------------------------------------------------------------
local function AddRow(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

C.EMBED_TITLES = {
    ["@guides"] = L["Pick a guide"], ["@recipes"] = L["Your recipes"], ["@materials"] = L["Materials needed"],
    ["@quest"] = L["Quest details"], ["@collections"] = L["Your collection"], ["@settings"] = L["Tracker layout"],
}
-- Where "Open in its own window" goes from each of Concept A's own pages.
C.EMBED_NATIVE = {
    ["@guides"] = function() C:Classic("leveling") end,
    ["@recipes"] = function() C:Activity("recipes") end,
    ["@materials"] = function() C:Activity("recipes") end,
    ["@quest"] = function() C:Launch("quest", "") end,
    ["@collections"] = function() C:Activity("collect") end,
    ["@settings"] = function() C:Classic("settings") end,
}

local Pages = {}
C.Pages = Pages -- ConceptAWorkspaces.lua adds the Studio and Trading desk pages

Pages["@guides"] = function(rows)
    for _, q in ipairs(FittingGuides(C.MAX_RETAINED)) do
        local r = PickGuideRow(q)
        AddRow(rows, r.label, r.run, r.tip)
    end
    if #rows == 0 then AddRow(rows, L["No guides are loaded."]) end
end

Pages["@quest"] = function(rows)
    local step = C:Active()
    local q = step and Finite(step.questId)
    local QK = E.QuestKnowledge
    if not q then AddRow(rows, L["This step has no quest."]); return end
    for _, line in ipairs(QK and Safe(QK.Lines, QK, q) or {}) do
        if type(line) == "string" and line ~= "" then AddRow(rows, line, nil, line) end
    end
    if #rows == 0 then AddRow(rows, L["The add-on knows nothing more about this quest."]) end
end

-- Recipes from your open profession window (AdaptiveProgress.lua).
Pages["@recipes"] = function(rows)
    local A = E.Adaptive
    local recipes, why
    if A and A.CaptureRecipes then recipes, why = Safe(A.CaptureRecipes, A) end
    if type(why) == "string" then AddRow(rows, why) end
    if type(recipes) ~= "table" then recipes = {} end
    for j = 1, math.min(C.MAX_RETAINED, #recipes) do
        local r = recipes[j]
        if type(r) == "table" and type(r.items) == "table" then
            local cap = Safe(A.RecipeCapacity, A, r)
            AddRow(rows, (L["%s · your bags can make %s"]):format(Str(r.name), tostring(cap or "?")), function()
                C.selectedRecipe = r
                C.selectedRecipeProfession = A.recipeProfession
                C.craftCount = 1
                C:OpenEmbedded("@materials", L["Materials needed"])
            end, L["Pick it to see what it needs, for as many as you want to make."])
        end
    end
    if #rows == 0 then AddRow(rows, L["Open a profession window first"]) end
end

-- What the picked recipe needs for n crafts, against your bags.
Pages["@materials"] = function(rows)
    local A = E.Adaptive
    local r = C.selectedRecipe
    if not (A and A.MaterialPlan and type(r) == "table" and type(r.items) == "table") then
        AddRow(rows, L["Pick one of your recipes first."], function() C:OpenEmbedded("@recipes", L["Your recipes"]) end)
        return
    end
    local n = math.floor(Clamp(C.craftCount or 1, 1, C.MAX_CRAFTS))
    C.craftCount = n
    AddRow(rows, (L["%s × %d"]):format(Str(r.name), n))
    AddRow(rows, L["One more"], function() C.craftCount = math.min(C.MAX_CRAFTS, n + 1) end)
    AddRow(rows, L["One fewer"], function() C.craftCount = math.max(1, n - 1) end)
    for _, m in ipairs(Safe(A.MaterialPlan, A, n, r.items) or {}) do
        local name = Str(Safe(E.ItemName, E, m.itemId))
        if name == "" then name = "#" .. tostring(m.itemId) end
        AddRow(rows, (L["%s: need %d, have %s, missing %s"]):format(name, m.need or 0, tostring(m.have or "?"), tostring(m.missing or "?")))
    end
    AddRow(rows, L["Your recipes"], function() C:OpenEmbedded("@recipes", L["Your recipes"]) end)
end

Pages["@collections"] = function(rows)
    local co = E.Collections
    if co and co.Ensure then Safe(co.Ensure, co) end
    local list = co and co.List and Safe(co.List, co)
    if type(list) ~= "table" or #list == 0 then AddRow(rows, L["Collection data isn't loaded."]); return end
    for j = 1, math.min(C.MAX_RETAINED, #list) do
        local r = list[j]
        if type(r) == "table" and type(r.e) == "table" then
            local line = co.Line and Safe(co.Line, r) or Str(r.e.name or r.e.key)
            AddRow(rows, Str(line), nil, Str(line))
        end
    end
end

-- The tracker's layout settings, each a click to the next choice.
C.TRACKER_SETTINGS = { "conceptALayoutPreset", "conceptATrackerDensity", "conceptAArt", "conceptAAutoRefresh", "conceptAMotion", "trackerWidth", "trackerUpcoming", "accessLargeText", "accessHighContrast",
    "conceptATrackerScale", "conceptATrackerAlpha", "conceptARoutePreview", "conceptATrackerContext" }

local function Def(key)
    for _, d in ipairs(E.settingDefs or {}) do if d.key == key then return d end end
    return nil
end

local function ChoiceLabel(d, v)
    if type(v) == "boolean" then return U.OnOff(v) end
    for _, c in ipairs(d.choices or {}) do if c.value == v then return L[c.label] end end
    return tostring(v)
end

-- A setting's current choice in words (its own choice label).
function C.SettingLabel(key)
    local d = Def(key)
    local v = Setting(key)
    if not d then return Str(v) end
    if v == nil then v = d.default end
    return ChoiceLabel(d, v)
end

Pages["@settings"] = function(rows)
    for _, key in ipairs(C.TRACKER_SETTINGS) do
        local d = Def(key)
        if d then
            local v = Setting(key)
            AddRow(rows, L[d.label] .. ": " .. ChoiceLabel(d, v), function()
                local now = Setting(key)
                if type(d.default) == "boolean" then
                    E:SetSetting(key, now ~= true)
                elseif type(d.choices) == "table" and #d.choices > 0 then
                    local nextValue = d.choices[1].value
                    for j, c in ipairs(d.choices) do
                        if c.value == now then nextValue = d.choices[j % #d.choices + 1].value; break end
                    end
                    E:SetSetting(key, nextValue)
                end
            end, d.tooltip and L[d.tooltip] or nil)
        end
    end
    AddRow(rows, L["Window check"], function() C:OpenEmbedded("@windowaudit") end)
end

-- The rows of an inside page: Concept A's own, or the activity center's
-- (with the bridge so its links stay here). At most C.MAX_RETAINED.
-- Rows as the cards draw them: text (at most C.MAX_TEXT long), tooltip and
-- click only; rows with no text are dropped; at most C.MAX_RETAINED. Pure.
C.MAX_TEXT = 4096
function C.NormalizeRows(rows)
    local out = {}
    if type(rows) ~= "table" then return out end
    for j = 1, math.min(#rows, C.MAX_RETAINED) do
        local r = rows[j]
        if type(r) == "table" then
            local text = Str(r.text)
            if text ~= "" then
                out[#out + 1] = { text = text:sub(1, C.MAX_TEXT),
                    tooltip = type(r.tooltip) == "string" and r.tooltip:sub(1, C.MAX_TEXT) or nil,
                    onClick = type(r.onClick) == "function" and r.onClick or nil }
            end
        end
    end
    return out
end

function C:ReadEmbedded(key)
    local rows = {}
    -- A page that fails says so and leaves Back and the other buttons working.
    local ok, err = pcall(function()
        if Pages[key] then
            Pages[key](rows)
        else
            local A = E.Adaptive
            local got = A and A.Rows and A.Rows(A, key, C.bridge)
            if type(got) == "table" then rows = got end
        end
    end)
    if not ok then
        U.Report("page " .. tostring(key), err)
        return { { text = L["This page couldn't be read. /ag bug has the details."] } }
    end
    return C.NormalizeRows(rows)
end

-- The open inside page as cards: one with the page's name and its buttons,
-- then the rows of this page, six to a card.
-- Pages made of their own cards (the guide browser, the gold goal):
-- C.CARD_PAGES[key]() -> cards.
C.CARD_PAGES = C.CARD_PAGES or {}

function C:EmbeddedCards()
    local key = self.embedded
    if not key then return {} end
    local own = C.CARD_PAGES[key]
    if own then
        local ok, cards = pcall(own)
        if ok and type(cards) == "table" then return cards end
        U.Report("page " .. key, cards)
        return { Card(self.embedTitle or C.EMBED_TITLES[key] or L["Activity center"], { L["This page couldn't be read. /ag bug has the details."] },
            { { label = L["Back"], run = function() C:CloseEmbedded() end } }) }
    end
    if not self.embedRows then self.embedRows = self:ReadEmbedded(key) end
    local rows = self.embedRows
    local per = C.PAGE_SIZE
    local pages = math.max(1, math.ceil(#rows / per))
    self.embedPage = math.floor(Clamp(self.embedPage or 1, 1, pages))
    local first = (self.embedPage - 1) * per + 1
    local title = self.embedTitle or C.EMBED_TITLES[key] or L["Activity center"]
    local native = C.EMBED_NATIVE[key] or function() C:Activity(key) end
    local out = {
        Card(title, { (L["Page %d of %d"]):format(self.embedPage, pages), (L["%d rows"]):format(#rows) }, {
            { label = L["Back"], run = function() C:CloseEmbedded() end },
            { label = L["Previous page"], run = function() C:PageMove(-1) end },
            { label = L["Next page"], run = function() C:PageMove(1) end },
            { label = L["Open in its own window"], run = native },
        }, pages > 1 and self.embedPage / pages or nil),
    }
    if #rows == 0 then
        out[2] = Card(title, { L["This page has nothing to show yet."] })
        return out
    end
    local last = math.min(first + per - 1, #rows)
    for i = first, last, C.MAX_ROWS do
        local lines = {}
        for j = i, math.min(i + C.MAX_ROWS - 1, last) do
            local r = rows[j]
            if type(r) == "table" then
                local fn = r.onClick
                local text = Str(r.text)
                lines[#lines + 1] = { label = text, tip = type(r.tooltip) == "string" and r.tooltip or nil,
                    run = type(fn) == "function" and function() C:EmbeddedAction(fn, text) end or nil }
            end
        end
        out[#out + 1] = Card((L["Rows %d to %d"]):format(i, math.min(i + C.MAX_ROWS - 1, last)), lines)
    end
    return out
end
