-- 5.0 #132 (Translate.lua): /ag translate counts.
-- Run from the repo root: lua5.1 tests/translate_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("Translate.lua"))("AetherGuide", {})
local T = Engine.Translate
print("AetherGuide translate")

test("strings are counted as reviewed, machine-written or English", function()
    local english = { a = true, b = true, c = true, d = true }
    local c = T.Counts(english, { a = "A", b = "B", c = "", x = "not English" }, 1)
    eq(c.total, 4, "total"); eq(c.translated, 2, "an empty text isn't a translation")
    eq(c.reviewed, 1, "reviewed"); eq(c.machine, 1, "machine"); eq(c.english, 2, "still English")
    eq(T.Counts(english, { a = "A" }, 9).reviewed, 1, "never more reviewed than translated")
    eq(T.Counts(english, {}, nil).reviewed, 0, "no counts yet")
end)

test("the percent rounds down and the lines say how to help", function()
    eq(T.Percent(999, 1000), 99, "rounded down"); eq(T.Percent(1, 0), 0, "nothing to count")
    local lines = T.Lines("deDE", "Deutsch", T.Counts({ a = true, b = true }, { a = "A" }, 1))
    assert(lines[1]:find("Deutsch", 1, true), lines[1])
    assert(lines[2]:find("1 of 2", 1, true) and lines[2]:find("50%", 1, true), lines[2])
    local all = table.concat(lines, "\n")
    assert(all:find("/help/translate/", 1, true), "links the help page")
    assert(all:find("1 still shown in English", 1, true), all)
    local en = table.concat(T.Lines("enUS"), "\n")
    assert(en:find("English", 1, true) and en:find("/help/translate/", 1, true), en)
end)

H.done()
