-- 9.0 work order 16, navigation detail and accessibility (9131-9140):
--   9131 entrance apart from the spot inside   9132 floor change ledger
--   9133 landmark cards per verified leg       9134 arrival radii by kind of place
--   9135 why the way changed                   9136 correction provenance and review
--   9137 directions in words without a map position
--   9138 travel unlock checklist               9139 getting back compared
--   9140 low-vision direction cues
-- Run from the repo root: lua5.1 tests/navigation_detail_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part) assert(tostring(text):find(part, 1, true), ("expected %q in:\n%s"):format(part, tostring(text))) end
local function hasnt(text, part) assert(not tostring(text):find(part, 1, true), ("did not expect %q in:\n%s"):format(part, tostring(text))) end
print("9.0 navigation detail and accessibility (9131-9140)")

local W, FL, GPS, RA, GR, Access, RL = E.Wayfinding, E.Floors, E.AdventureGPS, E.RouteAnalysis, E.GuideReliability, E.Access, E.RouteLines
local names = { [1436] = "Westfall", [291] = "Deadmines", [1429] = "Elwynn Forest", [500] = "Library", [501] = "Reading Room" }
local baseInfo = C_Map.GetMapInfo
C_Map.GetMapInfo = function(id) return { mapID = id, name = names[id] or ("Map " .. tostring(id)), mapType = 4, parentMapID = 1415 } end
local function MapName(m) return names[m] or ("#" .. tostring(m)) end

local wt = { id = "nav_wt_dm", title = "Deadmines walkthrough", kind = "walkthrough", dungeon = "The Deadmines", instanceId = 36,
    mapIds = { 291 }, entrance = { zoneMapId = 1436, x = 42.5, y = 71.7 },
    bosses = { { name = "Rhahk'Zor", where = "behind the first door, in the mine" }, { name = "Gilnid", where = "in the smelting room on the ledges" } },
    steps = { { action = "TRAVEL", zoneMapId = 1436, x = 42.5, y = 71.7, radius = 40, note = "The Deadmines: the entrance is here." },
        { action = "BOSS", zoneMapId = 291, x = 36.5, y = 61.7, bossIndex = 1, note = "Kill Rhahk'Zor. Floor: Deadmines." },
        { action = "BOSS", bossIndex = 2, note = "Kill Gilnid, in the smelting room on the ledges." } } }

test("9131 the documented entrance and the spot inside are shown apart, each with its source", function()
    local split = W.EntranceSplit(wt.steps[2], wt)
    assert(split, "split")
    eq(split.entrance.source, "documented", "source"); eq(split.entrance.map, 1436, "entrance map")
    eq(split.inside.map, 291, "inside map"); eq(split.inside.x, 36.5, "inside x")
    local lines = W.EntranceLines(split, MapName)
    has(lines[1], "Entrance (documented): Westfall 42.5, 71.7.")
    has(lines[2], "Inside: Deadmines 36.5, 61.7.")
    -- A boss with no spot: the entrance still, and no made-up inside spot.
    local s3 = W.EntranceSplit(wt.steps[3], wt)
    eq(s3.inside, nil, "no inside spot"); has(W.EntranceLines(s3, MapName)[2], "no map spot in the data")
    -- The entrance step itself (outside) has nothing to split.
    eq(W.EntranceSplit(wt.steps[1], wt), nil, "outside step")
    -- A cave step with a way in you learned, and one with nothing known.
    local cave = { action = "COMPLETE", zoneMapId = 1429, x = 50, y = 50 }
    local c = W.EntranceSplit(cave, nil, { map = 1429, x = 0.4, y = 0.3 }, nil)
    eq(c.entrance.source, "learned", "learned"); eq(c.entrance.x, 40, "door x")
    eq(W.EntranceSplit(cave, nil, nil, { map = 1429, x = 0.1, y = 0.2 }).entrance.source, "shared", "shared")
    eq(W.EntranceSplit(cave, nil, nil, nil), nil, "nothing guessed")
end)

test("9131 inside the dungeon there's nothing to split", function()
    local old = C_Map.GetBestMapForUnit
    C_Map.GetBestMapForUnit = function() return 291 end
    eq(W:EntranceNow(wt.steps[2], wt), nil, "inside")
    C_Map.GetBestMapForUnit = function() return 1436 end
    assert(W:EntranceNow(wt.steps[2], wt), "outside: split")
    C_Map.GetBestMapForUnit = old
end)

