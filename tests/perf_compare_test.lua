-- 5.0 #144: no slowdowns between versions. The whole add-on is loaded and
-- logged in; its memory, the time loading takes on this machine and the
-- frames it makes are compared with tests/perf_baseline.txt (the numbers
-- recorded last time). More than SLACK over fails, so a release can't
-- quietly get heavier. After a change that's meant to cost more, record the
-- new numbers: AG_PERF_WRITE=1 lua5.1 tests/perf_compare_test.lua
-- Run from the repo root: lua5.1 tests/perf_compare_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local SLACK = 0.15              -- memory and frames
local TIME_SLACK = 1.0          -- load time doubles before it fails (machines vary)
local frames = 0
local realCreate = CreateFrame
CreateFrame = function(...) frames = frames + 1; return realCreate(...) end

collectgarbage("collect")
local before = collectgarbage("count")
local t0 = os.clock()
UI.loadAddon(UI.tocFiles())
UI.login()
local seconds = os.clock() - t0
collectgarbage("collect")
local kb = collectgarbage("count") - before
local now = { memory = math.floor(kb + 0.5), frames = frames, time = math.floor(seconds * 1000 + 0.5) }

local path = "tests/perf_baseline.txt"
if os.getenv("AG_PERF_WRITE") then
    local f = assert(io.open(path, "w"))
    f:write(("memory %d\nframes %d\ntime %d\n"):format(now.memory, now.frames, now.time))
    f:close()
    print(("wrote %s: %d KB, %d frames, %d ms"):format(path, now.memory, now.frames, now.time))
    os.exit(0)
end
local base = {}
local f = io.open(path, "r")
if f then
    for k, v in f:read("*a"):gmatch("(%a+) (%d+)") do base[k] = tonumber(v) end
    f:close()
end

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide performance against the last release")
test("there are numbers to compare with", function() assert(base.memory, path .. " is missing: AG_PERF_WRITE=1") end)
test(("memory after login: %d KB (was %s)"):format(now.memory, tostring(base.memory)), function()
    assert(now.memory <= base.memory * (1 + SLACK), "more than 15% over")
end)
test(("frames made: %d (was %s)"):format(now.frames, tostring(base.frames)), function()
    assert(now.frames <= base.frames * (1 + SLACK), "more than 15% over")
end)
test(("loading time: %d ms (was %s)"):format(now.time, tostring(base.time)), function()
    assert(now.time <= base.time * (1 + TIME_SLACK), "more than twice as slow")
end)
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
