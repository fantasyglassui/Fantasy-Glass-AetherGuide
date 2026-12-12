-- AetherGuide/ToolFinder.lua
-- 8.2 phase 14 (8137): tools for what you're doing. AetherGuide has a great
-- many tools; this picks the few that fit right now: in a dungeon the boss
-- notes and the checklist, at the auction house prices and what to sell,
-- crafting the workshop, flying the flight times, a Hardcore character the
-- danger checks, full bags what to throw away, and so on. Each says why it
-- fits. Ctrl-click one you don't want to see again (/ag know tools reset
-- brings them back; kept on this computer, at most TF.MAX_DISMISSED).
--   /ag know tools          the list for right now
-- Also on the tracker's right-click menu. The dashboard's home gets a row
-- "Your tools" (order 93) with your workflows and workspaces, only once you
-- have made some.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local TF = {}
E.ToolFinder = TF

TF.SHOW = 6
TF.MAX_DISMISSED = 80
TF.ORDER = 93

-- { id, cmd, title, why, when = { activity = true } or a test on ctx, weight }
TF.RULES = {
    { id = "instance", cmd = "/ag instance", title = "Instance guide", why = "You're in a dungeon: bosses, the way through and loot.", activity = "dungeon" },
    { id = "bosses", cmd = "/ag bosses", title = "Boss notes", why = "What each boss does here.", activity = "dungeon" },
    { id = "checklist", cmd = "/ag checklist", title = "Dungeon checklist", why = "What to have before the first pull.", activity = "dungeon" },
    { id = "workshop", cmd = "/ag workshop", title = "Profession workshop", why = "You're crafting: recipe trees, make or buy.", activity = "crafting" },
    { id = "nextcraft", cmd = "/ag nextcraft", title = "What to craft next", why = "The next recipe that levels your skill.", activity = "crafting" },
    { id = "flights", cmd = "/ag flights", title = "Flight paths", why = "You're travelling: where you can fly and how long it takes.", activity = "traveling" },
    { id = "eta", cmd = "/ag eta", title = "How long until you're there", why = "The time to your step's spot.", activity = "traveling" },
    { id = "prices", cmd = "/ag prices", title = "Prices you've seen", why = "You're trading: what things sell for.", activity = "trading" },
    { id = "sellplan", cmd = "/ag sellplan", title = "What to sell", why = "Which of your things are worth the most.", activity = "trading" },
    { id = "honor", cmd = "/ag honor", title = "Honor this week", why = "You're in a battleground.", activity = "battleground" },
    { id = "nearby", cmd = "/ag nearby", title = "What else is near", why = "Quests and things to do close to you.", activity = "questing" },
    { id = "explain", cmd = "/ag explain", title = "Explain this step", why = "New to the game? Game words and the step, explained.", test = function(c) return c.activity == "questing" and (c.level or 99) <= 12 end },
    { id = "risk", cmd = "/ag risk", title = "How risky is this step", why = "A Hardcore character: the danger before you go.", test = function(c) return c.hardcore end, weight = 1.2 },
    { id = "survival", cmd = "/ag survival", title = "Survival plan", why = "A Hardcore character: ways out if it goes wrong.", test = function(c) return c.hardcore end },
    { id = "trash", cmd = "/ag trash", title = "What to throw away", why = "Your bags are nearly full.", test = function(c) return c.bags and c.bags <= 4 end, weight = 1.3 },
    { id = "party", cmd = "/ag party", title = "Your group's steps", why = "You're in a group: share and compare steps.", test = function(c) return c.group end },
    { id = "today", cmd = "/ag today", title = "Today", why = "You're resting: what's worth doing this session.", test = function(c) return c.resting end, weight = 0.6 },
    { id = "flow", cmd = "/ag flow", page = "workflows", title = "Workflows", why = "Run your usual commands in one go.", test = function(c) return c.resting end, weight = 0.5 },
    { id = "roadmap", cmd = "/ag goals roadmap", title = "Your road ahead", why = "The guides ahead and your goals, joined up.", test = function(c) return c.guide end, weight = 0.4 },
    { id = "graph", cmd = "/ag know graph", title = "Knowledge graph", why = "How the quest you're on links to the rest.", test = function(c) return c.quest end, weight = 0.4 },
    { id = "inspector", cmd = "/ag know inspector", title = "Floating inspector", why = "What's known about the NPC under your mouse.", test = function(c) return not c.inspector end, weight = 0.2 },
    { id = "see", cmd = "/ag see profiles", page = "seeprofiles", title = "Easier to see: profiles", why = "Text size, contrast and how much the tracker shows, in one go.", weight = 0.15 },
    { id = "filters", cmd = "/ag know filters", title = "Search filters", why = "Find quests by level and zone: kind:quest level:20-30.", weight = 0.15 },
}

