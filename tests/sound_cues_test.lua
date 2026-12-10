-- Sound cues (SoundCues.lua). Run from the repo root: lua5.1 tests/sound_cues_test.lua
local H = dofile("tests/harness.lua")({ "SoundCues.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SC = Engine.SoundCues
print("Sound cue tests")

local played = {}
PlaySound = function(id) played[#played + 1] = id end
local oldPrint = print
local function Quiet(fn) print = function() end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

test("a sound for each kind of step", function()
    eq(SC.For({ action = "ACCEPT" }), SC.SOUNDS.accept, "accept")
    eq(SC.For({ action = "TURNIN" }), SC.SOUNDS.turnin, "turn in")
    eq(SC.For({ action = "COMPLETE" }), SC.SOUNDS.task, "do")
    eq(SC.For({ action = "FLY" }), SC.SOUNDS.travel, "fly")
    eq(SC.For({ action = "NOTE" }), nil, "no sound for others")
    local seen = {}
    for k, id in pairs(SC.SOUNDS) do assert(not seen[id], "each kind sounds different: " .. k); seen[id] = true end
end)

test("off at first: steps are silent", function()
    played = {}
    local g = H.newGuide({ H.at("ACCEPT", { questId = 1 }), H.at("TURNIN", { questId = 1 }) })
    Engine:SelectGuide(g.id)
    eq(#played, 0, "silent")
end)

test("on: each new step plays its kind", function()
    Engine:SetSetting("soundCues", true)
    played = {}
    Engine:FireEvent("STEP_CHANGED", nil, { action = "TURNIN" }, 2)
    eq(played[1], SC.SOUNDS.turnin, "turn in")
    Engine:FireEvent("STEP_CHANGED", nil, nil, 3)
    eq(#played, 1, "the end of a guide plays nothing extra")
end)

test("/ag cues plays all five", function()
    played = {}
    Quiet(function() Engine.slashCommands.cues.fn("") end)
    eq(#played, 5, "five")
    Engine:SetSetting("soundCues", false)
end)

H.done()
