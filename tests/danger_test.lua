-- Danger nearby (Danger.lua).
-- Run from the repo root: lua5.1 tests/danger_test.lua
local H = dofile("tests/harness.lua")({ "Danger.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local D = Engine.Danger
print("Danger nearby tests")

-- Units the nameplates show: token -> { name, level, classification, hostile, dead, player, guid }
local units = {}
UnitExists = function(u) return units[u] ~= nil end
UnitName = function(u) return units[u] and units[u].name end
UnitGUID = function(u) return units[u] and units[u].guid end
local realUnitLevel = UnitLevel
UnitLevel = function(u)
    if u == "player" then return player.level end
    return units[u] and units[u].level
end
UnitClassification = function(u) return units[u] and units[u].classification or "normal" end
UnitCanAttack = function(_, u) return units[u] and units[u].hostile ~= false end
UnitReaction = function(u) return units[u] and (units[u].reaction or 2) end
UnitIsDead = function(u) return units[u] and units[u].dead or false end
UnitIsPlayer = function(u) return units[u] and units[u].player or false end
local instance = false
IsInInstance = function() return instance, instance and "party" or "none" end
local sounds = 0
PlaySound = function() sounds = sounds + 1 end

local function plate(token, info)
    units[token] = info
    fire("NAME_PLATE_UNIT_ADDED", token)
end
local function clearPlates()
    for token in pairs(units) do
        units[token] = nil
        fire("NAME_PLATE_UNIT_REMOVED", token)
    end
end

test("IsThreat: elites, much higher levels and skulls count", function()
    local function t(level, class, extra)
        local i = { level = level, classification = class or "normal", hostile = true }
        for k, v in pairs(extra or {}) do i[k] = v end
        return D.IsThreat(i, 10)
    end
    eq(t(10), false, "same level normal")
    eq(t(13), false, "3 above")
    eq(t(14), true, "4 above")
    eq(t(-1), true, "skull")
    eq(t(10, "elite"), true, "elite same level")
    eq(t(8, "elite"), true, "elite 2 below")
    eq(t(7, "elite"), false, "elite 3 below")
    eq(t(9, "rareelite"), true, "rare elite")
    eq(t(5, "worldboss"), true, "world boss")
    eq(t(20, "elite", { hostile = false }), false, "not hostile")
    eq(t(20, "elite", { dead = true }), false, "dead")
    eq(t(20, "elite", { player = true }), false, "enemy players aren't counted")
end)

test("an elite near the step shows a line", function()
    player.level, player.x, player.y = 10, 0.5, 0.5
    Engine:SelectGuide(H.newGuide({ H.at("GRIND", { level = 60 }) }).id)
    plate("nameplate1", { name = "Defias Overseer", level = 12, classification = "elite", guid = "Creature-0-1-0-1-1-a" })
    plate("nameplate2", { name = "Young Wolf", level = 9, guid = "Creature-0-1-0-1-2-b" })
    D:Scan()
    eq(#D.threats, 1, "one threat")
    local line = D:NoteLine(Engine:GetActiveStep())
    eq(line ~= nil and line:find("Danger nearby", 1, true) ~= nil, true, "line")
    eq(line:find("Defias Overseer (elite, level 12)", 1, true) ~= nil, true, "names it: " .. tostring(line))
    eq(line:find("Young Wolf", 1, true), nil, "not the easy one")
    -- It shows in the tracker through the note lines.
    local found = false
    for _, l in ipairs(Engine:GetNoteLines(Engine:GetActiveStep(), Engine:GetActiveGuide(), 1)) do
        if l:find("Defias Overseer", 1, true) then found = true end
    end
    eq(found, true, "note line registered")
    clearPlates()
end)

test("several threats: the worst two, then a count", function()
    player.level, player.x, player.y = 10, 0.5, 0.5
    plate("nameplate1", { name = "A", level = 15, guid = "g1" })
    plate("nameplate2", { name = "B", level = -1, guid = "g2" })
    plate("nameplate3", { name = "C", level = 16, guid = "g3" })
    D:Scan()
    local line = D:NoteLine(Engine:GetActiveStep())
    eq(line:find("B (level ??), C (level 16) and 1 more.", 1, true) ~= nil, true, line)
    clearPlates()
end)

test("nothing when far from the step, in a dungeon, or turned off", function()
    player.level, player.x, player.y = 10, 0.9, 0.9 -- over 500 yards away
    plate("nameplate1", { name = "Ogre", level = 30, guid = "g4" })
    D:Scan()
    eq(#D.threats, 0, "far away")
    player.x, player.y = 0.5, 0.5
    instance = true
    D:Scan()
    eq(#D.threats, 0, "in a dungeon")
    instance = false
    D:Scan()
    eq(#D.threats, 1, "back near the step")
    Engine:SetSetting("dangerNearby", false)
    eq(#D.threats, 0, "turned off clears it")
    eq(D:NoteLine(Engine:GetActiveStep()), nil, "no line")
    eq(next(D.plates), nil, "stops tracking plates")
    Engine:SetSetting("dangerNearby", true)
    clearPlates()
end)

test("the route's warning shows on its step", function()
    player.x, player.y = 0.5, 0.5
    Engine:SelectGuide(H.newGuide({ H.at("GRIND", { level = 60, warn = "Elite ogres patrol the road." }) }).id)
    local line = D:NoteLine(Engine:GetActiveStep())
    eq(line, "|cffff7a7aCareful:|r Elite ogres patrol the road.", "warn line")
end)

test("the route's warning shows once: not again in the danger list, not when the note says it", function()
    player.level, player.x, player.y = 10, 0.5, 0.5
    Engine:SelectGuide(H.newGuide({ H.at("GRIND", { level = 60,
        warn = "A rare monster can roam here (Vultros, level 26)." }) }).id)
    plate("nameplate1", { name = "Vultros", level = 26, classification = "rareelite", guid = "g9" })
    plate("nameplate2", { name = "Ogre", level = 30, guid = "g10" })
    D:Scan()
    local line = D:NoteLine(Engine:GetActiveStep())
    local _, n = line:gsub("Vultros", "")
    eq(n, 1, "Vultros named once: " .. line)
    eq(line:find("Ogre (level 30)", 1, true) ~= nil, true, "other threats still listed")
    clearPlates()
    local step = H.at("GRIND", { level = 60, note = "Kill ogres. Careful: elite ogres walk this road.",
        warn = "elite ogres walk this road." })
    eq(D:NoteLine(step), nil, "the note already says it")
    eq(Engine:GetStepWarning(step), nil, "no warning to add")
    eq(Engine:GetStepWarning(H.at("GRIND", { warn = "  " })), nil, "blank")
end)

test("sound only when turned on, once per enemy", function()
    player.level, player.x, player.y = 10, 0.5, 0.5
    sounds = 0
    Engine:SelectGuide(H.newGuide({ H.at("GRIND", { level = 60 }) }).id)
    plate("nameplate1", { name = "Ogre", level = 30, guid = "ogre-1" })
    D:Scan()
    eq(sounds, 0, "off by default")
    Engine:SetSetting("dangerSound", true)
    plate("nameplate1", { name = "Ogre", level = 30, guid = "ogre-1" })
    D:Scan(); D:Scan()
    eq(sounds, 1, "once")
    plate("nameplate2", { name = "Ogre Mage", level = 31, guid = "ogre-2" })
    D:Scan()
    eq(sounds, 2, "a new one")
    Engine:SetSetting("dangerSound", false)
    clearPlates()
end)

test("only ticks while plates are up", function()
    clearPlates()
    eq(D.frame.scripts.OnUpdate, nil, "idle")
    plate("nameplate1", { name = "Ogre", level = 30, guid = "g5" })
    eq(type(D.frame.scripts.OnUpdate), "function", "ticking")
    clearPlates()
    eq(D.frame.scripts.OnUpdate, nil, "idle again")
end)

UnitLevel = realUnitLevel
H.done()
