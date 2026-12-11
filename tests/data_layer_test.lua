-- 8.0 shared layer (DataLayer.lua): entities, confidence and guide checks.
-- Run from the repo root: lua5.1 tests/data_layer_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
AetherGuide = { L = setmetatable({}, { __index = function(_, k) return k end }) }
local E = AetherGuide
assert(loadfile("DataLayer.lua"))("AetherGuide", {})
print("8.0 data layer tests")

test("confidence words", function()
    eq(E:ConfidenceLevel(0.9), "verified"); eq(E:ConfidenceLevel(0.5), "estimated"); eq(E:ConfidenceLevel(0.1), "unverified")
    eq(E:ConfidenceLabel(nil), "Unverified", "nothing known")
    eq(E:CombineConfidence(0.9, nil, 0.5), 0.5, "least sure wins"); eq(E:CombineConfidence(), nil)
end)

test("an entity merges its sources; agreeing sources raise confidence, disagreeing ones lower it", function()
    E:RegisterEntitySource("pack", { kinds = { quest = true }, trust = 0.9,
        get = function(kind, id) if id == 1 then return { name = "Hides", map = 1437, x = 47.8, y = 56.2 } end
                                  if id == 2 then return { name = "Wolves", map = 1429, x = 10, y = 10 } end end })
    E:RegisterEntitySource("seen", { kinds = { quest = true }, trust = 0.5,
        get = function(kind, id) if id == 1 then return { x = 48.2, y = 56.0 } end
                                  if id == 2 then return { x = 40, y = 10 } end end })
    local r = E:Entity("quest", 1)
    eq(r.name, "Hides"); eq(r.x, 47.8, "the most trusted value"); eq(r.conflicts.x, nil, "within a map unit agrees")
    eq(r.verified, true); eq(#r.sources.x, 2)
    local w = E:Entity("quest", 2)
    eq(w.conflicts.x, true, "far apart"); eq(w.verified, false); assert(w.confidence < 0.8)
    eq(E:Entity("quest", 3), nil, "unknown"); eq(E:Entity("npc", 1), nil, "kind the sources don't know")
    eq(E:StepConfidence({ questId = 1 }) >= 0.8, true); eq(E:StepConfidence({ verified = true }), 1)
end)

test("a source that errors is skipped and the cache can be dropped", function()
    E:RegisterEntitySource("broken", { get = function() error("boom") end })
    E:ForgetEntities()
    eq(E:Entity("quest", 1).name, "Hides")
end)

test("guide checks: findings sorted by step, a failing check skipped, a score 0..100", function()
    E:RegisterGuideCheck("noPlace", function(g)
        local out = {}
        for i, s in ipairs(g.steps) do if not s.x then out[#out + 1] = { idx = i, severity = 2, text = "no place" } end end
        return out
    end, { label = "Steps without a place" })
    E:RegisterGuideCheck("bad", function() error("boom") end)
    local g = { steps = { { x = 1, y = 1 }, {}, { x = 2, y = 2 }, {} } }
    local f = E:CheckGuide(g)
    eq(#f, 2); eq(f[1].idx, 2); eq(f[1].check, "noPlace")
    local s = E:GuideScore(g, f)
    assert(s > 0 and s < 100, s)
    eq(E:GuideScore({ steps = { { x = 1 } } }), 100)
    eq(E:GuideScore({}), 0)
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
