-- Mount reminder (MountReminder.lua, 4.5). Run from the repo root: lua5.1 tests/mount_reminder_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "MountReminder.lua" })
local test, eq, Engine, player, fire = H.test, H.eq, H.Engine, H.player, H.fire
local MR = Engine.MountReminder
print("Mount reminder")

local base = { hasMount = true, yards = 400, now = 100 }
local function with(k, v) local s = {}; for a, b in pairs(base) do s[a] = b end; s[k] = v; return s end

test("on foot with a mount and a long way to go: remind", function()
    eq(MR.ShouldRemind(base), true, "remind")
end)

test("no reminder when it wouldn't help", function()
    eq(MR.ShouldRemind(with("hasMount", false)), false, "never ridden")
    eq(MR.ShouldRemind(with("mounted", true)), false, "mounted")
    eq(MR.ShouldRemind(with("combat", true)), false, "fighting")
    eq(MR.ShouldRemind(with("indoors", true)), false, "indoors")
    eq(MR.ShouldRemind(with("swimming", true)), false, "swimming")
    eq(MR.ShouldRemind(with("instance", true)), false, "in a dungeon")
    eq(MR.ShouldRemind(with("yards", 80)), false, "step close by")
    eq(MR.ShouldRemind(with("last", 70)), false, "reminded 30 s ago")
end)

local clock = 1000
GetTime = function() return clock end
local indoors = false
IsIndoors = function() return indoors end
IsMounted = function() return false end
local said = {}
local realPrint = print

test("a turn-in, then a few seconds later, the reminder", function()
    AetherGuideCharDB.travel = { mountSpeed = 14 }
    player.map, player.x, player.y = 1429, 0.1, 0.1
    local g = H.newGuide({ H.at("TURNIN", { questId = 900, x = 60, y = 10 }) })
    Engine:SelectGuide(g.id, 1)
    print = function(s) said[#said + 1] = s end
    fire("QUEST_TURNED_IN", 899)
    MR:Tick()
    eq(#said, 0, "not straight away")
    clock = clock + 4; MR:Tick()
    print = realPrint
    eq(#said, 1, "reminded")
    assert(said[1]:find("500 yards", 1, true), said[1])
end)

test("coming out of a cave counts too", function()
    said = {}
    clock = clock + 120
    indoors = true; MR:Tick()
    indoors = false; MR:Tick()
    clock = clock + 4
    print = function(s) said[#said + 1] = s end
    MR:Tick()
    print = realPrint
    eq(#said, 1, "reminded after the cave")
end)

test("the setting", function()
    eq(Engine:GetSetting("mountReminder"), true, "on by default")
end)

H.done()
