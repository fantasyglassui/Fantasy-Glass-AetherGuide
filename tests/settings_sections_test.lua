-- 5.0: the settings live in the dashboard's Settings view; a section shows
-- one section's rows at a time, with rows from RegisterSetting placed by
-- their `section`. The old settings window is gone.
-- Run from the repo root: lua5.1 tests/settings_sections_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice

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
print("AetherGuide settings sections")

local D = Engine.Dashboard
local function View() return D.Parts().settings end
-- The shown row for a setting, scrolling down to it.
local function FindRow(key)
    local v = View()
    for _ = 1, 200 do
        for _, r in ipairs(v.rows) do if r:IsShown() and r.spec and r.spec.key == key then return r end end
        v.scripts.OnMouseWheel(v, -1)
    end
end

test("the old settings window is gone", function()
    assert(_G.AetherGuideSettingsDialog == nil, "AetherGuideSettingsDialog")
    assert(_G.AetherGuideOpacitySlider == nil, "its slider")
end)

test("unknown or missing sections count as Other", function()
    assert(Engine:GetSettingSection({ key = "a", label = "A" }) == "other")
    assert(Engine:GetSettingSection({ key = "a", label = "A", section = "nonsense" }) == "other")
    assert(Engine:GetSettingSection({ key = "a", label = "A", section = "travel" }) == "travel")
end)

Engine:RegisterSetting({ key = "t_travel", label = "Test travel row", default = true, section = "travel" })
Engine:RegisterSetting({ key = "t_other", label = "Test other row", default = false })

test("each section shows only its own rows, in the dashboard", function()
    Engine:ShowSettingsSection("travel")
    assert(D:IsShown() and D:View() == "settings", "the dashboard's settings")
    local section, labels = Engine:GetShownSettings(true)
    assert(section == "travel", tostring(section))
    assert(has(labels, "Smart travel"), "built-in travel row")
    assert(has(labels, "Test travel row"), "registered travel row")
    assert(not has(labels, "Test other row"), "other row on travel page")
    Engine:ShowSettingsSection("other")
    section, labels = Engine:GetShownSettings(true)
    assert(section == "other" and has(labels, "Test other row"), table.concat(labels, ","))
    assert(has(labels, "Step inspector and route audit"), "the inspector is in Other")
    assert(not has(labels, "Test travel row"), "travel row in Other")
end)

test("the Look section has the glass sliders, tint, layouts and Reset theme", function()
    Engine:ShowSettingsSection("look")
    local ids = {}
    for _, r in ipairs(View().rows) do if r:IsShown() and r.spec then ids[r.spec.id] = r end end
    assert(ids["look:opacity"] and ids["look:opacity"].slider:IsShown(), "opacity slider")
    assert(ids["look:scale"] and ids["look:scale"].slider:IsShown(), "scale slider")
    assert(ids["look:tint"] and ids["look:tint"].buttons[5]:IsShown(), "five tints")
    assert(ids["look:layouts"] and ids["look:layouts"].buttons[3]:IsShown(), "three layouts")
    assert(ids["look:reset"] and ids["look:reset"].action:IsShown(), "Reset theme")
    Engine:ShowSettingsSection("quests")
    for _, r in ipairs(View().rows) do assert(not r.slider:IsShown(), "slider hidden on other pages") end
end)

test("the view keeps its size however many settings there are", function()
    for i = 1, 30 do
        Engine:RegisterSetting({ key = "t_many" .. i, label = "Many " .. i, default = true, section = "party" })
    end
    Engine:ShowSettingsSection("party")
    local _, labels = Engine:GetShownSettings()
    assert(#labels < 30 and #labels > 5, "rows shown: " .. #labels)
    assert(labels[1] == Engine.DashboardSettings.Rows("party")[1].label, "from the first row")
    assert(View().more:GetText() ~= "", "says there's more")
    local v = View()
    for _ = 1, 200 do v.scripts.OnMouseWheel(v, -1) end
    _, labels = Engine:GetShownSettings()
    assert(has(labels, "Many 30") and not has(labels, "Many 1"), "scrolled: " .. table.concat(labels, ","))
end)

test("clicking a row's switch switches the setting", function()
    Engine:ShowSettingsSection("travel")
    local before = Engine:GetSetting("t_travel")
    local row = FindRow("t_travel")
    assert(row, "the row")
    row.switch.scripts.OnClick(row.switch)
    assert(Engine:GetSetting("t_travel") ~= before, "toggled")
    assert(row.switch.on == Engine:GetSetting("t_travel"), "shows it")
end)

test("a setting with choices shows its choice and moves to the next", function()
    local def = { key = "t_choice", section = "other", label = "Pick one", default = "a",
        choices = { { value = "a", label = "First" }, { value = "b", label = "Second" } } }
    Engine:RegisterSetting(def)
    Engine:ShowSettingsSection("other")
    local row = FindRow("t_choice")
    assert(row, "listed")
    assert(row.choice:IsShown() and row.choice.label:GetText() == "First", "shows the choice")
    row.choice.scripts.OnClick(row.choice)
    assert(Engine:GetSetting("t_choice") == "b", "next choice")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
