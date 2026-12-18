-- AetherGuide/ProductHelp.lua
-- 8.2 phase 25: a help center for each part of AetherGuide (8245) and tours
-- that show the tools working (8244).
--
--   Help center  every system (ProductSystems.lua) has a short "what it's
--                for", a few tips and its commands with what each does (the
--                /ag help lines, so they never drift apart). A few entries
--                cover the basics (the tracker, the arrow, settings...).
--                Searchable three ways, all from one search:
--                  * /ag setup help <words>
--                  * /ag help <words> when no command or topic has that name
--                  * the Knowledge Center (kind "Help")
--                How much it says follows the experience level (beginner,
--                intermediate, expert: ProductExperience.lua): beginners get
--                the explanation and a few commands, experts every command
--                first (and the route-maker tools).
--   Tours        "Show me" on a system plays a short demonstration on the
--                tour card (Tour.lua): the first stop opens the tool, the
--                next asks you to try one command and moves on once you
--                have. "Tour of your tools" (a tutorial in Getting started,
--                /ag tour tools or /ag setup tour) visits each system you
--                have on, the ones you picked first.
-- Toured systems are saved in AetherGuideDB.product.toured (one flag each).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local PH = {}
E.ProductHelp = PH
local PS = E.ProductSystems

PH.TOUR_MAX = 8          -- systems in the tour of your tools at most
PH.SEARCH_LIMIT = 8

-- What each system is for, a few tips, and the command its demonstration asks you to try.
PH.TEXT = {
    director = { about = "The Adventure Director looks at your level, goals, route and time, and ranks what's worth doing now: a quest hub, a dungeon, a profession step or gold. Each idea says why.",
        tips = { "Rate or skip ideas in /ag next and the order changes to suit you.", "/ag blockers says what stops you going on and how to fix it." },
        try = "blockers" },
    quests = { about = "Quest helpers tell you everything about a quest, find quests near you and point out quests to do together or that rule each other out.",
        tips = { "/ag quest with a quest name or link shows its card.", "/ag radar 2 points the arrow to the second quest giver on the list." },
        try = "combos" },
    leveling = { about = "The leveling lab measures how you level: experience an hour, rested experience, split times and where your experience comes from.",
        tips = { "/ag forecast 40 says when you'll reach level 40 at your pace.", "/ag rested says how long your rested experience lasts." },
        try = "pace" },
    travel = { about = "Travel and exploring gives turn-by-turn directions, an atlas of what you've explored, an encyclopedia of places and ideas for where to explore next.",
        tips = { "/ag gps describes every turn to your step.", "/ag town orders your errands in a town." },
        try = "atlas" },
    safety = { about = "Safety and Hardcore rates how risky the route ahead is, checks you're ready, and keeps your close calls. The danger lines under the step are part of the guide and stay on either way.",
        tips = { "/ag readiness before a hard part.", "/ag saferoute after a death or a run." },
        try = "readiness" },
    professions = { about = "Professions plans your crafting: recipe trees, make or buy, materials, projects and cooldowns, from your own prices.",
        tips = { "/ag tree with an item shows what it needs, down to raw materials.", "/ag reserve keeps materials from being sold." },
        try = "nextcraft" },
    gold = { about = "Gold and market values your gold and bags at the prices you've seen, says how sure each price is, and compares ways to make gold.",
        tips = { "/ag sellplan says what to sell and what to keep.", "/ag goldgoal 250 in 7 plans a goal." },
        try = "wealth" },
    dungeons = { about = "Dungeons and raids puts everything about an instance in one place: maps, bosses, quests, loot, briefings and raid readiness.",
        tips = { "/ag briefing before a run, /ag afterrun when you're done.", "/ag ready scores how ready you are to raid." },
        try = "briefing" },
    character = { about = "Class and character teaches your class and shows your character's growth: lessons, rotations, training costs and talents.",
        tips = { "/ag rotation shows the rotation for your spec and level.", "/ag training says what your next trainings cost." },
        try = "classtips" },
    group = { about = "Group and guild helps you play together: your group's steps, shared progress, guild boards, races and tips left on steps.",
        tips = { "/ag lfg puts a group-finding message in your chat box; you send it.", "Sharing with your group is off until you turn it on." },
        try = "friends" },
    events = { about = "Rares, events and collections tracks rares and world bosses, world events, PvP rank and the mounts and pets you collect.",
        tips = { "/ag rares 2 points the arrow to a rare.", "/ag events says what's on and next." },
        try = "rares" },
    story = { about = "Your story keeps your adventure: a chronicle, a memory book, your own feats and your personal records.",
        tips = { "Keeping a chronicle is off until you turn it on.", "/ag card makes a short summary to paste in chat." },
        try = "records" },
    studio = { about = "Route making is for making and changing routes: the route editor, test runs, versions and the route studio.",
        tips = { "/ag edit new starts a route.", "/ag tryroute plays your draft without touching your progress." },
        try = "versions" },
}

