-- 8.1 phase 06, the advanced Hardcore guardian: the incident log and heat map
-- (8052), near-death analysis (8053), survival milestones (8058) and area
-- history (8059).
-- Run from the repo root: lua5.1 tests/hardcore_incidents_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide: Hardcore incidents and milestones")

local level, hp, fighting, dead = 20, 100, false, false
function UnitLevel() return level end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitName(u) if u == "player" then return "Thalwyn" end end
UI.login()
function UnitHealth() return hp end
function UnitHealthMax() return 100 end
function UnitAffectingCombat() return fighting end
function UnitIsDeadOrGhost() return dead end
local clock = 1000
function GetTime() return clock end

local HI, SH, DR, DE = E.HardcoreIncidents, E.SurvivalHistory, E.DeathReport, E.DangerEvidence
local R = E.ReferenceWorld
R.PlayerPoint = function() return 1429, 0.42, 0.37 end

local printed = {}
local function Capture(fn)
    printed = {}
    local oldPrint, oldSay = print, E.Print
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; printed[#printed + 1] = table.concat(t, " ") end
    E.Print = function(_, text) printed[#printed + 1] = tostring(text) end
    local ok, err = pcall(fn)
    print, E.Print = oldPrint, oldSay
    if not ok then error(err, 2) end
    return table.concat(printed, "\n")
end
local function Slash(word, rest) return Capture(function() E.slashCommands[word].fn(rest or "") end) end
local function has(text, part) assert(tostring(text):find(part, 1, true), ("expected %q in:\n%s"):format(part, tostring(text))) end

test("loaded with no errors; its words are there", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    for _, w in ipairs({ "last", "here", "heat", "milestones", "record" }) do assert(SH.SUB[w], "no /ag survival " .. w) end
    local rules = {}
    for _, r in ipairs(E.HistoryBounds.RULES) do rules[r.path] = r end
    assert(rules.hcIncidents and rules.hcRetreats and rules.hcZoneNotes and rules["hcMilestones.got"], "bounded")
end)

-- 8052 / 8053 pure ---------------------------------------------------------------
test("who hit you: shares, levels, the hardest first, capped", function()
    local hits = { { source = "Gnoll", amount = 30, at = 5 }, { source = "Brute", amount = 60, at = 6 },
        { source = "Gnoll", amount = 10, at = 7 }, { source = "Old", amount = 500, at = 1 },
        { source = "A", amount = 1, at = 8 }, { source = "B", amount = 1, at = 8 }, { source = "C", amount = 1, at = 8 } }
    local foes, total, n = HI.Foes(hits, 4, nil, { Brute = { level = 25, elite = true } })
    eq(n, 5, "five hit you after t0"); eq(total, 103, "damage"); eq(#foes, 4, "four kept")
    eq(foes[1].n, "Brute", "hardest first"); eq(foes[1].l, 25, "level"); eq(foes[1].e, true, "elite")
    eq(foes[2].n, "Gnoll", "then"); eq(foes[2].d, 40, "summed")
    eq(#HI.Foes({}, 0), 0, "nothing")
    local ev = HI.Make("hard", { at = 9, level = 20, zone = "Westfall", map = 1436, x = 50, y = 40, questId = 12, rating = "high" },
        foes, total, n, 0.333, 7.6)
    eq(ev.by, "Brute", "cause"); eq(ev.be, true, "elite"); eq(ev.low, 0.33, "low"); eq(ev.dur, 8, "seconds"); eq(ev.nf, 5, "count")
    eq(ev.m, 1436, "map"); eq(ev.r, "high", "rating then")
    local list = {}
    for i = 1, 5 do HI.Push(list, { n = i }, 3) end
    eq(#list, 3, "capped"); eq(list[1].n, 3, "oldest gone")
end)

test("one incident in several records is shown once, from the richest", function()
    local mine = { { k = "close", at = 100, m = 1429, x = 40, y = 40, foes = { { n = "Hogger", d = 1 } } } }
    local surv = { { k = "close", at = 101, map = 1429, x = 40, y = 40, by = "Hogger" }, { k = "level", at = 50 },
        { k = "death", at = 500, map = 1436, x = 1, y = 1, zone = "Westfall" } }
    local evid = { { k = "c", at = 140, m = 1429, x = 40, y = 40 }, { k = "d", at = 530, m = 1436, x = 1, y = 1 },
        { k = "c", at = 900, m = 1, x = 2, y = 2 } }
    local all = HI.Merge(mine, surv, evid)
    eq(#all, 3, "three incidents")
    eq(all[1].src, "log", "the log's copy"); eq(all[2].src, "survival", "the death from the history")
    eq(all[2].zone, "Westfall", "with its zone"); eq(all[3].src, "evidence", "the other close call")
    eq(#HI.Merge(nil, nil, nil), 0, "nothing")
end)

test("near, heat and zones", function()
    local list = { { k = "death", m = 1, x = 10, y = 10 }, { k = "close", m = 1, x = 11, y = 12 }, { k = "hard", m = 1, x = 60, y = 60 },
        { k = "close", m = 2, x = 10, y = 10, zone = "Two" } }
    eq(#HI.Near(list, 1, 10, 10), 2, "two near"); eq(#HI.Near(list, 1, nil, 1), 0, "no place")
    local sq = HI.Heat(list, 1, 5)
    eq(#sq, 2, "two squares"); eq(sq[1].n, 2, "busiest"); eq(sq[1].deaths, 1, "a death"); eq(sq[1].x, 12.5, "centre")
    eq(sq[2].hard, 1, "a hard fight")
    local z = HI.Zones(list)
    eq(z[1].m, 1, "busiest zone"); eq(z[1].n, 3, "three"); eq(z[2].zone, "Two", "named")
end)

test("the analysis says what was recorded and what stands out", function()
    local ev = { k = "close", at = 1, lvl = 20, zone = "Duskwood", x = 42, y = 37, q = 7, step = 14, guide = "Duskwood 20-30",
        r = "high", low = 0.08, dur = 5, nf = 3, src = "log",
        foes = { { n = "Mor'Ladim", s = 0.62, l = 35, e = true }, { n = "Skeleton", s = 0.38, l = 22 } } }
    local text = table.concat(HI.Analyze(ev, { title = function() return "The Night Watch" end, when = function() return "today" end, near = 2 }), "\n")
    has(text, "Close call today in Duskwood (42, 37), at level 20.")
    has(text, "step 14 of Duskwood 20-30 (The Night Watch)")
    has(text, "Your health fell to 8%; the fight went on 5 seconds")
    has(text, "3 enemies hit you:"); has(text, "62% of the damage")
    has(text, "an elite was in the fight"); has(text, "enemies up to 15 levels over you")
    has(text, "rated high danger before you went"); has(text, "it went fast: 5 seconds")
    has(text, "2 other incidents near this spot"); has(text, "Recorded by your incident log.")
    local thin = table.concat(HI.Analyze({ k = "death", src = "evidence" }, {}), "\n")
    has(thin, "Death  in somewhere unknown."); has(thin, "What hit you wasn't recorded.")
    has(thin, "weren't recorded: /ag survival record on")
    has(table.concat(HI.Analyze({ k = "close", by = "Hogger", src = "survival" }, {}), "\n"), "What hit hardest: Hogger")
end)

-- 8052 recording -----------------------------------------------------------
test("nothing is recorded with the setting off", function()
    AetherGuideDB.hcIncidents = nil
    E:FireEvent("SURVIVAL_INCIDENT", { k = "close", at = 5 })
    eq(AetherGuideDB.hcIncidents, nil, "off: nothing")
end)

test("with it on: close calls with who hit you, and hard fights", function()
    has(Slash("survival", "record on"), "Recording dangerous fights")
    eq(E:GetSetting("recordIncidents"), true, "on")
    DR.hits = { { source = "Hogger", amount = 70, at = 995 }, { source = "Gnoll", amount = 30, at = 996 } }
    DE.units = { Hogger = { level = 11, elite = true } }
    SH.state = nil
    fighting, hp = true, 15; clock = 997
    UI.fire("UNIT_HEALTH", "player")
    if not SH.state then SH:OnHealth() end
    clock = 1003; hp = 60
    SH:OnHealth()
    local log = AetherGuideDB.hcIncidents
    assert(log and #log >= 1, "kept")
    local ev = log[#log]
    eq(ev.k, "close", "a close call"); eq(ev.by, "Hogger", "who hit hardest"); eq(ev.be, true, "elite")
    eq(#ev.foes, 2, "both"); eq(ev.nf, 2, "count"); eq(ev.m, 1429, "where")
    -- a hard fight: under 40% but not a close call
    local before = #log
    HI.hard = nil; SH.state = nil
    hp = 35; clock = 1100
    HI:OnHealth()
    assert(HI.hard, "hard fight started")
    fighting = false
    UI.fire("PLAYER_REGEN_ENABLED")
    eq(#log, before + 1, "one more"); eq(log[#log].k, "hard", "a hard fight"); eq(log[#log].low, 0.35, "lowest")
    hp, fighting = 100, false
end)

test("/ag survival last, here and heat", function()
    HI:Changed()
    local out = Slash("survival", "last")
    has(out, "Hard fight"); has(out, "Recorded by your incident log")
    has(Slash("survival", "last 2"), "Close call")
    has(Slash("survival", "last 99"), "Only")
    local here = Slash("survival", "here")
    has(here, "1 close calls and 1 hard fights")
    has(Slash("survival", "here Nowhere"), "No incidents recorded in Nowhere")
    has(Slash("survival", "heat"), "Busiest spots in")
    has(Slash("survival", "record"), "kept")
    has(Slash("survival", "record clear"), "cleared")
    eq(AetherGuideDB.hcIncidents, nil, "cleared")
    has(Slash("survival", "record off"), "Not recording")
    HI:Changed()
end)

-- 8058 ---------------------------------------------------------------------
test("milestones from facts, newly reached ones once", function()
    local reached, nextList = HI.Milestones({ level = 25, close = 6, runs = 0, full = 0, zones = 4 })
    eq(#reached, 4, "level 10, 20, close 1, 5")
    local kinds = {}
    for _, x in ipairs(nextList) do kinds[x.m.kind] = x end
    eq(kinds.level.m.n, 30, "next level"); eq(kinds.close.have, 6, "how far"); eq(kinds.runs.m.n, 1, "first run")
    eq(HI.MilestoneText(reached[1]), "Survived to level 10", "text")
    local new = HI.NewlyReached({ level = 25 }, { level10 = 1 })
    eq(#new, 1, "only level 20 new"); eq(new[1].id, "level20", "id")
    eq(#HI.Milestones(nil), 0, "nothing known")
end)

test("announced once on a Hardcore character; the first check is quiet", function()
    AetherGuideCharDB.hcMilestones = nil
    E.SafeWay.IsHardcore = function() return false end
    eq(#HI:CheckMilestones(30), 0, "not hardcore, not asked: nothing")
    eq(AetherGuideCharDB.hcMilestones, nil, "nothing saved")
    E.SafeWay.IsHardcore = function() return true end
    local out = Capture(function() eq(#HI:CheckMilestones(30), 0, "first check quiet") end)
    eq(out, "", "said nothing")
    assert(AetherGuideCharDB.hcMilestones.got.level30, "but noted")
    out = Capture(function() eq(#HI:CheckMilestones(40), 1, "level 40 is new") end)
    has(out, "Survival milestone: Survived to level 40.")
    eq(#HI:CheckMilestones(40), 0, "once")
    AetherGuideCharDB.dungeonRuns = { { full = true }, { full = false } }
    level = 40
    local list = Slash("survival", "milestones")
    has(list, "Survival milestones:"); has(list, "Cleared your first dungeon in full"); has(list, "Next:")
    AetherGuideCharDB.dungeonRuns = nil
    E.SafeWay.IsHardcore = function() return false end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
