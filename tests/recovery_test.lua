-- Missing data recovery and clearer errors (Recovery.lua).
-- Run from the repo root: lua5.1 tests/recovery_test.lua
local H = dofile("tests/harness.lua")({ "CampaignLoader.lua", "QuietChat.lua", "Recovery.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local R = Engine.Recovery
local said = {}
R.Say = nil
local realPrint = print
print("Recovery tests")

local addons = { AetherGuide_Campaign_Speed = { loadable = false, reason = "DISABLED" } }
local enabled, reloaded = {}, 0
C_AddOns = {
    GetAddOnInfo = function(name)
        local a = addons[name]
        if not a then return nil end
        return name, name, "", a.loadable, a.reason
    end,
    EnableAddOn = function(name) enabled[#enabled + 1] = name end,
    LoadAddOn = function(name) local a = addons[name]; return false, a and a.reason or "MISSING" end,
    IsAddOnLoaded = function() return false end,
}
function ReloadUI() reloaded = reloaded + 1 end
Engine.CampaignCatalog = { families = { speed = { "speed_1" } }, byId = { speed_1 = "speed" },
    addons = { speed = "AetherGuide_Campaign_Speed" }, order = { "speed" },
    guides = { speed_1 = { title = "Speed 1-10" } } }

local function capture(fn)
    said = {}
    print = function(s) said[#said + 1] = s end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(said, "\n")
end

test("reason codes become what happened and what to do", function()
    local what, todo, fix = R.Describe("DISABLED")
    eq(what, "it's turned off in your AddOns list", "what"); eq(fix, true, "fixable")
    eq(todo:find("/ag fix", 1, true) ~= nil, true, "says how")
    what, todo, fix = R.Describe("MISSING")
    eq(fix, false, "can't fix a missing pack"); eq(todo:find("Install", 1, true) ~= nil, true, "reinstall")
    eq(select(2, R.Describe("something odd")):find("/ag bug", 1, true) ~= nil, true, "unknown: report it")
end)

test("a guide that can't load says which, why and the fix", function()
    local out = capture(function() R:GuideFailed("speed_1") end)
    eq(out:find("Speed 1-10 couldn't load: it's turned off in your AddOns list. Type /ag fix", 1, true) ~= nil, true, out)
    eq(R.pending.addon, "AetherGuide_Campaign_Speed", "remembered for /ag fix")
end)

test("/ag fix turns it on and reloads", function()
    capture(function() Engine.slashCommands.fix.fn("") end)
    eq(enabled[1], "AetherGuide_Campaign_Speed", "enabled"); eq(reloaded, 1, "reloaded")
    local out = capture(function() Engine.slashCommands.fix.fn("") end)
    eq(out:find("nothing to fix", 1, true) ~= nil, true, "nothing left")
end)

test("a guide with no pack installed says so", function()
    local out = capture(function() R:GuideFailed("nowhere_guide") end)
    eq(out:find("couldn't load: its route pack isn't installed", 1, true) ~= nil, true, out)
end)

test("loading a family by hand explains the failure", function()
    local out = capture(function() Engine:LoadCampaignFamilyByHand("speed") end)
    eq(out:find("turned off", 1, true) ~= nil, true, out)
end)

test("codes inside other text are made readable", function()
    local text, fix = R.Readable("speed: DISABLED; alt: MISSING")
    eq(text, "speed: it's turned off in your AddOns list; alt: it isn't installed. Type /ag fix to turn it on and reload.", "readable")
    eq(fix, true, "fix")
end)

test("these messages show even with quiet chat on", function()
    Engine:SetSetting("quietChat", true)
    debugstack = function() return "Interface/AddOns/AetherGuide/Recovery.lua:1:" end
    local out = capture(function() R:GuideFailed("speed_1") end)
    eq(out ~= "", true, "shown")
    debugstack = nil
    Engine:SetSetting("quietChat", false)
end)

test("errors name the part that failed in plain words", function()
    eq(Engine.ErrorPlace("STEP_CHANGED"), "moving to the next step", "event")
    eq(Engine.ErrorPlace("setting chatHelpers"), "the \"Chat helpers\" setting", "setting")
    eq(Engine.ErrorPlace("cut scenes"), "cut scenes", "guard name")
    eq(Engine.ErrorPlace("XYZ_1"), nil, "unknown")
    geterrorhandler = function() return function() end end
    local out = capture(function() Engine:ReportError("STEP_CHANGED", "boom") end)
    eq(out:find("hit a problem with moving to the next step but is still running", 1, true) ~= nil, true, out)
    eq(out:find("/ag bug", 1, true) ~= nil, true, "what to do")
end)

H.done()
