-- 4.5 performance pass: each change keeps what players see the same.
-- (tests/perf.lua measures; this checks the faster paths give the same answers.)
-- Run from the repo root: lua5.1 tests/perf_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceManifest.lua", "ReferenceWorld.lua", "MyPins.lua", "Guidance.lua", "KillSpot.lua", "Branches.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine

-- The old GetSetting: walk the list.
local function slowGetSetting(key)
    for _, def in ipairs(Engine.settingDefs) do
        if def.key == key then
            if AetherGuideDB and AetherGuideDB[key] ~= nil then return AetherGuideDB[key] end
            return def.default
        end
    end
    return AetherGuideDB and AetherGuideDB[key]
end

test("GetSetting gives the same answer as walking the settings list", function()
    for _, def in ipairs(Engine.settingDefs) do
        eq(Engine:GetSetting(def.key), slowGetSetting(def.key), def.key)
    end
    eq(Engine:GetSetting("perfNoSuchSetting"), nil, "unknown key")
    AetherGuideDB.perfLoose = 7
    eq(Engine:GetSetting("perfLoose"), 7, "a saved value with no definition")
end)

test("a setting's default, the saved value and a nil saved value", function()
    Engine:RegisterSetting({ key = "perfA", label = "Perf A", default = 3 })
    eq(Engine:GetSetting("perfA"), 3, "default copied into the saved settings")
    AetherGuideDB.perfA = nil
    eq(Engine:GetSetting("perfA"), 3, "nil saved value falls back to the default")
    AetherGuideDB.perfA = false
    eq(Engine:GetSetting("perfA"), false, "false is kept")
    Engine:SetSetting("perfA", 9)
    eq(Engine:GetSetting("perfA"), 9, "after SetSetting")
end)

test("registering a key again replaces its definition", function()
    Engine:RegisterSetting({ key = "perfB", label = "Perf B", default = 1 })
    AetherGuideDB.perfB = nil
    eq(Engine:GetSetting("perfB"), 1, "first default")
    Engine:RegisterSetting({ key = "perfB", label = "Perf B", default = 2 })
    AetherGuideDB.perfB = nil
    eq(Engine:GetSetting("perfB"), 2, "second default")
    eq(Engine:GetSetting("perfB"), slowGetSetting("perfB"), "same as the list")
end)

test("a failed module's settings go away with it", function()
    local tx = Engine:BeginModuleTransaction()
    Engine.moduleTransaction = nil -- RegisterSetting fires an event; let it through
    Engine:RegisterSetting({ key = "perfC", label = "Perf C", default = "staged" })
    Engine.moduleTransaction = tx
    AetherGuideDB.perfC = nil
    eq(Engine:GetSetting("perfC"), "staged", "while loading")
    Engine:EndModuleTransaction(tx, false)
    AetherGuideDB.perfC = nil
    eq(Engine:GetSetting("perfC"), nil, "rolled back")
    eq(Engine:GetSetting("perfC"), slowGetSetting("perfC"), "same as the list")
end)

test("a replaced settings list is used at once", function()
    local saved = Engine.settingDefs
    Engine.settingDefs = { { key = "perfD", label = "Perf D", default = "new list" } }
    AetherGuideDB.perfD = nil
    eq(Engine:GetSetting("perfD"), "new list", "new list")
    Engine.settingDefs = saved
    eq(Engine:GetSetting("perfD"), nil, "old list again")
end)

-- The old terrain decoder, to compare with.
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local values = {}
for i = 1, #alphabet do values[alphabet:byte(i)] = i - 1 end
local function number(s, i)
    local a, b, c = values[s:byte(i)], values[s:byte(i + 1)], values[s:byte(i + 2)]
    if a and b and c then return a * 4096 + b * 64 + c end
