-- 5.0 #144: no slowdowns between versions. The whole add-on is loaded and
-- logged in; its memory and the frames it makes are compared with
-- tests/perf_baseline.txt (the numbers recorded last time). More than SLACK
-- over fails, so a release can't quietly get heavier. After a change that's
-- meant to cost more, record the new numbers:
--     AG_PERF_WRITE=1 lua5.1 tests/perf_compare_test.lua
--
-- 10.0 (10-803): the loading time is compared with the last release measured
-- on this machine in the same run, not with a number from another machine.
-- The baseline's "release" line names it (a tag or a commit); it's checked
-- out in a git worktree and both are measured back to back with
-- tests/perf_measure.lua, three times each, alternating, the best of each
-- counting. Only when git or that commit isn't there does the time fall back
-- to the stored number (with the old, loose slack), and the test says so;
-- with AG_PERF_STRICT=1 (tools/release_gate.sh) that fails instead. After a
-- release, name it: AG_PERF_RELEASE=v10.0.0 AG_PERF_WRITE=1 lua5.1 tests/perf_compare_test.lua
-- Run from the repo root: lua5.1 tests/perf_compare_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local SLACK = 0.15              -- memory and frames
local TIME_SLACK = 1.0          -- against the stored number: doubles before it fails (machines vary)
local SAME_RUN_SLACK = 0.25     -- against the last release measured here, back to back
local RUNS = 3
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
local base = {}
local f = io.open(path, "r")
if f then
    local text = f:read("*a")
    for k, v in text:gmatch("(%a+) (%d+)") do base[k] = tonumber(v) end
    base.release = text:match("\nrelease (%S+)") or text:match("^release (%S+)")
    f:close()
end
if os.getenv("AG_PERF_WRITE") then
    local release = os.getenv("AG_PERF_RELEASE") or base.release
    local out = assert(io.open(path, "w"))
    out:write(("memory %d\nframes %d\ntime %d\n"):format(now.memory, now.frames, now.time))
    if release then out:write(("release %s\n"):format(release)) end
    out:close()
    print(("wrote %s: %d KB, %d frames, %d ms, release %s"):format(path, now.memory, now.frames, now.time, tostring(release)))
    os.exit(0)
end

-- The last release, measured here and now.
local function Shell(cmd)
    local p = io.popen(cmd .. " 2>/dev/null")
    if not p then return nil end
    local out = p:read("*a"); p:close()
    return out
end
local function Quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function Measure(dir, script)
    local out = Shell("cd " .. Quote(dir) .. " && lua5.1 " .. Quote(script)) or ""
    local m, fr, t = out:match("memory (%d+) frames (%d+) time (%d+)%s*$")
    return t and { memory = tonumber(m), frames = tonumber(fr), time = tonumber(t) } or nil
end
local function LastRelease()
    local ref = base.release
    if not ref then return nil, "the baseline names no release" end
    local here = (Shell("pwd") or ""):gsub("%s+$", "")
    if (Shell("git rev-parse --is-inside-work-tree") or ""):match("true") == nil then return nil, "git isn't available" end
    local sha = (Shell("git rev-parse --verify -q " .. Quote(ref .. "^{commit}")) or ""):match("^(%x+)")
    if not sha then return nil, ref .. " isn't in this clone (git fetch --tags)" end
    local dir = os.tmpname(); os.remove(dir)
    if os.execute("git worktree add -q --detach " .. Quote(dir) .. " " .. sha .. " >/dev/null 2>&1") ~= 0 then
        return nil, "couldn't check out " .. ref
    end
    local script = here .. "/tests/perf_measure.lua"
    local best, bestRelease
    for _ = 1, RUNS do
        local a, b = Measure(here, script), Measure(dir, script)
        if a and (not best or a.time < best) then best = a.time end
        if b and (not bestRelease or b.time < bestRelease) then bestRelease = b.time end
    end
    os.execute("git worktree remove --force " .. Quote(dir) .. " >/dev/null 2>&1")
    if not (best and bestRelease) then return nil, "couldn't measure " .. (best and ref or "this tree") end
    return { ref = ref, sha = sha:sub(1, 8), now = best, release = bestRelease }
end
local same, why = LastRelease()
local strict = os.getenv("AG_PERF_STRICT") == "1"

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide performance against the last release")
test("there are numbers to compare with", function() assert(base.memory, path .. " is missing: AG_PERF_WRITE=1") end)
test("the baseline names the last release to measure against", function()
    assert(base.release, path .. " has no release line: AG_PERF_RELEASE=vX.Y.Z AG_PERF_WRITE=1")
end)
test(("memory after login: %d KB (was %s)"):format(now.memory, tostring(base.memory)), function()
    assert(now.memory <= base.memory * (1 + SLACK), "more than 15% over")
end)
test(("frames made: %d (was %s)"):format(now.frames, tostring(base.frames)), function()
    assert(now.frames <= base.frames * (1 + SLACK), "more than 15% over")
end)
if same then
    test(("loading time: %d ms, last release %s (%s) %d ms on this machine, best of %d each"):format(
        same.now, same.ref, same.sha, same.release, RUNS), function()
        assert(same.now <= same.release * (1 + SAME_RUN_SLACK), "more than 25% slower than the last release")
    end)
else
    print(("  (loading time against the stored number: %s)"):format(why))
    test("the last release can be measured here (AG_PERF_STRICT)", function()
        assert(not strict, why)
    end)
    test(("loading time: %d ms (was %s)"):format(now.time, tostring(base.time)), function()
        assert(now.time <= base.time * (1 + TIME_SLACK), "more than twice as slow")
    end)
end
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
