-- Loads every file the TOC lists, in TOC order, against stand-in game frames
-- (tests/uistub.lua), the way the game loads the add-on. Then it logs in,
-- opens the windows, runs every /ag command and builds every note line, and
-- checks that features don't clash: no duplicate setting keys, slash words,
-- note line ids or keybind names, and the step's warning is shown once.
-- Run from the repo root: lua5.1 tests/load_all_test.lua
local load = dofile("tests/harness.lua")          -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()

local Engine = UI.loadAddon(UI.tocFiles())
local errors = UI.errors

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: every file loaded together")

test("every TOC file loads without an error", function()
    assert(#errors == 0, table.concat(errors, "\n"))
end)

UI.login()

test("logging in raises no error", function()
    assert(#errors == 0, table.concat(errors, "\n"))
end)

test("no two settings share a key or a label", function()
    local keys, labels = {}, {}
    for _, def in ipairs(Engine.settingDefs) do
        assert(not keys[def.key], "setting key registered twice: " .. def.key)
        assert(not labels[def.label], "setting label used twice: " .. def.label)
        keys[def.key], labels[def.label] = true, true
    end
    for key in pairs(Engine.settingKeysRegisteredTwice or {}) do
        error("setting key registered by two features: " .. key)
    end
end)

test("every setting belongs to a known section", function()
    local known = {}
    for _, s in ipairs(Engine.SETTING_SECTIONS or {}) do known[s.id] = true end
    for _, def in ipairs(Engine.settingDefs) do
        assert(known[Engine:GetSettingSection(def)], "setting " .. def.key .. " has no section")
    end
end)

test("every setting, section and /ag help line is in the English base (Locales/enUS.lua)", function()
    local base = Engine.locales and Engine.locales.enUS
    assert(base, "English base not loaded")
    for _, def in ipairs(Engine.settingDefs) do
        assert(base[def.label], "setting label: " .. def.label)
        if def.tooltip then assert(base[def.tooltip], "setting tooltip: " .. def.tooltip) end
    end
    for _, sec in ipairs(Engine.SETTING_SECTIONS) do assert(base[sec.label], "section: " .. sec.label) end
    for word, cmd in pairs(Engine.slashCommands) do
        if cmd.help then assert(base[cmd.help], "/ag " .. word .. " help: " .. cmd.help) end
    end
end)

test("no slash word is registered twice or hides a built-in", function()
    local seen = {}
    for word in pairs(Engine.slashCommands) do
        assert(not seen[word], "slash word twice: " .. word)
        seen[word] = true
    end
    for word in pairs(Engine.slashWordsRegisteredTwice or {}) do
        error("slash word registered by two features: " .. word)
    end
end)

test("no note line id is registered twice", function()
    local seen = {}
    for _, p in ipairs(Engine.noteProviders) do
        assert(not seen[p.id], "note line twice: " .. tostring(p.id))
        seen[p.id] = true
    end
end)

test("keybind names are unique", function()
    local seen = {}
    for name in io.open("Bindings.xml"):read("*a"):gmatch('name="([^"]+)"') do
        assert(not seen[name], "binding twice: " .. name)
        seen[name] = true
    end
end)

-- A guide with a step that carries every 2.0 field.
local g = {
    id = "load_all_guide", title = "Load all", faction = "Both", category = "Test",
    steps = {
        { action = "ACCEPT", questId = 9001, zoneMapId = 1429, x = 40, y = 40, note = "Accept the test quest.",
          warn = "Elite ogres walk this road.", groupSize = 3, item = 1234, itemName = "Torn page",
          vendor = { food = true } },
        { action = "COMPLETE", questId = 9001, zoneMapId = 1429, x = 45, y = 45, note = "Do it.",
          mobs = { "Kobold Vermin" }, warn = "Elite ogres walk this road." },
        { action = "TURNIN", questId = 9001, zoneMapId = 1429, x = 40, y = 40, note = "Hand it in." },
        { action = "TRAVEL", zoneMapId = 1429, x = 60, y = 60, note = "Go on." },
    },
}
Engine:RegisterGuide(g)

test("selecting a guide and building every note line raises no error", function()
    Engine:SelectGuide(g.id, 1)
    UI.runTimers(3)
    for i = 1, #g.steps do Engine:GetNoteLines(g.steps[i], g, i) end
    assert(#errors == 0, table.concat(errors, "\n"))
end)

-- A dungeon walkthrough whose entrance step's warning repeats a tip.
local wt = {
    id = "load_all_walkthrough", title = "Test walkthrough", kind = "walkthrough", faction = "Both",
    instanceId = 36, bosses = { { name = "Boss one" }, { name = "Boss two" } },
    tips = { { text = "Elite ogres walk this road." }, { text = "Pull one at a time." } },
    steps = {
        { action = "TRAVEL", zoneMapId = 1429, x = 40, y = 40, warn = "Elite ogres walk this road.", note = "Entrance." },
        { action = "COMPLETE", questId = 9002, zoneMapId = 1429, x = 45, y = 45, note = "Inside." },
    },
}
Engine:RegisterGuide(wt)

test("the step's warning is shown once", function()
    local function count(lines)
        local n = 0
        for _, l in ipairs(lines) do
            local plain = l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local _, k = plain:gsub("Elite ogres walk this road", "")
            n = n + k
        end
        return n
    end
    assert(count(Engine:GetNoteLines(g.steps[1], g, 1)) == 1, "step 1 warning count")
    assert(count(Engine:GetNoteLines(g.steps[2], g, 2)) == 1, "step 2 warning count")
    assert(count(Engine:GetNoteLines(wt.steps[1], wt, 1)) == 1, "walkthrough entrance: warning and tips")
end)

test("every /ag command runs without an error", function()
    local words = {}
    for word in pairs(Engine.slashCommands) do words[#words + 1] = word end
    table.sort(words)
    local builtins = { "", "help", "config", "smart", "bug", "list", "next", "prev", "skip" }
    for _, w in ipairs(builtins) do words[#words + 1] = w end
    for _, w in ipairs(words) do
        local ok, err = pcall(SlashCmdList["AETHERGUIDE"], w)
        if not ok then errors[#errors + 1] = "/ag " .. w .. ": " .. tostring(err) end
        UI.runTimers(1)
    end
    assert(#errors == 0, table.concat(errors, "\n"))
end)

test("the dashboard's settings open on every section", function()
    -- Modern Glass first (the primary look), then the classic dashboard.
    SlashCmdList["AETHERGUIDE"]("config")
    assert(Engine.ConceptA:IsShown(), "/ag config opens the Modern Glass settings")
    for _, s in ipairs(Engine.SETTING_SECTIONS or {}) do Engine:ShowSettingsSection(s.id) end
    Engine.ConceptA:Hide()
    UI.classicLook()
    SlashCmdList["AETHERGUIDE"]("config")
    assert(Engine.Dashboard:IsShown() and Engine.Dashboard:View() == "settings", "/ag config opens them")
    for _, s in ipairs(Engine.SETTING_SECTIONS or {}) do
        Engine:ShowSettingsSection(s.id)
        local v = Engine.Dashboard.Parts().settings
        for _ = 1, 80 do v.scripts.OnMouseWheel(v, -1) end
    end
    Engine:ShowSettingsSection(Engine.Dashboard.PANELS_SECTION)
    Engine.Dashboard:Hide()
    assert(#errors == 0, table.concat(errors, "\n"))
end)

test("the dashboard opens on every view", function()
    local D = Engine.Dashboard
    D:Show()
    for _, def in ipairs(D.KINDS) do D:SetView(def.id) end
    for _, v in ipairs({ "characters", "settings", "getmore", "foryou" }) do D:SetView(v) end
    for _, s in ipairs(D.SESSIONS) do D:SetSession(s.id) end
    D:SetQuery("a"); UI.runTimers(1); D:SetQuery("")
    D:SetView("settings"); D:SetSettingsQuery("arrow"); D:SetSettingsQuery("")
    D:ApplyLayout(760); D:ToggleRight(); D:ApplyLayout(D.WIDTH)
    D:Hide()
    assert(#errors == 0, table.concat(errors, "\n"))
end)

test("game events after login raise no error", function()
    for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP",
        "ZONE_CHANGED_NEW_AREA", "MERCHANT_SHOW", "MERCHANT_CLOSED", "GROUP_ROSTER_UPDATE",
        "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "SKILL_LINES_CHANGED", "UPDATE_FACTION" }) do
        UI.fire(e, 9001)
    end
    UI.runTimers(3)
    assert(#errors == 0, table.concat(errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
