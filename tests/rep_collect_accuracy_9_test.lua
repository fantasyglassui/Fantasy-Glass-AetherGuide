-- 9.0 work order 26 (reputation and collectible accuracy, 9231-9240):
--   9231 documented caps said before the estimate (RepFacts, RepMastery)
--   9232 whole hand-in batches and what goes over (RepMath, RepMastery)
--   9233 each activity's documented restrictions and what isn't known (RepFacts, RepMastery)
--   9234 evidence tiers: documented obtainable, uncertain, historical (Completionist)
--   9235 unlocks shared by several goals (Completionist)
--   9236 purchase, travel and prerequisite costs with their labels (Completionist)
--   9237 owning a mount apart from riding it (Collections)
--   9238 sources and restrictions, and acquisitions you confirm (Collections, Completionist)
--   9239 no suggestion of what you have already, unless asked (Collections, Completionist)
--   9240 the data's claims compared between content versions (Completionist)
-- Run from the repo root: lua5.1 tests/rep_collect_accuracy_9_test.lua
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
local function has(list, part)
    for _, l in ipairs(list) do if tostring(l):find(part, 1, true) then return l end end
    error(("expected %q in:\n%s"):format(part, table.concat(list, "\n")), 2)
end
local function hasNot(list, part)
    for _, l in ipairs(list) do if tostring(l):find(part, 1, true) then error(("did not expect %q in %q"):format(part, l), 2) end end
end
local function indexOf(list, part)
    for i, l in ipairs(list) do if tostring(l):find(part, 1, true) then return i end end
    return nil
end
print("9.0 reputation and collectible accuracy (9231-9240)")

function UnitLevel() return 30 end
function UnitClass() return "Mage", "MAGE" end
function UnitRace() return "Dwarf", "Dwarf" end
function UnitFactionGroup() return "Alliance" end
UI.login()
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local RF, RM, RMa, CP, CO = E.RepFacts, E.RepMastery, E.RepMath, E.Completionist, E.Collections