local function Word(cmd) return tostring(cmd or ""):match("^/ag%s+(%S+)") end

-- The situation: { activity, level, hardcore, bags, group, resting, guide, quest, inspector }.
function TF.Context()
    local c = {}
    local SP, W = E.SidePanel, E.Workspaces
    local facts, step = {}, nil
    if SP and SP.Facts then local ok, f, s = pcall(SP.Facts, SP); if ok then facts, step = f or {}, s end end
    c.activity = W and W.Activity and W.Activity(facts) or "questing"
    c.level = UnitLevel and tonumber(E.Plain(UnitLevel("player"))) or nil
    local WF = E.Workflows
    local wf = WF and WF.Facts and WF.Facts() or {}
    c.hardcore, c.bags, c.group, c.resting, c.guide = wf.hardcore, wf.bags, wf.group, wf.resting, wf.guide
    c.quest = step and tonumber(step.questId) and tonumber(step.questId) > 0 or false
    c.inspector = E:GetSetting("entityInspector") == true
    return c
end

-- The tools that fit, best first: { { rule, score } }. dismissed: { id = true }.
-- commands: the add-on's slash table (a rule whose command isn't there is
-- left out). Pure.
function TF.Pick(ctx, commands, dismissed, limit)
    local out = {}
    for i, r in ipairs(TF.RULES) do
        local word = Word(r.cmd)
        if word and commands and commands[word] and not (dismissed and dismissed[r.id]) then
            local fits, score
            if r.activity then fits, score = ctx.activity == r.activity, 1
            elseif r.test then local ok, v = pcall(r.test, ctx); fits, score = ok and v and true or false, 0.8
            else fits, score = true, 0.1 end
            if fits then out[#out + 1] = { rule = r, score = score * (r.weight or 1), n = i } end
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.n < b.n end)
    for i = #out, (limit or TF.SHOW) + 1, -1 do out[i] = nil end
    return out
end

function TF:Dismissed(create)
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or nil
    if not db then self.mem = self.mem or {}; return self.mem end
    if type(db.toolHintsDismissed) ~= "table" then
        if not create then return {} end
        db.toolHintsDismissed = {}
    end
    return db.toolHintsDismissed
end

function TF:Dismiss(id)
    local d = self:Dismissed(true)
    local n = 0
    for _ in pairs(d) do n = n + 1 end
    if n >= TF.MAX_DISMISSED then return false end
    d[id] = true
    return true
end

function TF:Now(limit) return TF.Pick(TF.Context(), E.slashCommands, self:Dismissed(false), limit) end

