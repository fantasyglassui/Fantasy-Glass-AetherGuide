-- Embedded module execution (9.0, 9056): every module chunk the engine ships
-- runs under each client the fixtures describe, dependencies first, with no
-- failed module, no Lua error and no missing game interface; the tool that
-- checks it (tools/module_exec.lua) finds a missing global when there is one.
-- Run from the repo root: lua5.1 tests/module_exec_test.lua
MODULE_EXEC_LIBRARY = true
local ME = dofile("tools/module_exec.lua")
MODULE_EXEC_LIBRARY = nil

local passed, failed = 0, 0
local realPrint = print
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
realPrint("AetherGuide embedded module execution")

test("the compiled code says which globals a chunk reads and writes, with the line", function()
    local fn = assert(loadstring("local a = GetCertProbe()\nlocal t = { C_Probe.Thing }\nfunction later()\n  return InsideFunction(a)\nend\nWritten = 1", "=probe"))
    local g = ME.Globals(fn)
    eq(g.reads.GetCertProbe, 1, "a call")
    eq(g.reads.C_Probe, 2, "a table")
    eq(g.reads.InsideFunction, 4, "inside a function that never runs")
    eq(g.writes.later, true, "a global function")
    eq(g.writes.Written, true, "a global value")
    eq(g.reads.a, nil, "a local isn't a global")
end)

-- A probe module, needing a shipped one: reads one missing global while it
-- runs and names another in a function it only defines.
local r = ME.Run({ extra = function(Engine)
    Engine:RegisterModule({ name = "Cert_Probe", loadOnDemand = true, deps = { "AetherGuide_QuestNames" } })
    Engine:AddModuleChunk("Cert_Probe", "probe.lua", "local x = NotAGameApi9056\nfunction CertProbeLater() return AlsoMissing9056() end")
    Engine:RegisterModule({ name = "Cert_Broken", loadOnDemand = true })
    Engine:AddModuleChunk("Cert_Broken", "broken.lua", "error('broken on purpose')")
end })
local function find(list, global)
    for _, d in ipairs(list) do if d.global == global then return d end end
end

test("a missing global read while a chunk runs is reported, with the module and line", function()
    local d = find(r.dynamic, "NotAGameApi9056")
    assert(d, "not reported")
    eq(d.module, "Cert_Probe", "module")
    eq(d.where, "probe.lua:1", "where")
end)

test("a missing global only named in a function is reported too", function()
    local d = find(r.static, "AlsoMissing9056")
    assert(d, "not reported")
    eq(d.module, "Cert_Probe", "module")
    assert(not find(r.static, "CertProbeLater"), "a global the chunk defines isn't missing")
end)

test("a module's dependency loads first, and a broken module is reported", function()
    local byName = {}
    for _, m in ipairs(r.modules) do byName[m.name] = m end
    eq(byName.Cert_Probe.ok, true, "probe")
    eq(byName.AetherGuide_QuestNames.ok, true, "its dependency")
    eq(byName.Cert_Broken.ok, false, "broken")
    assert(tostring(byName.Cert_Broken.why):find("broken on purpose", 1, true), byName.Cert_Broken.why)
end)

test("every shipped module loads on the stand-in client, with no missing global and no error", function()
    local n = 0
    for _, m in ipairs(r.modules) do
        if not m.name:find("^Cert_") then
            n = n + 1
            assert(m.ok, m.name .. ": " .. tostring(m.why))
        end
    end
    assert(n >= 18, n .. " modules")
    for _, d in ipairs(r.dynamic) do assert(d.module:find("^Cert_"), d.module .. " read " .. d.global) end
    for _, d in ipairs(r.static) do assert(d.module:find("^Cert_"), d.module .. " names " .. d.global) end
    local others = {}
    for _, e in ipairs(r.errors) do if not e:find("Cert_Broken", 1, true) then others[#others + 1] = e end end
    eq(#others, 0, table.concat(others, " | "))
end)

test("under every client (secret values, talents, no speech, a client answering nothing) the same holds", function()
    local all = ME.RunAll()
    for _, case in ipairs(ME.CASES) do
        local c = all[case]
        assert(#c.modules >= 18, case .. ": " .. #c.modules .. " modules")
        for _, m in ipairs(c.modules) do assert(m.ok, case .. ": " .. m.name .. ": " .. tostring(m.why)) end
        eq(#c.dynamic, 0, case .. ": missing globals read")
        eq(#c.errors, 0, case .. ": " .. table.concat(c.errors, " | "))
    end
    eq(ME.Problems(all), 0, "problems")
end)

test("the certification evidence lists the run", function()
    local fh = assert(io.open("docs/9.0-CERTIFICATION-EVIDENCE.md", "r"))
    local doc = fh:read("*a")
    fh:close()
    local block = doc:match("<!%-%- 9056:begin %-%->(.-)<!%-%- 9056:end %-%->")
    assert(block, "no 9056 section")
    for _, m in ipairs(r.modules) do
        if not m.name:find("^Cert_") then assert(block:find("| " .. m.name .. " |", 1, true), m.name .. " isn't in the evidence") end
    end
end)

realPrint(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
