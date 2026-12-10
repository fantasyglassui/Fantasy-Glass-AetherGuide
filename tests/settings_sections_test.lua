-- The settings window keeps one size and shows one section at a time, with
-- rows from RegisterSetting placed by their `section`.
-- Run from the repo root: lua5.1 tests/settings_sections_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua" })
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
print("AetherGuide settings sections")

local dialog = _G.AetherGuideSettingsDialog

test("unknown or missing sections count as Other", function()
    assert(Engine:GetSettingSection({ key = "a", label = "A" }) == "other")
    assert(Engine:GetSettingSection({ key = "a", label = "A", section = "nonsense" }) == "other")
    assert(Engine:GetSettingSection({ key = "a", label = "A", section = "travel" }) == "travel")
end)

Engine:RegisterSetting({ key = "t_travel", label = "Test travel row", default = true, section = "travel" })
Engine:RegisterSetting({ key = "t_other", label = "Test other row", default = false })

test("each section shows only its own rows", function()
    Engine:ShowSettingsSection("travel")
    local section, labels = Engine:GetShownSettings()
    assert(section == "travel", section)
    assert(has(labels, "Smart travel:"), "built-in travel row")
    assert(has(labels, "Test travel row:"), "registered travel row")
    assert(not has(labels, "Test other row:"), "other row on travel page")
    Engine:ShowSettingsSection("other")
    section, labels = Engine:GetShownSettings()
    assert(section == "other" and has(labels, "Test other row:") and #labels == 1, table.concat(labels, ","))
end)

test("the Look section shows the theme, not rows", function()
    Engine:ShowSettingsSection("look")
    local _, labels = Engine:GetShownSettings()
    assert(#labels == 0, table.concat(labels, ","))
    assert(_G.AetherGuideOpacitySlider:IsShown(), "opacity slider")
    Engine:ShowSettingsSection("quests")
    assert(not _G.AetherGuideOpacitySlider:IsShown(), "slider hidden on other pages")
end)

test("the window keeps its size however many settings there are", function()
    local h = dialog:GetHeight()
    for i = 1, 30 do
        Engine:RegisterSetting({ key = "t_many" .. i, label = "Many " .. i, default = true, section = "party" })
    end
    Engine:ShowSettingsSection("party")
    assert(dialog:GetHeight() == h, "height changed")
    local _, labels = Engine:GetShownSettings()
    assert(#labels < 30 and #labels > 5, "rows shown: " .. #labels)
    assert(has(labels, "Many 1:"), "first row")
    -- The mouse wheel scrolls to the rest.
    for _ = 1, 40 do dialog.scripts.OnMouseWheel(dialog, -1) end
    _, labels = Engine:GetShownSettings()
    assert(has(labels, "Many 30:") and not has(labels, "Many 1:"), "scrolled")
end)

test("clicking a row's button switches the setting", function()
    Engine:ShowSettingsSection("travel")
    local before = Engine:GetSetting("t_travel")
    -- Find the row's button: the shown registered row on this page.
    for _, child in ipairs(dialog.children) do
        if child.kind == "Button" and child.shown and child.scripts.OnClick and child.points[1]
            and child.points[1][1] == "TOPRIGHT" and child.points[1][3] == -40 + 3 - 4 - 26 then
            child.scripts.OnClick(child)
        end
    end
    assert(Engine:GetSetting("t_travel") ~= before, "toggled")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
