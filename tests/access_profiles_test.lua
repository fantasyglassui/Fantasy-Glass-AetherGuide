-- 8.2 phase 14 (8140): accessibility profiles (AccessProfiles.lua).
-- Run from the repo root: lua5.1 tests/access_profiles_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local APF = E.AccessProfiles
print("AetherGuide accessibility profiles")
AetherGuideDB.glass = { scale = 1 }
local synced
E.SyncExternalGlassTheme = function(_, opts) synced = opts; AetherGuideDB.glass.scale = opts.scale end

test("only values a setting can take are kept", function()
    local defs = { accessTextScale = E:GetSettingDef("accessTextScale"), trackerNoteLines = E:GetSettingDef("trackerNoteLines"),
        accessHighContrast = E:GetSettingDef("accessHighContrast") }
    local clean, n = APF.Clean({ accessTextScale = 1.4, trackerNoteLines = "lots", accessHighContrast = "yes", uiScale = 3,
        somethingElse = true, accessTextScale2 = 1 }, defs)
    eq(n, 1); eq(clean.accessTextScale, 1.4)
    eq(APF.ValueOK("uiScale", 1.1), true)
    eq(APF.ValueOK("uiScale", 2), false, "too big")
    eq(APF.ValueOK("accessTextScale", 3, defs.accessTextScale), false, "past the setting's end")
end)

test("built-in profiles switch everything, and back puts it back", function()
    H.capture()
    E.slashCommands.see.fn("profile low vision")
    local s = H.said()
    eq(s:find("Now using: Low vision", 1, true) ~= nil, true, s)
    eq(E:GetSetting("accessTextScale"), 1.4)
    eq(E:GetSetting("accessHighContrast"), true)
    eq(E:GetSetting("trackerNoteLines"), "two")
    eq(synced and synced.scale, 1.15, "the windows' size too")
    E.slashCommands.see.fn("profile calm")
    eq(E:GetSetting("minimalMode"), true)
    eq(E:GetSetting("stepReadingLevel"), "expert")
    eq(E:GetSetting("accessTextScale"), 1.4, "Calm leaves text size alone")
    E.slashCommands.see.fn("profile back")
    eq(E:GetSetting("minimalMode"), false, "back to before Calm")
    E.slashCommands.see.fn("profile back")
    eq(H.said():find("nothing to put back", 1, true) ~= nil, true)
    E.slashCommands.see.fn("profile standard")
    eq(E:GetSetting("accessTextScale"), 1)
    eq(E:GetSetting("accessHighContrast"), false)
    E.slashCommands.see.fn("profile nosuch")
    eq(H.said():find("No profile with that name", 1, true) ~= nil, true)
    H.release()
end)

test("your own: save how it looks now, use it, forget it", function()
    AetherGuideDB.accessProfiles = nil
    E:SetSetting("accessTextScale", 1.25)
    E:SetSetting("trackerUpcoming", 5)
    H.capture()
    E.slashCommands.see.fn("save Evening")
    eq(H.said():find("Saved as profile Evening", 1, true) ~= nil, true)
    local _, why = APF:Save("Standard"); eq(why, "builtin", "not a built-in name")
    E:SetSetting("accessTextScale", 1)
    E.slashCommands.see.fn("profile evening")
    eq(E:GetSetting("accessTextScale"), 1.25)
    eq(E:GetSetting("trackerUpcoming"), 5)
    E.slashCommands.see.fn("forget Evening")
    eq(APF:Find("Evening"), nil)
    H.release()
    for i = 1, APF.MAX do assert(APF:Save("P" .. i)) end
    _, why = APF:Save("One more"); eq(why, "full")
    AetherGuideDB.accessProfiles.list[1] = { name = "broken" }
    eq(#APF:Data().list, APF.MAX - 1, "a damaged one is dropped")
end)

test("the page lists them, and /ag see still works as before", function()
    local rows = H.page("seeprofiles")
    eq(H.rowWith(rows, "Low vision") ~= nil, true)
    eq(H.rowWith(rows, "Colour-blind") ~= nil, true)
    H.capture()
    E.slashCommands.see.fn("contrast")
    local s = H.said()
    H.release()
    eq(s:find("easier to see", 1, true) ~= nil, true, "the old summary")
    eq(s:find("/ag see profiles", 1, true), nil, "only with nothing after /ag see")
    eq(APF.Describe(APF.BUILTIN[2].values):find("text 140%", 1, true) ~= nil, true)
end)

H.done()
