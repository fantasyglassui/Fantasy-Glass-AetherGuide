-- 8.2 phase 14 (8131): workflows (Workflows.lua).
-- Run from the repo root: lua5.1 tests/workflows_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local WF = E.Workflows
print("AetherGuide workflows")

local ran = {}
for _, w in ipairs({ "town", "trash", "shoplist", "training", "today", "now" }) do
    if not E.slashCommands[w] then
        local word = w
        E:RegisterSlash(word, function(rest) ran[#ran + 1] = word .. (rest ~= "" and (" " .. rest) or "") end, "test " .. word)
    end
end
local function Track(word)
    local c = E.slashCommands[word]
    c.fn = function(rest) ran[#ran + 1] = word .. (rest ~= "" and (" " .. rest) or "") end
end
for _, w in ipairs({ "town", "trash", "shoplist", "training", "today", "now", "goals" }) do Track(w) end

test("conditions read and come back as text", function()
    local c = WF.ParseCondition("level >= 20")
    eq(c.what, "level"); eq(c.op, ">="); eq(c.value, 20)
    eq(WF.ConditionText(c), "level>=20")
    eq(WF.ConditionText(WF.ParseCondition("not solo")), "not solo")
    eq(WF.ConditionText(WF.ParseCondition("zone=Stormwind City")), "zone=stormwind city")
    eq(WF.ParseCondition("level >= high"), nil, "a level needs a number")
    eq(WF.ParseCondition("weather=rain"), nil, "unknown things")
    eq(WF.ParseCondition(""), nil)
end)

test("conditions are tested against the facts", function()
    local f = { level = 22, zone = "Redridge Mountains", group = false, bags = 3, rested = true, guide = true }
    eq(WF.Test(WF.ParseCondition("level>=20"), f), true)
    eq(WF.Test(WF.ParseCondition("level<20"), f), false)
    eq(WF.Test(WF.ParseCondition("bags<6"), f), true)
    eq(WF.Test(WF.ParseCondition("solo"), f), true)
    eq(WF.Test(WF.ParseCondition("not group"), f), true)
    eq(WF.Test(WF.ParseCondition("zone=redridge"), f), true)
    eq(WF.Test(WF.ParseCondition("zone!=redridge"), f), false)
    eq(WF.Test(WF.ParseCondition("bags<6"), { }), false, "unknown bags never hold")
    eq(WF.Test(nil, f), true, "no condition: always")
    eq(WF.ConditionWords(WF.ParseCondition("level>=20")), "your level is 20 or more")
end)

test("steps: only AetherGuide commands a workflow may run", function()
    local s = WF.ParseStep("if bags<6: /ag trash", E.slashCommands)
    eq(s.cmd, "/ag trash"); eq(s.cond, "bags<6")
    eq(WF.ParseStep("shoplist", E.slashCommands).cmd, "/ag shoplist", "the /ag may be left out")
    local _, why = WF.ParseStep("/ag flow run x", E.slashCommands); eq(why, "command", "not itself")
    E:RegisterSlash("wipe", function() end, "test wipe")
    _, why = WF.ParseStep("/ag wipe", E.slashCommands); eq(why, "command", "never the ones that delete things")
    _, why = WF.ParseStep("/ag nosuchword", E.slashCommands); eq(why, "command")
    _, why = WF.ParseStep("if level>>2: /ag town", E.slashCommands); eq(why, "condition")
end)

test("a workflow runs its steps in order, skipping and stopping by its conditions", function()
    local flow = { steps = { { cmd = "/ag town" }, { cmd = "/ag trash", cond = "bags<6" }, { stop = true, cond = "group" }, { cmd = "/ag today" } } }
    local cmds = {}
    local report = WF.Plan(flow, { bags = 10, group = true }, function(c) cmds[#cmds + 1] = c; return true end, E.slashCommands)
    eq(#cmds, 1, "town only")
    eq(report[2].why, "skipped")
    eq(report[3].why, "stopped")
    eq(#report, 3, "nothing after the stop")
    cmds = {}
    WF.Plan(flow, { bags = 2, group = false }, function(c) cmds[#cmds + 1] = c; return true end, E.slashCommands)
    eq(table.concat(cmds, ","), "/ag town,/ag trash,/ag today")
end)

test("saved workflows: make, add, run, move, remove, delete", function()
    AetherGuideDB.agWorkflows = nil
    E.Bags = { FreeSlots = function() return 3 end }
    H.capture()
    WF:Command("new Town")
    WF:Command("add Town: /ag town")
    WF:Command("add Town: if bags<6: /ag trash")
    WF:Command("stop Town: level>200")
    WF:Command("add Town: /ag shoplist")
    WF:Command("add Town: /ag nosuchword")
    local s = H.said()
    eq(s:find("isn't an AetherGuide command", 1, true) ~= nil, true, "a bad step is refused")
    local w = WF:Find("town")
    eq(#w.steps, 4)
    ran = {}
    WF:Command("run Town")
    s = H.said()
    eq(table.concat(ran, ","), "town,trash,shoplist")
    eq(s:find("3 of 4 steps ran", 1, true) ~= nil, true, s)
    E.Bags = { FreeSlots = function() return 20 end }
    ran = {}
    WF:Command("Town")
    eq(table.concat(ran, ","), "town,shoplist", "a workflow's name alone runs it; trash left out")
    eq(WF:MoveStep("Town", 2, -1), true)
    eq(w.steps[1].cmd, "/ag trash")
    eq(WF:RemoveStep("Town", 1), true)
    eq(#w.steps, 3)
    eq(WF:CycleCondition("Town", 1), "solo", "the designer's click: next condition")
    WF:Command("delete town")
    eq(WF:Find("Town"), nil)
    H.release()
end)

test("in combat nothing runs", function()
    WF:New("Quick"); WF:AddStep("Quick", "/ag town")
    local was = InCombatLockdown
    InCombatLockdown = function() return true end
    ran = {}
    H.capture(); eq(WF:Run("Quick"), nil); H.release()
    eq(#ran, 0)
    InCombatLockdown = was
end)

test("limits: names, steps and how many workflows", function()
    AetherGuideDB.agWorkflows = nil
    local _, why = WF:New("  "); eq(why, "name")
    for i = 1, WF.MAX do assert(WF:New("Flow " .. i)) end
    _, why = WF:New("One more"); eq(why, "full")
    local w = WF:Find("Flow 1")
    for i = 1, WF.MAX_STEPS do assert(WF:AddStep("Flow 1", "/ag town")) end
    _, why = WF:AddStep("Flow 1", "/ag town"); eq(why, "steps")
    AetherGuideDB.agWorkflows.list[1].steps[1] = "broken"
    AetherGuideDB.agWorkflows.list[#AetherGuideDB.agWorkflows.list + 1] = { name = "x|y;", steps = "no" }
    local d = WF:Data()
    eq(#d.list, WF.MAX, "the oldest go past the most there can be")
    eq(#WF:Find("Flow 2").steps, 0)
end)

test("ready-made workflows keep only the commands that are there", function()
    AetherGuideDB.agWorkflows = nil
    local w = WF:FromTemplate(1)
    assert(w, "town visit")
    for _, s in ipairs(w.steps) do eq(WF.Compatible(s.cmd, E.slashCommands), true, s.cmd) end
    local w2 = WF:FromTemplate(1)
    eq(w2.name ~= w.name, true, "a second copy gets its own name")
    eq(WF.TemplateSteps({ steps = { { stop = true, cond = "solo" }, { cmd = "/ag nosuch" } } }, E.slashCommands), nil, "nothing left to run")
end)

test("the designer page: chain, tools to add, and run", function()
    AetherGuideDB.agWorkflows = nil
    WF:New("Mine"); WF:AddStep("Mine", "if bags<6: /ag trash"); WF:AddStep("Mine", "/ag town")
    local rows, opened = H.page("workflow:Mine")
    eq(H.rowWith(rows, "1  /ag trash") ~= nil, true, "step 1")
    eq(H.rowWith(rows, "only if your free bag slots are under 6") ~= nil, true, "its condition in words")
    local add = H.rowWith(rows, "/ag shoplist")
    add.onClick()
    eq(#WF:Find("Mine").steps, 3, "clicking a tool adds it")
    eq(opened[#opened], "workflow:Mine")
    local list = H.page("workflows")
    eq(H.rowWith(list, "Mine") ~= nil, true)
    eq(H.rowWith(list, "+ Town visit") ~= nil, true, "ready-made")
    eq(H.rowWith(H.page("workflow:Nope"), "No workflow") ~= nil, true)
end)

H.done()
