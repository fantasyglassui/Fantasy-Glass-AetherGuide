-- Guide file check (FileCheck.lua). Run from the repo root: lua5.1 tests/file_check_test.lua
local H = dofile("tests/harness.lua")({ "Recovery.lua", "FileCheck.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local FC = Engine.FileCheck
print("Guide file check tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

local addons, meta = {}, {}
C_AddOns = {
    GetNumAddOns = function() return #addons end,
    GetAddOnInfo = function(i)
        if type(i) == "string" then
            for _, a in ipairs(addons) do if a == i then return a, a, "", true, "DEMAND_LOADED" end end
            return nil, nil, nil, false, "MISSING"
        end
        return addons[i], addons[i]
    end,
    GetAddOnMetadata = function(n, f) return meta[n] and meta[n][f] end,
}
Engine.PRODUCT_VERSION = "4.5.0"

test("versions compare by major and minor", function()
    eq(FC.Compare("4.0.0", "4.5.0"), -1, "older")
    eq(FC.Compare("4.5.3", "4.5.0"), 0, "a patch is the same")
    eq(FC.Compare("5.0", "4.5.0"), 1, "newer")
    eq(FC.Compare("@project-version@", "4.5.0"), 0, "a test build isn't judged")
    eq(FC.Compare(nil, "4.5.0"), 0, "none")
end)

test("nothing installed: nothing to say; /ag files says all is well", function()
    eq(#FC:Problems(), 0, "none")
    Quiet(function() Engine.slashCommands.files.fn("") end)
    assert(said[1]:find("complete and up to date", 1, true), said[1])
end)

test("an older and a newer pack are named", function()
    addons = { "AetherGuide", "AetherGuide_Gold", "AetherGuide_Endgame", "Questie" }
    meta = { AetherGuide_Gold = { Title = "AetherGuide - |cffffd100Gold|r", Version = "4.0.0" },
        AetherGuide_Endgame = { Title = "AetherGuide - Endgame", Version = "4.6.0" }, Questie = { Version = "1.0" } }
    local lines = FC:Problems()
    eq(#lines, 2, "two")
    assert(lines[1]:find("AetherGuide - Endgame is version 4.6.0, newer", 1, true), lines[1])
    assert(lines[2]:find("AetherGuide - Gold is version 4.0.0, older", 1, true), lines[2])
end)

test("a missing part of an installed campaign", function()
    addons = { "AetherGuide", "AetherGuide_Campaign", "AetherGuide_Campaign_Speed" }
    meta = { AetherGuide_Campaign = { Version = "4.5.0" }, AetherGuide_Campaign_Speed = { Version = "4.5.0" } }
    Engine.CampaignCatalog = { addons = { speed = "AetherGuide_Campaign_Speed", alt = "AetherGuide_Campaign_Alt" } }
    Engine.CampaignFamilyName = function(_, f) return f == "alt" and "Alt routes" or f end
    local lines = FC:Problems()
    eq(#lines, 1, "one"); assert(lines[1]:find("Alt routes", 1, true) and lines[1]:find("isn't installed", 1, true), lines[1])
end)

test("no campaign installed: its parts aren't mentioned", function()
    addons = { "AetherGuide" }
    eq(#FC:Problems(), 0, "not owned, not mentioned")
end)

test("a built-in data part that failed", function()
    local health = Engine.ModuleHealth
    Engine.ModuleHealth = function() return { { name = "AetherGuide_NPC", state = "failed" }, { name = "AetherGuide_Risk", state = "ready" } } end
    local lines = FC:Problems()
    Engine.ModuleHealth = health
    eq(#lines, 1, "one"); assert(lines[1]:find("AetherGuide_NPC", 1, true), lines[1])
end)

test("at login: quiet when all is well, and the setting turns it off", function()
    Quiet(function() Engine:FireEvent("ENGINE_READY") end)
    for _, s in ipairs(said) do assert(not s:find("guide files checked", 1, true), "quiet: " .. s) end
    addons = { "AetherGuide", "AetherGuide_Gold" }; meta = { AetherGuide_Gold = { Version = "3.0" } }
    Engine:SetSetting("fileCheck", false)
    Quiet(function() Engine:FireEvent("ENGINE_READY") end)
    for _, s in ipairs(said) do assert(not s:find("guide files checked", 1, true), "off: " .. s) end
    Engine:SetSetting("fileCheck", true)
    Quiet(function() Engine:FireEvent("ENGINE_READY") end)
    local found = false
    for _, s in ipairs(said) do if s:find("guide files checked", 1, true) then found = true end end
    eq(found, true, "told")
end)

H.done()
