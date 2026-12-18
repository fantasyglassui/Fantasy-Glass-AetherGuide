-- 10.0 (10-102, 10-804): the free starter routes are hand-kept here, the one
-- copy. The Elwynn and Durotar guides keep their section names (Modern
-- Glass's Today page lists them), each file says it's the copy to edit, and
-- the campaign repo's generators keep what's written here
-- (tools/starter_keep.py there; its tests/starter_keep_test.py plans these
-- files again and checks they come back unchanged).
-- Run from the repo root: lua5.1 tests/starter_sections_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function read(path)
    local f = assert(io.open(path, "r"), path)
    local s = f:read("*a"); f:close(); return s
end
print("starter routes: one copy, section names kept")
local WANT = {
    Alliance_Elwynn = { "Northshire Valley", "Goldshire", "Fargodeep Mine", "Eastvale Logging Camp", "Stormwind City" },
    Horde_Durotar = { "Valley of Trials", "Sen'jin Village", "Razor Hill", "Drygulch Ravine", "Orgrimmar" },
}
for name, places in pairs(WANT) do
    local text = read("AetherGuide_Starter/" .. name .. ".lua")
    test(name .. ": the first step starts a section", function()
        local first = text:match("\n        (%{ action = [^\n]*)")
        assert(first and first:find('section = "', 1, true), first)
    end)
    test(name .. ": its section names are there", function()
        for _, p in ipairs(places) do
            assert(text:find('section = "' .. p .. '"', 1, true), p .. " is missing")
        end
        local n = 0
        for s in text:gmatch('section = "([^"]*)"') do
            n = n + 1
            assert(#s > 0 and #s <= 40, "section name length: " .. s)
        end
        assert(n >= 10, "only " .. n .. " sections")
    end)
end
test("every starter route says it's the copy to edit", function()
    for _, name in ipairs({ "Alliance_Elwynn", "Alliance_DunMorogh", "Alliance_Teldrassil", "Horde_Durotar",
        "Horde_Mulgore", "Horde_Tirisfal", "Skyborne_ZephrasIsle" }) do
        local head = read("AetherGuide_Starter/" .. name .. ".lua"):sub(1, 400)
        assert(head:find("the one copy", 1, true), name .. " still says to edit the generator")
        assert(not head:find("Edit the generator, not this file", 1, true), name)
    end
end)
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
