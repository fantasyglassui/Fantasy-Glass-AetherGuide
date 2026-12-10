-- Pause reminders (BreakReminder.lua). Run from the repo root: lua5.1 tests/break_reminder_test.lua
local H = dofile("tests/harness.lua")({ "BreakReminder.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local BR = Engine.BreakReminder
print("Break reminder tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end
local function Play(seconds, afk, fighting)
    local n = 0
    Quiet(function()
        for _ = 1, math.floor(seconds / 30) do if BR:Tick(30, afk, fighting) then n = n + 1 end end
    end)
    return n
end

test("off at first: never reminds", function()
    eq(BR:Minutes(), 0, "off")
    eq(Play(5 * 3600), 0, "five hours, nothing")
end)

test("every hour of play, once each hour", function()
    Engine:SetSetting("breakReminder", 60)
    eq(Play(59 * 60), 0, "not yet")
    eq(Play(60), 1, "at the hour")
    assert(said[1]:find("an hour", 1, true), said[1])
    eq(Play(60 * 60), 1, "next hour again")
end)

test("time away doesn't count, and ten minutes away is a break", function()
    BR:Reset()
    eq(Play(50 * 60), 0, "50 minutes")
    eq(Play(5 * 60, true), 0, "five minutes away")
    eq(Play(9 * 60), 0, "away time didn't count: 59 minutes played")
    eq(Play(60), 1, "the hour")
    eq(Play(50 * 60), 0, "50 more")
    eq(Play(10 * 60, true), 0, "a ten minute break")
    eq(Play(50 * 60), 0, "the clock started again")
end)

test("waits until the fight is over", function()
    BR:Reset()
    eq(Play(60 * 60, false, true), 0, "fighting at the hour")
    eq(Play(30), 1, "right after the fight")
end)

test("two hours: says how long", function()
    Engine:SetSetting("breakReminder", 120)
    eq(Play(2 * 3600), 1, "once")
    assert(said[1]:find("2 hours", 1, true), said[1])
    Engine:SetSetting("breakReminder", 0)
end)

H.done()
