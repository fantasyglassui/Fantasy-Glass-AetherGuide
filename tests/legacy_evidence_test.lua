-- Legacy (8.0) acceptance evidence (9.0, 9059): the evidence file has one row
-- per proposal 8001-8250 with the tests that exercise it, and the rows still
-- match the repo (tools/legacy_evidence.py --check): the tests named exist,
-- nothing partial, external or client-only is counted as certified, and the
-- summary agrees with the rows.
-- Run from the repo root: lua5.1 tests/legacy_evidence_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide Legacy acceptance evidence")

local function Read(path)
    local fh = assert(io.open(path, "r"), path)
    local s = fh:read("*a")
    fh:close()
    return s
end

test("the evidence table matches the repo", function()
    local p = io.popen("python3 tools/legacy_evidence.py --check 2>&1")
    local out = p:read("*a")
    p:close()
    assert(out:find("legacy evidence: ok (250 proposals)", 1, true), out)
end)

test("every proposal in the 8.0 plan has exactly one row", function()
    local block = Read("docs/9.0-CERTIFICATION-EVIDENCE.md"):match("<!%-%- 9059:begin %-%->(.-)<!%-%- 9059:end %-%->")
    assert(block, "no 9059 section")
    local rows = {}
    for id in block:gmatch("\n| (8%d%d%d) |") do rows[#rows + 1] = tonumber(id) end
    local plan = {}
    for id in Read("docs/8.0-PLAN.md"):gmatch("\n%- %[x%] (8%d%d%d) ") do plan[tonumber(id)] = true end
    local n = 0
    for _ in pairs(plan) do n = n + 1 end
    assert(n == 250, n .. " proposals in the plan")
    assert(#rows == 250, #rows .. " rows")
    for _, id in ipairs(rows) do assert(plan[id], id .. " isn't in the plan") end
end)

test("the combat journal is not certified: WoW: Forever closes the combat log", function()
    local block = Read("docs/9.0-CERTIFICATION-EVIDENCE.md")
    local row = block:match("\n(| 8043 |[^\n]*)")
    assert(row and row:find("| partial:", 1, true), tostring(row))
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
