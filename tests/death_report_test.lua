-- Death report: what hit you before you died.
-- Run from the repo root: lua5.1 tests/death_report_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DeathReport.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local DR = Engine.DeathReport
print("AetherGuide death report")

local clock = 100
GetTime = function() return clock end
UnitGUID = function() return "Player-1" end
UnitName = function() return "Brave" end
GetRealZoneText = function() return "Westfall" end
local ev
CombatLogGetCurrentEventInfo = function() return unpack(ev, 1, 16) end
local function hit(sub, src, a12, a13, a14, a15, dest)
    ev = { 0, sub, false, "Creature-1", src, 0, 0, dest or "Player-1", "Brave", 0, 0, a12, a13, a14, a15 }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
end

test("hits on you are read from the combat log", function()
    local h = DR.Hit({ 0, "SWING_DAMAGE", false, "c", "Defias Thug", 0, 0, "me", "x", 0, 0, 35 }, "me")
    eq(h.source, "Defias Thug", "who"); eq(h.amount, 35, "how much"); eq(h.spell, nil, "a swing")
    h = DR.Hit({ 0, "SPELL_DAMAGE", false, "c", "Defias Conjurer", 0, 0, "me", "x", 0, 0, 133, "Fireball", 4, 60 }, "me")
    eq(h.spell, "Fireball", "spell"); eq(h.amount, 60, "amount")
    eq(DR.Hit({ 0, "SPELL_HEAL", false, "c", "x", 0, 0, "me" }, "me"), nil, "not damage")
    eq(DR.Hit({ 0, "SWING_DAMAGE", false, "c", "x", 0, 0, "other", "y", 0, 0, 5 }, "me"), nil, "not on you")
end)

test("a death prints a short report and keeps it for the account", function()
    hit("SWING_DAMAGE", "Defias Thug", 30)
    clock = 105
    hit("SPELL_DAMAGE", "Defias Conjurer", 133, "Fireball", 4, 60)
    hit("SWING_DAMAGE", "Someone Else", 99, nil, nil, nil, "Player-2")
    clock = 106
    hit("SWING_DAMAGE", "Defias Thug", 25)
    local out = {}
    local old = print; print = function(s) out[#out + 1] = s end
    fire("PLAYER_DEAD")
    print = old
    local rep = AetherGuideDB.deathReports[1]
    eq(rep.summary.total, 115, "damage"); eq(rep.summary.count, 2, "two enemies")
    eq(rep.summary.sources[1].name, "Defias Conjurer", "hardest hitter first")
    eq(rep.summary.killer.source, "Defias Thug", "killing blow")
    local text = table.concat(out, "\n")
    assert(text:find("Killing blow: Defias Thug, 25 damage.", 1, true), text)
    assert(text:find("Westfall", 1, true), "where")
    eq(#DR.hits, 0, "hits cleared")
end)

test("old hits fall out of the window", function()
    local s = DR.Summary({ { at = 1, source = "Old", amount = 10 }, { at = 50, source = "New", amount = 5 } }, 55)
    eq(s.total, 5, "only the recent hit")
    assert(pcall(Engine.slashCommands.deaths.fn, ""), "/ag deaths")
end)

test("a death with no hits seen is kept for /ag deaths but says nothing in chat", function()
    DR.hits = {}
    local out = {}
    local p = print; print = function(s) out[#out + 1] = s end
    local rep = DR:OnDeath(500)
    print = p
    eq(#out, 0, "quiet")
    eq(AetherGuideDB.deathReports[1], rep, "kept")
    local lines = table.concat(DR.Lines(rep), " ")
    assert(lines:find("No hits on you were recorded", 1, true), lines)
end)

H.done()
