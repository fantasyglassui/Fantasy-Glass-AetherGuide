-- AetherGuide/Workflows.lua
-- 8.2 phase 14 (8131): workflows. A workflow is a saved list of /ag commands
-- run one after the other with one click, each step with an optional simple
-- condition ("only if my bags have fewer than 6 free slots"), and steps that
-- stop the workflow ("stop if I'm in a group"). Only AetherGuide's own
-- commands can be steps, never the ones that delete or reset things, and a
-- workflow never runs in combat. Kept on this computer for every character
-- (AetherGuideDB.agWorkflows, at most WF.MAX workflows of WF.MAX_STEPS steps).
--
-- The designer is the "Workflows" page of the Knowledge Center: each
-- workflow is drawn as a chain of steps with their conditions; click a step's
-- condition to change it, add a tool from the list, move or remove steps.
--   /ag flow                         the designer
--   /ag flow new <name>              an empty workflow
--   /ag flow add <name>: [if <condition>:] /ag <command>
--   /ag flow stop <name>: <condition>   stop there when the condition holds
--   /ag flow run <name>              run it (also from the dashboard's home)
--   /ag flow show <name> | list | delete <name> | remove <name> <step>
--   /ag flow templates               ready-made workflows to start from
-- Conditions: level>=20, level<30, zone=<name>, rested, resting, solo,
-- group, guide (a guide is picked), bags<6 (free slots), hardcore, and
-- "not" before any of them.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WF = {}
E.Workflows = WF

WF.MAX = 12
WF.MAX_STEPS = 10
WF.NAME_MAX = 24
WF.CMD_MAX = 120
-- Commands a workflow may not run: they delete, reset or start over, or are
-- workflows themselves.
WF.BLOCKED = { flow = true, wipe = true, reset = true, restart = true, savedata = true, safemode = true,
    selftest = true, undo = true, translate = true, experimental = true, kctest = true, zzpackthing = true }
-- The conditions the designer cycles through when you click a step.
WF.PRESETS = { "", "solo", "group", "rested", "resting", "guide", "bags<6", "not hardcore" }

local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end

---------------------------------------------------------------------------
-- Conditions (pure)
---------------------------------------------------------------------------
local FLAGS = { rested = true, resting = true, solo = true, group = true, guide = true, hardcore = true, combat = true }

-- "level>=20" -> { what = "level", op = ">=", value = 20 }; "not solo" ->
-- { what = "solo", negate = true }; nil and a reason for text it can't read.
function WF.ParseCondition(text)
    text = Trim(text):lower()
    if text == "" then return nil, "empty" end
    local negate = false
    local rest = text:match("^not%s+(.+)$") or text:match("^!%s*(.+)$")
    if rest then negate, text = true, Trim(rest) end
    if FLAGS[text] then return { what = text, negate = negate } end
    local what, op, value = text:match("^(%a+)%s*([<>=!]=?)%s*(.-)$")
    if not what then return nil, "unknown" end
    if op == "==" then op = "=" end
    if what == "level" or what == "lvl" or what == "bags" then
        local n = tonumber(value)
        if not n or not ({ ["<"] = 1, ["<="] = 1, [">"] = 1, [">="] = 1, ["="] = 1, ["!="] = 1 })[op] then return nil, "unknown" end
        return { what = what == "lvl" and "level" or what, op = op, value = n, negate = negate }
    elseif what == "zone" then
        if (op ~= "=" and op ~= "!=") or value == "" then return nil, "unknown" end
        return { what = "zone", op = op, value = value, negate = negate }
    end
    return nil, "unknown"
end

-- The text form back ("level>=20", "not solo"). Pure.
function WF.ConditionText(c)
    if type(c) ~= "table" then return "" end
    local base = c.op and (c.what .. c.op .. tostring(c.value)) or c.what
    return (c.negate and "not " or "") .. base
end

local function Compare(a, op, b)
    if a == nil then return false end
    if op == "<" then return a < b elseif op == "<=" then return a <= b elseif op == ">" then return a > b
    elseif op == ">=" then return a >= b elseif op == "!=" then return a ~= b end
    return a == b
end

-- Does a condition hold for these facts? facts = { level, zone, rested,
-- resting, group, guide, bags, hardcore, combat }. A fact that isn't known
-- (bags with no bag API) counts as not holding. Pure.
function WF.Test(c, facts)
    if c == nil then return true end
    facts = facts or {}
    local ok
    if c.what == "level" or c.what == "bags" then
        ok = Compare(tonumber(facts[c.what]), c.op, c.value)
    elseif c.what == "zone" then
        local z = type(facts.zone) == "string" and facts.zone:lower() or nil
        local has = z ~= nil and z:find(c.value, 1, true) ~= nil
        if c.op == "!=" then ok = z ~= nil and not has else ok = has end
    elseif c.what == "solo" then
        ok = not facts.group
    else
        ok = facts[c.what] and true or false
    end
    if c.negate then return not ok end
    return ok
end

-- What a condition means, in words.
function WF.ConditionWords(c)
    if type(c) ~= "table" then return L["always"] end
    local w
    local OPS = { ["<"] = "under %s", ["<="] = "%s or less", [">"] = "over %s", [">="] = "%s or more", ["="] = "exactly %s", ["!="] = "not %s" }
    if c.what == "level" then w = (L["your level is %s"]):format((L[OPS[c.op]]):format(c.value))
    elseif c.what == "bags" then w = (L["your free bag slots are %s"]):format((L[OPS[c.op]]):format(c.value))
    elseif c.what == "zone" then w = c.op == "!=" and (L["you're not in %s"]):format(c.value) or (L["you're in %s"]):format(c.value)
    elseif c.what == "solo" then w = L["you're on your own"]
    elseif c.what == "group" then w = L["you're in a group"]
    elseif c.what == "rested" then w = L["you have rested XP"]
    elseif c.what == "resting" then w = L["you're in an inn or a city"]
    elseif c.what == "guide" then w = L["a guide is picked"]
    elseif c.what == "hardcore" then w = L["this is a Hardcore character"]
    elseif c.what == "combat" then w = L["you're in combat"]
    else w = WF.ConditionText(c) end
    if c.negate then return (L["not when %s"]):format(w) end
    return w
end

---------------------------------------------------------------------------
-- Steps (pure)
---------------------------------------------------------------------------
-- The command word of "/ag word rest" (or "word rest").
function WF.Word(cmd)
    local rest = Trim(cmd):match("^/ag%s*(.*)$") or Trim(cmd):match("^/aetherguide%s*(.*)$") or Trim(cmd)
    local word = rest:match("^(%S+)")
    return word and word:lower() or nil, rest
end

-- Can a workflow run this command? commands: the add-on's slash table.
function WF.Compatible(cmd, commands)
    local word = WF.Word(cmd)
    if not word or WF.BLOCKED[word] then return false end
    local c = commands and commands[word]
    return c ~= nil and not c.hidden
end

-- "if bags<6: /ag shop" -> { cmd, cond } or nil and why. Pure.
function WF.ParseStep(text, commands)
    text = Trim(text)
    local condText, cmd = text:match("^[Ii][Ff]%s+(.-)%s*:%s*(.+)$")
    local cond
    if condText then
        local why
        cond, why = WF.ParseCondition(condText)
        if not cond then return nil, "condition" end
    else
        cmd = text
    end
    local word, rest = WF.Word(cmd)
    if not word then return nil, "empty" end
    if not WF.Compatible(word, commands) then return nil, "command" end
    return { cmd = ("/ag " .. rest):sub(1, WF.CMD_MAX), cond = cond and WF.ConditionText(cond) or nil }
end

function WF.CleanName(name)
    name = Trim(tostring(name or ""):gsub("[|;:\\]", ""))
    if name == "" then return nil end
    return name:sub(1, WF.NAME_MAX)
end

-- Run a workflow's steps: runCmd(cmd) for each step whose condition holds;
-- a stop step whose condition holds ends it. Returns a report
-- { { n, cmd, ran = bool, why } }. Pure (runCmd does the work).
function WF.Plan(flow, facts, runCmd, commands)
    local report = {}
    for n, s in ipairs(flow.steps or {}) do
        local cond = s.cond and WF.ParseCondition(s.cond) or nil
        if s.stop then
            if WF.Test(cond, facts) then
                report[#report + 1] = { n = n, stop = true, ran = false, why = "stopped" }
                break
            end
        elseif s.cond and not cond then
            report[#report + 1] = { n = n, cmd = s.cmd, ran = false, why = "condition" }
        elseif not WF.Test(cond, facts) then
            report[#report + 1] = { n = n, cmd = s.cmd, ran = false, why = "skipped" }
        elseif commands and not WF.Compatible(s.cmd, commands) then
            report[#report + 1] = { n = n, cmd = s.cmd, ran = false, why = "command" }
        else
            local ok = runCmd and runCmd(s.cmd)
            report[#report + 1] = { n = n, cmd = s.cmd, ran = ok ~= false, why = ok == false and "failed" or nil }
        end
    end
    return report
end

---------------------------------------------------------------------------
-- Saved workflows
---------------------------------------------------------------------------
-- AetherGuideDB.agWorkflows = { list = { { name, steps = { { cmd, cond } or { stop = true, cond } } } } }
function WF:Data()
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or nil
    if not db then self.mem = self.mem or { list = {} }; return self.mem end
    local d = db.agWorkflows
    if type(d) ~= "table" then d = { list = {} }; db.agWorkflows = d end
    if type(d.list) ~= "table" then d.list = {} end
    for i = #d.list, 1, -1 do
        local w = d.list[i]
        local name = type(w) == "table" and WF.CleanName(w.name)
        if not name then table.remove(d.list, i)
        else
            w.name = name
            if type(w.steps) ~= "table" then w.steps = {} end
            for j = #w.steps, 1, -1 do
                local s = w.steps[j]
                if type(s) ~= "table" or (not s.stop and type(s.cmd) ~= "string") then table.remove(w.steps, j) end
            end
            while #w.steps > WF.MAX_STEPS do table.remove(w.steps) end
        end
    end
    while #d.list > WF.MAX do table.remove(d.list, 1) end
    return d
end

function WF:Find(name)
    local low = Trim(name):lower()
    for i, w in ipairs(self:Data().list) do if w.name:lower() == low then return w, i end end
end

function WF:New(name)
    name = WF.CleanName(name)
    if not name then return nil, "name" end
    local w = self:Find(name)
    if w then return w end
    local d = self:Data()
    if #d.list >= WF.MAX then return nil, "full" end
    w = { name = name, steps = {} }
    d.list[#d.list + 1] = w
    return w
end

function WF:Delete(name)
    local w, i = self:Find(name)
    if not w then return false end
    table.remove(self:Data().list, i)
    return true
end

-- Adds a step; returns the workflow, or nil and why ("full", "condition",
-- "command", "name").
function WF:AddStep(name, text)
    local w, why = self:New(name)
    if not w then return nil, why end
    if #w.steps >= WF.MAX_STEPS then return nil, "steps" end
    local step
    step, why = WF.ParseStep(text, E.slashCommands)
    if not step then return nil, why end
    w.steps[#w.steps + 1] = step
    return w
end

function WF:AddStop(name, condText)
    local w, why = self:New(name)
    if not w then return nil, why end
    if #w.steps >= WF.MAX_STEPS then return nil, "steps" end
    local c = WF.ParseCondition(condText)
    if not c then return nil, "condition" end
    w.steps[#w.steps + 1] = { stop = true, cond = WF.ConditionText(c) }
    return w
end

function WF:RemoveStep(name, n)
    local w = self:Find(name)
    n = tonumber(n)
    if not (w and n and w.steps[n]) then return false end
    table.remove(w.steps, n)
    return true
end

function WF:MoveStep(name, n, delta)
    local w = self:Find(name)
    n = tonumber(n)
    local to = n and n + delta
    if not (w and n and w.steps[n] and w.steps[to]) then return false end
    w.steps[n], w.steps[to] = w.steps[to], w.steps[n]
    return true
end

-- The next preset condition for a step (the designer's click).
function WF:CycleCondition(name, n)
    local w = self:Find(name)
    local s = w and w.steps[tonumber(n) or 0]
    if not s then return nil end
    local now, at = s.cond or "", 0
    for i, p in ipairs(WF.PRESETS) do if p == now then at = i end end
    local nxt = WF.PRESETS[at % #WF.PRESETS + 1]
    if s.stop and nxt == "" then nxt = WF.PRESETS[2] end
    s.cond = nxt ~= "" and nxt or nil
    return s.cond or ""
end

---------------------------------------------------------------------------
-- Running
---------------------------------------------------------------------------
local function Plain(v) return E.Plain(v) end

function WF.Facts()
    local f = {}
    f.level = UnitLevel and tonumber(Plain(UnitLevel("player"))) or nil
    local z = GetRealZoneText and Plain(GetRealZoneText()) or (GetZoneText and Plain(GetZoneText()))
    f.zone = type(z) == "string" and z or nil
    f.rested = GetXPExhaustion and (tonumber(Plain(GetXPExhaustion())) or 0) > 0 or false
    f.resting = IsResting and Plain(IsResting()) and true or false
    f.group = (IsInGroup and Plain(IsInGroup()) and true) or ((GetNumGroupMembers and (tonumber(Plain(GetNumGroupMembers())) or 0) > 0) or false)
    f.guide = E.GetActiveGuide and E:GetActiveGuide() ~= nil or false
    f.bags = E.Bags and E.Bags.FreeSlots and E.Bags:FreeSlots() or nil
    local SW = E.SafeWay
    f.hardcore = SW and SW.IsHardcore and SW:IsHardcore() and true or false
    f.combat = InCombatLockdown and InCombatLockdown() and true or false
    return f
end

function WF.RunCommand(cmd)
    local KC = E.KnowledgeCenter
    if KC and KC.RunCommand then return KC.RunCommand(cmd) end
    local word, rest = WF.Word(cmd)
    local c = word and E.slashCommands[word]
    if not c then return false end
    local ok, err = pcall(c.fn, rest:match("^%S+%s*(.-)$") or "", word)
    if not ok then E:ReportError("workflow", err) end
    return ok
end

WF.running = false
function WF:Run(name, quiet)
    local w = self:Find(name)
    if not w then if not quiet then E:Print(L["No workflow with that name. /ag flow list shows yours."]) end; return nil end
    if InCombatLockdown and InCombatLockdown() then E:Print(L["Workflows don't run in combat. Try again after the fight."]); return nil end
    if self.running then return nil end
    self.running = true
    local ok, report = pcall(WF.Plan, w, WF.Facts(), WF.RunCommand, E.slashCommands)
    self.running = false
    if not ok then E:ReportError("workflow", report); return nil end
    local ran = 0
    for _, r in ipairs(report) do if r.ran then ran = ran + 1 end end
    if not quiet then
        E:Print((L["Workflow %s: %d of %d steps ran."]):format(w.name, ran, #w.steps))
        for _, r in ipairs(report) do
            if r.why == "stopped" then AetherGuide.Out("  " .. (L["Stopped at step %d."]):format(r.n))
            elseif r.why == "skipped" then AetherGuide.Out("  " .. Dim((L["Step %d left out: %s."]):format(r.n, r.cmd)))
            elseif r.why then AetherGuide.Out("  " .. (L["Step %d couldn't run: %s."]):format(r.n, r.cmd)) end
        end
    end
    return report
end

---------------------------------------------------------------------------
-- Ready-made workflows (only steps whose commands exist are kept)
---------------------------------------------------------------------------
WF.TEMPLATES = {
    { name = "Town visit", steps = { { cmd = "/ag town" }, { cmd = "/ag trash", cond = "bags<6" }, { cmd = "/ag shoplist" }, { cmd = "/ag training" } } },
    { name = "Start of a session", steps = { { cmd = "/ag today" }, { cmd = "/ag goals" }, { cmd = "/ag now" } } },
    { name = "Before a dungeon", steps = { { stop = true, cond = "solo" }, { cmd = "/ag readiness" }, { cmd = "/ag checklist" }, { cmd = "/ag consumables" } } },
    { name = "Safety check", steps = { { stop = true, cond = "not hardcore" }, { cmd = "/ag risk" }, { cmd = "/ag survival" } } },
}

function WF.TemplateSteps(t, commands)
    local out = {}
    for _, s in ipairs(t.steps) do
        if s.stop or WF.Compatible(s.cmd, commands) then out[#out + 1] = { cmd = s.cmd, cond = s.cond, stop = s.stop } end
    end
    local any = false
    for _, s in ipairs(out) do if not s.stop then any = true end end
    return any and out or nil
end

function WF:FromTemplate(i)
    local t = WF.TEMPLATES[tonumber(i) or 0]
    if not t then return nil, "template" end
    local steps = WF.TemplateSteps(t, E.slashCommands)
    if not steps then return nil, "command" end
    local name, n = L[t.name], 1
    while self:Find(name) do n = n + 1; name = L[t.name] .. " " .. n end
    local w, why = self:New(name)
    if not w then return nil, why end
    w.steps = steps
    return w
end

---------------------------------------------------------------------------
-- The designer (a Knowledge Center page)
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

-- Commands a step can be: the add-on's commands that are allowed, sorted.
function WF.Tools(commands)
    local out = {}
    for word, c in pairs(commands or {}) do
        if WF.Compatible(word, commands) then out[#out + 1] = { word = word, help = c.help } end
    end
    table.sort(out, function(a, b) return a.word < b.word end)
    return out
end

-- The chain drawn as lines: "1  /ag town", "   | only if ...", "   v".
function WF.ChainLines(w)
    local out = {}
    for n, s in ipairs(w.steps) do
        local c = s.cond and WF.ParseCondition(s.cond)
        if s.stop then
            out[#out + 1] = { n = n, text = ("%d  %s"):format(n, (L["Stop if %s"]):format(WF.ConditionWords(c))) }
        else
            out[#out + 1] = { n = n, text = ("%d  %s"):format(n, s.cmd) }
            if c then out[#out + 1] = { n = n, cond = true, text = "    " .. (L["only if %s"]):format(WF.ConditionWords(c)) } end
        end
        if n < #w.steps then out[#out + 1] = { arrow = true, text = "    |" } end
    end
    return out
end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.workflows = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    Row(rows, Head(L["Your workflows"]), nil, L["A workflow runs several AetherGuide commands in one go. Click one to change it."])
    local list = WF:Data().list
    if #list == 0 then Row(rows, "  " .. Dim(L["None yet. Start from a ready-made one below, or /ag flow new <name>."])) end
    for _, w in ipairs(list) do
        local name = w.name
        Row(rows, "  " .. name .. "  " .. Dim((L["%d steps"]):format(#w.steps)), function() open("workflow:" .. name) end)
    end
    Row(rows, Head(L["Ready-made"]), nil, L["Click one to add it to your workflows, then change it as you like."])
    for i, t in ipairs(WF.TEMPLATES) do
        local idx = i
        if WF.TemplateSteps(t, E.slashCommands) then
            Row(rows, "  + " .. L[t.name], function()
                local w = WF:FromTemplate(idx)
                if w then open("workflow:" .. w.name) end
            end)
        end
    end
    Row(rows, "  " .. Dim(L["/ag flow add <name>: if bags<6: /ag trash"]))
end

E.ActivityPages.workflow = function(page, rows, open)
    local name = tostring(page or ""):match("^workflow:(.*)$") or ""
    local w = WF:Find(name)
    Row(rows, L["‹ Workflows"], function() open("workflows") end)
    if not w then Row(rows, L["No workflow with that name. /ag flow list shows yours."]); return end
    name = w.name
    local here = "workflow:" .. name
    Row(rows, Head(name), nil, L["Click a step to change when it runs. Shift-click to move it up; Ctrl-click to remove it."])
    Row(rows, "  " .. L["Run it now"], function() WF:Run(name) end)
    if #w.steps == 0 then Row(rows, "  " .. Dim(L["No steps yet. Add a tool from the list below."])) end
    for _, l in ipairs(WF.ChainLines(w)) do
        if l.arrow then Row(rows, Dim(l.text))
        else
            local n = l.n
            Row(rows, l.cond and Dim(l.text) or ("  " .. l.text), function()
                if IsShiftKeyDown and IsShiftKeyDown() then WF:MoveStep(name, n, -1)
                elseif IsControlKeyDown and IsControlKeyDown() then WF:RemoveStep(name, n)
                else WF:CycleCondition(name, n) end
                open(here)
            end, L["Click: change when it runs. Shift-click: move it up. Ctrl-click: remove it."])
        end
    end
    Row(rows, "  " .. L["+ Stop here unless you're on your own"], function() WF:AddStop(name, "group"); open(here) end,
        L["Adds a step that ends the workflow when its condition holds. Click it afterwards to pick another condition."])
    Row(rows, Head(L["Add a tool"]), nil, L["Click a command to add it as the next step."])
    for _, t in ipairs(WF.Tools(E.slashCommands)) do
        local word = t.word
        Row(rows, "  /ag " .. word .. (t.help and ("  " .. Dim(L[t.help])) or ""), function()
            WF:AddStep(name, "/ag " .. word)
            open(here)
        end)
    end
    Row(rows, Head(L["Delete this workflow"]), function() WF:Delete(name); open("workflows") end)
end

-- On the Knowledge Center's list of tools.
do
    local KC = E.KnowledgeCenter
    if KC and KC.TOOLS then
        table.insert(KC.TOOLS, math.max(1, #KC.TOOLS), { id = "workflows", title = "Workflows", detail = "Run several AetherGuide commands in one go, with simple conditions.",
            page = "workflows", command = "/ag flow", words = "macro sequence automate designer chain" })
    end
end

---------------------------------------------------------------------------
-- /ag flow
---------------------------------------------------------------------------
local WHY = {
    name = "Give it a name: /ag flow new Town",
    full = "You have the most workflows there can be. Delete one first.",
    steps = "That workflow has the most steps it can hold.",
    condition = "AetherGuide can't read that condition. Try level>=20, bags<6, solo, group, rested, guide or zone=<name>.",
    command = "That isn't an AetherGuide command a workflow can run.",
    empty = "Say which command: /ag flow add Town: /ag shoplist",
}
WF.WHY = WHY

function WF:Command(rest)
    local raw = Trim(rest)
    local word, more = raw:match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "new" then
        local w, why = self:New(more)
        E:Print(w and (L["Workflow %s is ready. Add steps: /ag flow add %s: /ag <command>"]):format(w.name, w.name) or L[WHY[why] or WHY.name])
    elseif word == "add" or word == "stop" then
        local name, text = more:match("^(.-)%s*:%s*(.+)$")
        if not name then E:Print(L[word == "add" and "/ag flow add <name>: [if <condition>:] /ag <command>" or "/ag flow stop <name>: <condition>"]); return end
        local w, why
        if word == "add" then w, why = self:AddStep(name, text) else w, why = self:AddStop(name, text) end
        if w then E:Print((L["Workflow %s now has %d steps."]):format(w.name, #w.steps)) else E:Print(L[WHY[why] or WHY.command]) end
    elseif word == "run" then
        self:Run(more)
    elseif word == "delete" then
        E:Print(self:Delete(more) and L["Workflow deleted."] or L["No workflow with that name. /ag flow list shows yours."])
    elseif word == "remove" then
        local name, n = more:match("^(.-)%s+(%d+)$")
        E:Print(name and self:RemoveStep(name, n) and L["Step removed."] or L["/ag flow remove <name> <step number>"])
    elseif word == "list" then
        local list = self:Data().list
        if #list == 0 then E:Print(L["No workflows yet. /ag flow templates has some to start from."]) end
        for _, w in ipairs(list) do AetherGuide.Out(("  %s (%d)"):format(w.name, #w.steps)) end
    elseif word == "show" then
        local w = self:Find(more)
        if not w then E:Print(L["No workflow with that name. /ag flow list shows yours."]); return end
        E:Print(w.name)
        for _, l in ipairs(WF.ChainLines(w)) do AetherGuide.Out("  " .. l.text) end
    elseif word == "templates" then
        for i, t in ipairs(WF.TEMPLATES) do
            if WF.TemplateSteps(t, E.slashCommands) then AetherGuide.Out(("  %d. %s"):format(i, L[t.name])) end
        end
        E:Print(L["/ag flow template <number> adds one to your workflows."])
    elseif word == "template" then
        local w, why = self:FromTemplate(more)
        E:Print(w and (L["Added workflow %s."]):format(w.name) or L[WHY[why] or "No ready-made workflow with that number."])
    elseif raw ~= "" and self:Find(raw) then
        self:Run(raw)
    else
        local KC = E.KnowledgeCenter
        if not (KC and KC:OpenPage("workflows")) then
            E:Print(L["/ag flow new <name>, add <name>: /ag <command>, run <name>, list, show <name>, templates"])
        end
    end
end

E:RegisterSlash("flow", function(rest) WF:Command(rest) end,
    L["workflows: several AetherGuide commands in one go, with simple conditions (new, add, run, list, templates)"])