-- Two floors of one building: map group 9, heights 1 and 2.
local oldGroup, oldMembers = C_Map.GetMapGroupID, C_Map.GetMapGroupMembersInfo
C_Map.GetMapGroupID = function(m) return (m == 500 or m == 501) and 9 or nil end
C_Map.GetMapGroupMembersInfo = function(g) return g == 9 and { { mapID = 500, relativeHeightIndex = 1 }, { mapID = 501, relativeHeightIndex = 2 } } or nil end

test("9132 floor changes come with how the data knows the way, and no line crosses floors", function()
    eq(FL.Change(500, 501), "up", "up a floor"); eq(FL.Change(501, 500), "down", "down")
    eq(FL.Change(500, 500), nil, "same map"); eq(FL.Change(1429, 1436), nil, "two zones")
    local routes = { { name = "Keep", floors = { { id = 700, name = "Courtyard" }, { id = 701, name = "Dining Hall" } } } }
    eq(FL.Change(700, 701, routes), "floor", "floor map order")
    local pts = {
        { idx = 3, map = 500, step = { note = "Talk to the librarian." } },
        { idx = 4, map = 501, step = { note = "Take the stairs up to the reading room. Find the book." } },
        { idx = 5, map = 700, step = {} }, { idx = 6, map = 701, step = {} },
        { idx = 7, map = 500, step = {} }, { idx = 8, map = 501, step = {} } }
    local ledger = FL.Ledger(pts, routes)
    eq(#ledger, 3, "three changes")
    eq(ledger[1].how, "named", "the route names the stairs"); eq(ledger[1].text, "Take the stairs up to the reading room.", "sentence")
    eq(ledger[2].how, "order", "floor map order"); eq(ledger[3].how, "none", "nothing documented")
    local lines = FL.LedgerLines(ledger)
    has(lines[1], "Step 3 to 4: Library to Reading Room (one floor up). The route says: Take the stairs")
    has(lines[2], "Courtyard to Dining Hall"); has(lines[3], "No stairs, portal or lift is documented here")
    -- The map lines leave the floor change out.
    E:SetSetting("referenceNavigation", false)
    local a = { step = { action = "TRAVEL", zoneMapId = 500, x = 40, y = 40 } }
    local b = { step = { action = "TRAVEL", zoneMapId = 501, x = 60, y = 60 } }
    local c = { step = { action = "TRAVEL", zoneMapId = 500, x = 60, y = 60 } }
    local Ahead = E.RouteAhead
    local oldOn = Ahead.StepOnMap
    Ahead.StepOnMap = function(step) return step.x / 100, step.y / 100 end
    eq(RL.FloorChange(a, b), true, "a floor change"); eq(RL.FloorChange(a, c), false, "same floor")
    eq(#RL:MapSegments(500, { a, b }), 0, "no line across floors")
    eq(#RL:MapSegments(500, { a, c }), 1, "a line on one floor")
    Ahead.StepOnMap = oldOn
end)

test("9133 a landmark card for each verified leg, in order, and none for an unverified one", function()
    local inn, smith, fm = { label = "the inn" }, { label = "the blacksmith" }, { label = "the flight master" }
    local dirs = { { kind = "turn", past = { inn }, lm = smith }, { kind = "arrive", past = { inn, fm }, lm = nil } }
    local seq = GPS.LandmarkSequence(dirs)
    eq(table.concat(seq, ">"), "the inn>the blacksmith>the flight master", "order, each once")
    local plan = { legs = {
        { kind = "walk", conf = 0.9 },
        { kind = "fly", fromName = "Stormwind, Elwynn", toName = "Sentinel Hill, Westfall", conf = 0.9 },
        { kind = "ship", fromName = "Menethil Harbor", toName = "Auberdine", conf = 0.5 } } }
    local cards = GPS.LegCards(plan, dirs, true)
    eq(#cards, 3, "fly, ship, on foot")
    eq(cards[1].verified, true, "flight verified"); has(table.concat(cards[1].marks, ";"), "the flight master at Sentinel Hill")
    eq(cards[2].verified, false, "boat not verified"); eq(#cards[2].marks, 0, "no marks")
    eq(cards[3].verified, true, "foot leg on a checked path")
    local lines = GPS.CardLines(cards)
    has(lines[2], "not verified, so no landmark card")
    has(lines[3], "the inn > the blacksmith > the flight master")
    eq(GPS.LegCards(nil, dirs, false)[1].verified, false, "a straight line isn't verified")
end)

test("9134 arrival radii suit doors, NPCs and broad areas, and the edge cases hold", function()
    eq(W.ArrivalRadius({ action = "ACCEPT", questId = 1 }), 8, "npc")
    eq(W.ArrivalRadius({ action = "TRAVEL", note = "Go in at the door of the inn." }), 12, "door")
    eq(W.ArrivalRadius({ action = "COMPLETE", questId = 2 }), 40, "broad area")
    eq(W.ArrivalRadius({ action = "TRAVEL", note = "Walk to the bridge." }), 25, "ordinary spot")
    eq(W.ArrivalRadius({ action = "TRAVEL", note = "Walk to the bridge." }, "arrow"), 10, "the arrow's ring keeps 10")
    eq(W.ArrivalRadius({ action = "TRAVEL", radius = 40 }), 40, "the step's own radius wins")
    eq(W.ArrivalRadius({ action = "TRAVEL", radius = 1000 }), 200, "capped")
    eq(W.ArrivalRadius({ action = "TRAVEL", radius = 1 }), 3, "floor")
    eq(W.ArrivalRadius({ action = "ACCEPT", radius = 0 }), 8, "a zero radius is ignored")
    eq(W.ArrivalRadius({ action = "ACCEPT", radius = "abc" }), 8, "a bad radius is ignored")
    eq(W.ArrivalRadius(nil), 25, "no step")
    -- A door step 20 yards off isn't reached yet; an ordinary spot is.
    local check = E.StepChecks.IsStepComplete
    local old = E.GetDistanceToStep
    E.GetDistanceToStep = function() return 20 end
    local g = { id = "nav_arrive", steps = {} }
    eq(check({ action = "TRAVEL", zoneMapId = 1429, x = 50, y = 50, note = "Go in at the door." }, 1, g), false, "door: closer")
    eq(check({ action = "TRAVEL", zoneMapId = 1429, x = 50, y = 50, note = "Walk to the bridge." }, 1, g), true, "spot: there")
    E.GetDistanceToStep = old
end)

test("9135 a changed way says whether it was travel, missed stops or uncertainty", function()
    local base = { guide = "g", idx = 5, way = "walk;fly:Sentinel Hill;walk", words = "fly Stormwind to Sentinel Hill", conf = 0.9, blocked = "", known = 4, hearth = true }
    local function copy(t, ch) local o = {}; for k, v in pairs(t) do o[k] = v end; for k, v in pairs(ch or {}) do o[k] = v end; return o end
    local r = RA.Deviation(base, copy(base, { idx = 8 }), { "5", "6" })
    eq(r[1].kind, "missed", "missed stops"); has(r[1].text, "moved past step 5, 6 without finishing it")
    eq(RA.Deviation(base, copy(base, { idx = 6 }), {})[1].kind, "step", "the step is done")
    r = RA.Deviation(base, copy(base, { blocked = "deeprun", way = "walk" }))
    eq(r[1].kind, "travel", "blocked"); has(r[1].text, "you marked deeprun as not usable")
    has(RA.Deviation(base, copy(base, { hearth = false }))[1].text, "Hearthstone can't be used now")
    has(RA.Deviation(base, copy(base, { known = 6 }))[1].text, "learned 2 more flight paths")
    r = RA.Deviation(base, copy(base, { conf = 0.5 }))
    eq(r[1].kind, "uncertain", "less sure"); has(r[1].text, "Verified before, Estimated now")
    eq(RA.Deviation(base, copy(base, { way = "walk", words = "on foot" }))[1].kind, "position", "from where you are")
    eq(RA.Deviation(base, copy(base))[1].kind, "same", "unchanged")
    -- Remember keeps the last two different summaries.
    RA.snaps = nil
    RA:Remember(nil, {}, { known = {}, walkCost = 100 }, {})
    RA:Remember({ cost = 50, conf = 0.9, legs = { { kind = "walk" }, { kind = "fly", fromName = "A", toName = "B" } } }, { blocked = { boat = true } }, { known = {} }, {})
    has(table.concat(RA:WhyLines(), "\n"), "you marked boat as not usable")
end)

test("9136 a coordinate correction keeps where it came from, and the review lists it", function()
    local step = { action = "COMPLETE", zoneMapId = 1429, x = 41.2, y = 65.3 }
    local p = GR.Provenance(step, { map = 1429, x = 42.0, y = 66.1, zone = "Elwynn Forest" }, "1.15.7 (61000)", os.time({ year = 2026, month = 12, day = 12, hour = 14 }))
    eq(p.how, "stood", "how"); eq(p.map, 1429, "map"); eq(p.sameMap, true, "same map")
    local lines = table.concat(GR.ProvenanceLines(p), "\n")
    has(lines, "Observed: map 1429 at 42.0, 66.1, where you stood (read from the game), "); has(lines, ", build 1.15.7 (61000).")
    has(lines, "The step: map 1429 at 41.2, 65.3.")
    local q = GR.Provenance(step, { map = 1430, x = 10, y = 10 }, "b", 1)
    has(table.concat(GR.ProvenanceLines(q), "\n"), "Your map isn't the step's")
    eq(GR.Provenance(step, { map = 1429 }), nil, "no spot, no provenance")
    local review = table.concat(GR.ReviewLines({ { title = "Elwynn", step = 3, fix = { zoneMapId = 1429, x = 42, y = 66.1 }, fixFrom = p },
        { title = "Other", step = 1, fix = { note = "x" } } }), "\n")
    has(review, "Elwynn step 3: to map 1429 at 42, 66.1."); has(review, "Observed: map 1429"); hasnt(review, "Other step")
    -- The command keeps it with the saved report.
    local g = { id = "nav_fix", title = "Fix guide", steps = { step } }
    assert(E:RegisterGuide(g))
    local oldActive, oldWhere, oldOpen = E.GetActiveStep, E.StepReport.Where, E.OpenCopyText
    E.GetActiveStep = function() return step, 1, g end
    E.StepReport.Where = function() return { map = 1429, x = 42.0, y = 66.1 } end
    local shown
    E.OpenCopyText = function(_, text) shown = text end
    GR:Slash("fix", "here")
    has(shown, "where you stood")
    GR:Slash("fix", "save")
    local list = E.StepReport.List()
    local last = list[#list]
    eq(last.fixFrom and last.fixFrom.map, 1429, "provenance saved with the report")
    GR:Slash("fix", "review")
    has(shown, "Fix guide step 1: to map 1429 at 42, 66.1.")
    E.GetActiveStep, E.StepReport.Where, E.OpenCopyText = oldActive, oldWhere, oldOpen
end)

test("9137 without a map position, the data's own words say where the step is", function()
    local floors = { { name = "Deadmines", floors = { { id = 291, name = "Deadmines", stops = { { "Gilnid", "boss", 600, 500 } } } } } }
    local d = W.IndoorDirections(wt.steps[3], wt, floors)
    has(d[1], "From the walkthrough: Gilnid is in the smelting room on the ledges.")
    has(d[2], "On the floor map: Gilnid, on Deadmines.")
    has(table.concat(W.IndoorDirections(wt.steps[2], wt, nil), " "), "On the floor called Deadmines.")
    eq(#W.IndoorDirections({ action = "TRAVEL", note = "Walk on." }, nil, nil), 0, "no evidence, nothing said")
    local oldPos = C_Map.GetPlayerMapPosition
    C_Map.GetPlayerMapPosition = function() return { x = 0.5, y = 0.5 } end
    eq(W:IndoorLine(wt.steps[3], wt), nil, "position known: the arrow does it")
    C_Map.GetPlayerMapPosition = function() return nil end
    has(W:IndoorLine(wt.steps[3], wt), "No map position here. From the walkthrough: Gilnid is")
    eq(W:IndoorLine({ action = "TRAVEL", note = "Walk on." }, nil), nil, "no evidence")
    C_Map.GetPlayerMapPosition = oldPos
end)

test("9138 a travel unlock checklist with what each needs and your own confirmations", function()
    local access = { { kind = "flight", place = "Sentinel Hill", text = "Learn the flight path at Sentinel Hill." },
        { kind = "contested", text = "not an unlock" }, { kind = "mount", text = "No mount seen." } }
    local list = RA.UnlockChecklist(access, nil)
    eq(#list, 2, "flight and mount"); eq(list[1].key, "flight:sentinel hill", "key")
    has(table.concat(list[1].needs, " "), "Talk to them once")
    local store = {}
    RA.Confirm(store, list[1], os.time({ year = 2026, month = 12, day = 1, hour = 12 }))
    list = RA.UnlockChecklist(access, store)
    assert(list[1].confirmed, "confirmed")
    local lines = table.concat(RA.UnlockLines(list), "\n")
    has(lines, "1. [x] Learn the flight path"); has(lines, "Confirmed by you on "); has(lines, "2. [ ] No mount seen.")
    for i = 1, RA.UNLOCK_KEEP + 5 do RA.Confirm(store, { key = "k" .. i, text = "t" }, 1000 + i) end
    local n = 0; for _ in pairs(store) do n = n + 1 end
    eq(n, RA.UNLOCK_KEEP, "capped")
    local rule
    for _, r in ipairs(E.HistoryBounds.RULES) do if r.path == "travelUnlocks" then rule = r end end
    assert(rule and rule.cap == RA.UNLOCK_KEEP, "bounded in HistoryBounds")
end)

test("9139 getting back: the Hearthstone, portals, walking and the best other way side by side", function()
    local Tr = E.Travel
    local start, dest = { cont = 0, x = 0, y = 0 }, { cont = 0, x = 7000, y = 0 }
    local ctx = { taxi = {}, ships = {}, speed = 7 }
    local out = RA.ReturnOptions(Tr, start, dest, ctx, { name = "Goldshire", ready = true, left = 0, spot = { cont = 0, x = 6930, y = 0 } })
    local text = {}
    for _, o in ipairs(out) do text[#text + 1] = o.text end
    text = table.concat(text, "\n")
    has(text, "Hearthstone: ready, to Goldshire, then about")
    has(text, "Portals: none in the add-on's travel data.")
    has(text, "Walking: about")
    has(text, "Quickest of these: Hearthstone")
    local late = RA.ReturnOptions(Tr, start, dest, ctx, { name = "Goldshire", ready = false, left = 1200, spot = { cont = 0, x = 6930, y = 0 } })
    has(late[1].text, "Hearthstone: ready in")
    has(late[#late].text, "Quickest of these: Walking")
    has(RA.ReturnOptions(Tr, start, dest, ctx, {})[1].text, "no home inn known")
    ctx.ships = { { kind = "portal", a = start, b = dest } }
    has(RA.ReturnOptions(Tr, start, dest, ctx, {})[2].text, "Portals: 1 in the travel data")
end)

test("9140 low-vision cues: words, shapes or a clock face, and a sound only when asked", function()
    eq(Access.NavCue(0, 40), "[^] ahead, 40 yards", "ahead")
    eq(Access.NavCue(math.pi / 2, 12.4), "[<] to your left, 12 yards", "left")
    eq(Access.NavCue(-math.pi / 2), "[>] to your right", "right")
    eq(Access.NavCue(math.pi), "[v] behind you", "behind")
    eq(Access.NavCue(-math.pi / 4), "[^>] ahead, to the right", "ahead right")
    eq(Access.NavCue(-math.pi / 2, nil, false, "clock"), "at 3 o'clock", "clock right")
    eq(Access.NavCue(0, nil, false, "clock"), "at 12 o'clock", "clock ahead")
    eq(Access.NavCue(1, 5, true), "[o] you're there", "arrived")
    eq(E:GetSetting("accessNavCues"), false, "off by default"); eq(E:GetSetting("accessNavSound"), false, "sound off by default")
    E.arrowNow = { dist = 30, angle = math.pi }
    eq(Access:NavCueNow(), nil, "off: no cue")
    E:SetSetting("accessNavCues", true)
    eq(Access:NavCueNow(), "[v] behind you, 30 yards", "on")
    E:SetSetting("accessNavCueStyle", "clock")
    eq(Access:NavCueNow(), "at 6 o'clock, 30 yards", "clock style")
    E:SetSetting("accessNavCues", false)
    local st = {}
    eq(Access.FacingSound(st, math.pi, 10), false, "facing away")
    eq(Access.FacingSound(st, 0.1, 11), true, "turned to face it")
    eq(Access.FacingSound(st, 0.1, 12), false, "still facing")
    eq(Access.FacingSound(st, 2, 12.5), false, "away again")
    eq(Access.FacingSound(st, 0, 13), false, "too soon for another")
    eq(Access.FacingSound(st, 2, 20), false, "away"); eq(Access.FacingSound(st, 0, 21), true, "again after the gap")
end)

C_Map.GetMapGroupID, C_Map.GetMapGroupMembersInfo, C_Map.GetMapInfo = oldGroup, oldMembers, baseInfo
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
