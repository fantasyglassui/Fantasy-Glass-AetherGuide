-- A guide per character (#89): each character keeps its own guide, step,
-- skips and choices; the account only shares settings.
-- Run from the repo root: lua5.1 tests/per_character_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at, fire = H.test, H.eq, H.Engine, H.at, H.fire
local player = H.player
print("AetherGuide per character tests")

local name = "Aria"
function UnitName() return name end
function GetRealmName() return "Forever" end

local g1 = H.newGuide({ at("ACCEPT", { questId = 1 }), at("ACCEPT", { questId = 2 }), at("ACCEPT", { questId = 3 }) })
local g2 = H.newGuide({ at("ACCEPT", { questId = 11 }), at("ACCEPT", { questId = 12 }) })
g2.choices = { { group = "g", options = { { id = "a" }, { id = "b" } } } }

-- Logging in as a character: WoW loads that character's saved table (or
-- none), then the add-on loads and the player enters the world.
local function login(who, charTable)
    name = who
    AetherGuideCharDB = charTable
    fire("ADDON_LOADED", "AetherGuide")
    fire("PLAYER_LOGIN")
    return AetherGuideCharDB
end

local aria, borin
test("two characters keep their own guide and step", function()
    aria = login("Aria", nil)
    Engine:SelectGuide(g1.id, 3)
    Engine:SkipStep()
    Engine.Branches:SetChoice(g2, "g", "b")
    eq(aria.owner, "Aria-Forever", "stamped with its character")

    borin = login("Borin", nil)
    eq(borin ~= aria, true, "a table of its own")
    Engine:SelectGuide(g2.id, 2)
    eq(borin.activeGuideId, g2.id, "Borin on guide 2")
    eq(Engine.Branches:GetChoice(g2, "g"), "a", "Borin has the default path")
    eq(next(borin.skippedSteps), nil, "Borin skipped nothing")

    login("Aria", aria)
    eq(AetherGuideCharDB.activeGuideId, g1.id, "Aria still on guide 1")
    eq(AetherGuideCharDB.guideProgress[g1.id] >= 3, true, "Aria's place kept")
    eq(Engine:IsStepSkipped(g1.id, 3), true, "Aria's skip kept")
    eq(Engine.Branches:GetChoice(g2, "g"), "b", "Aria's path kept")
    eq(borin.activeGuideId, g2.id, "Borin untouched")
end)

test("the account's saved data holds no one's place in a route", function()
    for _, field in ipairs(Engine.PER_CHARACTER_FIELDS) do
        eq(AetherGuideDB[field], nil, field .. " not shared")
    end
end)

test("a copied character folder is noticed (so the start finder treats it as new)", function()
    local copy = {}
    for k, v in pairs(aria) do copy[k] = v end
    player.level = 12 -- past the brand-new-character check
    Engine.StartAnywhere.askedThisSession = false
    login("Cara", copy)
    eq(Engine.charDataFromElsewhere, true, "noticed")
    eq(copy.owner, "Cara-Forever", "now Cara's")
    login("Cara", copy)
    eq(Engine.charDataFromElsewhere, false, "next login it is Cara's own")
end)

H.done()
