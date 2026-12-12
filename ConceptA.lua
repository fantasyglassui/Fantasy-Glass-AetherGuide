-- AetherGuide/ConceptA.lua
-- Concept A (development overlay 1): an opt-in dashboard and tracker look in
-- midnight, indigo, violet and gold. Off by default; nothing changes until
-- the player turns it on.
--   /ag concepta            open the Concept A dashboard (a preview, no setting changes)
--   /ag concepta on | off   use it for /ag dashboard and the tracker's gear, and style the tracker
--   /ag concepta classic    the usual dashboard
--   /ag concepta route      the reference points under the tracker's step list, on or off
--   /ag concepta <view>     open on one view (home, guides, routes, quests, ...)
--
-- The existing engines stay in charge: Concept A only shows what other
-- modules already know (the active guide, observed profession skill, the
-- Adventure Director, collections, the activity log, Hardcore risk) and
-- opens the existing tools (the activity center, the dashboard, /ag
-- commands) for everything else. It never makes up data: the route preview
-- draws the next few guide points on the same map as plain dots, and says
-- that they are not a checked walking path.
--
-- Works beside the 9.0 dashboard: opening one hides the other, the ? opens
-- the help center for the view (9270, with a way back), pinned commands
-- (9263) are on the home view, the Settings view links to the Commands and
-- Dashboard panels sections (9265), and the window fits the screen after
-- the game's UI scale (9051). Its place is kept with the other windows
-- (AetherGuideDB.panels.conceptA), so /ag reset layout covers it.
--
-- The window is made the first time it opens and reuses a fixed set of
-- cards, rows and buttons: a refresh never makes new frames.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local C = { version = 1, tab = "home", profTab = "overview", widgets = {}, tabs = {} }
E.ConceptA = C

local P = {
    bg = { 11 / 255, 16 / 255, 36 / 255 },
    panel = { 23 / 255, 29 / 255, 56 / 255 },
    violet = { 119 / 255, 57 / 255, 218 / 255 },
    glow = { 183 / 255, 138 / 255, 1 },
    gold = { 217 / 255, 181 / 255, 108 / 255 },
    text = { 243 / 255, 235 / 255, 221 / 255 },
    muted = { 0.70, 0.73, 0.83 },
    danger = { 1, 0.46, 0.43 },
    good = { 0.40, 0.9, 0.61 },
}
C.Palette = P

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function Report(where, err)
    if E.ReportError then E:ReportError("Concept A: " .. tostring(where), err) end
end

-- Calls a provider; an error is reported and gives nil, so one broken
-- module never stops a view from drawing.
local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    Report("data", a)
    return nil
end

local function Plain(x)
    if E.Plain then return E.Plain(x) end
    return x
end

local function Str(x)
    x = Plain(x)
    if type(x) == "string" or type(x) == "number" then return tostring(x) end
    return ""
end

local function Finite(x)
    x = tonumber(Plain(x))
    if x and x == x and math.abs(x) < math.huge then return x end
    return nil
end

local function Clamp(x, lo, hi)
    return math.max(lo, math.min(hi, Finite(x) or lo))
end

local function Setting(k) return E:GetSetting(k) end

local function Say(text) AetherGuide.Out(text) end

function C.Enabled() return Setting("conceptADashboard") == true end
function C.TrackerEnabled() return Setting("conceptATracker") == true end
function C.RouteEnabled() return Setting("conceptARoutePreview") == true end

function C:Contrast()
    return E.Access and E.Access.HighContrast and E.Access:HighContrast() and true or false
end

function C:Paint(f, role, selected, alpha)
    if not (f and f.SetBackdropColor) then return end
    local b = role == "root" and P.bg or P.panel
    local e = selected and P.glow or P.gold
    if selected then b = P.violet end
    if self:Contrast() then
        b, e, alpha = { 0, 0, 0 }, { 1, 1, 1 }, 1
    end
    f:SetBackdropColor(b[1], b[2], b[3], alpha or 0.96)
    f:SetBackdropBorderColor(e[1], e[2], e[3], selected and 1 or 0.72)
end

local function Panel(parent, role)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    E.ApplyGlassStyle(f, 0.96)
    E.RoundGlass(f, 8)
    C:Paint(f, role)
    return f
end

local function Text(parent, size, color, template)
    local f = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    local path, _, flags = f:GetFont()
    if path then f:SetFont(path, size, flags or "") end
    local rgb = P[color or "text"]
    f:SetTextColor(rgb[1], rgb[2], rgb[3])
    f:SetJustifyH("LEFT")
    f:SetWordWrap(false)
    if E.Access and E.Access.StyleText then E.Access:StyleText(f) end
    return f
end

local function Button(parent, label, fn)
    local b = E.CreateGlassButton(parent, 120, 25, label)
    E.RoundGlass(b, 6, true)
    C:Paint(b, "button")
    b:SetScript("OnClick", function()
        if not fn then return end
        local ok, err = pcall(fn)
        if not ok then Report("action", err) end
    end)
    return b
end

function C:Notify(s)
    if self.status then self.status:SetText(s or "") end
end

function C:Hide()
    if self.frame then self.frame:Hide() end
end

function C:IsShown()
    return self.frame ~= nil and self.frame:IsShown() and true or false
end

---------------------------------------------------------------------------
-- Opening the existing tools
---------------------------------------------------------------------------
-- An /ag command, as if typed (word and the rest of the line).
function C:Launch(word, arg)
    local cmd = E.slashCommands and E.slashCommands[word]
    if not (cmd and type(cmd.fn) == "function") then
        self:Notify(L["That tool isn't in this version."])
        return false
    end
    self:Hide()
    local ok, err = pcall(cmd.fn, arg or "")
    if not ok then
        Report(word, err)
        self:Show()
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
    end
    return ok
end

-- A page of the activity center (AdaptiveProgress.lua and the pages other
-- modules add to it).
function C:Activity(key)
    local A = E.Adaptive
    if not (A and A.Open) then
        self:Notify(L["The activity center isn't loaded."])
        return false
    end
    self:Hide()
    local ok, err = pcall(A.Open, A, key)
    if not ok then
        Report(key, err)
        self:Show()
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
    end
    return ok
