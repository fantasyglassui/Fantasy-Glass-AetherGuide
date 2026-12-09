-- Hide in cut scenes (Cutscenes.lua). Run from the repo root: lua5.1 tests/cutscenes_test.lua
local H = dofile("tests/harness.lua")({ "Cutscenes.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Cut = Engine.Cutscenes
print("Cut scene tests")

local function Frame(shown, protected)
    local f = { shown = shown, protected = protected }
    function f:IsShown() return self.shown end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsProtected() return self.protected end
    return f
end
local tracker, arrow, settings, item = Frame(true), Frame(true), Frame(false), Frame(true, true)
AetherGuideTrackerFrame, AetherGuideArrowFrame, AetherGuideSettingsDialog, AetherGuideArrowItemButton = tracker, arrow, settings, item
local combat = false
function InCombatLockdown() return combat end

test("on by default", function() eq(Engine:GetSetting("hideInCutscenes"), true, "default") end)

test("a cut scene hides what's shown, and brings back only that", function()
    fire("CINEMATIC_START")
    eq(tracker.shown, false, "tracker hidden"); eq(arrow.shown, false, "arrow hidden"); eq(item.shown, false, "item button")
    eq(Engine:InCutscene(), true, "playing")
    fire("CINEMATIC_STOP")
    eq(tracker.shown, true, "tracker back"); eq(arrow.shown, true, "arrow back"); eq(item.shown, true, "item back")
    eq(settings.shown, false, "a closed window stays closed")
    eq(Engine:InCutscene(), false, "over")
end)

test("movies too, and a frame a feature registers", function()
    local extra = Frame(true)
    Engine:RegisterCutsceneFrame(extra)
    fire("PLAY_MOVIE", 1)
    eq(extra.shown, false, "hidden")
    fire("STOP_MOVIE")
    eq(extra.shown, true, "back")
end)

test("secure buttons are left alone in combat", function()
    combat = true
    fire("CINEMATIC_START")
    eq(item.shown, true, "can't hide a secure button in combat")
    eq(tracker.shown, false, "the rest hides")
    fire("CINEMATIC_STOP")
    combat = false
end)

test("turned off: nothing hides", function()
    Engine:SetSetting("hideInCutscenes", false)
    fire("CINEMATIC_START")
    eq(tracker.shown, true, "still shown")
    fire("CINEMATIC_STOP")
    Engine:SetSetting("hideInCutscenes", true)
end)

test("no chime during a cut scene", function()
    local played = 0
    PlaySound = function() played = played + 1 end
    AetherGuideDB.soundEnabled = true
    Engine:SelectGuide(H.newGuide({ H.at("TRAVEL"), H.at("TRAVEL") }).id)
    fire("CINEMATIC_START")
    played = 0
    Engine:NextStep()
    eq(played, 0, "quiet")
    Engine.PlayStepChime()
    eq(played, 0, "still quiet")
    fire("CINEMATIC_STOP")
    Engine.PlayStepChime()
    eq(played, 1, "chimes again afterwards")
end)

H.done()
