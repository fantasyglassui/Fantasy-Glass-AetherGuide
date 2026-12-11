-- 6.0 final #13: a pickup the route lists before its prerequisite's hand-in says
-- where the guide hands that prerequisite in (GuideQuality.lua, Q:LaterHandIn and
-- the guideQuality note line).
-- Run from the repo root: lua5.1 tests/guide_quality_order_test.lua
local load = dofile("tests/harness.lua")
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local H = load({ "Locales.lua", "Locales/enUS.lua", "GuideReference.lua", "GuidePointReference.lua",
    "GuideReferenceForever.lua", "GuideQuality.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local Q = Engine.GuideQuality
print("AetherGuide guide check: prerequisites handed in later")

-- Reference: quest 900001 needs 900000 (as the forever-xp data lists a chain).
Engine.GuideQuestReference[900000] = "1||"
Engine.GuideQuestReference[900001] = "1||900000"
Engine.questNames = Engine.questNames or {}
Engine.questNames[900000] = "Powering the Pylons"

local function line(g, i)
    for _, p in ipairs(Engine.noteProviders) do
        if p.id == "guideQuality" then return p.fn(g.steps[i], g, i) end
    end
end

test("the pickup before its prerequisite's hand-in names that step", function()
    local g = H.newGuide({
        at("ACCEPT", { questId = 900000 }),
        at("ACCEPT", { questId = 900001 }),
        at("COMPLETE", { questId = 900000 }),
        at("TURNIN", { questId = 900000 }),
    })
    local q, step = Q:LaterHandIn(g, 2, { 900000 })
    eq(q, 900000, "the prerequisite"); eq(step, 4, "its hand-in")
    local text = line(g, 2)
    assert(text and text:find("step 4", 1, true) and text:find("Powering the Pylons", 1, true), tostring(text))
end)

test("no hand-in later in the guide: the usual line", function()
    local g = H.newGuide({ at("ACCEPT", { questId = 900001 }), at("TURNIN", { questId = 900001 }) })
    eq(Q:LaterHandIn(g, 1, { 900000 }), nil, "nothing later")
    local text = line(g, 1)
    assert(text and text:find("usually done first", 1, true), tostring(text))
end)

test("a hand-in on another class's path doesn't count", function()
    local g = H.newGuide({
        at("ACCEPT", { questId = 900001 }),
        at("TURNIN", { questId = 900000, class = "MAGE" }),
    })
    eq(Q:LaterHandIn(g, 1, { 900000 }), nil, "the warrior never hands it in here")
end)

test("done already: no line", function()
    H.completedQuests[900000] = true
    local g = H.newGuide({ at("ACCEPT", { questId = 900001 }), at("TURNIN", { questId = 900000 }) })
    eq(line(g, 1), nil, "nothing to say")
    H.completedQuests[900000] = nil
end)

test("the string is translated in every language", function()
    local key = "This guide hands in %s later (step %d): take this quest after that."
    for _, loc in ipairs({ "deDE", "esES", "esMX", "frFR", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }) do
        local text = io.open("Locales/" .. loc .. ".lua"):read("*a")
        local s = text:match('%["' .. key:gsub("%p", "%%%0") .. '"%] = "([^"]*)"')
        assert(s, loc .. " has no translation")
        local a, b = s:find("%%s"), s:find("%%d")
        assert(a and b and a < b, loc .. ": %s before %d")
    end
end)

H.done()
