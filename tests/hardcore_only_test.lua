-- Settings that are on by themselves only for Hardcore characters, and
-- chat-line helpers that are off by default.
-- Run from the repo root: lua5.1 tests/hardcore_only_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreSafeWay.lua", "Sounds.lua", "FightWatch.lua", "BuddyCheck.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SW = Engine.SafeWay
print("AetherGuide Hardcore-only defaults")
local hc = false
SW.IsHardcore = function() return hc end

test("not Hardcore and never set: off", function()
    AetherGuideDB.lowHealthSound, AetherGuideDB.overpullWarning, AetherGuideDB.buddyCheck = nil, nil, nil
    hc = false
    for _, k in ipairs({ "lowHealthSound", "overpullWarning", "buddyCheck" }) do eq(Engine:HardcoreOnly(k), false, k) end
end)

test("Hardcore and never set: on", function()
    hc = true
    for _, k in ipairs({ "lowHealthSound", "overpullWarning", "buddyCheck" }) do eq(Engine:HardcoreOnly(k), true, k) end
end)

test("the player's own choice wins either way", function()
    hc = true; AetherGuideDB.buddyCheck = false
    eq(Engine:HardcoreOnly("buddyCheck"), false, "off on Hardcore")
    hc = false; AetherGuideDB.lowHealthSound = true
    eq(Engine:HardcoreOnly("lowHealthSound"), true, "on elsewhere")
end)

H.done()
