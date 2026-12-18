-- Load time and memory per file (10.0, 10-702 and 10-703): loads every file
-- the TOC lists the way the game does, several times in fresh Lua states
-- (child processes), and keeps the fastest time per file so a busy machine
-- doesn't decide the result. Memory is what a file keeps after a full
-- garbage collection (its tables, closures and strings).
--
-- Usage, from the repo root (or another checkout's root):
--   lua5.1 tools/load_profile.lua            top 25 files by load time
--   lua5.1 tools/load_profile.lua 40 5       top 40, best of 5 runs
--   lua5.1 tools/load_profile.lua --tsv      every file: file, ms, KB
--   lua5.1 tools/load_profile.lua --child    one run (used by the above)
--
-- Time is compiling plus running a file; "running" is the part spent
-- running it (what making work lazy can save). tests/load_budget_test.lua
-- uses Profile() below (arg[1] = "--lib" loads this file without running).
local MODE = arg and arg[1]

-- This machine's speed: the best time to compile a fixed chunk of the shape
-- the add-on's files have (a table of strings, functions and calls). Load
-- times divided by it ("units") compare across machines.
local function Calibrate()
    local parts = { "local T = {}\n" }
    for i = 1, 3000 do
        parts[#parts + 1] = ('T["key %d"] = { label = "Some label %d", n = %d, fn = function(a, b) return (a or 0) + %d * (b or 1) end }\n'):format(i, i, i, i)
    end
    local src = table.concat(parts)
    local best = math.huge
    for _ = 1, 7 do
        collectgarbage("collect")
        local t0 = os.clock()
        assert(loadstring(src))
        best = math.min(best, os.clock() - t0)
    end
    return best * 1000
end

local function ChildRun()
    local calib = Calibrate()
    dofile("tests/harness.lua")
    local UI = dofile("tests/uistub.lua")
    UI.installFull()
    function geterrorhandler() return function(msg) UI.errors[#UI.errors + 1] = tostring(msg) end end
    local realPrint = print
    print = function() end
    local NS, rows = {}, {}
    collectgarbage("collect"); collectgarbage("collect")
    local total0, mem0 = os.clock(), collectgarbage("count")
    for _, file in ipairs(UI.tocFiles()) do
        collectgarbage("collect")
        local m0 = collectgarbage("count")
        local t0 = os.clock()
        local chunk = assert(loadfile(file))
        local t1 = os.clock()
        local ok, err = pcall(chunk, "AetherGuide", NS)
        local t2 = os.clock()
        chunk = nil -- what the file keeps, not its compiled text
        if not ok then UI.errors[#UI.errors + 1] = file .. ": " .. tostring(err) end
        collectgarbage("collect")
        rows[#rows + 1] = { file, (t2 - t0) * 1000, collectgarbage("count") - m0, (t2 - t1) * 1000 }
    end
    local loadMs = (os.clock() - total0) * 1000
    UI.login()
    collectgarbage("collect"); collectgarbage("collect")
    local loginKB = collectgarbage("count") - mem0
    print = realPrint
    for _, r in ipairs(rows) do io.write(("%s\t%.3f\t%.1f\t%.3f\n"):format(r[1], r[2], r[3], r[4])) end
    io.write(("TOTAL\t%.3f\t%.1f\n"):format(loadMs, loginKB))
    io.write(("ERRORS\t%d\n"):format(#UI.errors))
    io.write(("CALIB\t%.4f\n"):format(calib))
end

-- Best of `runs` child runs: { order = {file...}, ms = {file=ms}, kb = {file=kb},
-- run = {file=ms running}, totalMs, loginKB, calib (ms for the fixed chunk), errors }.
function Profile(runs, lua)
    runs = runs or 3
    local out = { order = {}, ms = {}, kb = {} }
    for i = 1, runs do
        local p = assert(io.popen((lua or "lua5.1") .. " tools/load_profile.lua --child"))
        for line in p:lines() do
            local f, a, b, c = line:match("^([^\t]+)\t([^\t]+)\t?([^\t]*)\t?([^\t]*)$")
            if f == "TOTAL" then
                a = tonumber(a)
                out.totalMs = math.min(out.totalMs or a, a)
                out.loginKB = tonumber(b)
            elseif f == "ERRORS" then
                out.errors = tonumber(a)
            elseif f == "CALIB" then
                out.calib = math.min(out.calib or tonumber(a), tonumber(a))
            elseif f then
                a, b = tonumber(a), tonumber(b)
                if i == 1 then out.order[#out.order + 1] = f end
                out.ms[f] = math.min(out.ms[f] or a, a)
                out.kb[f] = b
                c = tonumber(c)
                if c then out.run = out.run or {}; out.run[f] = math.min(out.run[f] or c, c) end
            end
        end
        p:close()
    end
    return out
end

if MODE == "--child" then
    ChildRun()
elseif MODE == "--tsv" then
    local p = Profile(tonumber(arg[2]) or 3)
    for _, f in ipairs(p.order) do io.write(("%s\t%.3f\t%.1f\t%.3f\n"):format(f, p.ms[f], p.kb[f], p.run and p.run[f] or 0)) end
    io.write(("TOTAL\t%.3f\t%.1f\n"):format(p.totalMs or 0, p.loginKB or 0))
elseif MODE ~= "--lib" then
    local top, runs = tonumber(arg and arg[1]) or 25, tonumber(arg and arg[2]) or 3
    local p = Profile(runs)
    local list = {}
    for _, f in ipairs(p.order) do list[#list + 1] = f end
    table.sort(list, function(a, b) return p.ms[a] > p.ms[b] end)
    local sum = 0
    for _, f in ipairs(p.order) do sum = sum + p.ms[f] end
    print(("all files %.0f ms (best of %d), memory after login %.0f KB, machine unit %.2f ms"):format(sum, runs, p.loginKB or 0, p.calib or 0))
    for i = 1, math.min(top, #list) do
        local f = list[i]
        print(("  %-48s %7.2f ms (running %6.2f) %8.0f KB"):format(f, p.ms[f], p.run and p.run[f] or 0, p.kb[f]))
    end
end
