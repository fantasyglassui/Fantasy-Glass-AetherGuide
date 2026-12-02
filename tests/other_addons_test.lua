-- TomTom and Questie (OtherAddons.lua).
-- Run from the repo root: lua5.1 tests/other_addons_test.lua
local H = dofile("tests/harness.lua")({ "OtherAddons.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local OA = Engine.OtherAddons
print("TomTom and Questie tests")

-- A stand-in TomTom with its public waypoint calls.
local added, removed, nextUid = {}, {}, 0
local function installTomTom()
    TomTom = {
        AddWaypoint = function(self, m, x, y, opts)
            assert(self == TomTom, "called as a method")
            nextUid = nextUid + 1
            local uid = { n = nextUid }
            added[#added + 1] = { uid = uid, m = m, x = x, y = y, opts = opts }
            return uid
        end,
        RemoveWaypoint = function(self, uid) removed[#removed + 1] = uid end,
    }
end

test("without TomTom nothing happens", function()
    TomTom = nil
    Engine:SelectGuide(H.newGuide({ H.at("GRIND", { level = 60 }) }).id)
    eq(OA:HasTomTom(), false, "no TomTom")
end)

local guide
test("the step in focus becomes a TomTom waypoint", function()
    installTomTom()
    guide = H.newGuide({
        H.at("GRIND", { level = 60, x = 40, y = 60 }),
        H.at("GRIND", { level = 61, x = 70, y = 20 }),
    })
    Engine:SelectGuide(guide.id)
    eq(#added, 1, "added")
    eq(added[1].m, 1429, "map")
    eq(math.abs(added[1].x - 0.40) < 1e-9, true, "x is 0-1")
    eq(math.abs(added[1].y - 0.60) < 1e-9, true, "y is 0-1")
    eq(added[1].opts.from, "AetherGuide", "from")
    eq(added[1].opts.title:find("^AetherGuide: ") ~= nil, true, "title")
end)

test("same spot isn't added twice; a new step replaces ours", function()
    OA:UpdateTomTom()
    eq(#added, 1, "not added again")
    Engine:NextStep()
    eq(#added, 2, "new waypoint")
    eq(removed[1], added[1].uid, "old one removed")
    eq(math.abs(added[2].x - 0.70) < 1e-9, true, "new spot")
end)

test("smart travel's leg goes to TomTom when there is one", function()
    local realHint, realMap = Engine.GetTravelHint, C_Map.GetMapPosFromWorldPos
    Engine.GetTravelHint = function() return { target = { cont = 0, x = 100, y = 250 }, text = "Fly from A to B." } end
    C_Map.GetMapPosFromWorldPos = function(cont, pos) return 1453, { x = pos.x / 1000, y = pos.y / 1000 } end
    OA:UpdateTomTom()
    local last = added[#added]
    eq(last.m, 1453, "the flight master's map")
    eq(math.abs(last.x - 0.1) < 1e-9 and math.abs(last.y - 0.25) < 1e-9, true, "the flight master's spot")
    eq(last.opts.title, "AetherGuide: Fly from A to B.", "says the leg")
    -- A spot off the map isn't used: back to the step.
    C_Map.GetMapPosFromWorldPos = function() return 1453, { x = 1.5, y = 0.2 } end
    OA:UpdateTomTom()
    eq(added[#added].m, 1429, "falls back to the step")
    Engine.GetTravelHint, C_Map.GetMapPosFromWorldPos = realHint, realMap
end)

test("turning it off removes our waypoint; errors in TomTom are contained", function()
    local before = #removed
    Engine:SetSetting("tomtomWaypoint", false)
    eq(#removed, before + 1, "removed")
    local count = #added
    OA:UpdateTomTom()
    eq(#added, count, "not added while off")
    Engine:SetSetting("tomtomWaypoint", true)
    eq(#added, count + 1, "back on")
    TomTom.AddWaypoint = function() error("TomTom broke") end
    Engine:NextStep() -- no error escapes
    TomTom = nil
end)

test("with Questie, quest pins other than the step in focus are left out", function()
    local g = H.newGuide({
        H.at("ACCEPT", { questId = 5 }), H.at("TRAVEL"), H.at("TURNIN", { questId = 5 }),
    })
    QuestieLoader = nil
    eq(Engine:ShouldHideMapPin(g.steps[3], 3, 1), false, "no Questie: keep")
    QuestieLoader = {}
    eq(Engine:ShouldHideMapPin(g.steps[3], 3, 1), true, "Questie: turn-in left out")
    eq(Engine:ShouldHideMapPin(g.steps[1], 1, 1), false, "the step in focus stays")
    eq(Engine:ShouldHideMapPin(g.steps[2], 2, 1), false, "travel stays")
    Engine:SetSetting("questieFewerPins", false)
    eq(Engine:ShouldHideMapPin(g.steps[3], 3, 1), false, "setting off: keep")
    Engine:SetSetting("questieFewerPins", true)
    C_AddOns = { IsAddOnLoaded = function(name) return name == "Questie" end }
    QuestieLoader = nil
    eq(OA:HasQuestie(), true, "found by add-on name")
    C_AddOns = nil
end)

H.done()
