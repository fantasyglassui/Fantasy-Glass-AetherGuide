-- Modern Glass (DEV14): the primary dashboard and tracker. C.PRIMARY makes
-- them the defaults; the settings (and /ag glass on/off) still bring back
-- the classic dashboard and tracker, and there is only ever one tracker.
-- The terrain evidence the campaign checks read is a load-on-demand module.
-- Run from the repo root: lua5.1 tests/modern_glass_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: Modern Glass")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()

local C, D, N = E.ConceptA, E.Dashboard, E.TerrainNavigation
local host = E.trackerParts.frame
local parents = {}
local setParent = host.SetParent
host.SetParent = function(self, p) parents[#parents + 1] = p; self.parent = p; if setParent then setParent(self, p) end end

test("loads and logs in without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(E.GlassFrame and C.GlassTrackerActive, "the Glass files")
end)

test("Modern Glass is the primary look: one switch, two settings that default to it", function()
    eq(C.PRIMARY, true, "primary")
    for _, def in ipairs(E.settingDefs) do
        if def.key == "conceptADashboard" or def.key == "conceptATracker" then
            eq(def.default, C.PRIMARY, def.key)
            assert(def.label and def.tooltip, def.key .. " has a label and a tip")
        end
    end
    eq(C.Enabled(), true, "dashboard")
    eq(C.TrackerEnabled(), true, "tracker")
    eq(C:GlassTrackerActive(), true, "the Glass tracker is the one shown")
end)

test("the gear and /ag dashboard open Modern Glass; the classic dashboard stays shut", function()
    C:Hide(); D:Hide()
    E.OnGearClick()
    eq(C:IsShown(), true, "gear: Modern Glass")
    eq(D:IsShown(), false, "never both")
    C:Hide()
    D:Show() -- an old link to the classic dashboard
    eq(C:IsShown(), true, "old links open Modern Glass")
    eq(D:IsShown(), false, "and not the classic one")
    C:Hide()
end)

test("/ag glass off: the classic dashboard and tracker are back; on: Modern Glass again", function()
    SlashCmdList["AETHERGUIDE"]("glass off")
    UI.runTimers(2)
    eq(E:GetSetting("conceptADashboard"), false, "dashboard setting")
    eq(E:GetSetting("conceptATracker"), false, "tracker setting")
    eq(C:GlassTrackerActive(), false, "Glass tracker off")
    eq(parents[#parents], UIParent, "the classic tracker is back under UIParent")
    E.OnGearClick()
    eq(D:IsShown(), true, "gear: the classic dashboard")
    eq(C:IsShown(), false, "not Modern Glass")
    D:Hide()
    SlashCmdList["AETHERGUIDE"]("glass on")
    UI.runTimers(2)
    eq(C:GlassTrackerActive(), true, "Glass tracker on")
    assert(parents[#parents] ~= UIParent, "the classic frame waits under a hidden parent")
    eq(D:IsShown(), false, "classic dashboard shut")
    C:Hide()
end)

test("in a fight the tracker switch waits for the end of the fight", function()
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    local before = #parents
    E:SetSetting("conceptATracker", false)
    eq(#parents, before, "nothing reparented in a fight")
    eq(C:GlassTrackerActive(), true, "still Glass")
    InCombatLockdown = combat
    UI.fire("PLAYER_REGEN_ENABLED")
    UI.runTimers(1)
    eq(C:GlassTrackerActive(), false, "switched after the fight")
    E:SetSetting("conceptATracker", true)
    UI.runTimers(1)
    eq(C:GlassTrackerActive(), true, "and back")
end)

test("terrain evidence: not loaded at login, loaded on the first real lookup, never by the travel planner", function()
    eq(N:EvidenceLoaded(), false, "not at login")
    eq(N:DirectedCampaignCost(1413, 0.352, 0.278, 0.353, 0.279, true), nil, "a peek doesn't load it")
    eq(N:EvidenceLoaded(), false, "still not loaded")
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    eq(N:DirectedCampaignCost(1413, 0.352, 0.278, 0.353, 0.279), nil, "in a fight: unknown, nothing loaded")
    InCombatLockdown = combat
    eq(N:EvidenceLoaded(), false, "not loaded in a fight")
    eq(N:DirectedCampaignCost(1413, 0.352, 0.278, 0.353, 0.279), 17, "loaded on demand: the measured cost")
    eq(N:EvidenceLoaded(), true, "loaded now")
    local ev = N:BasePointEvidence({ action = "ACCEPT", zoneMapId = 1411, x = 52.0, y = 43.7 })
    eq(ev and ev.base, "ground", "point evidence")
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
