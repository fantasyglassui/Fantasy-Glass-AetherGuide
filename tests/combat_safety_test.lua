-- Combat safety check (CombatSafety.lua): the whole add-on through a fight.
-- Every secure frame is watched; while in combat, nothing may change it
-- (show, hide, move, resize, set an attribute). Then blocked actions are
-- noted and reported.
-- Run from the repo root: lua5.1 tests/combat_safety_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()

local inCombat = false
local violations, secure = {}, {}
local WATCH = { "SetAttribute", "Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetAllPoints", "SetSize",
                "SetWidth", "SetHeight", "SetParent", "SetScale", "EnableMouse", "RegisterForClicks" }
local create = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = create(kind, name, parent, template)
    if type(template) == "string" and template:find("Secure") then
        secure[#secure + 1] = f
        for _, m in ipairs(WATCH) do
            local orig = f[m]
            f[m] = function(self, ...)
                if inCombat then violations[#violations + 1] = (name or "secure frame") .. ":" .. m .. "\n" .. debug.traceback("", 2) end
                if orig then return orig(self, ...) end
            end
        end
    end
    return f
end
function InCombatLockdown() return inCombat end

local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
print("Combat safety")

test("the add-on has its secure buttons", function()
    assert(#secure >= 1, "no secure frames found")
    inCombat = true
    secure[1]:SetAttribute("type", "macro")
    inCombat = false
    eq(#violations, 1, "the watch catches a change in combat")
    violations = {}
end)

test("a fight through the whole add-on changes no secure frame", function()
    -- A route with a quest item, so the item button has work to do.
    local g = { id = "combat_test", title = "Combat test", category = "Complete Campaign (12-60)", steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 50, y = 50, note = "a" },
        { action = "COMPLETE", questId = 1, zoneMapId = 1429, x = 51, y = 50, itemId = 5000, useItem = true, note = "b" },
        { action = "TURNIN", questId = 1, zoneMapId = 1429, x = 52, y = 50, note = "c" },
    } }
    Engine:RegisterGuide(g)
    Engine:SelectGuide(g.id, 1)
    UI.runTimers(2)
    inCombat = true
    UI.fire("PLAYER_REGEN_DISABLED")
    Engine:JumpToStep(2)
    for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "BAG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_TARGET_CHANGED",
                         "UPDATE_MOUSEOVER_UNIT", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP", "UNIT_INVENTORY_CHANGED",
                         "NAME_PLATE_UNIT_ADDED", "QUEST_TURNED_IN", "PLAYER_XP_UPDATE", "GOSSIP_SHOW" }) do
        UI.fire(e, "player")
    end
    Engine:JumpToStep(3)
    for _, def in ipairs(Engine.settingDefs) do
        if type(def.default) == "boolean" then
            local was = Engine:GetSetting(def.key)
            Engine:SetSetting(def.key, not was)
            Engine:SetSetting(def.key, was)
        end
    end
    UI.runTimers(4)
    Engine:JumpToStep(2)
    UI.runTimers(2)
    eq(#violations, 0, "secure frames changed in combat:\n" .. table.concat(violations, "\n----\n"))
    inCombat = false
    UI.fire("PLAYER_REGEN_ENABLED")
    UI.runTimers(2)
end)

test("a blocked action is noted, said once and in the bug report", function()
    local CS = Engine.CombatSafety
    UI.fire("ADDON_ACTION_BLOCKED", "OtherAddon", "CastSpellByName()")
    eq(#CS:Lines(), 0, "other add-ons aren't ours")
    UI.fire("ADDON_ACTION_BLOCKED", "AetherGuide", "AetherGuideTargetButton:SetAttribute()")
    eq(#CS:Lines(), 1, "ours")
    assert(Engine:BuildBugReport():find("Blocked by the game"), "in the report")
    assert(pcall(Engine.slashCommands.combatcheck.fn, ""), "command")
end)

test("a blocked call says where in AetherGuide it came from, its version and how long ago", function()
    local CS = Engine.CombatSafety
    local stack = "Interface/AddOns/AetherGuide/CombatSafety.lua:30: in function x\n"
        .. "[C]: in function `pcall'\n"
        .. "Interface\\AddOns\\AetherGuide\\TalentOrder.lua:292: in function <...>\n"
        .. "Interface/AddOns/AetherGuide/Dashboard.lua:2526: in function `click'\n"
        .. "Interface/AddOns/Blizzard_UIPanels/UIParent.lua:9: in function y"
    eq(CS.Origin(stack), "TalentOrder.lua:292 < Dashboard.lua:2526", "our files, newest first")
    local deep = "Interface/AddOns/Blizzard_ActionBar/StanceBar.lua:40: in function x\n"
        .. "Interface/AddOns/Blizzard_ActionBar/ActionBar.lua:12: in function y\n" .. stack
    eq(CS.Origin(deep), "Blizzard_ActionBar/StanceBar.lua:40 < Blizzard_ActionBar/ActionBar.lua:12 < TalentOrder.lua:292 < Dashboard.lua:2526",
        "and what our code was calling")
    eq(CS.Origin("Interface/AddOns/Other/x.lua:1: in function z"), nil, "nothing of ours")
    local was = debugstack
    debugstack = function() return stack end
    UI.fire("ADDON_ACTION_FORBIDDEN", "AetherGuide", "UNKNOWN()")
    debugstack = was
    local lines = CS:Lines()
    local last = lines[#lines]
    assert(last:find("UNKNOWN() v" .. CS.Version(), 1, true), last)
    assert(last:find("TalentOrder.lua:292 < Dashboard.lua:2526", 1, true), last)
    assert(last:find("%dm ago"), last)
    assert(not last:find("in combat", 1, true), "out of combat says so: " .. last)
    -- Only the event hub and the guard on the stack: no origin, but what ran just before.
    eq(CS.Origin("Interface/AddOns/AetherGuide/Registry.lua:97: in f\nInterface/AddOns/AetherGuide/Foundation.lua:232: in g\nInterface/AddOns/AetherGuide/Foundation.lua:245: in h"), nil, "logging path only")
    Engine.NoteRun("QuestTarget")
    local list = Engine.RecentRuns(3)
    eq(list[1], "QuestTarget", "newest first")
    assert(not (CS.Recent() or ""):lower():find("combatsafety"), "the logger itself is left out")
end)

test("the bug report names the race, the class and the content folder", function()
    local uc, ur = UnitClass, UnitRace
    UnitClass = function() return "Druid", "DRUID", 11 end
    UnitRace = function() return "Night Elf", "NightElf", 4 end
    local report = Engine:BuildBugReport()
    UnitClass, UnitRace = uc, ur
    assert(report:find("NightElf DRUID", 1, true), report:match("Character:[^\n]*"))
end)

test("the action bar watch notes AetherGuide on the stack, once per place", function()
    local CS = Engine.CombatSafety
    eq(CS.OurFrames("Interface/AddOns/Blizzard_ActionBar/StanceBar.lua:15: in f"), nil, "game only")
    eq(CS.OurFrames("Interface/AddOns/Blizzard_ActionBar/StanceBar.lua:15: in f\nInterface/AddOns/AetherGuide/Modules.lua:196: in g"), "Modules.lua:196")
    local was = debugstack
    debugstack = function() return "Interface/AddOns/AetherGuide/Modules.lua:196: in g" end
    assert(CS:BarTouched("StanceBar:UpdateState"))
    assert(CS:BarTouched("StanceBar:UpdateState"))
    debugstack = function() return "Interface/AddOns/Blizzard_ActionBar/StanceBar.lua:15: in f" end
    eq(CS:BarTouched("StanceBar:UpdateState"), false, "the game's own call")
    debugstack = was
    local lines = CS:BarLines()
    eq(#lines, 1)
    assert(lines[1]:find("Modules.lua:196", 1, true) and lines[1]:find("x2", 1, true), lines[1])
    assert(Engine:BuildBugReport():find("action bars were laid out", 1, true))
end)

test("the combat log isn't asked for where add-ons can't have it", function()
    local f = CreateFrame("Frame")
    local was = issecretvalue
    issecretvalue = function() return false end
    eq(AetherGuide.SafeRegister(f, "COMBAT_LOG_EVENT_UNFILTERED"), false)
    issecretvalue = was
end)
test("a new version forgets what older versions logged", function()
    local CS = Engine.CombatSafety
    local log = CS:Log()
    log[#log + 1] = { what = "X()", event = "ADDON_ACTION_FORBIDDEN", version = "0.0.1" }
    log[#log + 1] = { what = "Y()", event = "ADDON_ACTION_FORBIDDEN", version = CS.Version() }
    CS:ForgetOlder()
    for _, e in ipairs(CS:Log()) do eq(e.version, CS.Version(), "only this version's lines") end
end)
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
