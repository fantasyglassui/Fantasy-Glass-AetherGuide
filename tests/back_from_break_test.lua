-- Back from a break (#132): days away, the card's checks and when it shows.
-- Run from the repo root: lua5.1 tests/back_from_break_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Pace.lua", "RouteData.lua", "GrindSpots.lua", "QuestBank.lua", "BackFromBreak.lua" })
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
local BB = Engine.BackFromBreak
print("AetherGuide back from a break")

test("days away", function()
    eq(BB.DaysAway(0, 86400 * 9 + 5), 9, "nine days")
    eq(BB.DaysAway(nil, 100), nil, "never seen")
end)

local worn = { [5] = { 0, 100 }, [7] = { 10, 100 }, [8] = { 90, 100 } }
GetInventoryItemDurability = function(s) local d = worn[s]; if d then return d[1], d[2] end end
GetInventoryItemLink = function(_, s) return (s == 5 or s == 7 or s == 8) and "item:1" or nil end
local log = { { questID = 1, title = "Old one", level = 5 }, { questID = 2, title = "Fresh", level = 19 } }
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) return log[i] end

test("gear and grey quests", function()
    player.level = 20
    local g = BB:Gear()
    eq(g.broken, 1, "broken chest"); eq(g.worn, 1, "worn legs"); eq(g.empty, 6, "six empty")
    local grey = BB:GreyQuests()
    eq(#grey, 1, "one far under"); eq(grey[1].title, "Old one", "which")
end)

test("the card: route, gear, plan", function()
    local g = H.newGuide({ at("ACCEPT", { questId = 9 }) })
    g.minLevel = 22
    Engine:SelectGuide(g.id, 1)
    local text = table.concat(BB:Lines(12), "\n")
    assert(text:find("away 12 days", 1, true), text)
    assert(text:find("1 broken items", 1, true), text)
    assert(text:find("1 quests in your log are far under", 1, true), text)
    assert(text:find("2 levels under", 1, true), text)
end)

test("shown at login after a week, not after a day", function()
    AetherGuideCharDB.lastSeen = 1000
    eq(BB:OnLogin(1000 + 86400), nil, "a day")
    eq(BB:OnLogin(1000 + 86400 + 86400 * 8), 8, "eight days")
    Engine:SetSetting("backFromBreak", false)
    eq(BB:OnLogin(1000 + 86400 * 30), nil, "off")
    Engine:SetSetting("backFromBreak", true)
    assert(pcall(Engine.slashCommands.back.fn, ""), "/ag back")
end)

test("what changed while you were away: the version, your guide rebuilt, cooldowns ready", function()
    Engine.PRODUCT_VERSION = "5.0.0"
    local g = H.newGuide({ H.at("TRAVEL") })
    Engine:SelectGuide(g.id, 1)
    Engine.guideChecks = Engine.guideChecks or {}
    Engine.guideChecks.sources = { [g.id] = { built = "2026-12-10" } }
    local since = os.time({ year = 2026, month = 12, day = 1, hour = 12 })
    local text = table.concat(BB:Changed(since, "4.5.0"), "\n")
    assert(text:find("updated from 4.5.0 to 5.0.0", 1, true), text)
    assert(text:find("rebuilt on 2026-12-10", 1, true), text)
    eq(#BB:Changed(os.time({ year = 2026, month = 12, day = 11 }), "5.0.0"), 0, "same version, guide older than your last visit")
end)

H.done()
