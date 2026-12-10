-- Error report (ErrorCatch.lua): AetherGuide's own Lua errors go into the
-- /ag report store; every error still reaches the handler that was there.
-- Run from the repo root: lua5.1 tests/error_catch_test.lua
local H = dofile("tests/harness.lua")({ "Icons.lua", "StepReport.lua" })
-- The game's error handler, set up before ErrorCatch.lua loads.
local handled = {}
local current = function(msg) handled[#handled + 1] = msg; return "previous answer" end
function geterrorhandler() return current end
function seterrorhandler(fn) current = fn end
assert(loadfile("ErrorCatch.lua"))("AetherGuide", {})
local test, eq, Engine = H.test, H.eq, H.Engine
local EC, SR = Engine.ErrorCatch, Engine.StepReport
print("Error report tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

test("which errors are ours", function()
    eq(EC.IsOurs("Interface/AddOns/AetherGuide/UI.lua:12: attempt to index a nil value"), true, "engine")
    eq(EC.IsOurs("Interface\\AddOns\\AetherGuide_Campaign\\Guide.lua:3: oops"), true, "a pack, backslashes")
    eq(EC.IsOurs('[string "@Interface/AddOns/AetherGuide/Core.lua"]:40: bad'), true, "string chunk")
    eq(EC.IsOurs("AetherGuide (STEP_CHANGED): boom"), true, "our guarded error")
    eq(EC.IsOurs("Interface/AddOns/Questie/Questie.lua:5: nope"), false, "another add-on")
    eq(EC.IsOurs("Interface/AddOns/AetherGuideFan/x.lua:5: nope"), true, "a folder starting AetherGuide counts")
    eq(EC.IsOurs("Interface/AddOns/Other/x.lua:5: bad arg from Interface/AddOns/AetherGuide/UI.lua:3:"), false, "only where it happened")
    eq(EC.IsOurs("AetherGuide_NPC/Data.lua:3: bad"), true, "a data module")
    eq(EC.IsOurs("Questie/Data.lua:3: bad"), false, "not ours")
    eq(EC.IsOurs(nil), false, "nothing")
end)

test("installed in front, keeping the previous handler", function()
    eq(EC.installed, true, "installed when loaded")
    eq(EC:Install(), false, "only once")
    AetherGuideDB.reports = nil
    handled = {}
    local answer
    Quiet(function() answer = geterrorhandler()("Interface/AddOns/Questie/Questie.lua:5: nope") end)
    eq(#handled, 1, "other add-on's error passed on"); eq(answer, "previous answer", "its answer passed back")
    eq(#EC:List(), 0, "and not saved")
    Quiet(function() answer = geterrorhandler()("Interface/AddOns/AetherGuide/UI.lua:12: attempt to call nil") end)
    eq(#handled, 2, "our error passed on too"); eq(answer, "previous answer", "answer")
    eq(#EC:List(), 1, "and saved")
    eq(EC:List()[1].text, "AetherGuide/UI.lua:12: attempt to call nil", "short text")
    assert(said[1] and said[1]:find("/ag report errors", 1, true), "told once")
    Quiet(function() geterrorhandler()("Interface/AddOns/AetherGuide/UI.lua:12: attempt to call nil") end)
    eq(#EC:List(), 1, "same error counts up"); eq(EC:List()[1].count, 2, "count")
    eq(#said, 0, "not told again")
end)

test("a failure inside ours never stops the previous handler", function()
    handled = {}
    local saved = EC.Save
    EC.Save = function() error("broken") end
    Quiet(function() geterrorhandler()("Interface/AddOns/AetherGuide/UI.lua:1: x") end)
    EC.Save = saved
    eq(#handled, 1, "still passed on")
end)

test("setting off: nothing saved", function()
    AetherGuideDB.reports = nil
    Engine:SetSetting("errorCatch", false)
    Quiet(function() geterrorhandler()("Interface/AddOns/AetherGuide/UI.lua:1: x") end)
    eq(#EC:List(), 0, "off")
    Engine:SetSetting("errorCatch", true)
end)

test("kept with step reports, capped, shown and cleared on their own", function()
    AetherGuideDB.reports = { { reason = "place", guide = "g", step = 1 } }
    for i = 1, EC.MAX + 5 do EC:Save("Interface/AddOns/AetherGuide/A.lua:" .. i .. ": e" .. i) end
    eq(#EC:List(), EC.MAX, "newest kept")
    eq(SR.List()[1].reason, "place", "step report kept")
    local line = SR.Line(EC:List()[1], 3)
    assert(line:find("[error]", 1, true) and line:find("A.lua", 1, true), line)
    local text = EC:CopyText()
    assert(text:find("AetherGuide errors (" .. EC.MAX .. ")", 1, true), text)
    local copied
    Engine.OpenCopyText = function(title, t) copied = t end
    Quiet(function() SR:Slash("") end)
    assert(said[1]:find("1 step reports", 1, true), said[1])
    assert(said[2] and said[2]:find(EC.MAX .. " AetherGuide errors", 1, true), "errors counted apart")
    Quiet(function() SR:Slash("errors") end)
    assert(copied and copied:find("[error]", 1, true), "copy window")
    Quiet(function() SR:Slash("errors clear") end)
    eq(#EC:List(), 0, "errors gone"); eq(#SR.List(), 1, "step report stays")
end)

H.done()
