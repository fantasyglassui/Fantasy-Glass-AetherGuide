-- AetherGuide/Onboarding.lua
-- 7.0 phase 10: Getting started (#7097) and tutorials (#7098).
--
-- Builds on the first-run tour (Tour.lua): the same card now runs
--   * Getting started: short chapters on the main parts of AetherGuide
--     (the tracker and arrow, picking a guide, finding things, the activity
--     center, goals, making it yours, getting help). A chapter ticks off
--     when you finish it, or when you've already done what it teaches
--     (a guide picked, a goal set, a search made...).
--   * Tutorials: hands-on lessons for the bigger tools (the route editor,
--     recording a route, the profession workshop, notices and rules). Each
--     stop says what to try and moves on by itself once you've done it.
-- Ticks are saved account wide in AetherGuideDB.onboarding, with a way to
-- start over. The activity center has a Getting started and a Tutorials
-- page; the first time the tour ends, it says where they are.
--   /ag tour                the first tour, as before
--   /ag tour start          Getting started (the activity center page)
--   /ag tour <chapter>      one chapter or tutorial: basics, guide, search,
--                           activities, goals, yourway, help, editor,
--                           recorder, workshop, rules
--   /ag tour reset          start Getting started over
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local O = {}
E.Onboarding = O

---------------------------------------------------------------------------
-- Saved ticks: AetherGuideDB.onboarding = { done = { id = true }, marks = { name = true } }
---------------------------------------------------------------------------
function O:Data()
    if type(AetherGuideDB) ~= "table" then self.mem = self.mem or { done = {}, marks = {} }; return self.mem end
    local d = AetherGuideDB.onboarding
    if type(d) ~= "table" then d = {}; AetherGuideDB.onboarding = d end
    if type(d.done) ~= "table" then d.done = {} end
    if type(d.marks) ~= "table" then d.marks = {} end
    return d
end

-- Something you did that a chapter teaches ("searched", "knowledge", ...).
function O:Mark(name)
    if type(name) ~= "string" then return end
    local d = self:Data()
    if d.marks[name] then return end
    local n = 0
    for _ in pairs(d.marks) do n = n + 1 end
    if n < 40 then d.marks[name] = true end
end
function O:Marked(name) return self:Data().marks[name] == true end

local function Editor() return E.RouteEditor end
local function Dashboard() return E.Dashboard end
local function DashOpen() local D = Dashboard(); return D and D.IsShown and D:IsShown() or false end
local function HasGuide() return E.GetActiveGuide and E:GetActiveGuide() ~= nil end
local function HasGoal() local G = E.Goals; local list = G and G.List and G.List() or {}; return #list > 0 end

---------------------------------------------------------------------------
-- Chapters and tutorials
---------------------------------------------------------------------------
-- { id, title, blurb, stops = { { title, text, try, check, target } },
--   done = function() (already done without the tour) }
O.CHAPTERS = {
    { id = "basics", title = "The tracker, the arrow and the dashboard",
      blurb = "The first tour: where things are on your screen.",
      done = function() return type(AetherGuideDB) == "table" and AetherGuideDB.tourSeen == true end },
    { id = "guide", title = "Pick a guide",
      blurb = "Open the dashboard and start a guide that suits this character.",
      done = HasGuide,
      stops = {
        { title = "Open the dashboard", text = "The dashboard lists every guide you have. Its home shows a few picks for this character, with the reason for each.",
          try = "Click the gear on the tracker, or type /ag dashboard.", check = DashOpen,
          target = function() return _G.AetherGuideTrackerFrame end },
        { title = "Start a guide", text = "Click the button on a pick, or search for a zone. The tracker switches to the guide's first step.",
          try = "Start any guide.", check = HasGuide },
        { title = "Follow the step", text = "The tracker says what to do, the arrow where. Steps tick off by themselves when the game says they're done.",
          target = function() return _G.AetherGuideTrackerFrame end },
      } },
    { id = "search", title = "Find anything",
      blurb = "One search for guides, quests, NPCs, vendors, trainers, recipes, settings and commands.",
      done = function() return O:Marked("searched") and O:Marked("knowledge") end,
      stops = {
        { title = "The search box", text = "The box at the top of the dashboard finds guides and their steps, and under them NPCs, vendors and trainers, recipes, settings and commands.",
          try = "Type a zone, an NPC or a kind of trainer.", check = function() return O:Marked("searched") end },
        { title = "The Knowledge Center", text = "/ag know opens the Knowledge Center: what a search found, by kind, with more about each one and a button to go there.",
          try = "Type /ag know, or /ag know target with an NPC targeted.", check = function() return O:Marked("knowledge") end },
      } },
    { id = "activities", title = "The activity center",
      blurb = "Professions, classes, dungeons, Forever extras, raid readiness and suggestions.",
      done = function() return O:Marked("activities") end,
      stops = {
        { title = "The activity center", text = "Everything that isn't the guide you're on: your professions, class quests and talents, dungeon walkthroughs, Forever extras and raid readiness.",
          try = "Type /ag activities.", check = function() return O:Marked("activities") end },
        { title = "Suggestions", text = "The Suggestions page ranks what's worth doing now. Rate them, or dismiss the ones you don't want, and the order changes to suit you.",
          try = "Type /ag suggestions.", check = function() return O:Marked("suggestions") end },
      } },
    { id = "goals", title = "Set a goal",
      blurb = "Level, gold, a profession or anything you write: AetherGuide plans around it.",
      done = HasGoal,
      stops = {
        { title = "Your goals", text = "Goals can be a level, an amount of gold, a profession skill, an item or your own words. The dashboard shows how far you are.",
          try = "Type /ag goals level 30, or /ag goals add and your own words.", check = HasGoal },
      } },
    { id = "yourway", title = "Make it yours",
      blurb = "Tracker presets, focus mode, settings and workspaces.",
      stops = {
        { title = "The tracker", text = "/ag tracker compact, standard or detailed changes several tracker settings at once. /ag focus hides everything but the next step.",
          target = function() return _G.AetherGuideTrackerFrame end },
        { title = "Settings", text = "Every setting is in the dashboard, under Settings, with a box to find one by name." ,
          try = "Type /ag config.", check = function() local D = Dashboard(); return DashOpen() and D and D.View and D:View() == "settings" end },
        { title = "Workspaces", text = "Save the dashboard's panels as a workspace, and give the tracker its own look for dungeons, crafting or travel. /ag workspace shows them." },
      } },
    { id = "help", title = "When you need help",
      blurb = "Commands, notices, rules and bug reports.",
      stops = {
        { title = "Help", text = "/ag help lists every command by topic. /ag notices shows what AetherGuide said lately, and /ag rules decides which notices show." },
        { title = "Something wrong?", text = "/ag bug makes a report to copy and send. /ag tour start brings you back to Getting started." },
      } },
}

O.TUTORIALS = {
    { id = "editor", title = "Make your own route", blurb = "The route editor and Guide Studio: steps, places, test runs and sharing.",
      stops = {
        { title = "Open the editor", text = "The route editor makes a new route, or changes a copy of the one you're on.",
          try = "Type /ag edit new.", check = function() local Ed = Editor(); return Ed and Ed.IsOpen and Ed:IsOpen() end },
        { title = "Add a step", text = "Click Add. Each step has a type (accept, do, turn in, go to and more), a quest and a note.",
          try = "Add a step or change one.", check = function() local Ed = Editor(); return Ed and Ed.dirty == true end },
        { title = "Set its place", text = "Stand where the step happens and use your position, or turn on Place on map and click the world map. Shift-click moves the picked step." },
        { title = "Test run", text = "Test run plays the draft step by step as any side or class, without touching your saved progress.",
          try = "Click Test run, or type /ag tryroute." },
        { title = "Save and share", text = "Save keeps the route with your guides, and the version before it too (/ag versions). /ag share gives text to send, or sends it to your group.",
          try = "Click Save.", check = function() local Ed = Editor(); return Ed and Ed.work ~= nil and Ed.dirty == false end },
      } },
    { id = "recorder", title = "Record a route as you play", blurb = "Turn your own play into a route you can edit and share.",
      stops = {
        { title = "Allow recording", text = "Recording is off until you allow it: the setting is \"Record routes\" under Other in the settings. Nothing is recorded until you start." ,
          try = "Turn the setting on, then type /ag rec start.", check = function() local R = E.Recorder; return R and R.IsRecording and R:IsRecording() end },
        { title = "Play as usual", text = "Quests you take, finish and hand in become steps, with the place you stood. /ag rec mark adds a step of your own." },
        { title = "Stop", text = "/ag rec stop ends the recording. The steps are kept.",
          try = "Type /ag rec stop.", check = function() local R = E.Recorder; return R and R.IsRecording and not R:IsRecording() end },
        { title = "Edit it", text = "/ag rec edit opens the recording in the route editor as a draft. The Make your own route tutorial goes on from there." },
      } },
    { id = "workshop", title = "Plan your crafting", blurb = "Recipe trees, make or buy, and ways to get materials.",
      stops = {
        { title = "The workshop", text = "The profession workshop is a page of the activity center, for planning what to make.",
          try = "Type /ag activities workshop.", check = function() return O:Marked("workshop") end },
        { title = "Recipe trees", text = "/ag tree and an item shows what it needs, down to the raw materials. Click a part to open or close it." },
        { title = "Make or buy", text = "/ag makeorbuy and an item compares making it at your prices with buying it. /ag ways and an item lists every way to get a material." },
      } },
    { id = "rules", title = "Notices and rules", blurb = "Choose which notices show, which stand out and which suggestions come first.",
      stops = {
        { title = "Notices", text = "Everything AetherGuide says in chat is kept in a list. The Notices page shows it, newest first.",
          try = "Type /ag rules.", check = function() return O:Marked("notices") end },
        { title = "Make a rule", text = "Click a notice on that page to hide notices like it, only in combat or in dungeons, or to make them stand out.",
          try = "Make a rule.", check = function() local NR = E.NoticeRules; return NR and #NR:Rules() > (O.rulesAtStart or 0) end,
          start = function() local NR = E.NoticeRules; O.rulesAtStart = NR and #NR:Rules() or 0 end },
        { title = "Suggestions too", text = "Rules work on suggestions as well: /ag rules add lower suggestions dungeon puts dungeons lower. /ag rules remove and a number takes one away." },
      } },
}

local byId = {}
for _, c in ipairs(O.CHAPTERS) do byId[c.id] = c end
for _, c in ipairs(O.TUTORIALS) do byId[c.id] = c; c.tutorial = true end
O.byId = byId

function O:IsDone(id)
    local c = byId[id]
    if not c then return false end
    if self:Data().done[id] then return true end
    if c.done then
        local ok, yes = pcall(c.done)
        if ok and yes then return true end
    end
    return false
end

-- Getting started: chapters done, and how many there are.
function O:Progress()
    local done = 0
    for _, c in ipairs(O.CHAPTERS) do if self:IsDone(c.id) then done = done + 1 end end
    return done, #O.CHAPTERS
end

-- The first chapter not done yet, or nil.
function O:NextChapter()
    for _, c in ipairs(O.CHAPTERS) do if not self:IsDone(c.id) then return c end end
end

-- The stops of a chapter, with their start hooks run in order.
local function Stops(c)
    if c.id == "basics" then
        local T = E.Tour
        return T and T.STOPS
    end
    local out = {}
    for _, s in ipairs(c.stops or {}) do
        local stop = s
        if stop.start then
            local check = stop.check
            local started = false
            out[#out + 1] = setmetatable({ check = check and function()
                if not started then started = true; pcall(stop.start) end
                return check()
            end }, { __index = stop })
        else
            out[#out + 1] = stop
        end
    end
    return out
end
O.Stops = Stops

function O:Run(id)
    local c = byId[id]
    local T = E.Tour
    if not (c and T) then return false end
    if c.id == "basics" then
        T:Start()
        self:Data().done.basics = true
        return true
    end
    local finish = function()
        self:Data().done[c.id] = true
        local nx = not c.tutorial and self:NextChapter()
        if nx then E:Print((L["Done: %s. Next in Getting started: %s (/ag tour %s)."]):format(L[c.title], L[nx.title], nx.id))
        else E:Print((L["Done: %s."]):format(L[c.title])) end
    end
    return T:Run(Stops(c), finish) ~= nil
end

function O:Reset()
    local d = self:Data()
    for k in pairs(d.done) do d.done[k] = nil end
end

---------------------------------------------------------------------------
-- The activity center's pages
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end
local TICK, OPEN = "|cff66dd66[x]|r ", "|cff99aabb[ ]|r "

E.ActivityPages = E.ActivityPages or {}

E.ActivityPages.onboarding = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    local done, total = O:Progress()
    Row(rows, Head((L["Getting started: %d of %d done"]):format(done, total)), nil, L["Click a chapter to take it. It ticks off when you finish it, or when you've already done what it teaches."])
    for _, c in ipairs(O.CHAPTERS) do
        local id = c.id
        Row(rows, (O:IsDone(id) and TICK or OPEN) .. L[c.title] .. "  " .. Dim(L[c.blurb]), function() O:Run(id) end)
    end
    Row(rows, Head(L["Tutorials"]))
    Row(rows, "  " .. L["Hands-on lessons for the bigger tools"], function() open("tutorials") end)
    if done > 0 then Row(rows, Dim(L["Start over"]), function() O:Reset(); open("onboarding") end) end
end

E.ActivityPages.tutorials = function(_, rows, open)
    Row(rows, L["‹ Getting started"], function() open("onboarding") end)
    Row(rows, Head(L["Tutorials"]), nil, L["Each stop says what to try and moves on by itself once you've done it."])
    for _, c in ipairs(O.TUTORIALS) do
        local id = c.id
        Row(rows, (O:IsDone(id) and TICK or OPEN) .. L[c.title] .. "  " .. Dim(L[c.blurb]), function() O:Run(id) end)
    end
end

-- Pages you open count as having been there.
do
    local A = E.Adaptive
    if A and A.Open and not A.onbWrapped then
        A.onbWrapped = true
        local open0 = A.Open
        local MARKS = { home = "activities", knowledge = "knowledge", kentity = "knowledge", know = "knowledge",
            suggestions = "suggestions", workshop = "workshop", notices = "notices" }
        function A:Open(page, ...)
            local key = tostring(page or "home"):match("^[^:]+")
            if MARKS[key] then O:Mark(MARKS[key]) end
            if key ~= "home" then O:Mark("activities") end
            return open0(self, page, ...)
        end
    end
end

-- The first time the first tour ends: say where the rest is.
do
    local T = E.Tour
    if T and T.Stop and not T.onbWrapped then
        T.onbWrapped = true
        local stop0 = T.Stop
        function T:Stop(finished, ...)
            local basics = self.stops == nil and self.at ~= nil
            local r = stop0(self, finished, ...)
            if basics then
                local d = O:Data()
                d.done.basics = true
                if not d.told then
                    d.told = true
                    E:Print(L["There's more in Getting started: short tours of the main parts. /ag tour start"])
                end
            end
            return r
        end
    end
end

-- /ag tour <chapter> | start | reset, on top of the first tour.
do
    local c = E.slashCommands and E.slashCommands.tour
    if c and not c.onbWrapped then
        c.onbWrapped = true
        local fn0 = c.fn
        c.fn = function(rest, ...)
            local word = tostring(rest or ""):lower():match("^%s*(%S*)")
            if word == "" then return fn0(rest, ...) end
            if word == "start" or word == "more" or word == "list" then
                local KC = E.KnowledgeCenter
                if not (KC and KC:OpenPage("onboarding")) then
                    for _, ch in ipairs(O.CHAPTERS) do E:Print(("%s%s (/ag tour %s)"):format(O:IsDone(ch.id) and "[x] " or "[ ] ", L[ch.title], ch.id)) end
                end
                return
            elseif word == "tutorials" then
                local KC = E.KnowledgeCenter
                if not (KC and KC:OpenPage("tutorials")) then
                    for _, ch in ipairs(O.TUTORIALS) do E:Print(("%s (/ag tour %s)"):format(L[ch.title], ch.id)) end
                end
                return
            elseif word == "reset" then
                O:Reset()
                E:Print(L["Getting started starts over."])
                return
            elseif byId[word] then
                O:Run(word)
                return
            end
            E:Print(L["/ag tour, /ag tour start (Getting started), /ag tour tutorials, or a chapter: basics, guide, search, activities, goals, yourway, help, editor, recorder, workshop, rules."])
        end
        c.help = L["a short walk round the tracker, the arrow and the dashboard; /ag tour start for Getting started and the tutorials"]
    end
end
