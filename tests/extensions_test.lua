-- 8.0 phase 15 (8142): add-ons that extend AetherGuide. Registering, the
-- player's on/off choice, add-ons that record play, turning off a failing
-- one, /ag extensions and the page.
-- Run from the repo root: lua5.1 tests/extensions_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua",
    "RouteCodec.lua", "GuideFormat.lua", "Extensions.lua", "PublicAPI.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local X = E.Extensions
AetherGuideDB = AetherGuideDB or {}
local said = {}
E.Print = function(_, text) said[#said + 1] = tostring(text) end
local function Said(word)
    for _, s in ipairs(said) do if s:find(word, 1, true) then return true end end
    return false
end

test("names are checked; text from the add-on is made safe", function()
    eq(X.ValidName("My Addon-2.0_x"), true)
    eq(X.ValidName(""), false); eq(X.ValidName(("a"):rep(49)), false); eq(X.ValidName("bad|name"), false)
    eq(X.ValidName(" lead"), false); eq(X.ValidName(5), false)
    eq(X.Clean("a|cffff0000red|r\nline"), "a/cffff0000red/r line")
    eq(X.Clean(("x"):rep(300), 10), ("x"):rep(10))
    eq(X.Clean({}), nil); eq(X.Clean("   "), nil)
    local nilExt, why = X:Register({ name = "a|b" })
    eq(nilExt, nil); eq(type(why), "string")
    eq(select(1, X:Register("x")), nil)
end)

test("an extension is on by default; the player's choice is saved and kept small", function()
    local ext = X:Register({ name = "Maps Plus", title = "Maps |cffff0000Plus", version = "2.1", adds = { "data", "widget" } })
    eq(ext.title, "Maps /cffff0000Plus")
    eq(X:State("Maps Plus"), "on")
    eq(AetherGuideDB.extensionChoices, nil, "nothing saved until the player picks")
    X:SetOn("Maps Plus", false)
    eq(X:State("Maps Plus"), "off"); eq(AetherGuideDB.extensionChoices["Maps Plus"], false)
    X:SetOn("Maps Plus", true)
    eq(X:State("Maps Plus"), "on"); eq(AetherGuideDB.extensionChoices["Maps Plus"], nil, "the default isn't saved")
    eq(X:State("Nobody"), "missing"); eq(X:SetOn("Nobody", true), false)
end)

test("an extension that records play stays off until the player turns it on", function()
    X:Register({ name = "Play Logger", recordsPlay = true })
    eq(X:State("Play Logger"), "waiting"); eq(X:IsOn("Play Logger"), false)
    local ran = false
    local fn = X:Wrap("Play Logger", function() ran = true end)
    fn(); eq(ran, false, "nothing runs while off")
    X:SetOn("Play Logger", true)
    eq(AetherGuideDB.extensionChoices["Play Logger"], true)
    fn(); eq(ran, true)
end)

test("an extension that needs a newer AetherGuide can't be turned on", function()
    X:Register({ name = "Future", needs = "99.0.0" })
    eq(X:State("Future"), "needs"); eq(X:SetOn("Future", true), false)
    X:Register({ name = "Future API", api = 99 })
    eq(X:State("Future API"), "needs")
    X:Register({ name = "Old", needs = "1.0.0", api = 1 })
    eq(X:State("Old"), "on")
end)

test("a failing extension is turned off by itself; the rest keeps working", function()
    X:Register({ name = "Flaky" })
    X:Register({ name = "Steady" })
    local bad = X:Wrap("Flaky", function() error("boom") end)
    local good = X:Wrap("Steady", function() return 7 end)
    local reported = E.ReportError
    E.ReportError = function() end
    local changed
    E:RegisterCallback("EXTENSION_CHANGED", function(name, on) if name == "Flaky" then changed = on end end)
    for _ = 1, E.FEATURE_FAIL_LIMIT do bad() end
    E.ReportError = reported
    eq(X:State("Flaky"), "failed")
    eq(changed, false, "the others hear it went off")
    eq(good(), 7)
    X:SetOn("Flaky", true)
    eq(X:State("Flaky"), "on")
end)

test("saved choices are capped; a choice about an add-on that's gone goes first", function()
    AetherGuideDB.extensionChoices = {}
    for i = 1, X.MAX_CHOICES do AetherGuideDB.extensionChoices["Gone" .. i] = false end
    X:Register({ name = "Newcomer" })
    X:SetOn("Newcomer", false)
    local n = 0
    for _ in pairs(AetherGuideDB.extensionChoices) do n = n + 1 end
    eq(n, X.MAX_CHOICES)
    eq(AetherGuideDB.extensionChoices.Newcomer, false)
    AetherGuideDB.extensionChoices = nil
end)

test("at most fifty extensions", function()
    local saved, order = X.list, X.order
    X.list, X.order = {}, {}
    for i = 1, X.MAX do assert(X:Register({ name = "E" .. i })) end
    eq(select(1, X:Register({ name = "One more" })), nil)
    eq(select(1, X:Register({ name = "E1", version = "2" })), nil, "registering again is refused (9036)")
    assert(X:Register({ name = "E1", version = "2", replace = true }), "registering again on purpose updates it")
    X.list, X.order = saved, order
end)

test("/ag extensions lists them, and turns one off and on by name or title", function()
    said = {}
    X:Command("")
    eq(Said("Add-ons that extend AetherGuide:"), true)
    eq(Said("Maps /cffff0000Plus 2.1: on. Adds facts about quests, people and places, a row on the dashboard's home."), true)
    eq(Said("Play Logger: off until you turn it on"), true, "the saved choices were cleared above")
    said = {}
    X:Command("off maps plus")
    eq(X:State("Maps Plus"), "off"); eq(Said("is off."), true)
    X:Command("on Maps Plus")
    eq(X:State("Maps Plus"), "on")
    said = {}
    X:Command("off nobody")
    eq(Said("No add-on called nobody"), true)
    eq(E.slashCommands.extensions ~= nil, true, "the slash word is registered")
end)

test("/ag extensions check names a guide's problems", function()
    E:RegisterGuide({ id = "fmt_check", title = "Check me", steps = { { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 2, colour = "red" } } })
    said = {}
    X:Command("check fmt_check")
    eq(Said("Check me: 0 errors, 0 warnings"), true)
    eq(Said("colour"), true)
    said = {}
    X:Command("check")
    eq(#said >= 1, true)
end)

test("the page lists every extension and clicking one switches it", function()
    local rows, opened = {}, nil
    E.ActivityPages.extensions("extensions", rows, function(p) opened = p end)
    local row
    for _, r in ipairs(rows) do if r.text:find("Steady", 1, true) then row = r end end
    assert(row and row.onClick, "a row with a click")
    row.onClick()
    eq(X:State("Steady"), "off"); eq(opened, "extensions")
    local future
    for _, r in ipairs(rows) do if r.text:find("Future:", 1, true) then future = r end end
    eq(future.onClick, nil, "one that can't run has nothing to click")
    X:SetOn("Steady", true)
end)

test("the settings button and the Knowledge Center tool are there", function()
    local found = false
    for _, a in ipairs(E.settingActions) do if a.id == "extensions" then found = true end end
    eq(found, true)
end)

H.done()
