-- 10.0 (10-803): one measurement of the add-on as it loads and logs in, in the
-- folder this runs from: memory (KB), frames made and loading time (ms, CPU
-- time). tests/perf_compare_test.lua runs it here and in a worktree of the
-- last release, back to back, so the two load times come from the same
-- machine at the same moment. Prints one line: "memory N frames N time N".
-- Run from a repo root: lua5.1 /path/to/tests/perf_measure.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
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
io.stdout:write(("\nmemory %d frames %d time %d\n"):format(math.floor(kb + 0.5), frames, math.floor(seconds * 1000 + 0.5)))
os.exit(0)