end

-- The usual dashboard on a view; for "settings", on a section of it.
function C:Classic(view, section)
    local D = E.Dashboard
    self:Hide()
    if not D then return false end
    if view == "settings" and D.OpenSettings then
        D:OpenSettings(section)
        return true
    end
    if not D:IsShown() then D:Show() end
    if view and D.SetView then D:SetView(view) end
    return true
end

-- The help center's entry for the view in front of you (9270). Its first
-- row comes back here.
C.HELP_FOR_TAB = { home = "dashboard", guides = "leveling", routes = "travel", quests = "quests", director = "director",
    dungeons = "dungeons", professions = "professions", collections = "events", tools = "tools",
    analytics = "dashboard", settings = "settings" }
function C:OpenHelp()
    local PH = E.ProductHelp
    if not (PH and PH.OpenFrom) then
        self:Notify(L["The help center isn't loaded."])
        return false
    end
    local tab = self.tab
    local id = self.HELP_FOR_TAB[tab] or "dashboard"
    if PH.Exists and not PH:Exists(id) then id = "dashboard" end
    local back = { label = L["Concept A dashboard"], run = function() C:Show(); C:SetTab(tab) end }
    local ok = PH:OpenFrom(id, back)
    if ok then self:Hide() end
    return ok and true or false, id
end

local function Action(label, word, arg) return { label = label, run = function() C:Launch(word, arg) end } end
local function Page(label, key) return { label = label, run = function() C:Activity(key) end } end
local function Classic(label, view, section) return { label = label, run = function() C:Classic(view, section) end } end
local function Row(label, run) return { label = label, run = run } end
local function Card(title, lines, actions, progress, map)
    return { title = title, lines = lines or {}, actions = actions or {}, progress = progress, map = map }
end

---------------------------------------------------------------------------
-- What the cards show (read from other modules, never made up)
---------------------------------------------------------------------------
local function Describe(s)
    local v = Str(Safe(E.DescribeStep, E, s))
    if v ~= "" then return v end
    return Str(s and (s.note or s.action))
end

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
        if m and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            if not map then map = m end
            if m ~= map then break end
            points[#points + 1] = { x = x, y = y, index = r.index, step = r.step }
        end
    end
    local info = map and C_Map and C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, map)
    local name = type(info) == "table" and Str(info.name) or ""
    if name == "" then name = L["Reference locations"] end
    return { points = points, name = name }
end

C.PROFESSIONS = { "Herbalism", "Mining", "Skinning", "Alchemy", "Blacksmithing", "Enchanting", "Engineering",
    "Leatherworking", "Tailoring", "Cooking", "Fishing", "First Aid", "Jewelcrafting", "Inscription" }

-- The professions the game says you have (Branches.lua), with skill and cap.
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
        out[#out + 1] = Row(L[n] .. "  " .. SkillText(p), function()
            C.prof = n
            C.profTab = "overview"
            C:Render()
        end)
    end
    if #out == 0 then out[1] = L["No professions seen yet. Open your profession window or skills."] end
    return out
end

local function SkillCard()
    local list = Professions()
    local selected
    for _, p in ipairs(list) do if p.name == C.prof then selected = p end end
    selected = selected or list[1]
    if not selected then
        return Card(L["Profession progress"], { L["No professions seen yet."] }, { Page(L["Open professions"], "professions") })
    end
    C.prof = selected.name
    local p = selected
    local share = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil
    return Card(L[p.name], { SkillText(p), L["Skill as the game shows it. A profession guide has the next checked step."] },
        { Page(L["Profession guide"], "skill:" .. p.name) }, share)
end

local function GuideCard(g, s)
    if not g then
        return Card(L["Current guide"], { L["No guide is selected."] }, { Classic(L["Browse guides"], "leveling") })
    end
    local share, counts = C:Progress(g)
    local progressLine = counts and (L["Steps: %s"]):format(counts) or L["Progress isn't known yet."]
    return Card(L["Current guide"], { Str(g.title), progressLine, Describe(s) },
        { { label = L["Continue guide"], run = function() C:Hide() end }, Classic(L["Browse guides"], "leveling") }, share)
end

local function RouteCard(g, i)
    return Card(L["Route preview"], { L["Where the next steps are. Not a checked walking path."] },
        { Action(L["Route tools"], "route", ""), Page(L["Route shape"], "routeopt") }, nil, C:RoutePoints(g, i))
end

