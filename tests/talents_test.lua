-- Talent reminders (Talents.lua).
-- Run from the repo root: lua5.1 tests/talents_test.lua
local H = dofile("tests/harness.lua")({ "Talents.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local T = Engine.Talents
print("Talent tests")

local points, class, level = 0, "WARRIOR", 10
UnitCharacterPoints = function() return points end
UnitClass = function() return "Warrior", class end
UnitLevel = function() return level end

local out = {}
local realPrint = print
local function capture(fn) out = {}; print = function(s) out[#out + 1] = s end; fn(); print = realPrint; return out end

test("no line under the step without points to spend", function()
    points = 0
    eq(T:NoteLine(), nil, "nothing")
end)

test("points to spend: a line under the step, and a nudge on level up", function()
    points = 2
    eq(T:NoteLine():find("2 to spend", 1, true) ~= nil, true, T:NoteLine())
    local lines = capture(function() H.fire("PLAYER_LEVEL_UP", 11) end)
    eq(#lines, 1, "one chat line")
    eq(lines[1]:find("2 talent points", 1, true) ~= nil, true, lines[1])
    eq(lines[1]:find("Arms", 1, true) ~= nil, true, "the class's usual leveling tree")
end)

test("one point reads as one", function()
    points = 1
    eq(T:ChatLine(1, 10):find("a talent point to spend", 1, true) ~= nil, true, T:ChatLine(1, 10))
end)

test("a class guide's own talent plan wins", function()
    local g = H.newGuide({ H.at("TRAVEL") })
    g.class = "WARRIOR"
    g.talents = { { fromLevel = 10, toLevel = 19, text = "Deflection, then Tactical Mastery." } }
    eq(T:Suggestion(12), "Deflection, then Tactical Mastery.", "guide plan")
    eq(T:Suggestion(25):find("Arms", 1, true) ~= nil, true, "outside the plan's levels: the usual tree")
    g.talents = nil
end)

test("a class we don't know gets the nudge without a suggestion", function()
    class = "SKYBORNE"
    eq(T:Suggestion(12), nil, "no suggestion")
    eq(T:ChatLine(1, 12), "you have a talent point to spend (press N).", "nudge only")
    class = "WARRIOR"
end)

test("turned off: no line and no nudge", function()
    points = 3
    Engine:SetSetting("talentReminder", false)
    eq(T:NoteLine(), nil, "no line")
    eq(#capture(function() H.fire("PLAYER_LEVEL_UP", 12) end), 0, "no nudge")
    Engine:SetSetting("talentReminder", true)
end)

H.done()
