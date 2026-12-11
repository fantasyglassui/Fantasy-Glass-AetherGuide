-- The leveling benchmark tool (tools/leveling_bench.lua, 8.0 #8154): the
-- simulator and the leveling lab over route files, one table.
-- Run from the repo root: lua5.1 tests/leveling_bench_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function run(args)
    local p = io.popen("lua5.1 tools/leveling_bench.lua " .. args .. " 2>&1; echo \"exit=$?\"")
    local text = p:read("*a"); p:close()
    return text
end
print("Leveling benchmark tool")

-- Quest XP as text, the way QuestieDB writes it (read, never run).
local xpPath = os.tmpname()
local f = assert(io.open(xpPath, "w"))
f:write("QuestXP.db = {\n  [783] = {2, 85}, -- A Threat Within\n  [7] = {2, 170},\n  [33] = {5, 0},\n}\nerror('never run')\n")
f:close()

test("the starter routes, quests only", function()
    local out = run("--kills 0")
    assert(out:find("exit=0", 1, true), out)
    assert(out:find("starter_alliance_elwynn_1_12", 1, true), "a row per route")
    assert(out:find("0 stuck steps, 0 Lua errors", 1, true), "the simulator's totals")
    assert(out:find("monsters on the way 0%", 1, true), "the assumption is printed")
    assert(not out:find("tracker reads your quest log", 1, true), "no chat lines in the table")
end)

test("quest XP read from a file as text", function()
    local out = run("--xp " .. xpPath .. " --parts")
    assert(out:find("exit=0", 1, true), out)
    assert(out:find("quest XP for 2 quests", 1, true), "two entries with XP (the zero is left out): " .. out:sub(1, 300))
    local known = out:match("starter_alliance_elwynn_1_12%s+%d+%s+%d+%s+%d+/%d+%s+%d+%-%d+%s+(%d+)%%")
    assert(tonumber(known) and tonumber(known) > 0, "some hand-ins known on Elwynn: " .. tostring(known))
end)

test("a file with no XP in it says so", function()
    local out = run("--xp AetherGuide.toc")
    assert(out:find("no quest XP found", 1, true), out:sub(1, 300))
end)

os.remove(xpPath)
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
