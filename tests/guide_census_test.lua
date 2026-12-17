-- Guide registration and validation (9.0, 9057): every guide the engine
-- ships registers and passes the registration check; the census
-- (tools/guide_census.lua) counts guides, steps and fatal versus advisory
-- findings, and a planted bad guide shows up as fatal.
-- Run from the repo root: lua5.1 tests/guide_census_test.lua
GUIDE_CENSUS_LIBRARY = true
local GC = dofile("tools/guide_census.lua")
GUIDE_CENSUS_LIBRARY = nil

local passed, failed = 0, 0
local realPrint = print
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
realPrint("AetherGuide guide registration and validation")

-- Two planted guides: one takes a quest before the quest it needs is handed
-- in (its step says so), one the registration check refuses.
local res = GC.Run({ extra = function(Engine)
    Engine:RegisterGuide({ id = "cert_probe_order", title = "Probe", faction = "Alliance", steps = {
        { action = "ACCEPT", questId = 905701, pre = { 905702 }, zoneMapId = 1429, x = 40, y = 60, note = "Take the second." },
        { action = "ACCEPT", questId = 905702, zoneMapId = 1429, x = 40, y = 60, note = "Take the first." },
        { action = "TURNIN", questId = 905702, zoneMapId = 1429, x = 40, y = 60, note = "Hand in the first." },
        { action = "TURNIN", questId = 905701, zoneMapId = 1429, x = 40, y = 60, note = "Hand in the second." },
    } })
    local g = Engine:GetGuide("cert_probe_order")
    local all = Engine:GetAllGuides()
    all.cert_probe_broken = { id = "cert_probe_broken", title = "Broken", steps = { { action = "NOT_AN_ACTION" } } }
    assert(g, "the probe registered")
end })

test("every shipped guide registers, passes the registration check, and the counts add up", function()
    local t = GC.Totals(res)
    local shipped, steps = 0, 0
    for id, g in pairs(res.guides) do
        if not id:find("^cert_probe") then
            shipped = shipped + 1; steps = steps + g.steps
            assert(g.valid, id .. ": " .. tostring(g.why))
        end
    end
    assert(shipped >= 14, shipped .. " guides")
    assert(steps > 10000, steps .. " steps")
    eq(t.guides, shipped + 2, "guides counted")
    eq(t.steps, steps + 5, "steps counted")
    for _, m in ipairs(res.modules) do assert(m.ok, m.name .. ": " .. tostring(m.why)) end
    eq(#res.errors, 0, table.concat(res.errors, " | "))
end)

test("a quest taken before the quest it needs is handed in is a fatal finding", function()
    local g = res.guides.cert_probe_order
    assert(g.fatal >= 1, "fatal " .. g.fatal)
    local c = res.codes["fatal:prereqOrder"]
    assert(c and c.count >= 1, "counted under its check")
end)

test("a guide the registration check refuses is counted as not valid", function()
    eq(res.guides.cert_probe_broken.valid, false, "valid")
    eq(GC.Totals(res).invalid, 1, "invalid")
end)

test("every finding is fatal, to confirm in game or advisory, and the totals match the findings", function()
    local t = GC.Totals(res)
    local n = { fatal = 0, advisory = 0, confirm = 0 }
    for _, f in ipairs(res.findings) do
        assert(n[f[3]], f[3])
        n[f[3]] = n[f[3]] + 1
    end
    eq(t.fatal, n.fatal, "fatal")
    eq(t.advisory, n.advisory, "advisory")
    eq(t.confirm, n.confirm, "to confirm")
end)

test("the report gives the counts", function()
    local text = GC.Report(res)
    local t = GC.Totals(res)
    assert(text:find(("**%d fatal**"):format(t.fatal), 1, true), text)
    assert(text:find(("**%d advisory**"):format(t.advisory), 1, true), text)
    assert(text:find("| fatal | prereqOrder |", 1, true), "the check is listed")
    assert(text:find("not valid: cert_probe_broken", 1, true), "the refused guide is listed")
end)

test("the certification evidence has the census of everything shipped", function()
    local fh = assert(io.open("docs/9.0-CERTIFICATION-EVIDENCE.md", "r"))
    local doc = fh:read("*a")
    fh:close()
    local block = doc:match("<!%-%- 9057:begin %-%->(.-)<!%-%- 9057:end %-%->")
    assert(block, "no 9057 section")
    local guides = block:match("Registered: %*%*([%d,]+) guides")
    assert(guides, "no registered count")
    assert(tonumber((guides:gsub(",", ""))) >= 14, guides)
    assert(block:find("fatal%*%*") and block:find("advisory%*%*"), "fatal and advisory counts")
end)

realPrint(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
