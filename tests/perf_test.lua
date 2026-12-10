-- 4.5 performance pass: each change keeps what players see the same.
-- (tests/perf.lua measures; this checks the faster paths give the same answers.)
-- Run from the repo root: lua5.1 tests/perf_test.lua
local H = dofile("tests/harness.lua")({})
local test, eq, Engine = H.test, H.eq, H.Engine

-- The old GetSetting: walk the list.
local function slowGetSetting(key)
    for _, def in ipairs(Engine.settingDefs) do
        if def.key == key then
            if AetherGuideDB and AetherGuideDB[key] ~= nil then return AetherGuideDB[key] end
            return def.default
        end
    end
    return AetherGuideDB and AetherGuideDB[key]
end

test("GetSetting gives the same answer as walking the settings list", function()
    for _, def in ipairs(Engine.settingDefs) do
        eq(Engine:GetSetting(def.key), slowGetSetting(def.key), def.key)
    end
    eq(Engine:GetSetting("perfNoSuchSetting"), nil, "unknown key")
    AetherGuideDB.perfLoose = 7
    eq(Engine:GetSetting("perfLoose"), 7, "a saved value with no definition")
end)

test("a setting's default, the saved value and a nil saved value", function()
    Engine:RegisterSetting({ key = "perfA", label = "Perf A", default = 3 })
    eq(Engine:GetSetting("perfA"), 3, "default copied into the saved settings")
    AetherGuideDB.perfA = nil
    eq(Engine:GetSetting("perfA"), 3, "nil saved value falls back to the default")
    AetherGuideDB.perfA = false
    eq(Engine:GetSetting("perfA"), false, "false is kept")
    Engine:SetSetting("perfA", 9)
    eq(Engine:GetSetting("perfA"), 9, "after SetSetting")
end)

test("registering a key again replaces its definition", function()
    Engine:RegisterSetting({ key = "perfB", label = "Perf B", default = 1 })
    AetherGuideDB.perfB = nil
    eq(Engine:GetSetting("perfB"), 1, "first default")
    Engine:RegisterSetting({ key = "perfB", label = "Perf B", default = 2 })
    AetherGuideDB.perfB = nil
    eq(Engine:GetSetting("perfB"), 2, "second default")
    eq(Engine:GetSetting("perfB"), slowGetSetting("perfB"), "same as the list")
end)

test("a failed module's settings go away with it", function()
    local tx = Engine:BeginModuleTransaction()
    Engine.moduleTransaction = nil -- RegisterSetting fires an event; let it through
    Engine:RegisterSetting({ key = "perfC", label = "Perf C", default = "staged" })
    Engine.moduleTransaction = tx
    AetherGuideDB.perfC = nil
    eq(Engine:GetSetting("perfC"), "staged", "while loading")
    Engine:EndModuleTransaction(tx, false)
    AetherGuideDB.perfC = nil
    eq(Engine:GetSetting("perfC"), nil, "rolled back")
    eq(Engine:GetSetting("perfC"), slowGetSetting("perfC"), "same as the list")
end)

test("a replaced settings list is used at once", function()
    local saved = Engine.settingDefs
    Engine.settingDefs = { { key = "perfD", label = "Perf D", default = "new list" } }
    AetherGuideDB.perfD = nil
    eq(Engine:GetSetting("perfD"), "new list", "new list")
    Engine.settingDefs = saved
    eq(Engine:GetSetting("perfD"), nil, "old list again")
end)

H.done()
