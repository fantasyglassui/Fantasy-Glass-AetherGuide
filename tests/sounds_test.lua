-- Sound options.
-- Run from the repo root: lua5.1 tests/sounds_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Sounds.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SO = Engine.Sounds
print("AetherGuide sounds")

test("defaults, choices and off", function()
    eq(SO.For("step", {}), 8959, "default chime")
    eq(SO.For("step", { step = "bell" }), SO.CHOICES.bell, "bell")
    eq(SO.For("step", { step = "off" }), nil, "off")
    eq(SO.For("nope", {}), nil, "unknown event")
end)

test("the engine's chime plays the player's choice", function()
    local played
    PlaySound = function(id) played = id end
    AetherGuideDB.soundEnabled = true
    Engine.slashCommands.sound.fn("step ding")
    played = nil
    Engine.PlayStepChime(8959)
    eq(played, SO.CHOICES.ding, "ding")
    Engine.slashCommands.sound.fn("guide off")
    played = nil
    Engine.PlayStepChime(888)
    eq(played, nil, "guide sound off")
end)

H.done()
