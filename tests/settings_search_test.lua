-- Settings search and explanations (SettingsSearch.lua, DashboardSettings.lua)
-- and settings with choices (Registry.lua). 5.0: the settings live in the
-- dashboard; the search finds rows from every section there.
-- Run from the repo root: lua5.1 tests/settings_search_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua",
    "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua", "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua",
    "UIWidgets.lua", "UI.lua", "SettingsSearch.lua", "DashboardSettings.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function has(rows, text)
    for _, r in ipairs(rows) do if r.label == text then return true end end
    return false
end
print("AetherGuide settings search")

local S = Engine.SettingsSearch
local DS = Engine.DashboardSettings

Engine:RegisterSetting({ key = "t_party_bell", section = "party", label = "Ring a bell", default = false,
    tooltip = "Rings when a party member needs the same quest." })
Engine:RegisterSetting({ key = "t_map_bell", section = "map", label = "Map chimes", default = true,
    tooltip = "A bell sound when you reach a pin." })

test("words: every word must be found, any case", function()
    assert(S.Matches("Ring a bell when ready", S.Words("BELL ring")))
    assert(not S.Matches("Ring a bell", S.Words("bell map")))
end)

test("a search lists matching settings from every section", function()
    local rows = S:Find("bell")
    assert(has(rows, "Ring a bell"), "party row")
    assert(has(rows, "Map chimes"), "found by its explanation")
    assert(not has(rows, "Smart travel"), "no unrelated rows")
end)

test("built-in rows are found by their explanation", function()
    assert(has(DS.Search("moved by accident"), "Lock tracker position"))
end)

test("a section's name finds its rows", function()
    assert(has(DS.Search("travel"), "Smart travel"))
end)

test("the Look rows answer to look words", function()
    local rows = DS.Search("opacity")
    local found = false
    for _, r in ipairs(rows) do if r.id == "look:opacity" then found = true end end
    assert(found, "opacity slider row")
end)

test("nothing found says so and what to do", function()
    assert(#DS.Search("zzzz") == 0, "no rows")
    assert(S.Explain("zzzz"):find("Try a shorter word", 1, true), "explains")
    assert(#DS.Search("   ") == 0, "an empty search lists nothing")
end)

test("every built-in row explains itself in one line", function()
    for _, row in ipairs(DS.BuiltinRows()) do
        assert(type(row.tip) == "string" and #row.tip <= 120, "built-in row without a short explanation")
        assert(S.Tip(row), "Tip")
    end
end)

test("a setting with choices cycles through them and shows the choice", function()
    local def = { key = "t_choice", section = "other", label = "Pick one", default = "a",
        choices = { { value = "a", label = "First" }, { value = "b", label = "Second" } } }
    Engine:RegisterSetting(def)
    assert(Engine:SettingChoiceLabel(def) == "First")
    assert(Engine:NextSettingChoice(def) == "b")
    Engine:SetSetting("t_choice", "b")
    assert(Engine:NextSettingChoice(def) == "a", "wraps round")
    Engine:SetSetting("t_choice", "gone")
    assert(Engine:SettingChoiceLabel(def) == "First", "unknown value shows the first choice")
    local row
    for _, r in ipairs(DS.Rows("other")) do if r.key == "t_choice" then row = r end end
    assert(row and row.kind == "choice" and row.text() == "First", "listed as a choice")
    row.click()
    assert(Engine:GetSetting("t_choice") == "b", "its row moves it on")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
