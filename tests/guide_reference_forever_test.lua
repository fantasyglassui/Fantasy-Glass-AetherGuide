-- 6.0 final #12: quest reference records for every quest a starter route points at
-- (GuideReferenceForever.lua, built by the campaign repo's tools/quest_reference.py).
-- Run from the repo root: lua5.1 tests/guide_reference_forever_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1 else failed = failed + 1; print("  FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg) if a ~= b then error(("%s: expected %s, got %s"):format(msg, tostring(b), tostring(a)), 2) end end
print("AetherGuide quest reference records")

local function fresh(pre)
    AetherGuide = { API_VERSION = 1 }
    if pre then pre(AetherGuide) end
    dofile("GuideReference.lua"); dofile("GuidePointReference.lua"); dofile("GuideReferenceForever.lua")
    return AetherGuide
end

-- Quests on the starter routes no data in either repo covers (the campaign repo's
-- tools/audit/QUEST_REFERENCE.md lists every guide's): none today.
local KNOWN_MISSING = {}

test("every quest on the starter routes has a reference record", function()
    local E = fresh()
    local missing = {}
    local files = { "Alliance_DunMorogh", "Alliance_Elwynn", "Alliance_Teldrassil", "Horde_Durotar", "Horde_Mulgore",
                    "Horde_Tirisfal", "Journey_Skyborne", "Skyborne_ZephrasIsle" }
    local n = 0
    for _, f in ipairs(files) do
        local guides = {}
        AetherGuide.RegisterGuide = function(_, g) guides[#guides + 1] = g end
        dofile("AetherGuide_Starter/" .. f .. ".lua")
        for _, g in ipairs(guides) do
            for _, s in ipairs(g.steps) do
                if type(s.questId) == "number" and s.questId > 0 then
                    n = n + 1
                    if not E.GuideQuestReference[s.questId] and not KNOWN_MISSING[s.questId] then
                        missing[#missing + 1] = s.questId
                    end
                end
            end
        end
    end
    assert(n > 1000, "starter steps read: " .. n)
    eq(#missing, 0, "quests with no record: " .. table.concat(missing, ","))
end)

test("a record already there is never replaced", function()
    local E = fresh()
    eq(E.GuideQuestReference[7], "1|A|783", "the forever-xp record of quest 7")
    local before = E.GuideQuestReference[7]
    AetherGuide.GuideQuestReference[2] = "kept"
    AetherGuide.GuidePointReference["2:TURNIN"] = "kept"
    dofile("GuideReferenceForever.lua")
    eq(E.GuideQuestReference[2], "kept", "loading the supplement again leaves a record alone")
    eq(E.GuidePointReference["2:TURNIN"], "kept", "and a spot")
    eq(E.GuideQuestReference[7], before, "and the snapshot's")
end)

test("supplement records read like the snapshot's (level|side|pre)", function()
    local E = fresh()
    local n = 0
    for id, v in pairs(E.GuideQuestReference) do
        n = n + 1
        assert(type(id) == "number" and type(v) == "string" and v:match("^%d+|[AH]?|[%d,%-]*$"), tostring(id) .. "=" .. tostring(v))
    end
    assert(n > 4400, "snapshot plus supplement: " .. n)
    local level, side, pre = E.GuideQuestReference[2]:match("^(%d+)|([^|]*)|(.*)$")
    eq(level, "20", "Sharptalon's Claw: level 20 (AllTheThings)"); eq(side, "H", "Horde"); eq(pre, "6383", "after 6383")
end)

test("giver and turn-in spots are on a map, in range, with the NPC's name", function()
    local E = fresh()
    local n = 0
    for key, p in pairs(E.GuidePointReference) do
        n = n + 1
        assert(key:match("^%d+:ACCEPT$") or key:match("^%d+:TURNIN$"), key)
        assert(type(p[1]) == "number" and p[2] >= 0 and p[2] <= 100 and p[3] >= 0 and p[3] <= 100, key)
        assert(type(p[5]) == "string" and p[5] ~= "" and type(p[6]) == "string", key)
    end
    assert(n > 700, "spots: " .. n)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