function TF.Use(rule)
    local KC = E.KnowledgeCenter
    if rule.page and KC and KC:OpenPage(rule.page) then return true end
    return KC and KC.RunCommand and KC.RunCommand(rule.cmd)
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.tools = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    local ctx = TF.Context()
    local W = E.Workspaces
    Row(rows, Head((L["Tools for now: %s"]):format(W and W.ActivityLabel and W.ActivityLabel(ctx.activity) or ctx.activity)), nil,
        L["Click one to open it. Ctrl-click one you don't want to see here again."])
    local list = TF.Pick(ctx, E.slashCommands, TF:Dismissed(false))
    if #list == 0 then Row(rows, "  " .. Dim(L["Nothing in particular right now."])) end
    for _, p in ipairs(list) do
        local r = p.rule
        Row(rows, "  " .. L[r.title] .. "  " .. Dim(L[r.why]), function()
            if IsControlKeyDown and IsControlKeyDown() then TF:Dismiss(r.id); open("tools"); return end
            TF.Use(r)
        end, r.cmd)
    end
    Row(rows, "  " .. Dim(L["Right-click the tracker for what helps with your step."]))
    if next(TF:Dismissed(false)) then
        Row(rows, "  " .. L["Show the ones you hid again"], function()
            if type(AetherGuideDB) == "table" then AetherGuideDB.toolHintsDismissed = nil end
            open("tools")
        end)
    end
end

function TF:Open()
    local KC = E.KnowledgeCenter
    if KC and KC:OpenPage("tools") then return true end
    E:Print(L["Tools for what you're doing:"])
    for _, p in ipairs(self:Now()) do AetherGuide.Out(("  %s - %s (%s)"):format(L[p.rule.title], L[p.rule.why], p.rule.cmd)) end
    return false
end

-- /ag know tools [reset]
do
    local KC = E.KnowledgeCenter
    if KC and KC.Command and not KC.toolsWrapped then
        KC.toolsWrapped = true
        local cmd0 = KC.Command
        function KC:Command(rest)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            if (word or ""):lower() == "tools" then
                if more:lower() == "reset" then
                    if type(AetherGuideDB) == "table" then AetherGuideDB.toolHintsDismissed = nil end
                    E:Print(L["Every tool can be suggested again."])
                    return
                end
                return TF:Open()
            end
            return cmd0(self, rest)
        end
    end
    if KC and KC.TOOLS then
        table.insert(KC.TOOLS, math.max(1, #KC.TOOLS), { id = "toolsnow", title = "Tools for now",
            detail = "The tools that fit what you're doing right now.", page = "tools", command = "/ag know tools",
            words = "discover help suggest which tool what can" })
    end
end

---------------------------------------------------------------------------
-- The home's "Your tools" row: your workflows and workspaces (only once
-- you've made some, so the home looks the same until then).
---------------------------------------------------------------------------
local ICON = "Interface\\Icons\\INV_Misc_Gear_01"

function TF.HomeItems()
    local out = {}
    local WF = E.Workflows
    for _, w in ipairs(WF and WF:Data().list or {}) do
        if #out >= 4 then break end
        local name, steps = w.name, #w.steps
        out[#out + 1] = { text = name, icon = ICON,
            tip = function() return name, { { text = (L["%d steps. Click: run it. Right-click: change it."]):format(steps), color = "muted" } } end,
            click = function() WF:Run(name) end,
            rightClick = function() local KC = E.KnowledgeCenter; if KC then KC:OpenPage("workflow:" .. name) end end }
    end
    local W = E.Workspaces
    local d = W and W:Data()
    if d and #d.list > 1 then
        for _, w in ipairs(d.list) do
            if #out >= 7 then break end
            if w.name ~= d.active then
                local name = w.name
                out[#out + 1] = { text = (L["Layout: %s"]):format(name), icon = ICON,
                    tip = function() return name, { { text = L["Click: switch the dashboard (and tracker) to this workspace."], color = "muted" } } end,
                    click = function() W:Use(name) end }
            end
        end
    end
    return out
end

do
    local D = E.Dashboard
    if D and D.AddHomeSection then
        D:AddHomeSection({ id = "yourTools", order = TF.ORDER, head = L["Your tools"], items = function() return TF.HomeItems() end })
    end
end
