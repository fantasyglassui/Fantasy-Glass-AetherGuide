-- Dungeon walkthroughs (Walkthrough.lua): switch in when you enter the
-- dungeon, back out when you leave, boss list and tips, kills ticked off;
-- zone suggestions and start anywhere never pick walkthroughs or class guides.
-- Run from the repo root: lua5.1 tests/walkthrough_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua",
    "StartAnywhere.lua", "Danger.lua", "Walkthrough.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local WT = Engine.Walkthrough
print("AetherGuide dungeon walkthroughs")

local where = { inside = false, kind = "none", instanceId = nil }
IsInInstance = function() return where.inside, where.kind end
GetInstanceInfo = function() return "Dungeon", where.kind, 1, "Normal", 5, 0, false, where.instanceId end
local combat = false
InCombatLockdown = function() return combat end
local combatLog
CombatLogGetCurrentEventInfo = function() return unpack(combatLog) end
function strsplit(sep, s)
    local out = {}
    for piece in (s .. sep):gmatch("([^" .. sep .. "]*)" .. sep) do out[#out + 1] = piece end
    return unpack(out)
end

local route = H.newGuide({
    H.at("ACCEPT", { questId = 501 }), H.at("TURNIN", { questId = 501 }),
    H.at("ACCEPT", { questId = 502 }), H.at("TURNIN", { questId = 502 }),
})
local wt = {
    id = "pack_dc_dungeon_test", title = "Deadmines walkthrough", kind = "walkthrough", pack = "dungeons_classes",
    faction = "Both", dungeon = "The Deadmines", instanceId = 36, mapIds = { 291, 292 }, minLevel = 15, maxLevel = 22,
    bosses = {
        { name = "Rhahk'Zor", npcId = 644 }, { name = "Sneed", npcId = 643 }, { name = "Gilnid", npcId = 1763 },
        { name = "Mr. Smite", npcId = 646 }, { name = "Captain Greenskin", npcId = 647 }, { name = "Edwin VanCleef", npcId = 639 },
    },
    tips = { { text = "Defias Evokers cast fire: interrupt them." }, "Watch for patrols in the shipyard." },
    steps = {
        { action = "TRAVEL", zoneMapId = 1436, x = 42, y = 72, radius = 40, optional = true,
          warn = "Defias Evokers cast fire: interrupt them.", note = "The Deadmines: the entrance is here." },
        { action = "COMPLETE", questId = 503, zoneMapId = 291, gameWaypoint = true, note = "Red Silk Bandanas." },
    },
}
assert(Engine:RegisterGuide(wt))
local cls = { id = "pack_dc_class_warrior", title = "Warrior guide", kind = "class", pack = "dungeons_classes",
    faction = "Both", steps = { H.at("TRAIN", { zoneMapId = 1429 }) } }
assert(Engine:RegisterGuide(cls))

local function enter(id, map)
    where.inside, where.kind, where.instanceId = true, "party", id
    player.map = map or 291
    fire("PLAYER_ENTERING_WORLD")
end
local function leave()
    where.inside, where.kind, where.instanceId = false, "none", nil
    player.map = 1429
    fire("PLAYER_ENTERING_WORLD")
end

test("entering the dungeon switches to its walkthrough; leaving goes back to your route", function()
    Engine:SelectGuide(route.id, 3)
    enter(36)
    eq(Engine:GetActiveGuide().id, wt.id, "switched in")
    local n = Engine:GetRouteNotice()
    assert(n and n.text:find("go back to", 1, true), "notice says so")
    leave()
    eq(Engine:GetActiveGuide().id, route.id, "back on the route")
    eq(select(2, Engine:GetActiveStep()), 3, "at the same step")
end)

test("found by map when the instance ID doesn't match, and not in combat", function()
    combat = true
    enter(9999, 292)
    eq(Engine:GetActiveGuide().id, route.id, "waits while in combat")
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    eq(Engine:GetActiveGuide().id, wt.id, "switches after combat")
    leave()
end)

test("with the setting off it asks instead", function()
    Engine:SetSetting("walkthroughSwitch", false)
    enter(36)
    eq(Engine:GetActiveGuide().id, route.id, "not switched")
    local n = Engine:GetRouteNotice()
    assert(n and n.text:find("There's a walkthrough", 1, true), "offered")
    n.buttons[2].fn()
    eq(Engine:GetActiveGuide().id, wt.id, "Open it switches")
    leave()
    eq(Engine:GetActiveGuide().id, route.id, "and back")
    Engine:SetSetting("walkthroughSwitch", true)
end)

test("a route you pick yourself in the dungeon stays when you leave", function()
    enter(36)
    Engine:SelectGuide(route.id, 1)
    leave()
    eq(select(2, Engine:GetActiveStep()), 1, "kept your pick")
end)

local function noteText(idx)
    local step = wt.steps[idx]
    return table.concat(Engine:GetNoteLines(step, wt, idx), "\n")
end

test("the boss list and tips show under the step, the warning once", function()
    enter(36)
    local text = noteText(1)
    assert(text:find("Bosses left:|r Rhahk'Zor > Sneed > Gilnid > Mr. Smite (+2 more).", 1, true), text)
    assert(text:find("Watch for patrols in the shipyard.", 1, true), "tip shown: " .. text)
    local _, n = text:gsub("interrupt them", "")
    eq(n, 1, "the tip that's also the step's warning shows once")
    assert(not noteText(2):find("Tip:", 1, true), "tips only at the start")
    leave()
end)

test("bosses tick off on ENCOUNTER_END and from the combat log", function()
    enter(36)
    fire("ENCOUNTER_END", 1234, "Rhahk'Zor", 1, 5, 1)
    fire("ENCOUNTER_END", 1235, "Sneed", 1, 5, 0) -- a wipe doesn't count
    combatLog = { 0, "UNIT_DIED", false, "", "", 0, 0, "Creature-0-1-36-1-1763-0000AB", "Gilnid" }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    eq(WT:IsKilled(wt, 1), true, "Rhahk'Zor")
    eq(WT:IsKilled(wt, 2), false, "Sneed (wipe)")
    eq(WT:IsKilled(wt, 3), true, "Gilnid")
    local text = noteText(2)
    assert(text:find("Sneed > Mr. Smite > Captain Greenskin > Edwin VanCleef, 2 of 6 down.", 1, true), text)
    leave()
    -- Back in soon: the same run.
    enter(36)
    eq(WT:IsKilled(wt, 1), true, "same run")
    leave()
end)

test("/ag bosses lists them; /ag bosses reset clears the run", function()
    enter(36)
    Engine.slashCommands.bosses.fn("")
    Engine.slashCommands.bosses.fn("reset")
    eq(WT:IsKilled(wt, 1), false, "cleared")
    leave()
end)

test("zone suggestions and the first-login pick never choose a walkthrough or class guide", function()
    eq(Engine:IsSideGuide(wt), true, "walkthrough")
    eq(Engine:IsSideGuide(cls), true, "class guide")
    eq(Engine:IsSideGuide(route), false, "route")
    -- Standing on the walkthrough's and the class guide's first-step maps.
    AetherGuideCharDB.activeGuideId = nil
    player.map = 1436
    local g = Engine:FindGuideForCurrentZone()
    assert(not g or not Engine:IsSideGuide(g), "zone suggestion picked " .. tostring(g and g.id))
    player.map = 1429
    g = Engine:FindGuideForCurrentZone()
    assert(not g or not Engine:IsSideGuide(g), "zone suggestion picked " .. tostring(g and g.id))
end)

test("start anywhere never offers them", function()
    eq(Engine.StartAnywhere:Evaluate(wt), nil, "walkthrough")
    eq(Engine.StartAnywhere:Evaluate(cls), nil, "class guide")
    assert(Engine.StartAnywhere:Evaluate(route) ~= nil, "the route is scored")
end)

H.done()
