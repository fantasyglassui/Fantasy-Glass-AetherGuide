-- 8.3 Aether Journey Challenges: your own challenge rules (ChallengeRules.lua).
-- Run from the repo root: lua5.1 tests/challenge_rules_test.lua
local H = dofile("tests/harness.lua")({ "RouteCodec.lua", "Pace.lua", "RunHistory.lua", "Challenges.lua", "Feats.lua",
    "GuideGenerator.lua", "GuideGeneratorMore.lua", "ChallengeRules.lua" })
local test, eq, fire, E = H.test, H.eq, H.fire, H.Engine
local CR, Ch, FT, GEN = E.ChallengeRules, E.Challenges, E.Feats, E.GuideGen
print("AetherGuide 8.3 challenge rules")

AetherGuideCharDB = AetherGuideCharDB or {}
AetherGuideDB = AetherGuideDB or {}
local said = {}
local function quiet(fn, ...)
    local p, ep = print, E.Print
    said = {}
    print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
    E.Print = function(_, t) said[#said + 1] = tostring(t) end
    local ok, err = pcall(fn, ...)
    print, E.Print = p, ep
    assert(ok, err)
end
local function saidHas(text)
    for _, s in ipairs(said) do if s:find(text, 1, true) then return true end end
    return false
end
local function reader(values, deaths, now)
    return { now = now or 100, deaths = deaths or 0, get = function(c) return values[c] end }
end
local function reset() AetherGuideCharDB.challengeRuns = nil; AetherGuideDB.challengeRecords = nil; AetherGuideDB.challengeDefs = nil end

-- 8211 rules ---------------------------------------------------------------
test("rules: known words only, sorted, duplicates once; covers expand", function()
    local r = CR.ParseRules("noflights, nohearth noflights")
    eq(#r, 2, "two"); eq(r[1], "noflights", "sorted"); eq(r[2], "nohearth", "sorted")
    local bad, why, word = CR.ParseRules("noflights nofligths")
    eq(bad, nil, "a typo is refused"); eq(why, "rule", "why"); eq(word, "nofligths", "which word")
    eq(#CR.ParseRules(""), 0, "no rules is fine")
    local set = CR.Expand({ "selffound" })
    eq(set.noah and set.notrade and set.nomail and true, true, "self-found covers the auction house, trades and mail")
    for _, id in ipairs(CR.RULE_ORDER) do assert(CR.RULES[id] and CR.HOW[CR.RULES[id].how], id .. " has a known watch level") end
    eq(CR.RULES.noboats.how, "honour", "boats can't be seen")
end)

test("parse a whole challenge: name, rules and feat goals", function()
    local def = CR.Parse("Long walk = noflights nohearth; level 30; finds 40")
    eq(def.name, "Long walk", "name"); eq(#def.rules, 2, "rules"); eq(#def.goals, 2, "goals")
    eq(def.goals[1].c, "level", "goal counter"); eq(def.goals[2].target, 40, "target")
    eq(select(2, CR.Parse("= noflights")), "name", "no name")
    eq(select(2, CR.Parse("X = noflights; level 99")), "cap", "a goal past its cap")
    eq(select(2, CR.Parse("X = ")), "empty", "nothing to do")
    eq(CR.Parse("Rules only = solo").name, "Rules only", "rules without milestones are fine")
    eq(CR.Parse("Pipe|name = solo").name:find("|", 1, true), nil, "no pipes in names")
end)

-- 8219 sharing ---------------------------------------------------------------
test("share text: round trip, checksum, size and content checks", function()
    local def = CR.Parse("Herbal road = noah selffound; skill herbalism 150; level 20 nodeaths")
    local text = assert(CR.Export(def))
    eq(text:sub(1, 6), "AGCH1:", "prefix")
    local back = assert(CR.Import("  " .. text .. "  "))
    eq(back.name, "Herbal road", "name")
    eq(#back.rules, 2, "rules"); eq(back.goals[1].what, "Herbalism", "profession kept")
    eq(back.goals[2].nodeaths, true, "no deaths kept")
    local tampered = text:gsub("Herbal", "HerbaL")
    eq(select(2, CR.Import(tampered)), "damaged", "changed text fails the checksum")
    eq(select(2, CR.Import("AGFEAT1:x=finds 5")), "text", "not a challenge")
    eq(select(2, CR.Import(string.rep("A", CR.SHARE_MAX + 1))), "long", "too long")
    -- A well-formed string with a rule that doesn't exist is refused.
    local SC = E.ShareCodec
    local body = SC.encode({ v = 1, name = "Bad", rules = { "nolag" }, goals = {}, theme = "custom" })
    eq(select(2, CR.Import("AGCH1:" .. SC.checksum(body) .. ":" .. body)), "rule", "unknown rule")
    body = SC.encode({ v = 1, name = "Bad", rules = { "solo" }, goals = { "level 900" }, theme = "custom" })
    eq(select(2, CR.Import("AGCH1:" .. SC.checksum(body) .. ":" .. body)), "goal", "a goal the feats can't read")
    body = SC.encode({ v = 2, name = "Future", rules = { "solo" }, goals = {} })
    eq(select(2, CR.Import("AGCH1:" .. SC.checksum(body) .. ":" .. body)), "damaged", "unknown version")
end)

-- 8212 / 8216 / 8217 / 8218 generator ---------------------------------------
test("campaigns made for you fit the theme and the rules", function()
    local read = reader({ finds = 10, mastered = 1, rares = 2 })
    local lvl = assert(CR.Generate("level", nil, { level = 14, read = read }))
    eq(lvl.goals[1].target, 20, "next ten levels"); eq(lvl.goals[2].c, "quests", "and quests")
    local noq = assert(CR.Generate("level", { "noquests" }, { level = 14, read = read }))
    eq(noq.goals[2].c, "finds", "no quests: finds instead"); eq(noq.rules[1], "noquests", "rule kept")
    eq(select(2, CR.Generate("level", nil, { level = 60, read = read })), "done", "nothing past 60")
    local zone = assert(CR.Generate("zone", { "noquests" }, { map = 1429, zone = "Elwynn", read = read,
        parts = { quests = { done = 1, total = 9 }, explore = { done = 2, total = 12 }, rares = { done = 0, total = 0 } } }))
    eq(#zone.goals, 1, "no quests: just the areas"); eq(zone.goals[1].c, "zoneareas", "areas")
    eq(select(2, CR.Generate("zone", nil, { read = read })), "zone", "zone needed")
    -- 8216
    local prof = assert(CR.Generate("profession", nil, { read = read, profs = { { name = "Mining", skill = 80 }, { name = "Cooking", skill = 300 } } }))
    eq(#prof.goals, 1, "maxed profession left out"); eq(prof.goals[1].target, 150, "next rank"); eq(prof.goals[1].what, "Mining", "which")
    eq(prof.rules[1], "noah", "profession theme: make it yourself")
    eq(select(2, CR.Generate("profession", nil, { read = read, profs = {} })), "profs", "no professions")
    -- 8217
    local ex = assert(CR.Generate("explore", nil, { read = read, map = 1429, parts = { explore = { done = 3, total = 10 } } }))
    eq(ex.goals[1].target, 35, "25 more finds"); eq(ex.goals[2].c, "zoneareas", "areas of the zone")
    eq(CR.Expand(ex.rules).noquests, true, "exploration only: no quests")
    -- 8218
    local tr = assert(CR.Generate("travel", nil, { level = 58, read = read }))
    eq(tr.goals[1].target, 60, "capped at 60"); eq(CR.Expand(tr.rules).noflights and CR.Expand(tr.rules).nohearth, true, "travel rules")
    eq(select(2, CR.Generate("swim", nil, {})), "theme", "unknown theme")
end)

-- 8213 / 8214 runs ----------------------------------------------------------
test("a run: slips are noted once per moment, capped, and milestones counted", function()
    local def = CR.Parse("Walk = selffound noflights; level 20; finds 5")
    local vals = { level = 15, finds = 0 }
    local run = CR.NewRun(def, reader(vals, 0, 1000), 15)
    eq(CR.Breaks(run, "noah"), "selffound", "auction house breaks self-found")
    eq(CR.Breaks(run, "solo"), nil, "not a rule here")
    eq(CR.Note(run, { rule = "noflights", why = "took a flight", at = 1000, level = 15 }), true, "noted")
    eq(CR.Note(run, { rule = "noflights", why = "took a flight", at = 1005, level = 15 }), false, "same flight, same slip")
    eq(CR.Note(run, { rule = "noflights", at = 1005, by = "you", why = "boat" }), true, "you can always add one")
    eq(run.slips.noflights, 2, "two slips")
    for i = 1, CR.JOURNAL + 5 do CR.Note(run, { rule = "selffound", at = 2000 + i * 100 }) end
    eq(#run.journal, CR.JOURNAL, "journal capped"); eq(run.more, 7, "the rest counted")
    local done, total, state = CR.Progress(run, reader({ level = 20, finds = 2 }, 0, 3000))
    eq(done, 1, "level done"); eq(total, 2, "two"); eq(state, nil, "not finished")
    done, total, state = CR.Progress(run, reader({ level = 20, finds = 5 }, 0, 3100))
    eq(state, "done", "finished")
    run.status = "done"
    eq(CR.Note(run, { rule = "noflights", at = 9999 }), false, "a finished run isn't noted")
end)

test("live: watched events reach running challenges only", function()
    reset()
    quiet(function() CR.SUB.new("Solo walk = solo noflights nohearth nodeaths noah") end)
    local run = CR.Running()[1]
    assert(run, "started")
    eq(saidHas("on your honour"), true, "says what isn't seen")
    -- Polled: a flight, a mount (not a rule here), a group.
    local onTaxi, mounted, grouped = true, true, false
    UnitOnTaxi = function() return onTaxi end
    IsMounted = function() return mounted end
    IsInGroup = function() return grouped end
    quiet(CR.Poll)
    eq(run.slips.noflights, 1, "flight seen"); eq(run.slips.nomount, nil, "mount isn't a rule here")
    quiet(CR.Poll)
    eq(run.slips.noflights, 1, "still the same flight")
    grouped = true
    quiet(CR.Poll)
    eq(run.slips.solo, 1, "group seen")
    quiet(function() fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 133) end)
    eq(run.slips.nohearth, nil, "another spell")
    quiet(function() fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", CR.HEARTH_SPELL) end)
    eq(run.slips.nohearth, 1, "hearthstone seen")
    quiet(function() Ch:Seen("noah", "bought on the auction house") end)
    eq(run.slips.noah, 1, "auction house through the challenges' hooks")
    quiet(function() Ch:Seen("nomail", "took mail") end)
    eq(run.slips.nomail, nil, "mail isn't a rule here")
    eq(#run.journal, 4, "four entries")
    eq(run.journal[1].level ~= nil, true, "with the level")
end)

test("note lines under the step follow your rules", function()
    local set = CR.Expand({ "noflights", "solo", "noah" })
    assert(CR.StepLine({ action = "FLY" }, set):find("no flights", 1, true), "fly")
    assert(CR.StepLine({ action = "BUY", itemId = 1 }, set), "buy")
    assert(CR.StepLine({ action = "ACCEPT", questId = 1, groupSize = 3 }, set):find("solo", 1, true), "group quest")
    eq(CR.StepLine({ action = "ACCEPT", questId = 1 }, set), nil, "a normal quest")
    eq(CR.StepLine({ action = "HEARTH" }, set), nil, "hearth isn't a rule here")
end)

-- 8215 / 8220 ---------------------------------------------------------------
test("scorecard, history and records", function()
    local run = CR.Running()[1]
    local card = CR.Card(run, FT.Reader(), 12)
    eq(card.slips, 4, "slips"); eq(card.seenSlips, 4, "all seen by the add-on")
    local lines = CR.CardLines(card)
    assert(lines[1]:find("Solo walk", 1, true), "name first")
    local entry, news = CR.End(1, "given")
    eq(entry.status, "given", "given up")
    eq(#CR.Running(), 0, "not running")
    eq(#CR.Store().history, 1, "in the history")
    local rec = CR.Records()[CR.RecordKey(entry.rules)]
    eq(rec.runs, 1, "a record row"); eq(rec.clean, 0, "not clean")
    -- A clean finished run sets the record; a better one says so.
    local clean = { rules = { "solo" }, slips = {}, status = "done", startLevel = 10, endLevel = 14, goalsDone = 2, ended = 50 }
    CR.Record(CR.Records(), clean, "Me")
    local better = { rules = { "solo" }, slips = {}, status = "done", startLevel = 10, endLevel = 20, goalsDone = 1, ended = 60 }
    local msgs = CR.Record(CR.Records(), better, "Me")
    eq(CR.Records().solo.levels, 10, "best levels"); eq(CR.Records().solo.goals, 2, "best milestones kept")
    eq(#msgs, 1, "one new record said")
    -- The map stays at its size.
    for i = 1, CR.KEEP_RECORDS + 5 do CR.Record(CR.Records(), { rules = { "r" .. i }, slips = {}, ended = i }, "Me") end
    local n = 0
    for _ in pairs(CR.Records()) do n = n + 1 end
    eq(n, CR.KEEP_RECORDS, "records capped")
    eq(#CR.RecordLines({ solo = CR.Records().solo or { runs = 1 } }), 1, "a line per set")
    -- A history card still reads.
    local hcard = CR.CardLines(CR.Card(CR.Store().history[1], nil, 1))
    assert(hcard[1]:find("given up", 1, true), "history card says how it ended")
end)

test("milestones finish a run by themselves and the history stays capped", function()
    reset()
    local def = CR.Validate({ name = "Quick", rules = {}, goals = { { c = "level", target = 5 } } })
    for i = 1, CR.KEEP_HISTORY + 3 do
        local run = assert(CR.Start(def))
        quiet(function() CR.Check() end)
        eq(run.status, "done", "player level 10 is past 5")
    end
    eq(#CR.Store().history, CR.KEEP_HISTORY, "history capped")
    eq(#CR.Running(), 0, "none left running")
    eq(CR.Records().none.finished > 0, true, "counted in the records")
    for _ = 1, CR.MAX_RUNS do CR.Start(CR.Validate({ name = "Long", rules = { "solo" }, goals = {} })) end
    eq(select(2, CR.Start(def)), "full", "three at most")
end)

test("slash words: import keeps it, play starts it, slip and card work", function()
    reset()
    local text = CR.Export(CR.Parse("Friend's run = nomount; finds 3"))
    quiet(function() CR.SUB.import(text) end)
    eq(#CR.Defs(), 1, "kept")
    quiet(function() CR.SUB.play("1") end)
    eq(CR.Running()[1].name, "Friend's run", "started")
    quiet(function() CR.SUB.slip("1 nomount rode a friend's mount") end)
    eq(CR.Running()[1].slips.nomount, 1, "your own note")
    eq(CR.Running()[1].journal[1].by, "you", "marked as yours")
    quiet(function() CR.SUB.slip("1 solo") end)
    eq(CR.Running()[1].slips.solo, nil, "not a rule of that run")
    local opened
    E.OpenCopyText = function(_, t) opened = t end
    quiet(function() CR.SUB.card("1") end)
    assert(opened and opened:find("Friend's run", 1, true), "card opened")
    quiet(function() CR.SUB.share("1") end)
    eq(opened:sub(1, 6), "AGCH1:", "share text")
    quiet(function() CR.SUB.import("nonsense") end)
    eq(saidHas("isn't a shared challenge"), true, "bad text explained")
    for i = 1, CR.KEEP_DEFS + 2 do CR.Defs()[#CR.Defs() + 1] = { name = "x" .. i, text = text } end
    quiet(function() CR.SUB.import(text) end)
    eq(#CR.Defs(), CR.KEEP_DEFS, "kept list capped")
    -- Through /ag challenges, case kept for the share text.
    quiet(function() E.slashCommands.challenges.fn("status") end)
    eq(saidHas("Friend's run"), true, "status through the slash word")
    quiet(function() E.slashCommands.challenges.fn("") end)
    eq(saidHas("Your own challenges"), true, "listed with the other challenges")
    -- Made from where you stand: an exploration campaign, and a profession one with none known.
    reset()
    quiet(function() CR.SUB.make("explore") end)
    eq(CR.Running()[1] and CR.Running()[1].theme, "explore", "explore campaign started")
    quiet(function() CR.SUB.make("profession") end)
    eq(saidHas("no professions"), true, "no professions explained")
    quiet(function() CR.SUB.make("travel nofligths") end)
    eq(saidHas("nofligths"), true, "the typo is named")
    eq(#CR.HomeItems(), 1, "home shows the running one")
end)

-- 8212 route variant ---------------------------------------------------------
test("a route fitted to the rules: flights walked, group quests out, buy steps marked", function()
    local g = { id = "r1", title = "Route", faction = "Alliance", minLevel = 10, maxLevel = 12, steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 10, y = 10 },
        { action = "FLY", zoneMapId = 1429, x = 20, y = 20, note = "Fly to Goldshire." },
        { action = "ACCEPT", questId = 2, groupSize = 3, zoneMapId = 1429, x = 30, y = 30 },
        { action = "ACCEPT", questId = 3, pre = { 2 }, zoneMapId = 1429, x = 40, y = 40 },
        { action = "BUY", itemId = 159, zoneMapId = 1429, x = 50, y = 50 },
        { action = "HEARTH", zoneMapId = 1429, x = 60, y = 60, hearth = "Goldshire" },
        { action = "TURNIN", questId = 1, zoneMapId = 1429, x = 10, y = 10 },
    } }
    local d = assert(CR.RouteVariant(g, { "noah", "noflights", "solo" }))
    eq(#d.steps, 5, "group quest and the one needing it left out")
    eq(d.steps[2].action, "TRAVEL", "flight walked"); eq(d.steps[2].drafted, true, "marked as written")
    assert(d.steps[3].note:find("auction", 1, true), "buy marked")
    eq(d.steps[4].action, "HEARTH", "hearth kept: not a rule")
    eq(d.generated.kind, "challenge", "a challenge draft"); eq(d.generated.reviewed, false, "needs a review")
    assert(E:ValidateRouteData(d), "reads back")
    local d2 = assert(CR.RouteVariant(g, { "nohearth", "noboats" }))
    eq(d2.steps[6].action, "TRAVEL", "hearth walked")
    assert(d2.generated.note:find("Not checked", 1, true), "honour rules named")
    eq(select(2, CR.RouteVariant({ id = "w", title = "W", kind = "walkthrough", steps = g.steps }, { "solo" })) ~= nil, true, "walkthrough refused")
    local _, why = CR.RouteVariant({ id = "q", title = "Q", steps = { g.steps[1], g.steps[7] } }, { "noquests" })
    eq(type(why), "string", "nothing left: explained")
    eq(GEN.KINDS.challenge ~= nil, true, "/ag studio gen challenge")
    local _, err = GEN.KINDS.challenge.fn("route")
    assert(err:find("rules", 1, true), "rules first")
end)

H.done()
