-- Settings search and explanations (SettingsSearch.lua), and settings with
-- choices (Registry.lua) in the settings window.
-- Run from the repo root: lua5.1 tests/settings_search_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua",
    "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua", "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua",
    "UIWidgets.lua", "UI.lua", "SettingsSearch.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function has(list, text)
    for _, v in ipairs(list) do if v == text then return true end end
    return false
end
print("AetherGuide settings search")

local S = Engine.SettingsSearch
local box = _G.AetherGuideSettingsSearch

Engine:RegisterSetting({ key = "t_party_bell", section = "party", label = "Ring a bell", default = false,
    tooltip = "Rings when a party member needs the same quest." })
Engine:RegisterSetting({ key = "t_map_bell", section = "map", label = "Map chimes", default = true,
    tooltip = "A bell sound when you reach a pin." })

test("words: every word must be found, any case", function()
    assert(S.Matches("Ring a bell when ready", S.Words("BELL ring")))
    assert(not S.Matches("Ring a bell", S.Words("bell map")))
end)

test("the box sits in the settings window", function()
    assert(box and box.parent == _G.AetherGuideSettingsDialog, "box in the window")
end)

test("typing lists matching settings from every section", function()
    Engine:ShowSettingsSection("look")
    box:SetText("bell"); box.scripts.OnTextChanged(box)
    local _, labels = Engine:GetShownSettings()
    assert(has(labels, "Ring a bell:"), "party row: " .. table.concat(labels, ","))
    assert(has(labels, "Map chimes:"), "found by its explanation")
    assert(not has(labels, "Smart travel:"), "no unrelated rows")
    assert(not _G.AetherGuideOpacitySlider:IsShown(), "Look page hidden while searching")
end)

test("built-in rows are found by their explanation", function()
    box:SetText("moved by accident"); box.scripts.OnTextChanged(box)
    local _, labels = Engine:GetShownSettings()
    assert(has(labels, "Lock tracker position:"), table.concat(labels, ","))
end)

test("a section's name finds its rows", function()
    box:SetText("travel"); box.scripts.OnTextChanged(box)
    local _, labels = Engine:GetShownSettings()
    assert(has(labels, "Smart travel:"), table.concat(labels, ","))
end)

test("nothing found says so and what to do", function()
    box:SetText("zzzz"); box.scripts.OnTextChanged(box)
    local _, labels = Engine:GetShownSettings()
    assert(#labels == 0, "no rows")
    assert(S.Explain("zzzz"):find("Try a shorter word", 1, true), "explains")
end)

test("clearing the search goes back to sections; picking a section clears it", function()
    box:SetText(""); box.scripts.OnTextChanged(box)
    assert(not S:Active())
    Engine:ShowSettingsSection("party")
    local _, labels = Engine:GetShownSettings()
    assert(has(labels, "Ring a bell:") and not has(labels, "Map chimes:"), "one section again")
    S.query = "bell"
    S:Clear()
    assert(S.query == "" and box:GetText() == "", "cleared")
end)

test("every built-in row explains itself in one line", function()
    for _, row in ipairs(Engine.settingsBuiltinRows) do
        assert(type(row.tip) == "string" and #row.tip <= 120, "built-in row without a short explanation")
        assert(row.btn.scripts.OnEnter, "no tooltip on " .. tostring(row.label:GetText()))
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
    Engine:ShowSettingsSection("other")
    local _, labels = Engine:GetShownSettings()
    assert(has(labels, "Pick one:"), "listed")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
