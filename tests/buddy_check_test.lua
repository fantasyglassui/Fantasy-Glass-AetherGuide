-- Buddy check: your duo partner's health and distance.
-- Run from the repo root: lua5.1 tests/buddy_check_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreSafeWay.lua", "BuddyCheck.lua" })
-- Off by default (on by itself for Hardcore characters for the safety ones); these tests turn it on.
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.buddyCheck = true
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local BC = Engine.BuddyCheck
print("AetherGuide buddy check")

local partner = { hp = 80, x = 0, y = 0, dead = false }
local members = 2
IsInRaid = function() return false end
GetNumGroupMembers = function() return members end
UnitExists = function() return true end
UnitName = function(u) return u == "party1" and "Anna" or "Me" end
UnitHealth = function(u) return u == "party1" and partner.hp or 100 end
UnitHealthMax = function() return 100 end
UnitIsDeadOrGhost = function(u) return u == "party1" and partner.dead end
UnitPosition = function(u) if u == "party1" then return partner.y, partner.x, 0, 0 end return 0, 0, 0, 0 end

test("when it's worth a line", function()
    eq(BC.Worth({ share = 0.9, yards = 20 }, false), false, "fine and close")
    eq(BC.Worth({ share = 0.9, yards = 20 }, true), true, "hardcore: always")
    eq(BC.Worth({ share = 0.4, yards = 20 }, false), true, "hurt")
    eq(BC.Worth({ share = 0.9, yards = 150 }, false), true, "far")
    eq(BC.Text({ name = "Anna", share = 0.45, yards = 81 }), "Buddy: Anna, 45% health, about 80 yards away.", "text")
end)

test("the line in a party of two", function()
    Engine.SafeWay.IsHardcore = function() return false end
    eq(BC:Line(), nil, "partner fine and close")
    partner.x = 150
    assert(BC:Line():find("150 yards", 1, true), "far away")
    members = 3
    eq(BC:Line(), nil, "not a duo")
    members = 2
    Engine.SafeWay.IsHardcore = function() return true end
    partner.x = 10
    assert(BC:Line():find("80% health", 1, true), "hardcore shows it always")
end)

test("a warning when your partner's health gets low, once", function()
    local out = {}
    local old = print; print = function(s) out[#out + 1] = s end
    partner.hp = 25; fire("UNIT_HEALTH", "party1")
    partner.hp = 20; fire("UNIT_HEALTH", "party1")
    partner.hp = 70; fire("UNIT_HEALTH", "party1")
    partner.hp = 10; fire("UNIT_HEALTH", "party1")
    print = old
    eq(#out, 2, "once per drop")
    Engine:SetSetting("buddyCheck", false)
    eq(BC:Line(), nil, "off")
end)

H.done()
