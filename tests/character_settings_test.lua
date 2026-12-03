-- Same settings on every character, or kept apart (CharacterSettings.lua).
-- Run from the repo root: lua5.1 tests/character_settings_test.lua
local H = dofile("tests/harness.lua")({ "CharacterSettings.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CS = Engine.CharacterSettings
print("Character settings tests")

Engine:RegisterSetting({ key = "testLines", label = "Test lines", default = true })

local function login()
    -- What Core does once the saved variables are in place.
    CS:Apply()
end
local function logout()
    CS:Store()
end

test("shared by default: nothing swaps", function()
    AetherGuideDB.testLines = true
    AetherGuideDB.compact = false
    AetherGuideCharDB.ownSettingsOn = nil
    login()
    AetherGuideDB.compact = true
    logout()
    eq(AetherGuideDB.compact, true, "a change goes to the shared settings")
    eq(AetherGuideCharDB.ownSettings, nil, "nothing kept for the character")
    AetherGuideDB.compact = false
end)

test("own settings start as a copy, and changes stay on the character", function()
    AetherGuideDB.testLines = true
    AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 40, -180 }
    eq(CS:MakeOwn(), true, "switched")
    eq(CS:MakeOwn(), false, "already own")
    Engine:SetSetting("testLines", false)
    AetherGuideDB.point = { "CENTER", "UIParent", "CENTER", 0, 0 }
    logout()
    eq(AetherGuideDB.testLines, true, "the account's setting is back for other characters")
    eq(AetherGuideDB.point[1], "TOPLEFT", "and the account's tracker position")
    eq(AetherGuideCharDB.ownSettings.testLines, false, "the character keeps its own")
    eq(AetherGuideCharDB.ownSettings.point[1], "CENTER", "and its own position")
end)

test("next login swaps the character's settings in", function()
    login()
    eq(Engine:GetSetting("testLines"), false, "its own setting")
    eq(AetherGuideDB.point[1], "CENTER", "its own position")
    logout()
    eq(AetherGuideDB.testLines, true, "account's again after logout")
end)

test("another character on the account sees the shared settings", function()
    local mine = AetherGuideCharDB
    AetherGuideCharDB = {}
    login()
    eq(Engine:GetSetting("testLines"), true, "shared value")
    logout()
    AetherGuideCharDB = mine
end)

test("account records never swap", function()
    AetherGuideDB.importedGuides = { shared = true }
    login()
    AetherGuideDB.importedGuides.mine = true
    logout()
    eq(AetherGuideDB.importedGuides.mine, true, "an imported guide stays on the account")
    eq(AetherGuideCharDB.ownSettings.importedGuides, nil, "not copied to the character")
end)

test("a setting added later keeps the account's value", function()
    Engine:RegisterSetting({ key = "testNewer", label = "Newer", default = 7 })
    AetherGuideDB.testNewer = 7
    login()
    eq(AetherGuideDB.testNewer, 7, "account's value, since the character never saved one")
    logout()
end)

test("going back to shared gives the account's values and keeps the character's copy", function()
    login()
    eq(CS:MakeShared(), true, "switched")
    eq(CS:MakeShared(), false, "already shared")
    eq(AetherGuideDB.testLines, true, "shared value in place")
    eq(AetherGuideCharDB.ownSettings.testLines, false, "own copy kept for later")
    login()
    eq(Engine:GetSetting("testLines"), true, "shared from now on")
    logout()
end)

test("/ag settings words", function()
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = s end
    Engine.slashCommands.settings.fn("")
    Engine.slashCommands.settings.fn("own")
    Engine.slashCommands.settings.fn("shared")
    print = realPrint
    eq(#out, 3, "three replies")
    eq(out[2]:find("own settings", 1, true) ~= nil, true, out[2])
    eq(out[3]:find("/reload", 1, true) ~= nil, true, out[3])
end)

H.done()
