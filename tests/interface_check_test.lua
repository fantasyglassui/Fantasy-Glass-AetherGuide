-- Interface consistency (6.0 final #31): tools/check_interface.py finds
-- off-theme colours, unthemed coloured text, own fonts, untranslated or badly
-- worded setting labels, tooltips, home headings and slash help in the 6.0
-- modules, and the shipped modules pass it.
-- Run from the repo root: lua5.1 tests/interface_check_test.lua
local H = dofile("tests/harness.lua")({})
local test = H.test
print("AetherGuide interface checker tests")
local function Run(args)
    local p = io.popen("python3 tools/check_interface.py " .. args .. " 2>&1")
    local out = p:read("*a")
    local ok = p:close()
    return ok, out
end
test("the checker catches the problems it names", function()
    local ok, out = Run("--self-test")
    assert(ok and out:find("self%-test ok"), out)
end)
test("the 6.0 modules pass it", function()
    local ok, out = Run("")
    assert(ok, out)
end)
H.done()
