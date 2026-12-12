-- 8.0 #127, the repo-side before and after check (tools/route_regression.py
-- with the simulator's SIM_TSV lines). Run from the repo root:
-- lua5.1 tests/route_regression_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. ": " .. tostring(err)) end
end
print("route before and after check")

local function route(path, extraTurnin, far)
    local f = assert(io.open(path, "w"))
    f:write([[
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end
AetherGuide:RegisterGuide({ id = "regress_fixture", title = "Fixture", category = "Test", faction = "Alliance", minLevel = 1, maxLevel = 5,
  steps = {
    { action = "ACCEPT", questId = 783, zoneMapId = 1429, x = 48.2, y = 42.9 },
    { action = "TURNIN", questId = 783, zoneMapId = 1429, x = 48.9, y = 41.6 },
    { action = "ACCEPT", questId = 7, zoneMapId = 1429, x = 48.9, y = 41.6 },
    { action = "COMPLETE", questId = 7, zoneMapId = 1429, x = ]] .. (far and "80.0" or "50.0") .. [[, y = 40.0 },
]] .. (extraTurnin and [[    { action = "TURNIN", questId = 7, zoneMapId = 1429, x = 48.9, y = 41.6 },
]] or "") .. [[  } })
]])
    f:close()
end

local a, b = os.tmpname(), os.tmpname()
local function run(args)
    local p = io.popen("python3 tools/route_regression.py " .. args .. " 2>&1; echo \"exit=$?\"")
    local out = p:read("*a")
    p:close()
    return out
end

test("the same routes: nothing worse, exit 0", function()
    route(a, true); route(b, true)
    local out = run("--before " .. a .. " --after " .. b)
    assert(out:find("1 route chains, 0 worse", 1, true), out)
    assert(out:find("exit=0", 1, true), out)
end)

test("a hand-in taken out: worse, exit 1; --no-fail exits 0", function()
    route(a, true); route(b, false)
    local out = run("--before " .. a .. " --after " .. b)
    assert(out:find("WORSE", 1, true) and out:find("quests handed in 2 > 1", 1, true), out)
    assert(out:find("exit=1", 1, true), out)
    assert(run("--no-fail --before " .. a .. " --after " .. b):find("exit=0", 1, true))
end)

test("longer walking is reported, not failed; JSON output", function()
    route(a, true, false); route(b, true, true)
    local out = run("--json --before " .. a .. " --after " .. b)
    assert(out:find("\"walking ", 1, true), out)
    assert(out:find("\"worse\": 0", 1, true), out)
    assert(out:find("exit=0", 1, true), out)
end)

os.remove(a); os.remove(b)
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
