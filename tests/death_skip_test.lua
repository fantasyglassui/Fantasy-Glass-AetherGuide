-- Death skip (DeathSkip.lua, 4.5). Run from the repo root: lua5.1 tests/death_skip_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Death.lua", "Guidance.lua", "DeathSkip.lua" })
local test, eq, Engine, player, fire = H.test, H.eq, H.Engine, H.player, H.fire
local DS = Engine.DeathSkip
print("Death skip")

local here, grave = { cont = 0, x = 0, y = 0 }, { cont = 0, x = 4000, y = 0 }

test("past deaths say where you come back", function()
    local list = {}
    DS.Record(list, here, grave, "Alliance")
    eq(DS.GraveFor(list, { cont = 0, x = 50, y = 0 }, "Alliance"), grave, "near the old death")
    eq(DS.GraveFor(list, { cont = 0, x = 900, y = 0 }, "Alliance"), nil, "too far from it")
    eq(DS.GraveFor(list, here, "Horde"), nil, "the other faction's")
    DS.Record(list, { cont = 0, x = 10, y = 0 }, { cont = 0, x = 1, y = 1 }, "Alliance")
    eq(#list, 1, "a death at the same spot replaces the old one")
end)

test("only when it's clearly quicker", function()
    local goal = { cont = 0, x = 4100, y = 0 }
    local a = DS.Advice(here, goal, grave, 4100 / 7, 7)
    assert(a, "advice")
    eq(math.floor(a.skip + 0.5), 74, "60 s plus 100 yards")
    eq(DS.Advice(here, goal, grave, 150, 7), nil, "travelling is about as quick")
    eq(DS.Advice(here, { cont = 0, x = 0, y = 500 }, grave, 500 / 7, 7), nil, "the graveyard is the wrong way")
end)

local ghost, dead = false, false
UnitIsGhost = function() return ghost end
UnitIsDeadOrGhost = function() return dead end
local clock = 100
GetTime = function() return clock end
C_Map.GetWorldPosFromMapPos = function(_, pos) return 0, { x = pos.x * 10000, y = pos.y * 10000 } end

test("dying and releasing teaches the graveyard", function()
    player.map, player.x, player.y = 1429, 0.05, 0.05
    dead = true; fire("PLAYER_DEAD")
    player.x, player.y = 0.45, 0.05
    clock = clock + 1 -- positions are read once per frame
    ghost = true; fire("PLAYER_ALIVE")
    dead, ghost = false, false
    eq(#DS.Log(), 1, "one death")
    eq(DS.Log()[1].grave.x, 4500, "the graveyard")
end)

test("the line: off by default, never for hardcore, only without sickness", function()
    player.x, player.y = 0.05, 0.05
    clock = clock + 1
    local step = H.at("TURNIN", { x = 46, y = 5 })
    eq(DS:Line(step), nil, "off by default")
    Engine:SetSetting("deathSkip", true)
    clock = clock + 5
    local line = DS:Line(step)
    assert(line and line:find("Quicker to die", 1, true), tostring(line))
    C_GameRules = { IsHardcoreActive = function() return true end }
    clock = clock + 5
    eq(DS:Line(step), nil, "hardcore character")
    C_GameRules = nil
    player.level = 20
    clock = clock + 5
    eq(DS:Line(step), nil, "resurrection sickness at 20")
    player.level = 10
end)

H.done()