local function QuestCard(g, i)
    local lines = {}
    for _, r in ipairs(C:Steps(g, i, 4)) do lines[#lines + 1] = Describe(r.step) end
    if #lines == 0 then lines[1] = L["No steps ahead."] end
    return Card(L["Next steps"], lines, { Action(L["Quest details"], "quest", ""), Action(L["Review guide"], "review", "") })
end

C.RISK_WORDS = { high = L["High risk"], medium = L["Some risk"] }
local function RiskCard(g, i)
    local h = E.HardcoreGuardian
    local risks = h and g and Safe(h.RiskyAhead, h, g, (i or 1) - 1, 12, 3)
    local lines = {}
    if type(risks) == "table" then
        for _, r in ipairs(risks) do
            local word = C.RISK_WORDS[r.rating] or L["Risk"]
            lines[#lines + 1] = word .. ": " .. Describe(r.step)
        end
    end
    if #lines == 0 then lines[1] = L["No risky steps noted ahead. The data isn't complete."] end
    return Card(L["Danger ahead"], lines, { Page(L["Preparation"], "prep") })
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
                    lines[#lines + 1] = Row(Str(o.title), function() C:Hide(); Safe(d.Act, d, o) end)
                end
            end
        end
    end
    if #lines == 0 then lines[1] = L["No suggestions right now."] end
    return Card(L["What to do next"], lines, { Action(L["Adventure Director"], "next", "") })
end

local function CollectionCard()
    local co = E.Collections
    local list = co and Safe(co.List, co)
    if type(list) == "table" then
        local done = 0
        for _, r in ipairs(list) do if type(r) == "table" and r.have then done = done + 1 end end
        local share = #list > 0 and done / #list or nil
        return Card(L["Collections"], { (L["%d of %d mounts and pets for you collected"]):format(done, #list) },
            { Page(L["Open collections"], "collect") }, share)
    end
    return Card(L["Collections"], { L["Collection data isn't loaded."] }, { Page(L["Open collections"], "collect") })
end

local function ActivityCard()
    local s = E.AdventureStats
    local lines = s and Safe(s.TimelineLines, s, 1)
    if type(lines) ~= "table" or #lines == 0 then lines = { L["No activity recorded."] } end
    return Card(L["Recent activity"], lines, { Action(L["Activity"], "activity", ""), Action(L["Records"], "records", "") })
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
    return Card(L["Pinned commands"], lines, { Page(L["Knowledge Center"], "knowledge"), Classic(L["Commands"], "settings", "commands") })
end

local function ToolCard(title, description, actions) return Card(title, { description }, actions) end

-- A few loaded guides that fit your faction, in the usual order.
local function GuideLibrary()
    local lines = {}
    local list = Safe(E.GetOrderedGuides, E) or {}
    local faction = UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil
    for _, q in ipairs(list) do
        if type(q) == "table" and (not faction or not q.faction or q.faction == "Both" or q.faction == faction) then
            local id = q.id
            lines[#lines + 1] = Row(Str(q.title), function()
                if Safe(E.SelectGuide, E, id) then C:Hide() end
            end)
            if #lines >= 6 then break end
        end
    end
    if #lines == 0 then lines[1] = L["No guides are loaded."] end
    return lines
end

C.TABS = {
    { "home", L["Dashboard"] }, { "guides", L["Guides"] }, { "routes", L["Routes"] }, { "quests", L["Quests"] },
    { "director", L["Adventure Director"] }, { "dungeons", L["Dungeons"] }, { "professions", L["Professions"] },
    { "collections", L["Collections"] }, { "tools", L["Tools"] }, { "analytics", L["Analytics"] }, { "settings", L["Settings"] },
}
C.PROF_TABS = {
    { "overview", L["Professions"] }, { "planner", L["Planner"] }, { "recipes", L["Recipes"] },
    { "materials", L["Materials"] }, { "markets", L["Markets"] }, { "custom", L["Custom routes"] },
}

local function ProfessionCards()
    local p = C.profTab
    if p == "overview" then
        return {
            Card(L["My professions"], C:ProfessionRows(), { Page(L["All professions"], "professions") }),
            SkillCard(),
            ToolCard(L["Leveling plan"], L["Checked guide steps and skill-up planning."],
                { Page(L["Profession guides"], "professions"), Page(L["Skill-up planner"], "recipeplan") }),
            ToolCard(L["Materials"], L["Plan from recipes you've seen and your bags."],
                { Page(L["Workshop"], "workshop"), Action(L["Shopping list"], "shop", "") }),
            ToolCard(L["Gathering routes"], L["Pick a guide and see where its points are."],
                { Action(L["Gathering routes"], "gatherroute", ""), Classic(L["Gathering guides"], "professions") }),
            ToolCard(L["Quick actions"], L["Recipe and market tools."],
                { Page(L["Recipes"], "recipes"), Action(L["Market"], "market", "") }),
        }
    end
    local spec = {
        planner = {
            { L["Skill progression"], L["Plan training and skill targets."],
                { Page(L["Profession guides"], "professions"), Page(L["Skill-up planner"], "recipeplan") } },
            { L["Crafting projects"], L["What your crafting projects need."], { Page(L["Workshop"], "workshop") } },
        },
        recipes = {
            { L["Your recipes"], L["Open your profession window to read your recipes."],
                { Page(L["Recipes"], "recipes"), Page(L["Recipe atlas"], "recipeatlas") } },
            { L["Recipe tree"], L["What a recipe needs and where else it comes from."], { Page(L["Workshop"], "workshop") } },
        },
        materials = {
            { L["Materials needed"], L["What your recipes need and what you have."],
                { Page(L["Workshop"], "workshop"), Action(L["Shopping list"], "shop", "") } },
            { L["Your other characters"], L["Materials your other characters were seen with."],
                { Page(L["Other characters"], "altmats"), Page(L["Spare materials"], "surplus") } },
        },
        markets = {
            { L["Market"], L["Prices you've seen, not promised sale prices."],
                { Action(L["Market"], "market", ""), Action(L["Gold goals"], "goldplan", "") } },
            { L["Farming returns"], L["Compare what your farming brought in."], { Action(L["Route gold"], "routegold", "") } },
        },
        custom = {
            { L["Custom routes"], L["Make and edit guide drafts in the Studio."],
                { Action(L["Studio"], "studio", ""), Action(L["Gathering routes"], "gatherroute", "") } },
            { L["Route review"], L["Check the guide you're on before you follow it."],
                { Action(L["Review guide"], "review", ""), Page(L["Route shape"], "routeopt") } },
        },
    }
    local out = { SkillCard() }
    for _, r in ipairs(spec[p] or {}) do out[#out + 1] = ToolCard(r[1], r[2], r[3]) end
    return out
end

local function OnOff(v) return v and L["On"] or L["Off"] end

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
            L["Tracker look"] .. ": " .. OnOff(C.TrackerEnabled()),
            L["Route preview"] .. ": " .. OnOff(C.RouteEnabled()),
        }, { Classic(L["All settings"], "settings"), Classic(L["Commands"], "settings", "commands") }),
        ToolCard(L["Tracker layout"], L["The tracker's own layouts and accessibility settings."], {
            Action(L["Compact"], "tracker", "compact"), Action(L["Standard"], "tracker", "standard"),
            Action(L["Detailed"], "tracker", "detailed"),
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
    elseif t == "guides" then
        return {
            GuideCard(g, s),
            Card(L["Loaded guides"], GuideLibrary(), { Classic(L["All leveling guides"], "leveling"), Classic(L["Class guides"], "class") }),
            ToolCard(L["Kinds of guide"], L["Browse the packs you have and the ones you can add."], {
                Classic(L["Endgame"], "endgame"), Classic(L["Exploring"], "exploring"),
                Classic(L["Battlegrounds"], "pvp"), Classic(L["World events"], "events"),
            }),
            ToolCard(L["Make a guide"], L["Write, check and share guide drafts."],
                { Action(L["Studio"], "studio", ""), Action(L["Review guide"], "review", "") }),
        }
    elseif t == "routes" then
        return {
            RouteCard(g, i), QuestCard(g, i),
            ToolCard(L["Travel planning"], L["Compare route options and see the guide's points."],
                { Action(L["Route tools"], "route", ""), Page(L["Route shape"], "routeopt") }),
            ToolCard(L["Exploring"], L["Places and routes the add-on knows."],
                { Action(L["Atlas"], "atlas", ""), Action(L["Gathering routes"], "gatherroute", "") }),
        }
    elseif t == "quests" then
        return {
            QuestCard(g, i), GuideCard(g, s),
            ToolCard(L["Quest details"], L["What a quest needs and what it leads to."],
                { Action(L["Quest details"], "quest", ""), Page(L["Knowledge Center"], "knowledge") }),
            RiskCard(g, i),
        }
    elseif t == "director" then
        return {
            DirectorCard(), GuideCard(g, s), RiskCard(g, i),
            ToolCard(L["Plan ahead"], L["Goals, suggestions and getting ready."],
                { Page(L["Activity center"], "home"), Page(L["Preparation"], "prep") }),
        }
    elseif t == "dungeons" then
        return {
            ToolCard(L["Dungeon guides"], L["Dungeon and raid walkthroughs."],
                { Page(L["Instances"], "instance"), Page(L["Dungeon walkthroughs"], "dungeons"), Page(L["Raid journal"], "raidj") }),
            ToolCard(L["Dungeon maps"], L["Floors and bosses the add-on knows."],
                { Action(L["Dungeon atlas"], "dungeonatlas", ""), Page(L["Boss mechanics"], "mechanics") }),
            ToolCard(L["Getting ready and loot"], L["Gear, consumables and your role."],
                { Page(L["Role check"], "roleready"), Page(L["Loot plan"], "lootplan") }),
            ToolCard(L["Your runs"], L["How your runs went."], { Page(L["Dungeon numbers"], "dstats"), Page(L["Runs"], "runs") }),
        }
    elseif t == "collections" then
        return {
            CollectionCard(),
            ToolCard(L["Mounts and pets"], L["What each one needs."], { Page(L["Mounts"], "collectmounts"), Page(L["Pets"], "collectpets") }),
            ToolCard(L["Reputation"], L["Your standing and its rewards."],
                { Page(L["Reputation"], "reputation"), Page(L["Collection goals"], "collectgoals") }),
            ToolCard(L["Exploring"], L["Zones to find and rare creatures."], { Page(L["Rares"], "collectrare"), Action(L["Atlas"], "atlas", "") }),
        }
    elseif t == "tools" then
        return {
            ToolCard(L["Knowledge Center"], L["Search everything the add-on knows and its tools."],
                { Page(L["Knowledge Center"], "knowledge"), Page(L["Tools"], "tools") }),
            ToolCard(L["Studio"], L["Check a guide's steps and edit guides."],
                { Action(L["Studio"], "studio", ""), Action(L["Review guide"], "review", "") }),
            ToolCard(L["Workspaces and extensions"], L["Your workspaces and the add-ons that extend AetherGuide."],
                { Page(L["Workspaces"], "workspaces"), Page(L["Extensions"], "extensions") }),
            ToolCard(L["Usual dashboard"], L["Every part of the usual dashboard is still there."], {
                Classic(L["Usual dashboard"], "foryou"), Classic(L["Get more guides"], "getmore"),
                Classic(L["Characters"], "characters"),
            }),
        }
    elseif t == "analytics" then
        return {
            ActivityCard(),
            ToolCard(L["Leveling numbers"], L["Your recorded experience and pace."],
                { Action(L["Activity"], "activity", ""), Action(L["Forecast"], "forecast", "") }),
            ToolCard(L["Gold numbers"], L["Prices and farming you've recorded."],
                { Action(L["Market"], "market", ""), Action(L["Route gold"], "routegold", "") }),
            ToolCard(L["Your records"], L["Activity history and records, when turned on."],
                { Action(L["Records"], "records", ""), Page(L["Dungeon numbers"], "dstats") }),
        }
    elseif t == "settings" then
        return SettingsCards()
    end
    return {}
end

---------------------------------------------------------------------------
-- Drawing: a fixed set of cards, rows, buttons and pins
---------------------------------------------------------------------------
local WIDTH, HEIGHT, RAIL = 1180, 690, 174
local GAP = 10
local MAX_CARDS, MAX_ROWS, MAX_ACTIONS = 9, 6, 4
C.WIDTH, C.HEIGHT = WIDTH, HEIGHT
C.MAX_CARDS = MAX_CARDS

-- The route preview: a plain box with up to five numbered pins. The faint
-- lines are decoration, not terrain.
local function RouteWidget(parent)
    local w = Panel(parent, "panel")
    w:SetHeight(90)
    w.label = Text(w, 10, "muted")
    w.label:SetPoint("TOPLEFT", 8, -6)
    w.label:SetPoint("TOPRIGHT", -8, -6)
    local area = CreateFrame("Frame", nil, w)
    area:SetPoint("TOPLEFT", 10, -22)
    area:SetPoint("BOTTOMRIGHT", -10, 8)
    w.area = area
    local fill = area:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.08, 0.10, 0.18, 1)
    for j = 1, 3 do
        local ln = area:CreateTexture(nil, "ARTWORK")
        ln:SetColorTexture(0.33, 0.36, 0.49, 0.25)
        ln:SetHeight(1)
        ln:SetPoint("LEFT", area, "TOPLEFT", 0, -j * 12)
        ln:SetPoint("RIGHT", area, "TOPRIGHT", 0, -j * 12)
    end
    w.pins = {}
    for j = 1, 5 do
        local pin = Button(area, tostring(j), nil)
        pin:SetSize(18, 18)
        C:Paint(pin, "button", true)
        pin:SetScript("OnClick", function(self)
            if self.step then Safe(E.SetWaypoint, E, self.step, true) end
        end)
        pin:Hide()
        w.pins[j] = pin
    end
    return w
end

function C:DrawRoute(w, data)
    local pts = data and data.points or {}
    w.label:SetText((data and data.name or L["Reference locations"]) .. "  ·  " .. L["Guide points only"])
    local aw, ah = Finite(w.area:GetWidth()), Finite(w.area:GetHeight())
    if not aw or aw < 20 then aw = 220 end
    if not ah or ah < 20 then ah = 50 end
    for j, pin in ipairs(w.pins) do
        local r = pts[j]
        pin.step = r and r.step or nil
        pin:ClearAllPoints()
        if r then
            pin:SetPoint("CENTER", w.area, "TOPLEFT", 9 + r.x * (aw - 18), -9 - r.y * (ah - 18))
            pin:SetText(tostring(j))
            pin:Show()
        else
            pin:Hide()
        end
    end
end

local function RunSelf(self)
    if self.run then Safe(self.run) end
end

local function NewCard(parent)
    local f = Panel(parent, "panel")
    f.head = Text(f, 14, "gold", "GameFontNormal")
    f.head:SetPoint("TOPLEFT", 12, -9)
    f.head:SetPoint("TOPRIGHT", -12, -9)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(P.gold[1], P.gold[2], P.gold[3], 0.28)
    line:SetPoint("TOPLEFT", 10, -30)
    line:SetPoint("TOPRIGHT", -10, -30)
    line:SetHeight(1)
    f.rows = {}
    for j = 1, MAX_ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(20)
        r:SetPoint("TOPLEFT", 10, -35 - (j - 1) * 21)
        r:SetPoint("TOPRIGHT", -10, -35 - (j - 1) * 21)
        r.label = Text(r, 12, "text")
        r.label:SetPoint("LEFT", 2, 0)
        r.label:SetPoint("RIGHT", -2, 0)
        r.highlight = r:CreateTexture(nil, "HIGHLIGHT")
        r.highlight:SetAllPoints()
        r.highlight:SetColorTexture(P.violet[1], P.violet[2], P.violet[3], 0.25)
        r:SetScript("OnClick", RunSelf)
        f.rows[j] = r
    end
    f.actions = {}
    for j = 1, MAX_ACTIONS do
        local b = Button(f, "", nil)
        b:SetScript("OnClick", RunSelf)
        f.actions[j] = b
    end
    local track = f:CreateTexture(nil, "ARTWORK")
    track:SetHeight(7)
    track:SetColorTexture(0.05, 0.06, 0.12, 1)
    f.track = track
    local fill = f:CreateTexture(nil, "OVERLAY")
    fill:SetHeight(7)
    fill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1)
    f.fill = fill
    f.map = RouteWidget(f)
    f.map:Hide()
    return f
end

local function FillCard(f, d, w, h)
    C:Paint(f, "panel")
    f:SetSize(w, h)
    f.head:SetText(d.title or "")
    local n = math.min(#d.lines, MAX_ROWS)
    for j, r in ipairs(f.rows) do
        local v = d.lines[j]
        r.run = type(v) == "table" and v.run or nil
        local label = ""
        if type(v) == "table" then label = v.label or "" elseif v ~= nil then label = Str(v) end
        r.label:SetText(label)
        r:EnableMouse(r.run ~= nil)
        r:SetShown(j <= n)
    end
    local actions = math.min(#d.actions, MAX_ACTIONS)
    local actionRows = math.ceil(actions / 2)
    local bw = (w - 28) / 2
    for j, b in ipairs(f.actions) do
        local a = d.actions[j]
        b.run = a and a.run or nil
        b:SetText(a and a.label or "")
        b:ClearAllPoints()
        b:SetSize(bw, 24)
        b:SetPoint("BOTTOMLEFT", 12 + ((j - 1) % 2) * (bw + 4), 10 + (actionRows - 1 - math.floor((j - 1) / 2)) * 28)
        C:Paint(b, "button", j == 1)
        b:SetShown(a ~= nil)
    end
    f.map:ClearAllPoints()
    f.map:SetPoint("TOPLEFT", 10, -35 - n * 21)
    f.map:SetPoint("TOPRIGHT", -10, -35 - n * 21)
    f.map:SetHeight(90)
    f.map:SetShown(d.map ~= nil)
    if d.map then C:DrawRoute(f.map, d.map) end
    local y = -(35 + n * 21 + (d.map and 96 or 0))
    f.track:ClearAllPoints()
    f.track:SetPoint("TOPLEFT", 12, y)
    f.track:SetPoint("TOPRIGHT", -12, y)
    f.fill:ClearAllPoints()
    f.fill:SetPoint("TOPLEFT", f.track, "TOPLEFT", 0, 0)
    f.fill:SetWidth(math.max(1, (w - 24) * Clamp(d.progress, 0, 1)))
    f.track:SetShown(d.progress ~= nil)
    f.fill:SetShown(d.progress ~= nil and d.progress > 0)
    f:Show()
end

local function CardHeight(d)
    return math.max(145, 35 + math.min(#d.lines, MAX_ROWS) * 21 + (d.map and 96 or 0) + (d.progress ~= nil and 14 or 0)
        + math.ceil(math.min(#d.actions, MAX_ACTIONS) / 2) * 28 + 16)
end

-- The window's scale: your size setting, made smaller when the screen
-- (after the game's UI scale) has less room, so it always fits (9051).
C.MIN_SCALE = 0.5
function C.ScaleFor(screenW, screenH, wanted)
    local s = Clamp(wanted or 1, 0.60, 1.20)
    screenW, screenH = Finite(screenW), Finite(screenH)
    if screenW and screenW > 0 then s = math.min(s, (screenW - 24) / WIDTH) end
    if screenH and screenH > 0 then s = math.min(s, (screenH - 24) / HEIGHT) end
    return math.max(C.MIN_SCALE, s)
end

function C:Fit()
    if not self.frame then return end
    local w = GetScreenWidth and Safe(GetScreenWidth)
    local h = GetScreenHeight and Safe(GetScreenHeight)
    self.frame:SetScale(C.ScaleFor(w, h, Setting("conceptAScale")))
    self.frame:SetAlpha(Clamp(Setting("conceptAAlpha") or 0.96, 0.65, 1))
end

C.SCALES = { 0.70, 0.80, 0.90, 1, 1.10, 1.20 }
C.ALPHAS = { 0.70, 0.80, 0.90, 0.96, 1 }

-- The next value in a list after v (back to the first after the last).
local function NextIn(list, v)
    v = Finite(v)
    for _, x in ipairs(list) do
        if v and x > v + 0.001 then return x end
    end
    return list[1]
end

function C:CycleScale()
    E:SetSetting("conceptAScale", NextIn(C.SCALES, Setting("conceptAScale") or 1))
    self:Fit()
    self:Render()
end

function C:CycleAlpha()
    E:SetSetting("conceptAAlpha", NextIn(C.ALPHAS, Setting("conceptAAlpha") or 0.96))
    self:Fit()
    self:Render()
end

function C:SetTab(id)
    for _, t in ipairs(C.TABS) do
        if t[1] == id then
            self.tab = id
            if self.scroll then self.scroll:SetVerticalScroll(0) end
            self:Render()
            return true
        end
    end
    return false
end

local function SavePosition(f)
    if not AetherGuideDB then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    local point, _, relPoint, x, y = f:GetPoint(1)
    if type(point) == "string" then AetherGuideDB.panels.conceptA = { point, relPoint or point, Finite(x) or 0, Finite(y) or 0 } end
end

local function RestorePosition(f)
    local Panels = E.Panels
    if Panels and Panels.RestorePosition then
        Panels.RestorePosition(f, "conceptA", { "CENTER", UIParent, "CENTER", 0, 0 })
    else
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

function C:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "AetherGuideConceptADashboard", UIParent, "BackdropTemplate")
    self.frame = f
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    E.ApplyGlassStyle(f, 0.96)
    E.RoundGlass(f, 12)
    self:Paint(f, "root")
    f:Hide()
    RestorePosition(f)

    local head = Panel(f, "panel")
    self.head = head
    head:SetPoint("TOPLEFT", 8, -8)
    head:SetPoint("TOPRIGHT", -8, -8)
    head:SetHeight(52)
    head:EnableMouse(true)
    head:RegisterForDrag("LeftButton")
    head:SetScript("OnDragStart", function()
        local fighting = InCombatLockdown and Plain(InCombatLockdown()) == true
        if not (AetherGuideDB and AetherGuideDB.locked) and not fighting then f:StartMoving() end
    end)
    head:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        SavePosition(f)
    end)
    local mark = head:CreateTexture(nil, "ARTWORK")
    mark:SetSize(30, 30)
    mark:SetPoint("LEFT", 12, 0)
    mark:SetTexture("Interface\\Icons\\INV_Misc_Gem_Amethyst_02")
    local title = Text(head, 19, "gold", "GameFontNormalLarge")
    title:SetPoint("LEFT", mark, "RIGHT", 9, 0)
    title:SetText("AetherGuide")
    self.heading = Text(head, 16, "text")
    self.heading:SetPoint("LEFT", title, "RIGHT", 24, 0)
    self.heading:SetWidth(260)

    local close = Button(head, "x", function() C:Hide() end)
    close:SetSize(30, 28)
    close:SetPoint("RIGHT", -10, 0)
    local help = Button(head, "?", function() C:OpenHelp() end)
    help:SetSize(30, 28)
    help:SetPoint("RIGHT", close, "LEFT", -6, 0)
    self.helpButton = help
    local settings = Button(head, L["Settings"], function() C:SetTab("settings") end)
    settings:SetSize(84, 28)
    settings:SetPoint("RIGHT", help, "LEFT", -6, 0)
    local searchBtn = Button(head, L["Search"], function() C:Search() end)
    searchBtn:SetSize(78, 28)
    searchBtn:SetPoint("RIGHT", settings, "LEFT", -8, 0)
    local search = CreateFrame("EditBox", nil, head, "InputBoxTemplate")
    self.search = search
    search:SetAutoFocus(false)
    search:SetMaxLetters(80)
    search:SetSize(252, 28)
    search:SetPoint("RIGHT", searchBtn, "LEFT", -8, 0)
    search:SetScript("OnEnterPressed", function() search:ClearFocus(); C:Search() end)
    search:SetScript("OnEscapePressed", function() search:ClearFocus() end)

    local rail = Panel(f, "panel")
    self.rail = rail
    rail:SetPoint("TOPLEFT", 8, -68)
    rail:SetPoint("BOTTOMLEFT", 8, 32)
    rail:SetWidth(RAIL)
    for j, t in ipairs(C.TABS) do
        local id = t[1]
        local b = Button(rail, t[2], function() C:SetTab(id) end)
        b:SetSize(RAIL - 16, 36)
        b:SetPoint("TOPLEFT", 8, -8 - (j - 1) * 41)
        self.tabs[id] = b
    end
    local art = rail:CreateTexture(nil, "ARTWORK")
    art:SetPoint("TOPLEFT", 8, -465)
    art:SetPoint("BOTTOMRIGHT", -8, 8)
    art:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\ConceptARail")
    art:SetAlpha(0.8)

    local bar = Panel(f, "panel")
    self.subbar = bar
    bar:SetPoint("TOPLEFT", RAIL + 18, -68)
    bar:SetPoint("TOPRIGHT", -8, -68)
    bar:SetHeight(40)
    self.profButtons = {}
    for j, t in ipairs(C.PROF_TABS) do
        local id = t[1]
        local b = Button(bar, t[2], function()
            C.profTab = id
            C.scroll:SetVerticalScroll(0)
            C:Render()
        end)
        b:SetSize(151, 28)
        b:SetPoint("TOPLEFT", 8 + (j - 1) * 160, -6)
        self.profButtons[id] = b
    end

    local scroll = CreateFrame("ScrollFrame", "AetherGuideConceptAScroll", f, "UIPanelScrollFrameTemplate")
    self.scroll = scroll
    scroll:SetPoint("TOPLEFT", RAIL + 18, -68)
    scroll:SetPoint("BOTTOMRIGHT", -32, 38)
    scroll:EnableMouseWheel(true)
    local child = CreateFrame("Frame", nil, scroll)
    self.child = child
    child:SetSize(WIDTH - RAIL - 50, HEIGHT - 106)
    scroll:SetScrollChild(child)
    for j = 1, MAX_CARDS do
        self.widgets[j] = NewCard(child)
        self.widgets[j]:Hide()
    end

    self.status = Text(f, 11, "muted")
    self.status:SetPoint("BOTTOMLEFT", 12, 10)
    self.status:SetPoint("BOTTOMRIGHT", -120, 10)
    local refresh = Button(f, L["Refresh"], function() C:Render() end)
    refresh:SetSize(90, 22)
    refresh:SetPoint("BOTTOMRIGHT", -10, 8)

    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "AetherGuideConceptADashboard") end
    f:SetScript("OnHide", function()
        search:ClearFocus()
        f:StopMovingOrSizing()
    end)
    -- With the other windows, for /ag reset check, layout and undo (Windows.lua).
    local Panels = E.Panels
    if Panels then
        Panels.made = Panels.made or {}
        Panels.made[#Panels.made + 1] = { key = "conceptA", title = L["Concept A dashboard"], frame = f,
            point = { "CENTER", UIParent, "CENTER", 0, 0 } }
    end
end

-- Search: the Knowledge Center's results for the words, or its front page.
function C:Search()
    local q = self.search and self.search:GetText() or ""
    if q:match("%S") then return self:Activity("know:" .. q) end
    return self:Activity("knowledge")
end

function C:Render()
    if not self.frame then return end
    local name = L["Dashboard"]
    for _, t in ipairs(C.TABS) do if t[1] == self.tab then name = t[2] end end
    self.heading:SetText(name)
    self:Paint(self.frame, "root")
    self:Paint(self.head, "panel")
    self:Paint(self.rail, "panel")
    self:Paint(self.subbar, "panel")
    for id, b in pairs(self.tabs) do self:Paint(b, "button", id == self.tab) end
    local prof = self.tab == "professions"
    self.subbar:SetShown(prof)
    for id, b in pairs(self.profButtons) do self:Paint(b, "button", id == self.profTab) end
    self.scroll:ClearAllPoints()
    self.scroll:SetPoint("TOPLEFT", RAIL + 18, prof and -116 or -68)
    self.scroll:SetPoint("BOTTOMRIGHT", -32, 38)

    local cards = self:Cards()
    local columns = (self.tab == "home" or prof) and 3 or 2
    local width = WIDTH - RAIL - 50
    local cw = math.floor((width - (columns - 1) * GAP) / columns)
    local y = 0
    for first = 1, math.min(#cards, MAX_CARDS), columns do
        local last = math.min(first + columns - 1, #cards, MAX_CARDS)
        local h = 0
        for j = first, last do h = math.max(h, CardHeight(cards[j])) end
        for j = first, last do
            local w = self.widgets[j]
            w:ClearAllPoints()
            w:SetPoint("TOPLEFT", self.child, "TOPLEFT", (j - first) * (cw + GAP), -y)
            FillCard(w, cards[j], cw, h)
        end
        y = y + h + GAP
    end
    for j = #cards + 1, MAX_CARDS do self.widgets[j]:Hide() end
    self.child:SetHeight(math.max(y, prof and HEIGHT - 154 or HEIGHT - 106))
    if self.scroll.UpdateScrollChildRect then self.scroll:UpdateScrollChildRect() end
    local range = Finite(self.scroll:GetVerticalScrollRange()) or 0
    self.scroll:SetVerticalScroll(math.min(Finite(self.scroll:GetVerticalScroll()) or 0, range))
    self:Notify(L["Concept A preview: it shows what AetherGuide already knows and plays nothing for you."])
end

function C:Show()
    local D = E.Dashboard
    if D and D.IsShown and D:IsShown() then D:Hide() end
    self:Build()
    self:Fit()
    self.frame:Show()
    self:Render()
    return true
end

function C:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
    return true
end

---------------------------------------------------------------------------
-- The tracker: the usual tracker keeps its steps, objectives, arrow,
-- warnings, collapse and dragging. Concept A only paints it after the
-- theme is applied and leaves high contrast alone.
---------------------------------------------------------------------------
function C:StyleTracker()
    local p = E.trackerParts
    if not p then return end
    if not self.TrackerEnabled() then
        if self.trackerRoute then self.trackerRoute:Hide() end
        return
    end
    local cfg = E.GetGlassConfig and E.GetGlassConfig() or {}
    local alpha = Finite(cfg.bgAlpha) or 0.88
    if not self:Contrast() then
        self:Paint(p.frame, "root", false, alpha)
        if E.TrackerPill then self:Paint(E.TrackerPill, "panel", false, alpha) end
        self:Paint(p.drawer, "panel", false, alpha)
        if p.progressFill then p.progressFill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 0.95) end
        if p.nextButton then
            self:Paint(p.nextButton, "button", true)
            if p.nextButton.label then p.nextButton.label:SetTextColor(P.text[1], P.text[2], P.text[3]) end
        end
    end
    self:TrackerPreview()
end

-- The guide points under the tracker's open step list: only with the
-- tracker look and the preview on, the list open and the tracker full size.
function C:TrackerPreview()
    local p = E.trackerParts
    if not (p and p.drawer and p.frame) then return end
    local enabled = self.TrackerEnabled() and self.RouteEnabled() and p.drawer:IsShown() and p.frame:IsShown()
        and not (AetherGuideDB and AetherGuideDB.compact)
    if not enabled then
        if self.trackerRoute then self.trackerRoute:Hide() end
        return
    end
    if not self.trackerRoute then
        local w = RouteWidget(p.drawer)
        self.trackerRoute = w
        w:SetPoint("TOPLEFT", p.drawer, "BOTTOMLEFT", 0, -4)
        w:SetPoint("TOPRIGHT", p.drawer, "BOTTOMRIGHT", 0, -4)
        w:SetHeight(90)
        w:SetClampedToScreen(true)
    end
    local _, i, g = self:Active()
    self:Paint(self.trackerRoute, "panel")
    self:DrawRoute(self.trackerRoute, self:RoutePoints(g, i))
    self.trackerRoute:Show()
end

-- The theme drawn again puts the usual look back; GLASS_THEME_APPLIED then
-- paints Concept A's on top when it's on.
function C:TrackerRefresh()
    if E.ApplyLiveGlassTheme then Safe(E.ApplyLiveGlassTheme) else self:StyleTracker() end
end

---------------------------------------------------------------------------
-- Settings (Tracker and display), all off by default
---------------------------------------------------------------------------
local function Percent(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end
local scaleChoices, alphaChoices = {}, {}
for _, v in ipairs(C.SCALES) do scaleChoices[#scaleChoices + 1] = { value = v, label = Percent(v) } end
for _, v in ipairs(C.ALPHAS) do alphaChoices[#alphaChoices + 1] = { value = v, label = Percent(v) } end

E:RegisterSetting({ key = "conceptADashboard", section = "display", default = false,
    label = L["Concept A dashboard"],
    tooltip = L["The tracker's gear and /ag dashboard open the Concept A dashboard instead of the usual one."],
    onChange = function(v) if not v then C:Hide() end end })
E:RegisterSetting({ key = "conceptATracker", section = "display", default = false,
    label = L["Concept A tracker look"],
    tooltip = L["The tracker in midnight and gold. Your own theme settings stay saved."],
    onChange = function() C:TrackerRefresh() end })
E:RegisterSetting({ key = "conceptARoutePreview", section = "display", default = false,
    label = L["Concept A route preview"],
    tooltip = L["With the Concept A tracker look, the next guide points show under the open step list. They aren't a path to walk."],
    onChange = function() C:TrackerPreview() end })
E:RegisterSetting({ key = "conceptAScale", section = "display", default = 1, choices = scaleChoices,
    label = L["Concept A window size"],
    tooltip = L["The Concept A dashboard's size. It gets smaller by itself when the screen has less room."],
    onChange = function() C:Fit() end })
E:RegisterSetting({ key = "conceptAAlpha", section = "display", default = 0.96, choices = alphaChoices,
    label = L["Concept A see-through"],
    tooltip = L["How solid the Concept A dashboard is."],
    onChange = function() C:Fit() end })

---------------------------------------------------------------------------
-- Ways in: the gear, /ag dashboard, /ag concepta
---------------------------------------------------------------------------
-- The gear: Concept A when it's on (unless the gear opens settings).
local oldGear = E.OnGearClick
E.OnGearClick = function(...)
    if C.Enabled() and E:GetSetting("gearOpensSettings") ~= true then return C:Toggle() end
    if C:IsShown() then C:Hide() end
    if oldGear then return oldGear(...) end
end

do
    local dash = E.slashCommands and E.slashCommands.dashboard
    if dash and type(dash.fn) == "function" then
        local original = dash.fn
        dash.fn = function(...)
            if C.Enabled() then return C:Toggle() end
            C:Hide()
            return original(...)
        end
    end
    -- Anything that opens the usual dashboard (its key, the help center's
    -- way back, a link) closes Concept A's window, so they never overlap.
    local D = E.Dashboard
    if D and type(D.Show) == "function" and hooksecurefunc then
        hooksecurefunc(D, "Show", function() if C:IsShown() then C:Hide() end end)
    end
end

C.VIEWS_HELP = "home, guides, routes, quests, director, dungeons, professions, collections, tools, analytics, settings"
E:RegisterSlash("concepta", function(rest)
    local cmd = (Str(rest):match("^%s*(%S*)") or ""):lower()
    if cmd == "on" then
        E:SetSetting("conceptADashboard", true)
        E:SetSetting("conceptATracker", true)
        C:Show()
        Say(L["Concept A is on: the gear and /ag dashboard open it, and the tracker uses its look. /ag concepta off undoes it."])
    elseif cmd == "off" then
        E:SetSetting("conceptADashboard", false)
        E:SetSetting("conceptATracker", false)
        C:Hide()
        Say(L["Concept A is off. The usual dashboard and tracker look are back."])
    elseif cmd == "classic" then
        C:Classic("foryou")
    elseif cmd == "route" then
        E:SetSetting("conceptARoutePreview", not C.RouteEnabled())
        Say(L["Concept A route preview"] .. ": " .. OnOff(C.RouteEnabled()))
        if C.RouteEnabled() and not C.TrackerEnabled() then
            Say(L["It shows with the Concept A tracker look: /ag concepta on."])
        end
    elseif cmd ~= "" then
        if C:SetTab(cmd) then
            C:Show()
        else
            Say((L["/ag concepta: on, off, classic, route, or a view: %s"]):format(C.VIEWS_HELP))
        end
    else
        C:Toggle()
    end
end, L["try the Concept A dashboard and tracker look: on, off, classic, route"])

---------------------------------------------------------------------------
-- Keeping it current
---------------------------------------------------------------------------
E:RegisterCallback("GLASS_THEME_APPLIED", function()
    C:StyleTracker()
    if C:IsShown() then C:Render() end
end)

E:RegisterCallback("ENGINE_READY", function()
    local p = E.trackerParts
    if p and p.drawer and p.frame then
        p.drawer:HookScript("OnShow", function() C:TrackerPreview() end)
        p.drawer:HookScript("OnHide", function() if C.trackerRoute then C.trackerRoute:Hide() end end)
        p.frame:HookScript("OnShow", function() C:TrackerPreview() end)
        p.frame:HookScript("OnSizeChanged", function()
            if C.trackerRoute and C.trackerRoute:IsShown() then C:TrackerPreview() end
        end)
    end
    C:StyleTracker()
end)

-- Only the cheap tracker preview follows each step; the open dashboard
-- says so and waits for Refresh, so no provider runs on every step.
E:RegisterCallback("STEP_CHANGED", function()
    C:TrackerPreview()
    if C:IsShown() then C:Notify(L["Your step changed. Refresh shows it."]) end
end)

-- The game's UI scale or the screen changed while it's open: fit it again.
local function Refit()
    if C:IsShown() then C:Fit() end
end
E:OnGameEvent("UI_SCALE_CHANGED", "ConceptA", Refit)
E:OnGameEvent("DISPLAY_SIZE_CHANGED", "ConceptA", Refit)
