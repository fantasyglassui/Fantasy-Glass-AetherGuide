-- Memory and processor use (/ag perf, Housekeeping.lua).
-- Run from the repo root: lua5.1 tests/memory_report_test.lua
local H = dofile("tests/harness.lua")({ "Housekeeping.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local HK = Engine.Housekeeping
print("Memory use report tests")

local cvar = "0"
GetCVar = function(name) return name == "scriptProfile" and cvar or nil end
local addons = { "AetherGuide", "AetherGuide_Campaign", "Questie" }
GetNumAddOns = function() return #addons end
GetAddOnInfo = function(i) return addons[i] end
local cpu = { AetherGuide = 1200, AetherGuide_Campaign = 300, Questie = 9000 }
UpdateAddOnCPUUsage = function() end
GetAddOnCPUUsage = function(name) return cpu[name] end
UpdateAddOnMemoryUsage = function() end
GetAddOnMemoryUsage = function(name) return name == "Questie" and 50000 or 2048 end

local function Has(lines, text)
    for _, l in ipairs(lines) do if l:find(text, 1, true) then return true end end
    return false
end

test("profiling off: says how to turn it on and off", function()
    cvar = "0"
    local lines = HK:CpuLines()
    eq(#lines, 1, "one line")
    assert(lines[1]:find("scriptProfile 1", 1, true) and lines[1]:find("scriptProfile 0", 1, true), lines[1])
end)

test("profiling on: only AetherGuide's parts, biggest first", function()
    cvar = "1"
    HK.loadedAt = (GetTime and GetTime() or 0) - 600 -- ten minutes
    local lines = HK:CpuLines()
    assert(lines[1]:find("1500 ms", 1, true), lines[1])
    assert(lines[1]:find("150.0 ms a minute", 1, true), lines[1])
    assert(lines[2]:find("AetherGuide: 1200", 1, true), "biggest first")
    assert(not Has(lines, "Questie"), "other add-ons left out")
end)

test("/ag perf has memory and processor lines", function()
    cvar = "1"
    local lines = HK:PerfLines()
    assert(Has(lines, "Memory: 4.0 MB in 2 loaded parts"), "memory")
    assert(Has(lines, "Processor time"), "cpu")
end)

H.done()
