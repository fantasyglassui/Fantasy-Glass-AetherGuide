-- The 4.5 settings audit: every setting sits in the section a player would
-- look in, the sections fit the settings window, and the defaults the owner
-- picked stay as they are.
-- Run from the repo root: lua5.1 tests/settings_audit_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: settings audit")

local defs = {}
for _, d in ipairs(Engine.settingDefs) do defs[d.key] = d end
local function section(key)
    assert(defs[key], "no setting " .. key)
    return Engine:GetSettingSection(defs[key])
end

test("safety and Hardcore settings are together", function()
    for _, k in ipairs({ "hardcoreConservative", "hardcoreConfirm", "hardcoreAllowCaution", "safeWayOut", "safeSpot",
        "safeLevelCheck", "hardcoreZoneSkip", "lowHealthSound", "overpullWarning", "lowManaWarning", "buddyCheck",
        "deathReport", "deathHelper", "dangerNearby", "dangerSound", "stepDanger", "patrolWarning", "referenceRisk",
        "escapeHints", "corpseArrow" }) do
        assert(section(k) == "safety", k .. " is in " .. section(k))
    end
end)

test("profession settings are together", function()
    for _, k in ipairs({ "profitAware", "cooldownReminders", "firstAidReminder", "professionTrainerNearby",
        "gatheringDetours", "gatherHeatMap", "recipeVendorPins" }) do
        assert(section(k) == "professions", k .. " is in " .. section(k))
    end
end)

test("travel, party and chat settings sit with their kind", function()
    assert(section("mailReminder") == "travel")
    assert(section("flightNearby") == "travel" and section("flightNearbyAlert") == "travel")
    for _, k in ipairs({ "followLeader", "groupFinderHint", "groupQuestAhead", "groupSizeLine" }) do
        assert(section(k) == "party", k)
    end
    assert(section("quietChat") == "display" and section("streamerMode") == "display")
end)

test("every section's name fits the settings window's list", function()
    local n = #Engine.SETTING_SECTIONS
    assert(40 + n * 25 <= 430 - 48, n .. " sections don't fit")
    for _, s in ipairs(Engine.SETTING_SECTIONS) do
        assert(#s.label <= 20, s.label .. " is too long for the section button")
        assert(Engine.Dashboard.SECTION_BLURBS[s.id], "no dashboard line for " .. s.id)
    end
end)

test("the owner's recent defaults are unchanged", function()
    for _, k in ipairs({ "itemQuestReminder", "greyQuestNote", "groupQuestAhead", "optionalSummary",
        "lowHealthSound", "overpullWarning", "buddyCheck", "trainerVisits", "dashboardOnLogin", "deathSkip" }) do
        assert(defs[k].default == false, k .. " should be off by default")
    end
end)

test("labels say Hardcore the same way", function()
    for _, d in ipairs(Engine.settingDefs) do
        assert(not d.label:find("hardcore"), "lower-case hardcore in: " .. d.label)
        assert(not d.label:find("^Hardcore:"), "old Hardcore: prefix in: " .. d.label)
    end
end)

test("Hardcore-only settings follow the character until the player picks", function()
    local SW = Engine.SafeWay
    local real = SW.IsHardcore
    for _, k in ipairs({ "lowHealthSound", "overpullWarning", "buddyCheck" }) do
        assert(defs[k].hardcoreOnly, k .. " is marked")
        assert(AetherGuideDB[k] == nil, k .. " isn't saved at login, so it can follow the character")
        SW.IsHardcore = function() return true end
        assert(Engine:GetSetting(k) == true and Engine:HardcoreOnly(k) == true, k .. " on for Hardcore")
        SW.IsHardcore = function() return false end
        assert(Engine:GetSetting(k) == false and Engine:HardcoreOnly(k) == false, k .. " off elsewhere")
        Engine:SetSetting(k, true)
        assert(Engine:HardcoreOnly(k) == true, k .. " the player's pick wins")
        AetherGuideDB[k] = nil
    end
    SW.IsHardcore = real
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
