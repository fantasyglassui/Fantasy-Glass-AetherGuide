-- Keybinds (Bindings.xml, Keybinds.lua). Run from the repo root: lua5.1 tests/keybinds_test.lua
local H = dofile("tests/harness.lua")({ "Keybinds.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
print("Keybind tests")

local function readFile(path)
    local f = assert(io.open(path, "r"))
    local s = f:read("*a")
    f:close()
    return s
end
local xml = readFile("Bindings.xml")

test("every binding has a name for the Key Bindings window", function()
    local n = 0
    for name in xml:gmatch('<Binding%s+name="([%w_]+)"') do
        n = n + 1
        eq(type(_G["BINDING_NAME_" .. name]), "string", "BINDING_NAME_" .. name)
    end
    eq(n >= 4, true, "at least next, previous, skip, show/hide")
    for header in xml:gmatch('header="([%w_]+)"') do
        eq(type(_G["BINDING_HEADER_" .. header]), "string", "BINDING_HEADER_" .. header)
    end
end)

test("the bindings call an action that exists", function()
    for action in xml:gmatch('AetherGuide_Binding%("(%w+)"%)') do
        eq(type(Engine.Keys.actions[action]), "function", "action " .. action)
    end
end)

test("Bindings.xml is well formed enough and not in the TOC", function()
    local opens = select(2, xml:gsub("<Binding%s", ""))
    local closes = select(2, xml:gsub("</Binding>", ""))
    eq(opens, closes, "every Binding closed")
    eq(xml:find("<Bindings>", 1, true) ~= nil and xml:find("</Bindings>", 1, true) ~= nil, true, "root")
    eq(readFile("AetherGuide.toc"):find("Bindings.xml", 1, true), nil, "the game loads it on its own")
    eq(readFile("AetherGuide.toc"):find("Keybinds.lua", 1, true) ~= nil, true, "names file listed")
end)

test("next, previous and skip move through the guide", function()
    local g = H.newGuide({ at("ACCEPT", { questId = 9001 }), at("ACCEPT", { questId = 9002 }),
        at("ACCEPT", { questId = 9003 }), at("ACCEPT", { questId = 9004 }) })
    AetherGuideDB.smartOrder = false
    Engine:SelectGuide(g.id, 1)
    AetherGuide_Binding("next")
    eq(H.activeIdx(), 2, "next")
    AetherGuide_Binding("prev")
    eq(H.activeIdx(), 1, "previous")
    AetherGuide_Binding("skip")
    eq(Engine:IsStepSkipped(g.id, 1), true, "skipped")
    eq(H.activeIdx(), 2, "moved on")
end)

test("show/hide calls the tracker toggle; unknown keys do nothing", function()
    local toggled = 0
    Engine.ToggleTracker = function() toggled = toggled + 1 end
    AetherGuide_Binding("toggle")
    eq(toggled, 1, "toggled")
    AetherGuide_Binding("nonsense")
end)

test("a failing action is reported, not thrown", function()
    Engine.ToggleTracker = function() error("boom") end
    local real = geterrorhandler
    local seen
    geterrorhandler = function() return function(msg) seen = msg end end
    AetherGuide_Binding("toggle")
    geterrorhandler = real
    eq(seen ~= nil and seen:find("boom") ~= nil, true, "reported")
end)

test("pace key switches the pace window setting", function()
    Engine:RegisterSetting({ key = "pacePanel", label = "Pace window", default = false })
    AetherGuide_Binding("pace")
    eq(Engine:GetSetting("pacePanel"), true, "on")
end)

H.done()
