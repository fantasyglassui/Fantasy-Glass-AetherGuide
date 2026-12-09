-- Settings backup and sharing: the text format and what an import may set.
-- Run from the repo root: lua5.1 tests/settings_share_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "CharacterSettings.lua", "SettingsShare.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SS = Engine.SettingsShare
print("AetherGuide settings sharing")

test("values round-trip", function()
    for _, v in ipairs({ true, false, 12, 0.5, "plain", "semi;colon=equals\\slash" }) do
        eq(SS.DecodeValue(SS.EncodeValue(v)), v, tostring(v))
    end
    local c = SS.DecodeValue(SS.EncodeValue({ 0.66, 0.52, 0.17, 1 }))
    eq(#c, 4, "color"); eq(c[1], 0.66, "red")
end)

test("a text round-trips and keeps only known keys", function()
    local text = SS.Encode({ a = true, b = 3, evil = "x" }, { themeKey = "goldtrim", other = 1 })
    local s, l = SS.Decode(text, { a = true, b = true }, { themeKey = true })
    eq(s.a, true, "a"); eq(s.b, 3, "b"); eq(s.evil, nil, "unknown setting dropped")
    eq(l.themeKey, "goldtrim", "look"); eq(l.other, nil, "unknown look key dropped")
end)

test("junk isn't taken", function()
    eq((SS.Decode("hello", {}, {})), nil, "no prefix")
    eq((SS.Decode("AGS1:nope=b1", { a = true }, {})), nil, "nothing allowed")
end)

test("export and import through the add-on", function()
    Engine:RegisterSetting({ key = "shareTestA", section = "display", label = "A", default = false })
    Engine:SetSetting("shareTestA", true)
    AetherGuideDB.glass = { themeKey = "frost", bgAlpha = 0.7 }
    local text = SS:Export()
    assert(text:find("shareTestA=b1", 1, true), text)
    Engine:SetSetting("shareTestA", false)
    AetherGuideDB.glass = {}
    local ok, n = SS:Import(text)
    eq(ok, true, "imported"); assert(n >= 3, "count " .. tostring(n))
    eq(Engine:GetSetting("shareTestA"), true, "setting back")
    eq(AetherGuideDB.glass.themeKey, "frost", "look back")
end)

test("/ag settings still does own and shared", function()
    assert(pcall(Engine.slashCommands.settings.fn, ""), "plain")
    assert(pcall(Engine.slashCommands.settings.fn, "export"), "export prints when there's no window")
end)

H.done()
