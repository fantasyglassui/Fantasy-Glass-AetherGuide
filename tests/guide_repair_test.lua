-- 8.0, 8018 guide repair (GuideRepair.lua): proposed fixes for outdated
-- steps, each with its evidence, as guide checks.
-- Run from the repo root: lua5.1 tests/guide_repair_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "ZoneRoute.lua", "DataLayer.lua",
    "GuideGenerator.lua", "GuideGeneratorMore.lua", "GuideRepair.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local GR = E.GuideRepair
AetherGuideDB = AetherGuideDB or {}
print("AetherGuide guide repair")

local function st(action, q, x, y, extra)
    local s = { action = action, questId = q, zoneMapId = 1429, x = x or 10, y = y or 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function base(extra)
    local look = { own = function() return false end, known = function() return true end, elsewhere = function() return false end,
        givers = function() return nil end, sourceSteps = function() return {} end, entity = function() return nil end }
    for k, v in pairs(extra or {}) do look[k] = v end
    return look
end

test("a quest the data marks as gone: make it optional, with the source", function()
    local g = { id = "pack", steps = { st("ACCEPT", 5), st("TURNIN", 5), st("ACCEPT", 6) } }
    local look = base({ entity = function(kind, id)
        if kind == "quest" and id == 5 then return { removed = true, confidence = 0.9, sources = { removed = { { source = "game" } } } } end
    end })
    local f = GR.QuestGone(g, look)
    eq(#f, 1, "once per quest"); eq(f[1].idx, 1); eq(f[1].severity, 3); eq(f[1].fix.optional, true)
    assert(f[1].evidence:find("game"), f[1].evidence)
end)

test("in your own routes, a quest nothing knows is flagged; in a pack's route it isn't", function()
    local g = { id = "mine", steps = { st("ACCEPT", 7) } }
    local look = base({ own = function(id) return id == "mine" end, known = function() return false end })
    eq(#GR.QuestGone(g, look), 1)
    eq(#GR.QuestGone({ id = "pack", steps = g.steps }, look), 0, "a pack route isn't second-guessed this way")
    look.elsewhere = function() return true end
    eq(#GR.QuestGone(g, look), 0, "another pack has it")
    eq(#GR.QuestGone({ id = "d", generated = {}, steps = { st("ACCEPT", 7) } }, base({ known = function() return false end })), 1, "drafts count as yours")
end)

test("a pickup away from every spawn of the quest's giver: move it to the nearest one", function()
    local g = { id = "pack", steps = { st("ACCEPT", 5, 10, 10), st("ACCEPT", 6, 50, 50), st("ACCEPT", 7, 30, 30, { item = 99 }) } }
    local look = base({ givers = function(q)
        if q == 5 then return { { npc = 1, name = "Smith", spawns = { { map = 1429, x = 40, y = 40 }, { map = 1429, x = 20, y = 21 } } } } end
        if q == 6 then return { { npc = 2, name = "Jones", spawns = { { map = 1429, x = 51, y = 50 } } } } end
        if q == 7 then return { { npc = 3, name = "Item", spawns = { { map = 1429, x = 90, y = 90 } } } } end
    end })
    local f = GR.GiverMoved(g, look)
    eq(#f, 1, "only the moved one; not one that's close, not an item pickup")
    eq(f[1].idx, 1); eq(f[1].fix.x, 20); eq(f[1].fix.y, 21)
    assert(f[1].evidence:find("Estimated"), "without an entity record the NPC data counts as estimated")
    eq(#GR.GiverMoved(g, base()), 0, "no NPC data loaded: nothing said")
    local other = base({ givers = function() return { { npc = 1, spawns = { { map = 1411, x = 1, y = 1 } } } } end })
    eq(#GR.GiverMoved(g, other), 0, "giver only on another map: can't tell")
end)

test("your own route against the packs: all agree somewhere else, propose it", function()
    local g = { id = "mine", steps = { st("ACCEPT", 5, 10, 10), st("TURNIN", 5, 10, 10) } }
    local packA = { id = "a", title = "Pack A" }
    local look = base({ own = function(id) return id == "mine" end, sourceSteps = function(action, q)
        if action == "ACCEPT" then return { { step = st("ACCEPT", 5, 30, 30), guide = packA }, { step = st("ACCEPT", 5, 30.5, 30), guide = { id = "b" } } } end
        return { { step = st("TURNIN", 5, 30, 30), guide = packA }, { step = st("TURNIN", 5, 60, 60), guide = { id = "b" } } }
    end })
    local f = GR.PackMoved(g, look)
    eq(#f, 1, "the turn-in's sources disagree: nothing proposed")
    eq(f[1].idx, 1); eq(f[1].fix.x, 30); eq(f[1].fix.zoneMapId, nil)
    eq(#GR.PackMoved({ id = "pack", steps = g.steps }, look), 0, "not for a pack's own route")
end)

test("the checks are registered and run on loaded data without errors", function()
    local ids = {}
    for _, c in ipairs(E:GuideChecks()) do ids[c.id] = true end
    assert(ids.repairQuestGone and ids.repairGiverMoved and ids.repairPackMoved and ids.generatedDraft)
    E:RegisterGuide({ id = "pack_x", title = "X", faction = "Alliance", steps = { st("ACCEPT", 5, 30, 30), st("TURNIN", 5, 30, 30) } })
    AetherGuideDB.importedGuides = { mine = "x" }
    local mine = { id = "mine", title = "Mine", steps = { st("ACCEPT", 5, 10, 10) } }
    local f = E:CheckGuide(mine)
    local hit
    for _, x in ipairs(f) do if x.check == "repairPackMoved" then hit = x end end
    assert(hit and hit.fix.x == 30, "the loaded pack's place")
end)

H.done()