---------------------------------------------------------------------------
-- 9231
---------------------------------------------------------------------------
test("9231 caps are flagged before the estimate", function()
    local plan = { quests = { { label = "A", amount = 500, upTo = 6 }, { label = "B", amount = 500, upTo = 6 }, { label = "C", amount = 250 } },
        handin = { label = "Scourgestones", gain = 25, upTo = 7, daily = true } }
    local caps = RF.Caps(plan, { standing = 5, current = 0 }, 8)
    local kinds = {}
    for _, c in ipairs(caps) do kinds[#kinds + 1] = c.kind .. ":" .. tostring(c.standing or "") end
    eq(table.concat(kinds, ","), "standing:6,standing:7,daily:", "caps")
    local lines = RM.CapLines(caps)
    has(lines, "Cap: 2 quests stop counting at Honored")
    has(lines, "Cap: Scourgestones stops counting at Revered, so nothing past it comes from it.")
    has(lines, "Cap: Scourgestones is a daily, one a day.")
    -- A cap past the goal isn't one.
    eq(#RF.Caps({ quests = { { label = "A", amount = 1, upTo = 8 } } }, { standing = 5 }, 6), 0, "beyond the goal")
    -- In /ag reps sim the caps come before the milestones.
    local old = RM.Simulate
    RM.Simulate = function(_, hit, goal)
        return { milestones = { { standing = 6, quests = 2, handins = 0, items = {} } }, short = 0 }, { standing = 5, current = 0, maximum = 6000 }, 6, plan
    end
    local sim = RM:SimLines({ name = "Argent Dawn", fid = 529 }, 6)
    RM.Simulate = old
    local cap, est = indexOf(sim, "Cap: 2 quests"), indexOf(sim, "Honored: after")
    assert(cap and est and cap < est, "caps before the estimate:\n" .. table.concat(sim, "\n"))
end)

---------------------------------------------------------------------------
-- 9232
---------------------------------------------------------------------------
test("9232 hand-ins come in whole batches, with the excess said", function()
    local b = RMa.Batches(1000, 75, { { 12840, 10 } }, function() return 35 end)
    eq(b.batches, 14, "1000 / 75 rounded up"); eq(b.rep, 1050, "rep"); eq(b.excess, 50, "50 over")
    eq(b.items[1].need, 140, "items"); eq(b.items[1].short, 105, "still to find"); eq(b.carried, 3, "whole batches carried")
    eq(RMa.Batches(1000, 0), nil, "no amount, no batches")
    eq(RMa.Batches(750, 75).excess, 0, "exact")
    -- The hand-in line under a step says how much goes over.
    local line = RMa:RowLine({ questId = 99901, rep = 250, items = { { 12840, 10 } } },
        { name = "Argent Dawn", standing = 4, current = 2900, maximum = 3000 }, 5)
    assert(line:find("1 hand-ins at +250", 1, true) and line:find("150 over", 1, true), line)
    -- /ag reps batch: the batches and the assumption behind them.
    local oldRead, oldRep = RM.Read, RF.RepeatsFor
    RM.Read = function() return { standing = 4, current = 0, maximum = 3000 } end
    RF.RepeatsFor = function() return { { kind = "handin", label = "Minion's Scourgestone", gain = 25, items = { { 12840, 10 } }, upTo = 8 } } end
    local lines = RM:BatchLines({ name = "Argent Dawn", fid = 529 }, 5)
    RM.Read, RF.RepeatsFor = oldRead, oldRep
    has(lines, "Minion's Scourgestone: 120 hand-ins for 3000 reputation, 0 over what's needed")
    has(lines, "1200 ")
    has(lines, "Assumes +25 each (the pack's amount), every one counting in full until Friendly.")
end)

---------------------------------------------------------------------------
-- 9233
---------------------------------------------------------------------------
test("9233 each activity says its documented restrictions and what's missing", function()
    local ctx = { side = "A", level = 30, r = { standing = 5 }, fid = 529 }
    local e = RF.Eligibility({ rec = { sd = "H", rl = 20 } }, ctx)
    eq(e.state, "blocked", "other side"); has(e.reasons, "only for the Horde (documented)")
    e = RF.Eligibility({ rec = { rl = 40, mn = { 529, 6 } } }, ctx)
    has(e.reasons, "needs level 40 (documented)"); has(e.reasons, "needs Honored; you're Friendly (documented)")
    e = RF.Eligibility({ rec = { mx = { 529, 5 } } }, ctx)
    eq(e.state, "capped", "capped"); has(e.reasons, "gives nothing from Friendly on")
    e = RF.Eligibility({ rec = { mn = { 529, 6 } } }, { side = "A", level = 30, fid = 529 })
    eq(e.state, "unknown", "not met"); has(e.missing, "your standing isn't known (you haven't met them)")
    e = RF.Eligibility({ label = "A hand-in" }, ctx)
    eq(e.state, "unknown", "nothing documented"); has(e.missing, "documents no restriction for it, nor that it has none")
    eq(RF.Eligibility({ rec = { sd = "A", rl = 10 } }, ctx).state, "ok", "fits")
    -- /ag reps eligible
    local oldRead, oldQ, oldRep = RM.Read, RF.QuestsFor, RF.RepeatsFor
    RM.Read = function() return { standing = 5 } end
    RF.QuestsFor = function() return { { q = 1, label = "Horde quest", rec = { sd = "H" } }, { q = 2, label = "Open quest", rec = { sd = "A" } } } end
    RF.RepeatsFor = function() return { { kind = "handin", label = "Cloth", from = 6 } } end
    local lines = RM:EligibleLines({ name = "Argent Dawn", fid = 529 })
    RM.Read, RF.QuestsFor, RF.RepeatsFor = oldRead, oldQ, oldRep
    has(lines, "Horde quest: not yet - only for the Horde")
    has(lines, "Open quest: you can")
    has(lines, "Cloth: not yet - needs Honored; you're Friendly")
end)

---------------------------------------------------------------------------
-- 9234
---------------------------------------------------------------------------
test("9234 collectibles are tiered by how sure the data is", function()
    eq((CP.EvidenceTier({ how = "vendor", detail = "Buy it from a vendor." })), "confirmed", "documented")
    local t, why = CP.EvidenceTier({ how = "drop", detail = "Drops here (not yet confirmed in game here).", luck = { mobIds = { 1 } } })
    eq(t, "uncertain", "not confirmed"); assert(why:find("isn't confirmed on WoW: Forever", 1, true), why)
    eq((CP.EvidenceTier({ how = "drop", luck = { mobIds = {} } })), "uncertain", "no carrier documented")
    eq((CP.EvidenceTier({ how = "drop", luck = { mobIds = {} }, dungeon = "Stratholme" })), "confirmed", "a dungeon drop")
    eq((CP.EvidenceTier({ how = "vendor", step = { available = false } })), "historical", "marked unavailable")
    eq((CP.EvidenceTier({ how = "vendor", removed = true })), "historical", "gone from the data")
    -- Historical goes last and is blocked; uncertain counts less.
    local ctx = { side = "Alliance", lockouts = {}, eventOf = {}, seconds = {}, goals = {}, setLeft = {}, price = function() return nil end, money = 0 }
    local s1 = CP.Score({ e = { key = "a", how = "vendor" }, needs = {} }, ctx)
    local s2, why2 = CP.Score({ e = { key = "b", how = "vendor", detail = "not confirmed" }, needs = {} }, ctx)
    local s3, _, blocked = CP.Score({ e = { key = "c", how = "vendor", historical = true }, needs = {} }, ctx)
    assert(s1 > s2 and s2 > s3, ("%d %d %d"):format(s1, s2, s3))
    has(why2, "uncertain:"); eq(blocked, true, "historical is blocked")
end)

---------------------------------------------------------------------------
-- 9235
---------------------------------------------------------------------------
test("9235 an unlock that serves several goals is named once", function()
    local rows = {
        { e = { key = "m1", rep = { factionId = 72, standing = 8 } }, have = false },
        { e = { key = "m2", rep = { factionId = 72, standing = 8 } }, have = false },
        { e = { key = "p1", step = { pre = { 100 } } }, have = false },
        { e = { key = "p2", step = { pre = { 100, 101 } }, dungeon = "Scholomance" }, have = false },
        { e = { key = "p3", dungeon = "Scholomance" }, have = false },
        { e = { key = "had", rep = { factionId = 72, standing = 8 } }, have = true },
    }
    local ctx = { rep = function() return { name = "Stormwind", standing = 6 } end, done = function(q) return q == 100 end }
    local list = CP.SharedUnlocks(rows, ctx, function(e) return e.key end)
    eq(#list, 3, "three shared unlocks")
    local by = {}
    for _, g in ipairs(list) do by[g.key] = g end
    eq(table.concat(by["rep:72:8"].names, ","), "m1,m2", "the had one isn't counted")
    eq(by["rep:72:8"].text, "Exalted with Stormwind", "text"); eq(by["rep:72:8"].done, false, "not yet")
    eq(by["quest:100"].done, true, "done"); eq(#by["dungeon:scholomance"].names, 2, "dungeon")
    eq(by["quest:101"], nil, "one goal isn't shared")
end)

---------------------------------------------------------------------------
-- 9236
---------------------------------------------------------------------------
test("9236 costs split into purchase, travel and prerequisites, each labelled", function()
    local ctx = { level = 30, price = function(id) return id == 5 and 120000 or nil end, seconds = { v = 300 },
        rep = function() return { name = "Ironforge", standing = 6, current = 0, maximum = 12000 } end, done = function() return false end }
    local c = CP.Costs({ key = "v", how = "vendor", itemId = 5, level = 35, step = { pre = { 7 } } }, ctx)
    eq(c.purchase.copper, 120000, "price"); eq(c.purchase.label, "observed", "seen")
    eq(c.travel.seconds, 300, "travel"); eq(c.travel.label, "estimate", "estimate")
    eq(#c.prereq, 2, "levels and quests")
    local lines = CP.CostLines({ key = "v" }, c, "Parrot Cage")
    has(lines, "What Parrot Cage costs:")
    has(lines, "(a price you've seen)")
    has(lines, "on foot in straight lines (an estimate)")
    has(lines, "Before it: 5 more levels (from the data).")
    has(lines, "Before it: 1 quests (from the data).")
    c = CP.Costs({ key = "r", how = "reputation", rep = { factionId = 47, standing = 8 }, items = { 9 } }, ctx)
    eq(c.purchase.label, "unknown", "no price seen")
    eq(c.travel.label, "unknown", "no travel known")
    has(CP.CostLines({ key = "r" }, c, "Ram"), "Before it: 33000 reputation with Ironforge (an estimate).")
    has(CP.CostLines({ key = "r" }, c, "Ram"), "Purchase: not known; visit the vendor to see the price.")
end)

---------------------------------------------------------------------------
-- 9237
---------------------------------------------------------------------------
test("9237 owning a mount is told apart from riding it", function()
    local epic = { kind = "mount", how = "quest", guide = { id = "mounts_alliance_60" } }
    local r = CO.Riding(epic, { owned = nil, firstDone = true })
    eq(r.riding, "known", "first mount quest done"); has(r.needs, "epic riding: the pack says it comes with the epic mount quest")
    eq(#CO.Riding(epic, { firstDone = true, epicDone = true }).needs, 0, "epic quest done")
    local rep = { kind = "mount", how = "reputation", detail = "At exalted with Stormwind: ... You need riding skill too." }
    r = CO.Riding(rep, { owned = "bags" })
    eq(r.owned, "bags", "owned"); eq(r.riding, "unknown", "owning isn't riding")
    has(r.needs, "riding skill: the pack's note says you need it")
    r = CO.Riding(rep, { owned = "bags", seenRiding = true })
    eq(r.riding, "known", "seen riding"); eq(#r.needs, 0, "nothing more")
    has(CO.Riding({ kind = "mount", how = "drop" }, {}).needs, "which riding it needs isn't in the data")
end)

---------------------------------------------------------------------------
-- 9238
---------------------------------------------------------------------------
test("9238 a pet's sources and your own confirmations, without claiming more", function()
    local none = { count = function() return 0 end, done = function() return false end, journal = function() return nil end,
        luck = function() return false end, confirmed = {} }
    local e = { key = "pet:item:8485", kind = "pet", how = "vendor", itemId = 8485, faction = "Alliance", level = 10 }
    eq(CO.HasHow(e, none), nil, "not seen")
    local map = {}
    eq(CO.Confirm(map, e.key, 50), true, "confirmed")
    none.confirmed = map
    eq(CO.HasHow(e, none), "confirmed", "you said so")
    eq(CO.Has(e, none), true, "counts as had")
    local bags = { count = function() return 1 end, confirmed = map }
    eq(CO.HasHow(e, bags), "bags", "the game's own evidence wins")
    eq(CO.Confirm(map, e.key), false, "taken back")
    local full = {}
    for i = 1, 3 do CO.Confirm(full, "k" .. i, 1, 3) end
    eq(CO.Confirm(full, "k4", 1, 3), nil, "capped")
    local line = CP.SourceLine(e, nil, { eventOf = {} }, "Cat Carrier")
    assert(line:find("vendor, Alliance only, level 10", 1, true) and line:find("not seen on this character", 1, true), line)
    line = CP.SourceLine(e, "confirmed", { eventOf = {} }, "Cat Carrier")
    assert(line:find("you said so", 1, true), line)
end)

---------------------------------------------------------------------------
-- 9239
---------------------------------------------------------------------------
test("9239 what you have isn't suggested again unless asked", function()
    local step = { zoneMapId = 1429, x = 1, y = 1 }
    local rows = {
        { e = { key = "a", itemId = 1, step = step }, have = true, needs = {} },
        { e = { key = "b", itemId = 1, step = step }, have = false, needs = {} },   -- the same item through another entry
        { e = { key = "c", itemId = 2, step = step }, have = false, needs = {} },
        { e = { key = "d", itemId = 2, step = step }, have = false, needs = {} },   -- listed twice
    }
    local kept, left = CO.Suppress(rows)
    eq(#kept, 1, "one to suggest"); eq(kept[1].e.key, "c", "the new one"); eq(left, 3, "three left out")
    eq(#CO.Routable(rows), 1, "the route leaves them out")
    eq(#CO.Routable(rows, false, true), 4, "asked again: all of them")
    local ctx = { side = "Alliance", lockouts = {}, eventOf = {}, seconds = {}, goals = {}, setLeft = {}, price = function() return nil end, money = 0 }
    eq(#CP.Rank(rows, ctx), 1, "the wishlist ranks it once")
end)

---------------------------------------------------------------------------
-- 9240
---------------------------------------------------------------------------
test("9240 availability claims are compared between content versions", function()
    local v1 = {
        { key = "mount:a", how = "vendor", name = "A" },
        { key = "mount:b", how = "drop", name = "B", luck = { mobIds = { 1 } } },
        { key = "mount:c", how = "quest", name = "C" },
    }
    local v2 = {
        { key = "mount:a", how = "vendor", name = "A" },
        { key = "mount:b", how = "drop", name = "B", luck = { mobIds = {} } },   -- now uncertain
        { key = "mount:d", how = "vendor", name = "D" },
    }
    local name = function(e) return e.name end
    local d = CP.ClaimDiff(CP.Claims(v1, name), CP.Claims(v2, name))
    eq(#d.removed, 1, "one gone"); eq(d.removed[1].name, "C", "C")
    eq(#d.changed, 1, "one changed"); eq(d.changed[1].from, "drop/confirmed", "from"); eq(d.changed[1].to, "drop/uncertain", "to")
    eq(d.added, 1, "one new")
    AetherGuideDB.collectClaims = nil
    local review, first = CP:Audit(v1, "1.0", 10)
    eq(first, true, "first look keeps a snapshot"); eq(review, nil, "nothing to review")
    review = CP:Audit(v2, "1.0", 20)
    eq(review, nil, "same version: not compared")
    review = CP:Audit(v2, "1.1", 30)
    eq(#review.removed, 1, "review kept"); eq(review.from, "1.0", "from")
    local lines = CP.AuditLines(review, { ["mount:c"] = true })
    has(lines, "Collections changed from 1.0 to 1.1: 1 gone, 1 changed, 1 new.")
    has(lines, "Gone: C (was quest). Treat it as historical")
    has(lines, "It was on your collection goals.")
    has(lines, "Changed: B, from drop/confirmed to drop/uncertain.")
    eq(AetherGuideDB.collectClaims.review.to, "1.1", "kept until reviewed")
    AetherGuideDB.collectClaims = nil
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