-- The basics: not systems, always there.
PH.GENERAL = {
    { id = "tracker", title = "The tracker", words = "step tracker window skip back",
      text = "The tracker shows your step: what to do, where, and the objectives. Back, Skip and Steps are under it.", command = "/ag tour basics" },
    { id = "arrow", title = "The arrow", words = "arrow direction way point",
      text = "The arrow points to the step and says how far it is. Drag it anywhere, right-click it to lock it.", command = "/ag tour basics" },
    { id = "dashboard", title = "The dashboard", words = "dashboard guides home window",
      text = "Every guide, what you're on and your settings in one window.", command = "/ag dashboard" },
    { id = "settings", title = "Settings", words = "settings options config",
      text = "Every setting is in the dashboard under Settings, with a box to find one by name.", command = "/ag config" },
    { id = "steptext", title = "How much the step text says", words = "beginner intermediate expert reading level explain words",
      text = "Beginner explains game words and complicated steps, expert keeps only the instruction. /ag setup mode changes it.", command = "/ag setup mode" },
    { id = "tools", title = "Turning parts of AetherGuide off", words = "turn off disable enable systems modules simpler",
      text = "Turn off the parts you don't use: their commands, home rows, step lines and timers go away until you turn them back on.", command = "/ag setup tools" },
    { id = "problems", title = "Something wrong?", words = "bug error problem broken report",
      text = "/ag bug makes a report to copy and send. /ag features lists anything turned off after errors.", command = "/ag bug" },
}

---------------------------------------------------------------------------
-- Experience level (from ProductExperience, which reads the step text level)
---------------------------------------------------------------------------
local function Mode()
    local PX = E.ProductExperience
    return PX and PX.Mode and PX:Mode() or "intermediate"
end

