-- 9.0 (9128): the compatibility fixture recorder. The client's interface is
-- recorded as kinds only (no names, places or values), written as a Lua
-- fixture, and installed again offline: the same shape and the same
-- capabilities come back.
-- Run from the repo root: lua5.1 tests/compat_fixture_test.lua
issecretvalue = function() return false end
C_Traits = { GetNodeInfo = function() return { secret = "x" } end, GetConfigInfo = function() end }
C_ClassTalents = { GetActiveConfigID = function() return 42 end }
C_EventUtils = { IsEventValid = function(ev) return ev ~= "CHARACTER_POINTS_CHANGED" end }
CombatLogGetCurrentEventInfo = function() end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
Engine.Dashboard = nil
assert(loadfile("Resilience.lua"))("AetherGuide", {})
local R = Engine.Resilience
local Compat = dofile("tests/compat_fixture.lua")
print("AetherGuide compatibility fixtures")

local function same(a, b, path)
    if type(a) ~= type(b) then error(("%s: %s vs %s"):format(path, tostring(a), tostring(b)), 2) end
    if type(a) ~= "table" then if a ~= b then error(("%s: %s vs %s"):format(path, tostring(a), tostring(b)), 2) end return end
    for k, v in pairs(a) do same(v, b[k], path .. "." .. tostring(k)) end
    for k in pairs(b) do if a[k] == nil then error(path .. "." .. tostring(k) .. " only in the second", 2) end end
end

local shape, text
test("the shape records kinds: tables, functions, events and capabilities", function()
    shape = R.CompatShape()
    eq(shape.tables.C_Traits.GetNodeInfo, true, "a function of a table")
    eq(shape.tables.C_VoiceChat, false, "a table this client hasn't")
    eq(shape.functions.issecretvalue, true, "secret values")
    eq(shape.events.COMBAT_LOG_EVENT_UNFILTERED, "closed", "the combat log is closed")
    eq(shape.events.CHARACTER_POINTS_CHANGED, "missing", "an event this client hasn't")
    eq(shape.events.TRAIT_NODE_CHANGED, "open", "an event it has")
    eq(shape.capabilities.traitTalents, true, "a capability")
end)

test("the fixture text holds no values, only kinds, and reads back the same", function()
    text = R.CompatText(shape)
    assert(not text:find("42", 1, true) and not text:find('"x"', 1, true), "no values from calls")
    assert(not text:find("Warrior", 1, true), "nothing about the character")
    local back = assert(loadstring(text))()
    same(shape.tables, back.tables, "tables")
    same(shape.events, back.events, "events")
    same(shape.capabilities, back.capabilities, "capabilities")
    eq(R.CompatText(back), text, "the same text twice")
end)

test("installed offline, the fixture gives the same interface and capabilities", function()
    local back = loadstring(text)()
    local env = Compat.install(back, {})
    same(R.CompatShape(env).tables, shape.tables, "tables")
    same(R.CompatShape(env).functions, shape.functions, "functions")
    -- Into the game's globals: the add-on's capabilities come out the same.
    C_Traits, C_ClassTalents, issecretvalue = nil, nil, nil
    Engine:RecheckCapabilities()
    eq(Engine:Can("traitTalents"), false, "gone")
    Compat.install(back)
    Engine:RecheckCapabilities()
    for name, has in pairs(back.capabilities) do eq(Engine:Can(name), has, name) end
end)

test("/ag features api offers the shape to copy", function()
    local title, body
    Engine.OpenCopyText = function(t, b) title, body = t, b end
    Engine.slashCommands.features.fn("api")
    eq(title, "This game client's interface", "the copy window")
    assert(body:find("capabilities = {", 1, true), "the shape")
end)

H.done()
