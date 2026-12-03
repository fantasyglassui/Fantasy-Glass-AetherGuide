-- Features join the engine through explicit hooks, not by wrapping its core
-- functions: after every file is loaded, Engine.SkipStep and friends are
-- still the functions Core.lua defined.
-- Run from the repo root: lua5.1 tests/hooks_test.lua
local load = dofile("tests/harness.lua")          -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()

local files = UI.tocFiles()
local coreAt
for i, f in ipairs(files) do if f == "Core.lua" then coreAt = i end end
assert(coreAt, "Core.lua in the TOC")
local first, rest = {}, {}
for i, f in ipairs(files) do
    if i <= coreAt then first[#first + 1] = f else rest[#rest + 1] = f end
end

local Engine = UI.loadAddon(first)
local CORE = { "GetActiveStep", "SelectGuide", "SkipStep", "UnskipStep", "AdvanceStep", "EvaluateProgress",
    "RefreshPassedPoint", "QuestAvailability" }
local original = {}
for _, name in ipairs(CORE) do original[name] = Engine[name] end
UI.loadAddon(rest)
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide hook tests")

test("every file loads", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

for _, name in ipairs(CORE) do
    test("Engine:" .. name .. " is still Core's own", function()
        assert(type(original[name]) == "function", name .. " is defined in Core.lua")
        assert(Engine[name] == original[name], name .. " was replaced by a feature file")
    end)
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