-- The commands of a system with their /ag help lines: { { word, line } }.
function PH:Commands(id)
    local s = PS:Get(id)
    local out = {}
    if not s then return out end
    local H = E.SlashHelp
    for _, w in ipairs(s.words or {}) do
        local line = H and H:Line(w)
        if line then out[#out + 1] = { word = w, line = line } end
    end
    if id == "studio" and Mode() == "expert" and H then
        for _, t in ipairs(H.TOPICS) do
            if t.id == "routemaker" then
                for _, w in ipairs(t.words) do
                    local c = E.slashCommands and E.slashCommands[w]
                    if c then out[#out + 1] = { word = w, line = c.help and L[c.help] or "" } end
                end
            end
        end
    end
    return out
end

-- What the help center says about a system, as lines, for the experience level.
function PH:Lines(id, mode)
    local s = PS:Get(id)
    if not s then return {} end
    mode = mode or Mode()
    local t = self.TEXT[id] or {}
    local lines = {}
    local cmds = self:Commands(id)
    local function AddCmds(max)
        for i, c in ipairs(cmds) do
            if max and i > max then
                lines[#lines + 1] = (L["...and %d more: /ag help %s"]):format(#cmds - max, s.topic or id)
                break
            end
            lines[#lines + 1] = "/ag " .. c.word .. (c.line ~= "" and (": " .. c.line) or "")
        end
    end
    if mode == "expert" then
        AddCmds()
        for _, tip in ipairs(t.tips or {}) do lines[#lines + 1] = L[tip] end
    else
        lines[#lines + 1] = L[t.about or s.blurb]
        for _, tip in ipairs(t.tips or {}) do lines[#lines + 1] = L[tip] end
        AddCmds(mode == "beginner" and 3 or nil)
    end
    if PS:IsOff(id) then lines[#lines + 1] = (L["It's turned off: /ag setup on %s."]):format(id) end
    return lines
end

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------
local function Words(q)
    local out = {}
    for w in tostring(q or ""):lower():gmatch("[%w']+") do if #w >= 2 then out[#out + 1] = w end end
    return out
end

-- How many of the words are in the text (0..1).
local function Hits(text, words)
    if #words == 0 then return 0 end
    local low, n = text:lower(), 0
    for _, w in ipairs(words) do if low:find(w, 1, true) then n = n + 1 end end
    return n / #words
end

-- Help that fits the words: { { id, system, title, text, command, score } }, best first.
function PH:Search(query, limit)
    limit = tonumber(limit) or self.SEARCH_LIMIT
    local words = Words(query)
    local out = {}
    if #words == 0 then return out end
    -- One or two words must all be there; with more, most of them.
    local need = #words <= 2 and 1 or 0.6
    for _, s in ipairs(PS.SYSTEMS) do
        local t = self.TEXT[s.id] or {}
        local cmds = self:Commands(s.id)
        local hay = { s.id, L[s.label], L[s.blurb], L[t.about or ""] }
        for _, tip in ipairs(t.tips or {}) do hay[#hay + 1] = L[tip] end
        local title = Hits(L[s.label] .. " " .. s.id, words)
        local body = Hits(table.concat(hay, " "), words)
        local best, bestCmd = 0, nil
        for _, c in ipairs(cmds) do
            local h = Hits(c.word .. " " .. c.line, words)
            if c.word == words[1] then h = h + 0.5 end
            if h > best then best, bestCmd = h, c end
        end
        local score = math.max(title * 1.2, body, best * 0.9)
        if score >= need then
            local text = L[t.about or s.blurb]
            local command = "/ag " .. (s.main or s.words[1])
            if bestCmd and best >= body and best * 0.9 >= title * 1.2 then
                text, command = bestCmd.line, "/ag " .. bestCmd.word
            end
            out[#out + 1] = { id = s.id, system = s.id, title = L[s.label], text = text, command = command, score = score }
        end
    end
    for _, g in ipairs(self.GENERAL) do
        local score = math.max(Hits(L[g.title] .. " " .. g.words, words), Hits(L[g.text], words) * 0.8)
        if score >= need * 0.8 then
            out[#out + 1] = { id = "general:" .. g.id, title = L[g.title], text = L[g.text], command = g.command, score = score }
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
    end)
    for i = #out, limit + 1, -1 do out[i] = nil end
    return out
end

-- Lines for /ag setup help <words> and /ag help <words>.
function PH:SearchLines(query)
    local found = self:Search(query, 5)
    if #found == 0 then return {} end
    local lines = { (L["Help about \"%s\":"]):format(tostring(query)) }
    for _, r in ipairs(found) do
        lines[#lines + 1] = "  " .. E:ThemeText("|cffffd966") .. r.title .. "|r: " .. r.text .. (r.command and ("  (" .. r.command .. ")") or "")
    end
    return lines
end

E:RegisterKnowledgeProvider("help", {
    search = function(query, limit)
        local out = {}
        for _, r in ipairs(PH:Search(query, limit)) do
            local sys = r.system
            out[#out + 1] = { kind = "help", id = r.id, title = r.title, detail = r.text, command = r.command,
                score = math.min(1, r.score * 0.85), actLabel = sys and L["Open its help"] or nil,
                run = sys and function() PH:Open(sys) end or nil }
        end
        return out
    end,
    inspect = function(id)
        local sys = tostring(id or ""):match("^general:") and nil or id
        if sys and PS:Get(sys) then return PH:Lines(sys) end
        for _, g in ipairs(PH.GENERAL) do
            if "general:" .. g.id == id then return { L[g.text], g.command and (L["Or type %s."]):format(g.command) or nil } end
        end
    end,
})
do
    local KC = E.KnowledgeCenter
    if KC and KC.KIND_LABELS then
        KC.KIND_LABELS.help = "Help"
        local have = false
        for _, k in ipairs(KC.KIND_ORDER or {}) do if k == "help" then have = true end end
        if not have and KC.KIND_ORDER then table.insert(KC.KIND_ORDER, 2, "help") end
    end
end

---------------------------------------------------------------------------
-- Tours (8244)
---------------------------------------------------------------------------
local function RunWord(word, rest)
    local c = E.slashCommands and E.slashCommands[word]
    if c and c.fn then
        local ok, err = pcall(c.fn, rest or "")
        if not ok then E:ReportError("/ag " .. word, err) end
    end
end
PH.RunWord = RunWord

local function Toured()
    local d = PS:Data()
    if type(d.toured) ~= "table" then d.toured = {} end
    return d.toured
end
function PH:Toured(id) return Toured()[id] == true end

-- A system's demonstration: open it, try one command, where to find more.
function PH:DemoStops(id)
    local s = PS:Get(id)
    if not s then return {} end
    local t = self.TEXT[id] or {}
    local stops = {
        { title = L[s.label], text = L[t.about or s.blurb], show = function() RunWord(s.main or s.words[1]) end },
    }
    local try = t.try
    if try and E.slashCommands and E.slashCommands[try] then
        local tip = t.tips and t.tips[1]
        stops[#stops + 1] = { title = L["Try it"], text = L[tip or s.blurb], try = (L["Type /ag %s."]):format(try),
            check = function() return PS.sessionWords and PS.sessionWords[try] == true end }
    end
    stops[#stops + 1] = { title = L["More about it"], text = (L["/ag setup help %s lists every command it has. /ag setup tools turns it off if you don't need it."]):format(id) }
    return stops
end

function PH:Demo(id)
    local s = PS:Get(id)
    local T = E.Tour
    if not (s and T) then return false end
    if PS:IsOff(id) then PS:SayOff(id); return false end
    return T:Run(self:DemoStops(id), function() Toured()[id] = true end) ~= nil
end

-- The systems the tour visits: on, the ones you picked first, at most TOUR_MAX.
function PH:TourSystems()
    local PX = E.ProductExperience
    local ranked = PX and PX.Ranked and PX:Ranked() or nil
    local out = {}
    for _, r in ipairs(ranked or {}) do
        if #out < self.TOUR_MAX and PS:IsOn(r.system.id) then out[#out + 1] = r.system end
    end
    if not ranked then
        for _, s in ipairs(PS.SYSTEMS) do if #out < self.TOUR_MAX and PS:IsOn(s.id) then out[#out + 1] = s end end
    end
    return out
end

function PH:TourStops()
    local stops = { { title = L["Tour of your tools"], text = L["A quick look at each part of AetherGuide you have on. Each stop opens the tool; Next moves on, Close stops."] } }
    for _, s in ipairs(self:TourSystems()) do
        local sys = s
        local t = self.TEXT[s.id] or {}
        stops[#stops + 1] = { title = L[s.label], text = L[t.about or s.blurb],
            try = "/ag " .. (s.main or s.words[1]), show = function() RunWord(sys.main or sys.words[1]) end }
    end
    stops[#stops + 1] = { title = L["That's the tour"], text = L["/ag setup brings back this list, help for each part and the setup. /ag setup tour shows the tour again."] }
    return stops
end

function PH:Tour()
    local T = E.Tour
    if not T then return false end
    local list = self:TourSystems()
    return T:Run(self:TourStops(), function()
        for _, s in ipairs(list) do Toured()[s.id] = true end
        Toured().all = true
    end) ~= nil
end

-- In Getting started: a tutorial that runs the tour of your tools.
do
    local O = E.Onboarding
    if O and O.TUTORIALS and O.byId and not O.byId.tools then
        local tut = setmetatable({ id = "tools", title = "Tour of your tools", tutorial = true,
            blurb = "Each part of AetherGuide you have on, opened and explained." },
            { __index = function(_, k) if k == "stops" then return PH:TourStops() end end })
        table.insert(O.TUTORIALS, 1, tut)
        O.byId.tools = tut
    end
end

---------------------------------------------------------------------------
-- Pages: the help center in the activity center
---------------------------------------------------------------------------
E.ActivityPages = E.ActivityPages or {}
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return E:ThemeText("|cff99aabb") .. text .. "|r" end

function PH:Open(id)
    PH.returnTo = nil
    local KC = E.KnowledgeCenter
    return KC and KC:OpenPage(id and ("phelp:" .. id) or "phelp") or false
end

-- Context help (9.0 9270): a panel opens its own help entry straight away,
-- and the entry's first row takes you back to the panel. back = { label =
-- "Settings: Travel", run = function() ... end }.
function PH:Exists(id)
    if PS:Get(id) then return true end
    for _, g in ipairs(PH.GENERAL) do if g.id == id then return true end end
    return false
end
function PH:OpenFrom(id, back)
    if not self:Exists(id) then id = nil end
    local KC = E.KnowledgeCenter
    PH.returnTo = type(back) == "table" and type(back.run) == "function" and back or nil
    return KC and KC:OpenPage(id and ("phelp:" .. id) or "phelp") or false
end
-- The way back, as a row (taken once it's used).
local function BackRow(rows)
    local back = PH.returnTo
    if not back then return end
    rows[#rows + 1] = { text = (L["‹ Back to %s"]):format(tostring(back.label or L["the dashboard"])), onClick = function()
        PH.returnTo = nil
        local panel = _G.AetherGuideActivityPanel
        if panel and panel.Hide then panel:Hide() end
        local ok, err = pcall(back.run)
        if not ok then E:ReportError("help back", err) end
    end, tooltip = L["Back where you opened the help from."] }
end
PH.BackRow = BackRow

E.ActivityPages.phelp = function(page, rows, open)
    local id = page:match("^phelp:(.+)$")
    BackRow(rows)
    -- One of the basics (the tracker, the arrow, settings...): its own entry.
    for _, g in ipairs(PH.GENERAL) do
        if id == g.id then
            Row(rows, L["‹ Help center"], function() open("phelp") end)
            Row(rows, Head(L[g.title]))
            Row(rows, "  " .. L[g.text], nil, L[g.text])
            local word = g.command and g.command:match("^/ag (%w+)")
            Row(rows, "  " .. Dim(g.command or ""), word and function() RunWord(word, g.command:match("^/ag %w+%s+(.+)$")) end or nil)
            return
        end
    end
    if id and id:match("^find:") then
        local q = id:sub(6)
        Row(rows, L["‹ Help center"], function() open("phelp") end)
        Row(rows, Head((L["Help about \"%s\""]):format(q)))
        local found = PH:Search(q)
        if #found == 0 then Row(rows, Dim(L["Nothing found. Try other words, or /ag help for every command."])) end
        for _, r in ipairs(found) do
            local sys = r.system
            Row(rows, r.title .. "  " .. Dim(r.text), sys and function() open("phelp:" .. sys) end or nil, r.command)
        end
        return
    end
    local s = id and PS:Get(id)
    if s then
        Row(rows, L["‹ Help center"], function() open("phelp") end)
        Row(rows, Head(L[s.label]) .. (PS:IsOff(s.id) and ("  " .. Dim(L["(turned off)"])) or ""), nil, L[s.blurb])
        for _, line in ipairs(PH:Lines(s.id)) do
            local word = line:match("^/ag (%w+)")
            Row(rows, "  " .. line, word and PS:IsOn(s.id) and function() RunWord(word) end or nil)
        end
        if PS:IsOn(s.id) then
            Row(rows, "  " .. L["Show me how it works"], function() PH:Demo(s.id) end)
        else
            Row(rows, "  " .. L["Turn it on"], function() PS:Set(s.id, true); open("phelp:" .. s.id) end)
        end
        return
    end
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    Row(rows, Head(L["Help center"]), nil, L["Click a part for what it's for, tips and its commands. /ag setup help <words> searches it."])
    for _, sys in ipairs(PS.SYSTEMS) do
        local sid = sys.id
        Row(rows, "  " .. L[sys.label] .. "  " .. Dim(L[sys.blurb]), function() open("phelp:" .. sid) end)
    end
    Row(rows, Head(L["The basics"]))
    for _, g in ipairs(PH.GENERAL) do
        local gid = g.id
        Row(rows, "  " .. L[g.title] .. "  " .. Dim(L[g.text]), function() open("phelp:" .. gid) end, g.command)
    end
end

---------------------------------------------------------------------------
-- 10.0 (10-204): help for each Modern Glass page, opened by the "?" on the
-- page (GlassHelp.lua draws it in the dashboard). Each: its name, what it is
-- for, then one line for each part of it. tour = the page has a stop of the
-- Glass tour (GlassWelcome.lua).
---------------------------------------------------------------------------
PH.GLASS = {
    { id = "today", title = L["Today"], tour = true,
      about = L["Today shows the guide you're on and what to do now."],
      lines = {
          L["The banner names your guide and how far through it you are."],
          L["Guide sections: click one to look at its steps; Back to current step comes back."],
          L["Current objective: your step, who it's with and its objectives. Continue guide closes the window and takes you back to it."],
          L["Route preview: where the step is and the way there. Travel itinerary has the whole trip."],
          L["Up next: the steps after this one."],
      } },
    { id = "guides", title = L["Guides"], tour = true,
      about = L["Guides lists every guide you have, by kind, with the next one for your level first."],
      lines = {
          L["The tabs pick a kind of guide; Filters narrows the list."],
          L["Click a guide to see it beside the list. Start guide starts it and keeps your place in it."],
          L["A guide from a pack that isn't loaded says Load to preview; that changes nothing until you start it."],
          L["The search box at the top finds a guide by its name or zone."],
      } },
    { id = "tools", title = L["Tools"],
      about = L["Tools holds everything else, in Play, Plan and Review."],
      lines = {
          L["Pinned: the tools you use most, in the row under the banner. More shows the rest."],
          L["Settings: Basic first, then Advanced, with one search over both."],
          L["Back at the top of a tool's page brings you here again."],
      } },
    { id = "tracker", title = L["The tracker"], tour = true,
      about = L["The tracker shows your step: where, what to do, who it's with and its objectives."],
      lines = {
          L["A tinted box is a danger warning for this step."],
          L["Up next is the step after this one."],
          L["Next moves on by hand, Skip passes this step, Back goes to the one before and Undo Skip brings a skipped step back."],
          L["Drag the tracker to move it, unless it's locked. Settings has the rest."],
      } },
    { id = "trackermenu", title = L["The tracker's Settings"],
      about = L["The Settings button on the tracker moves, locks and sizes it."],
      lines = {
          L["Unlock to move lets you drag the tracker; Lock keeps it where it is."],
          L["Snap to screen edges lines it up with the edges and the middle of the screen."],
          L["Reset position puts it back where it started."],
          L["Tracker size: - and + make it smaller or larger."],
          L["All tracker settings opens them in the dashboard."],
      } },
}
function PH:GlassPage(id)
    for _, p in ipairs(self.GLASS) do if p.id == id then return p end end
    return nil
end
