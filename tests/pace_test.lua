-- Your pace (Pace.lua). Run from the repo root: lua5.1 tests/pace_test.lua
local xp = { cur = 0, max = 7600, level = 10 }
function UnitXP() return xp.cur end
function UnitXPMax() return xp.max end
local now = 1000
local H = dofile("tests/harness.lua")({ "Panels.lua", "Pace.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local Pace = Engine.Pace
Pace.clock = function() return now end
UnitLevel = function() return xp.level end
print("Pace tests")

local function fresh(level, cur, max)
    xp.level, xp.cur, xp.max = level, cur, max
    AetherGuideCharDB.paceLog = {}
    Pace:Start()
end

test("rate needs two minutes and some experience", function()
    eq(Pace.Rate(1000, 60), nil, "too soon")
    eq(Pace.Rate(0, 3600), nil, "no xp")
    eq(Pace.Rate(5000, 1800), 10000, "per hour")
end)

test("time and experience read plainly", function()
    eq(Pace.FormatTime(30), "under a minute", "seconds")
    eq(Pace.FormatTime(38 * 60), "38m", "minutes")
    eq(Pace.FormatTime(2 * 3600 + 5 * 60), "2h 5m", "hours")
    eq(Pace.FormatTime(27 * 3600), "1d 3h", "days")
    eq(Pace.FormatXP(950), "950", "small")
    eq(Pace.FormatXP(12340), "12.3k", "thousands")
    eq(Pace.FormatXP(24000), "24k", "round thousands")
end)

test("experience to 60 adds up the levels left", function()
    eq(Pace.XPToReach(58, 2300, 202300, 60), 200000 + 209800, "58 to 60")
    eq(Pace.XPToReach(60, 0, 0, 60), 0, "at 60")
end)

test("levels the game showed us replace the table", function()
    AetherGuideDB.xpToLevel = { [59] = 100000 }
    eq(Pace.XPToReach(58, 0, 202300, 60), 302300, "learned 59")
    AetherGuideDB.xpToLevel = {}
end)

test("session counts experience across a level-up", function()
    fresh(10, 7000, 7600)
    now = now + 600
    xp.cur = 7500
    eq(Pace:Update(), 500, "same level")
    xp.level, xp.cur, xp.max = 11, 300, 8800
    eq(Pace:Update(), 400, "100 to finish 10, 300 into 11")
    eq(Pace:Session().xp, 900, "total")
    eq(AetherGuideDB.xpToLevel[11], 8800, "learned the new level")
end)

test("log keeps one entry per session, newest first, at most eight", function()
    fresh(20, 0, 23200)
    xp.cur = 100
    Pace:Update()
    Pace:SaveSession()
    Pace:SaveSession()
    eq(#Pace.Log(), 1, "upserted")
    for i = 1, 10 do
        Pace:Start()
        xp.cur = xp.cur + 10
        Pace:Update()
        Pace:Session().id = 5000 + i
        Pace:SaveSession()
    end
    eq(#Pace.Log(), 8, "trimmed")
    eq(Pace.Log()[1].id, 5010, "newest first")
end)

test("no experience, nothing saved", function()
    fresh(20, 0, 23200)
    Pace:SaveSession()
    eq(#Pace.Log(), 0, "empty")
end)

test("short session leans on recent sessions", function()
    fresh(20, 0, 23200)
    AetherGuideCharDB.paceLog = { { id = 1, seconds = 3600, xp = 20000 } }
    now = now + 300
    xp.cur = 1000
    Pace:Update()
    local rate, basis = Pace:EstimateRate()
    eq(basis, "recent sessions", "basis")
    eq(math.floor(rate), math.floor(21000 * 3600 / 3900), "blended")
    now = now + 600
    rate, basis = Pace:EstimateRate()
    eq(basis, "this session", "long enough")
    eq(rate, 1000 * 3600 / 900, "session rate")
end)

test("summary: next level and 60", function()
    fresh(59, 0, 209800)
    now = now + 3600
    xp.cur = 104900
    Pace:Update()
    local s = Pace:Summary()
    eq(s.rate, 104900, "rate")
    eq(math.floor(s.toNext + 0.5), 3600, "an hour to go")
    eq(math.floor(s.toTarget + 0.5), 3600, "60 is the next level")
    xp.level, xp.max = 60, 0
    eq(Pace:Summary().maxLevel, true, "top level")
    eq(Pace:NoteLine(), nil, "no note at the top")
end)

test("note line only when asked", function()
    fresh(10, 0, 7600)
    eq(Engine:GetSetting("paceNote"), false, "off by default")
    for _, line in ipairs(Engine:GetNoteLines({}, nil, 1)) do
        eq(line:find("Pace") == nil, true, "no pace line")
    end
    Engine:SetSetting("paceNote", true)
    local found
    for _, line in ipairs(Engine:GetNoteLines({}, nil, 1)) do if line:find("Pace") then found = line end end
    eq(found ~= nil, true, "pace line shown")
    Engine:SetSetting("paceNote", false)
end)

test("/ag pace is registered and logs print", function()
    eq(type(Engine.slashCommands.pace), "table", "slash")
    Engine.slashCommands.pace.fn("log", "pace log")
    Engine.slashCommands.pace.fn("reset", "pace reset")
    eq(#Pace.Log(), 0, "reset clears the log")
end)

test("logout saves the session", function()
    fresh(10, 0, 7600)
    now = now + 900
    xp.cur = 2000
    H.fire("PLAYER_LOGOUT")
    eq(Pace.Log()[1].xp, 2000, "saved")
    eq(Pace.Log()[1].seconds, 900, "time")
end)

H.done()
