-- Arrow hints: the step after this one, floor words, the danger tint and
-- time instead of yards.
-- Run from the repo root: lua5.1 tests/arrow_hints_test.lua
local H = dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua", "RouteAhead.lua", "ArrowHints.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide arrow hints")
local AH, AW = Engine.ArrowHints, Engine.ArrowWindow
local clock = 100
GetTime = function() clock = clock + 1; return clock end

local function near(a, b) return math.abs(a - b) < 1e-6 end

test("the small arrow sits on the rim at its heading", function()
    local x, y = AH.RimOffset(0, 10)
    assert(near(x, 0) and near(y, 10), "ahead: top")
    x, y = AH.RimOffset(math.pi / 2, 10)
    assert(near(x, -10) and near(y, 0), "a quarter turn left: left")
end)

test("seconds read as ~40 s or ~3 min", function()
    assert(AH.FormatSeconds(41) == "~40 s", AH.FormatSeconds(41))
    assert(AH.FormatSeconds(1) == "~5 s", "at least 5 s")
    assert(AH.FormatSeconds(170) == "~3 min", AH.FormatSeconds(170))
    assert(AH.FormatSeconds(nil) == nil)
end)

test("floor words", function()
    assert(AH.FloorWord("up", 1) == "1 floor up")
    assert(AH.FloorWord("down", 2) == "2 floors down")
    assert(AH.FloorWord("inside", "Fargodeep Mine") == "Go inside")
    assert(AH.FloorWord("outside") == "Go outside")
    assert(AH.FloorWord(nil) == nil)
end)

test("time uses the speed you move at, mounts and swimming included", function()
    local cur, run, swim, swimming = 0, 7, 4.72, false
    GetUnitSpeed = function() return cur, run, 7, swim end
    IsSwimming = function() return swimming end
    assert(AH:TimeText(70) == nil, "off by default")
    Engine:SetSetting("arrowTime", true)
    assert(AH:TimeText(70) == "~10 s", "standing: run speed")
    cur = 14
    assert(AH:TimeText(140) == "~10 s", "moving: the speed you move at (a mount)")
    cur, run = 0, 14
    assert(AH:TimeText(840) == "~1 min", "standing on a mount: the mount's speed")
    swimming = true
    assert(AH:TimeText(47.2) == "~10 s", "swimming")
    GetUnitSpeed, IsSwimming = nil, nil
    assert(AH:TimeText(70) == "~10 s", "no speed from the game: on foot")
    Engine:SetSetting("arrowTime", false)
end)

test("the arrow's distance shows the time when it's on", function()
    local g = { id = "eta_test", title = "Eta", category = "Complete Campaign (12-60)",
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 50, y = 57, note = "Go" } } }
    assert(Engine:RegisterGuide(g))
    Engine:SelectGuide(g.id, 1)
    Engine:SetSetting("arrowTime", true)
    Engine:RunNavigationTasks(1)
    assert((AW.dist:GetText() or ""):find("^~%d+ s$"), tostring(AW.dist:GetText()))
    Engine:SetSetting("arrowTime", false)
    Engine:RunNavigationTasks(1)
    assert((AW.dist:GetText() or ""):find("yds"), tostring(AW.dist:GetText()))
end)

local g = { id = "ahead_test", title = "Ahead", category = "Complete Campaign (12-60)",
    steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 50, y = 60, note = "A" },
              { action = "ACCEPT", questId = 2, zoneMapId = 1429, x = 50, y = 60.5, note = "Same spot" },
              { action = "TURNIN", questId = 1, zoneMapId = 1429, x = 60, y = 60, note = "B" } } }
assert(Engine:RegisterGuide(g))

test("lookahead: off by default, points at the step after, not at the same spot", function()
    Engine:SelectGuide(g.id, 2)
    AH:Update(true)
    assert(not AH.ahead.shown, "off by default")
    Engine:SetSetting("arrowLookahead", true)
    local a = AH:LookaheadAngle()
    assert(a, "an angle to step 3")
    assert(AH.ahead.shown and AH.ahead.rotation == a, "drawn and turned")
    Engine:SelectGuide(g.id, 1)
    assert(AH:LookaheadAngle() == nil, "step 2 is where step 1 is")
    assert(not AH.ahead.shown, "hidden")
    Engine:SetSetting("arrowLookahead", false)
end)

test("danger turns the arrow red, and back", function()
    local color
    AW.arrow.SetVertexColor = function(_, r, g, b) color = { r, g, b } end
    Engine.Danger = { threats = { { name = "Ogre" } }, NearStep = function() return false end }
    assert(AH:InDanger(), "a threat near the step")
    AH:Update(true)
    assert(AH.danger and color[1] == AH.DANGER_RGB[1] and color[2] == AH.DANGER_RGB[2], "red")
    Engine.Danger.threats = {}
    assert(not AH:InDanger(), "nothing near")
    AH:Update(true)
    local nav = Engine.Palette.rgb.navigation
    assert(not AH.danger and color[1] == nav[1] and color[3] == nav[3], "back to the theme's colour")
    Engine.GetStepWarning = function() return "Patrol" end
    Engine.Danger.NearStep = function() return true end
    assert(AH:InDanger(), "the route warns and you're close")
    Engine:SetSetting("arrowDanger", false)
    assert(not AH:InDanger(), "setting off")
    Engine:SetSetting("arrowDanger", true)
    Engine.Danger, Engine.GetStepWarning = nil, nil
end)

test("floor word above the arrow", function()
    Engine.Floors = { StepWhere = function() return "up", 2 end }
    AH:Update(true)
    assert(AH.floorText.shown and AH.floorText:GetText() == "2 floors up", tostring(AH.floorText:GetText()))
    Engine:SetSetting("arrowFloors", false)
    assert(not AH.floorText.shown, "setting off")
    Engine:SetSetting("arrowFloors", true)
    Engine.Floors = nil
    AH:Update(true)
    assert(not AH.floorText.shown, "nothing known")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

test("a note that puts the step indoors says Go inside, until a floor is learned", function()
    assert(AH.NoteSaysInside({ note = "Kill Mor'Ladim inside the crypt." }) == true, "inside")
    assert(AH.NoteSaysInside({ note = "Collect ore in the Jasperlode Mine." }) == true, "a mine")
    assert(AH.NoteSaysInside({ note = "Wait outside the cave." }) == false, "outside says otherwise")
    assert(AH.NoteSaysInside({ note = "Kill wolves." }) == false, "nothing indoors")
    assert(AH.NoteSaysInside({}) == false, "no note")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
