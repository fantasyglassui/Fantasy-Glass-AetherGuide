-- Locale format checker (6.0 final #33): tools/check_locale_formats.py must
-- catch a wrong specifier order, a missing or extra argument, positional
-- specifiers, stray % signs, changed {templates} and lost colour codes, and
-- every shipped translation must pass it.
-- Run from the repo root: lua5.1 tests/locale_formats_test.lua
local H = dofile("tests/harness.lua")({})
local test = H.test
print("AetherGuide locale format tests")

local function Run(args)
    local p = io.popen("python3 tools/check_locale_formats.py " .. args .. " 2>&1")
    local out = p:read("*a")
    local ok = p:close()
    return ok, out
end

test("the checker catches bad translations and passes good ones", function()
    local ok, out = Run("--self-test")
    assert(ok and out:find("self%-test ok"), out)
end)

test("every translation keeps the English format specifiers in order", function()
    local ok, out = Run("")
    assert(ok, out)
end)