end
local function oldDecode(z)
    local out, i, total = {}, 1, 0
    local expected = z.grid * z.grid * 3
    while i <= #z.stream do
        local count = 1
        if z.stream:sub(i, i) == "~" then count = number(z.stream, i + 1); i = i + 4; if not count or count < 3 then return nil end end
        local id = number(z.stream, i); i = i + 3
        if not id or (id + 1) * 8 > #z.dict or total + count > expected then return nil end
        total = total + count; out[#out + 1] = z.dict:sub(id * 8 + 1, id * 8 + 8):rep(count)
    end
    if total ~= expected then return nil end
    return table.concat(out)
end
local function enc(n) return alphabet:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
    .. alphabet:sub(math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1) .. alphabet:sub(n % 64 + 1, n % 64 + 1) end

test("terrain decodes the same as before, good data and bad", function()
    local R = Engine.ReferenceWorld
    local dict = "AAAAAAA0BBBBBBB1CCCCCCC0"
    local cases = {
        { grid = 2, dict = dict, stream = "~" .. enc(12) .. enc(1) },                           -- one run
        { grid = 2, dict = dict, stream = enc(0) .. enc(1) .. "~" .. enc(9) .. enc(2) .. enc(0) }, -- mixed
        { grid = 2, dict = dict, stream = enc(0) .. enc(1) },                                   -- too short
        { grid = 2, dict = dict, stream = "~" .. enc(13) .. enc(1) },                           -- too long
        { grid = 2, dict = dict, stream = "~" .. enc(2) .. enc(1) .. "~" .. enc(10) .. enc(0) }, -- run under 3
        { grid = 2, dict = dict, stream = "~" .. enc(12) .. enc(3) },                           -- id not in dict
        { grid = 2, dict = dict, stream = "~" .. enc(12) .. "!!!" },                            -- bad letters
        { grid = 2, dict = dict, stream = "~" .. enc(12) .. enc(1):sub(1, 2) },                 -- cut off
        { grid = 1, dict = dict, stream = enc(2) .. enc(1) .. enc(0) },
        { grid = 3, dict = dict, stream = "" },
    }
    for i, z in ipairs(cases) do
        eq(R:DecodeTerrain(z), oldDecode(z), "case " .. i)
    end
    assert(R:DecodeTerrain(cases[1]) == ("BBBBBBB1"):rep(12), "a run repeats its piece")
end)

test("navigation tasks run on their interval, as before", function()
    local runs, actives, on = {}, 0, true
    Engine:RegisterNavigationTask("perfTask", 0.5, function() actives = actives + 1; return on end,
        function() runs[#runs + 1] = "run" end)
    Engine:RunNavigationTasks(0.3); eq(#runs, 0, "not yet")
    Engine:RunNavigationTasks(0.3); eq(#runs, 1, "after 0.6 s")
    Engine:RunNavigationTasks(0.3); eq(#runs, 1, "counting again")
    on = false
    Engine:RunNavigationTasks(0.3); eq(#runs, 1, "off")
    on = true
    Engine:RunNavigationTasks(0.3); eq(#runs, 1, "turning off started the count again")
    Engine:RunNavigationTasks(0.3); eq(#runs, 2, "on again")
    local reported
    local realReport = Engine.ReportError
    Engine.ReportError = function(_, where) reported = where end
    Engine:RegisterNavigationTask("perfBroken", 0.1, nil, function() error("boom") end)
    Engine:RunNavigationTasks(0.6)
    Engine.ReportError = realReport
    eq(reported, "navigation perfBroken", "an error is reported")
    eq(#runs, 3, "the other tasks still run")
    Engine:RegisterNavigationTask("perfBroken", 0.1, function() return false end, function() end)
    UnitOnTaxi = function() return true end
    Engine:RegisterNavigationTask("perfFast", 0.1, nil, function() runs[#runs + 1] = "fast" end)
    local fast = 0
    for _ = 1, 10 do Engine:RunNavigationTasks(0.15) end
    for _, r in ipairs(runs) do if r == "fast" then fast = fast + 1 end end
    UnitOnTaxi = nil
    eq(fast, 1, "on a flight path fast tasks run once a second")
end)

test("Engine.Every uses a timer, or a throttled OnUpdate without timers", function()
    local made
    C_Timer = { NewTicker = function(sec, fn) made = { sec = sec, fn = fn }; return { Cancel = function() made.cancelled = true end } end }
    local n = 0
    local t = Engine.Every(7, function() n = n + 1 end)
    eq(made.sec, 7, "ticker seconds")
    made.fn(); eq(n, 1, "ticker runs the function")
    t:Cancel(); eq(made.cancelled, true, "cancel")
    C_Timer = nil
    local f = CreateFrame("Frame")
    t = Engine.Every(2, function() n = n + 1 end, f)
    f.scripts.OnUpdate(f, 1.5); eq(n, 1, "not yet")
    f.scripts.OnUpdate(f, 0.6); eq(n, 2, "after 2 s")
    t:Cancel(); eq(f.scripts.OnUpdate, nil, "cancel clears the OnUpdate")
end)

test("the best kill spot is the same as comparing every spawn with every other", function()
    local KS = Engine.KillSpot
    local function same(a, b, what)
        if a == nil or b == nil then eq(a, b, what); return end
        eq(a.x, b.x, what .. " x"); eq(a.y, b.y, what .. " y"); eq(a.count, b.count, what .. " count")
    end
    math.randomseed(45)
    for case = 1, 60 do
        local pts, n = {}, math.random(1, 520)
        local spread = ({ 0.02, 0.05, 0.2, 1 })[case % 4 + 1]
        local cx, cy = math.random(), math.random()
        for i = 1, n do
            if i % 7 == 0 then pts[i] = { math.random(), math.random() }
            else pts[i] = { cx + (math.random() - 0.5) * spread, cy + (math.random() - 0.5) * spread } end
            if case % 10 == 0 then pts[i][1] = math.floor(pts[i][1] * 50) / 50 end -- many on one line
        end
        local w, h = math.random(300, 3000), math.random(300, 3000)
        local r = ({ 60, 25, 120, 0.5 })[case % 4 + 1]
        local m = math.random(1, 5)
        same(KS.Densest(pts, w, h, r, m), KS.DensestAll(pts, w, h, r, m, math.min(#pts, KS.MAX_POINTS)), "case " .. case)
    end
    -- Exactly one radius apart, on the line between two squares.
    local grid = {}
    for i = 0, 59 do grid[#grid + 1] = { (i % 10) * 0.06, math.floor(i / 10) * 0.06 } end
    same(KS.Densest(grid, 1000, 1000, 60), KS.DensestAll(grid, 1000, 1000, 60, KS.MIN_GROUP, #grid), "grid")
    same(KS.Densest(grid, 0, 1000, 60), KS.DensestAll(grid, 0, 1000, 60, KS.MIN_GROUP, #grid), "no width")
end)

-- The old TidySteps, to compare with.
local NUMBERS = { "questId", "zoneMapId", "x", "y", "minLevel", "maxLevel", "level", "count", "itemId",
    "skillCap", "skillTarget", "radius", "objectiveSlot", "groupSize" }
local QUEST_STEP = { ACCEPT = true, COMPLETE = true, TURNIN = true }
local function oldTidy(guide)
    local fixed, out = 0, {}
    for _, s in ipairs(guide.steps) do
        if type(s) ~= "table" then fixed = fixed + 1
        else
            if type(s.action) == "string" and s.action ~= s.action:upper() then s.action = s.action:upper(); fixed = fixed + 1 end
            for _, k in ipairs(NUMBERS) do
                local v = s[k]
                if type(v) == "string" then s[k] = tonumber(v); fixed = fixed + 1 end
            end
            local x, y = s.x, s.y
            local bad = (x ~= nil or y ~= nil) and not (type(x) == "number" and type(y) == "number"
                and x == x and y == y and x >= 0 and x <= 100 and y >= 0 and y <= 100)
            if bad then s.x, s.y = nil, nil; fixed = fixed + 1 end
            if QUEST_STEP[s.action] and s.x == nil and not s.gameWaypoint and (s.questId or 0) > 0 then
                s.gameWaypoint = true
                if bad then fixed = fixed + 0 else fixed = fixed + 1 end
            end
            out[#out + 1] = s
        end
    end
    if #out ~= #guide.steps then guide.steps = out end
    guide.repaired = fixed > 0 and fixed or nil
    return fixed
end
local function dump(v)
    if type(v) ~= "table" then return type(v) .. ":" .. tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. dump(v[k] ~= nil and v[k] or v[tonumber(k)]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

test("tidying a guide's steps changes the same things as before", function()
    local function steps()
        return {
            { action = "accept", questId = "12", x = "40.5", y = 30 },
            { action = "Complete", questId = 12, zoneMapId = "1429" },
            { action = "TURNIN", questId = 12, x = 120, y = 30 },
            "not a step",
            { action = "TRAVEL", x = 0 / 0, y = 5, minLevel = "7", maxLevel = "x" },
            { action = 5, count = "3", itemId = "4", radius = "2.5", groupSize = "3", objectiveSlot = "1" },
            { action = "accept", questId = 0, gameWaypoint = false },
            { action = "turnin", questId = 9, skillCap = "75", skillTarget = "50", level = "10" },
            { questId = "-1", x = 50 },
            { action = "ACCEPT", questId = 3, x = 10, y = 10 },
        }
    end
    local a, b = { steps = steps() }, { steps = steps() }
    eq(Engine:TidySteps(a), oldTidy(b), "how many fixes")
    eq(dump(a), dump(b), "the steps")
    local c, d = { steps = { { action = "ACCEPT", questId = 1, x = 1, y = 1 } } }, { steps = { { action = "ACCEPT", questId = 1, x = 1, y = 1 } } }
    local same = c.steps
    eq(Engine:TidySteps(c), oldTidy(d), "nothing to fix")
    eq(c.steps, same, "a clean list is kept")
    eq(c.repaired, nil, "nothing repaired")
end)

test("route choices hide and show the same steps as before", function()
    local B = Engine.Branches
    local function old(value, guide)
        if not B:GuideHasChoices(guide) then return true end
        local wanted = type(value) == "table" and value or { value }
        local known = false
        for _, group in ipairs(guide.choices) do
            local pick = B:GetChoice(guide, group)
            for _, o in ipairs(group.options or {}) do
                for _, w in ipairs(wanted) do
                    if o.id == w then known = true; if pick == w then return true end end
                end
            end
        end
        return not known
    end
    local guide = { id = "perf_choices", choices = {
        { group = "g1", options = { { id = "a" }, { id = "b" } } },
        { group = "g2", options = { { id = "c" }, { id = "d" }, { id = "e" } } },
    } }
    local values = { "a", "b", "c", "d", "e", "zz", { "a", "c" }, { "b", "e" }, { "zz" }, {}, nil, false }
    for _, picks in ipairs({ {}, { g1 = "b" }, { g2 = "e" }, { g1 = "b", g2 = "d" }, { g1 = "gone" } }) do
        AetherGuideCharDB.routeChoices = { perf_choices = picks }
        for i = 1, 12 do
            eq(B:ChoiceApplies(values[i], guide), old(values[i], guide), "value " .. i)
        end
        eq(B:ChoiceApplies("a", { id = "x" }), true, "guide without choices")
        -- a list value after a single one still reads the list
        eq(B:ChoiceApplies({ "zz" }, guide), old({ "zz" }, guide), "list after single")
    end
end)

H.done()
