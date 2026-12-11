-- 6.0 phase 10, the quality-of-life companion: town visit, departure
-- checklist, notebook, interruption recovery, login and daily briefings,
-- screenshot journal and focus mode.
-- Run from the repo root: lua5.1 tests/companion_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
for _, f in ipairs({ "TownVisit.lua", "Departure.lua", "Notebook.lua", "Resume.lua", "LoginBriefing.lua",
    "ScreenshotJournal.lua", "FocusMode.lua" }) do
    assert(loadfile(f))("AetherGuide", {})
end
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide companion")

local function said(fn)
    local out, old = {}, print
    print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end out[#out + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = old
    assert(ok, err)
    return table.concat(out, "\n")
end
local function slash(word, rest) return said(function() Engine.slashCommands[word].fn(rest or "") end) end

---------------------------------------------------------------------------
-- 6075 Town visit
---------------------------------------------------------------------------
local TV = Engine.TownVisit

test("town: the shortest order is found, ending near the route", function()
    local stops = { { name = "A", x = 10, y = 0 }, { name = "B", x = 30, y = 0 }, { name = "C", x = 20, y = 0 } }
    local order, yards = TV.Order({ x = 0, y = 0 }, stops, 100, 100)
    eq(order[1].name .. order[2].name .. order[3].name, "ACB", "walk along the line")
    eq(math.floor(yards + 0.5), 30, "yards")
    -- Ending back near the start flips nothing worse than walking there.
    local back = TV.Order({ x = 0, y = 0 }, stops, 100, 100, { x = 0, y = 0 })
    eq(#back, 3, "all stops")
    -- Many stops: nearest first, then improved; every stop once.
    local many = {}
    for i = 1, 9 do many[i] = { name = tostring(i), x = (i * 37) % 100, y = (i * 53) % 100 } end
    local got = TV.Order({ x = 0, y = 0 }, many, 100, 100)
    local seen = {}
    for _, s in ipairs(got) do seen[s.name] = true end
    for i = 1, 9 do assert(seen[tostring(i)], "stop " .. i) end
end)

test("town: needs go to the nearest fitting NPC, joined at the same NPC", function()
    local npcs = {
        { name = "Smith", kind = "vendor", sub = "Armorer", x = 50, y = 50, repair = true },
        { name = "Inn", kind = "vendor", sub = "Innkeeper", x = 52, y = 50 },
        { name = "Far Inn", kind = "vendor", sub = "Innkeeper", x = 90, y = 90 },
        { name = "Mage", kind = "trainer", sub = "Mage Trainer", x = 48, y = 50 },
        { name = "Priest", kind = "trainer", sub = "Priest Trainer", x = 49, y = 50 },
    }
    local plan = TV.Plan({ repair = 40, junk = 3, food = true, train = true, ammo = true }, npcs, { x = 50, y = 49 }, 1000, 1000,
        { class = "MAGE" })
    eq(#plan.stops, 3, "smith (repair + sell), inn, mage")
    local byName = {}
    for _, s in ipairs(plan.stops) do byName[s.name] = s end
    eq(#byName.Smith.tasks, 2, "repair and sell at one NPC")
    assert(byName.Inn and not byName["Far Inn"], "the nearer inn")
    assert(byName.Mage and not byName.Priest, "your class's trainer")
    eq(plan.missing[1], "ammo", "no ammo seller here")
    local lines = TV.Lines(plan)
    assert(lines[1]:find("3 stops", 1, true), lines[1])
    assert(lines[#lines]:find("ammo", 1, true), lines[#lines])
    local none = TV.Plan({}, npcs, { x = 50, y = 50 }, 1000, 1000, {})
    eq(#none.stops, 0, "nothing to do")
end)

test("town: skipped stops and the bank and mailbox", function()
    local plan = TV.Plan({ bank = 2, mail = true }, {}, { x = 0, y = 0 }, 1000, 1000,
        { bank = { x = 10, y = 10 }, mailbox = { x = 5, y = 5 } })
    eq(plan.stops[1].name, "Mailbox", "nearest first")
    assert(plan.stops[1].tasks[1]:find("mail", 1, true))
    local skipped = TV.Plan({ bank = 2 }, {}, { x = 0, y = 0 }, 1000, 1000, { bank = { x = 10, y = 10 }, skip = { Bank = true } })
    eq(#skipped.stops, 0, "left out"); eq(skipped.missing[1], "bank", "said as missing")
end)

test("town: training is due from saved prices only", function()
    eq(TV.TrainDue(10, { [10] = 100, [12] = 200 }, 8), true, "level 10 not trained yet")
    eq(TV.TrainDue(10, { [10] = 100 }, 10), false, "already trained at 10")
    eq(TV.TrainDue(11, {}, 0), false, "no prices: no guess")
    eq(TV.Sells("General Supplies", "food"), true); eq(TV.Sells("Bowyer", "ammo"), true)
    eq(TV.Sells("Weaponsmith", "food"), false)
end)

---------------------------------------------------------------------------
-- 6074 Departure checklist
---------------------------------------------------------------------------
local DC = Engine.Departure

test("departure: misses and notes", function()
    local items = DC.Check({ durability = 30, free = 2, food = { { kind = "water", have = 2, target = 20 } },
        pickups = { "Bounty" }, handins = {}, logUsed = 19, logMax = 20, pickupsAhead = 3, hasHearth = true, hearthLeft = 0 })
    local miss = DC.Misses(items)
    eq(table.concat(miss, ","), "repair,food,bag space,pickups,quest log room", "the misses in order")
    local hearth = items[#items]
    eq(hearth.ok, nil, "the Hearthstone is a note"); assert(hearth.text:find("ready", 1, true))
    local fine = DC.Check({ durability = 90, free = 10, food = {}, logUsed = 5, logMax = 20, pickupsAhead = 2 })
    eq(#DC.Misses(fine), 0, "all set")
end)

---------------------------------------------------------------------------
-- 6076 Notebook
---------------------------------------------------------------------------
local NB = Engine.Notebook

test("notebook: guide, zone, spot and step notes in one list", function()
    AetherGuideDB.notebook = nil
    NB:SetGuide("g1", "  do the cave last  ", "Elwynn")
    NB:SetZone(1429, "watch for Hogger", "Elwynn Forest")
    NB:AddPlace(1429, 0.42, 0.65, "nice view", "Elwynn Forest")
    local all = NB.Entries(NB.Store(), { g1 = { ["ACCEPT:7"] = "bring 2 bandages", ["#4"] = "jump down" } },
        function(id) return id == "g1" and "Elwynn" or nil end, function() return "A Threat Within" end)
    eq(#all, 5, "five notes")
    eq(all[1].kind, "guide"); eq(all[1].text, "do the cave last", "trimmed")
    eq(all[3].where, "Elwynn Forest 42.0, 65.0", "spot place")
    local steps = {}
    for _, r in ipairs(all) do if r.kind == "step" then steps[#steps + 1] = r.where end end
    assert(table.concat(steps, "|"):find("A Threat Within", 1, true), "quest steps by quest name")
    eq(#NB.Find(all, "HOGGER"), 1, "find ignores case")
    eq(#NB.Find(all, "elwynn view"), 1, "every word")
    eq(NB:SetGuide("g1", "   "), nil, "empty clears")
    eq(NB.Store().guides.g1, nil, "cleared")
end)

test("notebook: capped, oldest first out", function()
    AetherGuideDB.notebook = nil
    for i = 1, NB.MAX + 5 do NB:AddPlace(1, 0.1, 0.1, "n" .. i) end
    eq(#NB.Store().places, NB.MAX, "capped"); eq(NB.Store().places[1].text, "n6", "oldest dropped")
    local zones = {}
    for i = 1, NB.MAX + 2 do zones[i] = { text = "z", t = i } end
    NB.Trim(zones)
    local n = 0
    for _ in pairs(zones) do n = n + 1 end
    eq(n, NB.MAX, "keyed notes capped"); eq(zones[1], nil, "oldest gone")
    local out = slash("notebook", "clear")
    assert(out:find("cleared", 1, true), out)
    eq(AetherGuideDB.notebook, nil, "gone")
end)

---------------------------------------------------------------------------
-- 6077 Interruption recovery
---------------------------------------------------------------------------
local RS = Engine.Resume

test("resume: when the card shows", function()
    local now = 1000000
    eq(RS.Why({ t = now - 60, clean = false }, now, 7), "cut", "stopped without a log out")
    eq(RS.Why({ t = now - 60, clean = true }, now, 7), nil, "a short, clean stop")
    eq(RS.Why({ t = now - 3 * 3600, clean = true }, now, 7), "long", "a long break")
    eq(RS.Why({ t = now - 8 * 86400, clean = false }, now, 7), nil, "Back from a break has it")
    eq(RS.Why(nil, now, 7), nil, "nothing kept")
    eq(RS.Ago(3 * 3600 + 20 * 60), "3 h 20 min"); eq(RS.Ago(90), "1 min"); eq(RS.Ago(3 * 86400), "3 days")
end)

test("resume: the card says where you were", function()
    local old = { t = 0, guide = "g1", idx = 12, title = "Elwynn", what = "Kill wolves", instance = "The Deadmines",
        map = 1429, x = 0.4, y = 0.6, zone = "Elwynn Forest", arrow = { label = "Mine" } }
    local lines = RS.Lines(old, "cut", 600, { guide = "g1", idx = 13, inside = false, objectives = { "Wolves 3/8" }, townStops = 2 })
    local text = table.concat(lines, "\n")
    for _, want in ipairs({ "without a log out", "Elwynn, step 12: Kill wolves", "takes you back", "So far: Wolves 3/8",
        "inside The Deadmines", "Elwynn Forest (40, 60)", "points the arrow back", "pointed at Mine", "2 stops" }) do
        assert(text:find(want, 1, true), want .. " in:\n" .. text)
    end
    local same = table.concat(RS.Lines(old, "long", 600, { guide = "g1", idx = 12, inside = true, dist = 10 }), "\n")
    assert(not same:find("takes you back", 1, true), "still on the same step")
    assert(not same:find("inside", 1, true), "still inside")
    assert(not same:find("points the arrow back", 1, true), "close by")
end)

test("resume: the note is off until turned on, and clean stops are marked", function()
    AetherGuideCharDB.resumePoint = nil
    RS.started = false
    RS:Update()
    eq(AetherGuideCharDB.resumePoint, nil, "off: nothing kept")
    Engine:SetSetting("interruptionRecovery", true)
    RS:Update()
    local rp = AetherGuideCharDB.resumePoint
    assert(rp and rp.t, "kept"); eq(rp.clean, false, "not a clean stop yet")
    RS.intent = "logout"
    H.fire("PLAYER_LOGOUT")
    eq(AetherGuideCharDB.resumePoint.clean, true, "a log out you asked for")
    slash("resume", "clear")
    eq(AetherGuideCharDB.resumePoint, nil, "forgotten")
    Engine:SetSetting("interruptionRecovery", false)
    RS.intent = nil
end)

---------------------------------------------------------------------------
-- 6073 / 6079 Briefings
---------------------------------------------------------------------------
local LB = Engine.LoginBriefing

test("login briefing: what changed and what first", function()
    local ch = LB.Changes({ rested = 0, guide = "g1", idx = 5 }, { rested = 1500, maxXP = 3000, level = 20, guide = "g1", idx = 7 },
        { changed = { "AetherGuide was updated." }, mail = true })
    local text = table.concat(ch, "\n")
    assert(text:find("now 50% of a level", 1, true), text)
    assert(text:find("from 5 to 7", 1, true), text)
    assert(text:find("updated", 1, true) and text:find("mail", 1, true), text)
    eq(#LB.Changes({ guide = "a", title = "A" }, { guide = "b", title = "B", level = 60 }), 1, "guide changed")
    assert(LB.First({ dead = true }):find("body", 1, true))
    assert(LB.First({ durability = 10, free = 0 }):find("repair", 1, true), "repairs come before bags")
    assert(LB.First({ free = 0 }):find("bags", 1, true))
    assert(LB.First({ banked = 4 }):find("4 finished", 1, true))
    assert(LB.First({ banked = 1, townStops = 2 }):find("town", 1, true))
    eq(LB.First({ step = "Kill wolves" }), "First: Kill wolves")
end)

test("login briefing: the note is kept at log out only with it on", function()
    AetherGuideCharDB.lastSession = nil
    H.fire("PLAYER_LOGOUT")
    eq(AetherGuideCharDB.lastSession, nil, "off: nothing kept")
    Engine:SetSetting("loginBriefing", true)
    H.fire("PLAYER_LOGOUT")
    assert(AetherGuideCharDB.lastSession and AetherGuideCharDB.lastSession.t, "kept")
    local out = slash("brief")
    assert(out:find("Since you last played", 1, true), out)
    assert(out:find("First:", 1, true), out)
    slash("brief", "clear")
    eq(AetherGuideCharDB.lastSession, nil, "forgotten")
    Engine:SetSetting("loginBriefing", false)
end)

test("daily briefing: once a day, and its items", function()
    Engine:SetSetting("dailyBriefing", true)
    AetherGuideCharDB.briefDay = nil
    local out = said(function() LB:OnLogin() end)
    assert(out:find("Today", 1, true), out)
    local again = said(function() LB:OnLogin() end)
    eq(again, "", "not twice the same day")
    for _, it in ipairs(LB.Items()) do assert(it.text and it.tip, "a chip with a tooltip") end
    Engine:SetSetting("dailyBriefing", false)
end)

---------------------------------------------------------------------------
-- 6078 Screenshot journal
---------------------------------------------------------------------------
local SJ = Engine.ScreenshotJournal

test("journal: off until turned on, then each screenshot is an entry", function()
    AetherGuideCharDB.screenshotLog = nil
    H.fire("SCREENSHOT_SUCCEEDED")
    eq(#SJ.List(), 0, "off: nothing kept")
    Engine:SetSetting("screenshotJournal", true)
    H.fire("PLAYER_LEVEL_UP", 11)
    H.fire("SCREENSHOT_SUCCEEDED")
    local e = SJ.List()[1]
    assert(e and e.t, "an entry"); eq(e.level, 10, "level"); eq(e.levelUp, true, "just after a level up")
    local lines = table.concat(SJ.Lines(e), "\n")
    assert(lines:find("file time " .. SJ.FileTime(e.t), 1, true), lines)
    slash("screenshots", "note a nice sunset")
    eq(e.caption, "a nice sunset", "caption on the newest")
    eq(#SJ.Find(SJ.List(), "SUNSET"), 1, "found")
    local out = slash("screenshots")
    assert(out:find("page 1 of 1", 1, true), out)
    eq(#SJ.Items(), 1, "on the dashboard")
    slash("screenshots", "clear")
    eq(#SJ.List(), 0, "cleared")
    Engine:SetSetting("screenshotJournal", false)
end)

test("journal: capped, newest is number one", function()
    local list = {}
    for i = 1, SJ.MAX + 3 do SJ.Add(list, { t = i }) end
    eq(#list, SJ.MAX, "capped"); eq(list[1].t, 4, "oldest dropped")
    eq(SJ.At(list, 1).t, SJ.MAX + 3, "newest first"); eq(SJ.At(list, 0), nil, "no entry 0")
    eq(SJ.FileTime(0):match("^%d%d%d%d%d%d_%d%d%d%d%d%d$") ~= nil, true, "MMDDYY_HHMMSS")
end)

---------------------------------------------------------------------------
-- 6080 Focus mode
---------------------------------------------------------------------------
local FM = Engine.FocusMode

test("focus: changes only what it must and puts back exactly that", function()
    local values = { minimalMode = false, sidePanel = true, chatHelpers = true, trackerChips = false }
    local has = function(k) return values[k] ~= nil end
    local get = function(k) return values[k] end
    local change = FM.ToChange(has, get)
    eq(change.minimalMode, true); eq(change.sidePanel, false); eq(change.chatHelpers, false)
    eq(change.trackerChips, nil, "already off: left alone")
    local saved = { minimalMode = false, sidePanel = true, chatHelpers = true }
    for k, v in pairs(change) do values[k] = v end
    values.sidePanel = true -- you turned it back on yourself meanwhile
    local back = FM.ToRestore(saved, get)
    eq(back.minimalMode, false); eq(back.chatHelpers, true)
    eq(back.sidePanel, nil, "your own change is kept")
end)

test("focus: on and off through the setting, timed and by step", function()
    if not Engine:GetSettingDef("minimalMode") then -- Personal.lua's, not loaded here
        Engine:RegisterSetting({ key = "minimalMode", section = "display", default = false, label = "Minimal mode", tooltip = "x" })
    end
    AetherGuideDB.minimalMode, AetherGuideDB.focusSaved = nil, nil
    slash("focus")
    eq(Engine:GetSetting("focusMode"), true, "on")
    eq(Engine:GetSetting("minimalMode"), true, "minimal mode on")
    slash("focus", "off")
    eq(Engine:GetSetting("focusMode"), false, "off")
    eq(Engine:GetSetting("minimalMode"), false, "minimal mode back off")
    eq(AetherGuideDB.focusSaved, nil, "nothing left over")
    slash("focus", "30")
    assert(AetherGuideDB.focusUntil, "timed")
    eq(FM:Expired(AetherGuideDB.focusUntil - 1), false); eq(FM:Expired(AetherGuideDB.focusUntil), true, "time's up")
    slash("focus", "off")
    eq(AetherGuideDB.focusUntil, nil, "cleared")
    local out = slash("focus", "999")
    assert(out:find("between 1 and", 1, true), out)
end)

H.done()
