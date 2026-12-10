-- In-game changelog.
-- Run from the repo root: lua5.1 tests/changes_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Changes.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CH = Engine.Changes
print("AetherGuide changes")

test("versions are found, patch versions too", function()
    eq(CH.Find("3.5")[1], "3.5", "3.5"); eq(CH.Find("3.5.1")[1], "3.5", "3.5.1 finds 3.5")
    eq(CH.Find("3.50"), nil, "3.50 isn't 3.5"); eq(CH.Find("1.0"), nil, "not listed")
end)

test("newest first, and the current version is there", function()
    eq(CH.VERSIONS[1][1], "5.0", "5.0 first")
    eq(CH.VERSIONS[2][1], "4.5", "then 4.5")
    eq(Engine.Welcome == nil or Engine.Welcome.NEWS_VERSION == "4.5", true, "what's new matches")
end)

test("/ag changes runs", function()
    assert(pcall(Engine.slashCommands.changes.fn, ""), "all")
    assert(pcall(Engine.slashCommands.changes.fn, "3.6"), "one")
    assert(pcall(Engine.slashCommands.changes.fn, "9.9"), "unknown")
end)

H.done()
