-- 10-105: Today fits the window without scrolling at 150% text on a
-- 1920x1080 screen: three sections instead of five, one step under Up next
-- (beside its title), a lower banner. Nothing cut; at 100% text Today is
-- as before; at 1280x720 scrolling is still allowed.
-- Run from the repo root: lua5.1 tests/today_large_text_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: Today at large text")

local function Preview(scale, size)
    local dir = os.tmpname()
    os.remove(dir)
    local pipe = io.popen(("AG_TEXT_SCALE=%s lua5.1 tools/ui_preview/preview.lua '%s' %s 2>&1"):format(scale, dir, size))
    local out = pipe:read("*a")
    pipe:close()
    assert(out:find("\nok\n", 1, true) or out:match("ok%s*$"), out)
    assert(not out:find("errors while drawing", 1, true), out)
    local f = assert(io.open(dir .. "/today-" .. size .. ".json"))
    local doc = f:read("*a")
    f:close()
    os.execute("rm -rf '" .. dir .. "'")
    return doc
end
local function Count(doc, word)
    local _, n = doc:gsub('"' .. word .. '"', "")
    return n
end
local function Fits(doc)
    local content = tonumber(doc:match('"content":([%d%.]+)'))
    local view = tonumber(doc:match('"view":([%d%.]+)'))
    return content and view and content <= view + 0.5, content, view
end

test("150% text at 1920x1080: no scrolling, three sections, one next step, nothing cut", function()
    local doc = Preview("1.5", "1920x1080")
    local ok, content, view = Fits(doc)
    assert(ok, ("content %s, window %s"):format(tostring(content), tostring(view)))
    local states = Count(doc, "Completed") + Count(doc, "Current") + Count(doc, "Upcoming")
    assert(states == 3, "three sections, not " .. states)
    assert(doc:find('"Turn in Further Concerns"', 1, true), "the next step")
    assert(not doc:find("Find the Lost Guards", 1, true), "one step under Up next")
    assert(not doc:find('"cut":true', 1, true), "nothing cut")
end)

test("100% text: Today as before (five sections, two next steps)", function()
    local doc = Preview("1.0", "1920x1080")
    assert((Fits(doc)), "fits")
    local states = Count(doc, "Completed") + Count(doc, "Current") + Count(doc, "Upcoming")
    assert(states == 5, "five sections, not " .. states)
    assert(doc:find("Find the Lost Guards", 1, true), "two steps under Up next")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
