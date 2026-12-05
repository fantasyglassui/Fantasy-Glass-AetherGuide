-- Farm comparison.
-- Run from the repo root: lua5.1 tests/farm_compare_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "FarmCompare.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local FC = Engine.FarmCompare
print("AetherGuide farm comparison")

test("farms are combined and ranked by gold an hour", function()
    local list = FC.Compare({
        { id = "a", minutes = 30, revenue = 30000, cost = 0 },     -- 6g/h
        { id = "a", minutes = 30, revenue = 10000, cost = 0 },     -- together 4g/h
        { id = "b", minutes = 60, revenue = 90000, cost = 10000 }, -- 8g/h
        { id = "c", minutes = 0, revenue = 5, cost = 0 },          -- no time: left out
    })
    eq(#list, 2, "two farms"); eq(list[1].id, "b", "b first")
    eq(list[1].perHour, 80000, "8g an hour"); eq(list[2].runs, 2, "a has two runs"); eq(list[2].perHour, 40000, "4g an hour")
end)

test("/ag farms runs with and without runs", function()
    assert(pcall(Engine.slashCommands.farms.fn, ""), "empty")
    AetherGuideCharDB.adventure = { farms = { { id = "x", minutes = 10, revenue = 100, cost = 0 } } }
    assert(pcall(Engine.slashCommands.farms.fn, ""), "with runs")
end)

H.done()
