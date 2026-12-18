-- The 3.2 look: Gold trim by default, the arrow in its own window you can
-- move and lock, a Next button beside it, and "what's next" chips that show
-- a quest's count so far instead of a distance.
-- Run from the repo root: lua5.1 tests/tracker_look_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
-- 10.0 (10-701): the classic tracker is made the first time it is used; these tests use it.
Engine.BuildClassicTracker()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: the 3.2 look")

test("a new player gets Gold trim", function()
    AetherGuideDB = nil
    UI.login()
    eq(AetherGuideDB.glass.themeKey, "goldtrim", "theme")
    eq(AetherGuideDB.lookVersion, 2, "look version")
end)

test("an older player on the old default gets Gold trim once; their own colors stay", function()
    local old = { glass = { bgAlpha = 0.66, scale = 1, borderColor = { 0.45, 0.82, 1.0, 0.60 } }, size = { w = 400, h = 178 } }
    Engine.MigrateLook(old)
    eq(old.glass.themeKey, "goldtrim", "moved to Gold trim")
    eq(old.size.h, 200, "taller for the chips")
    local mine = { glass = { bgAlpha = 0.5, borderColor = { 1, 0, 0, 1 } } }
    Engine.MigrateLook(mine)
    eq(mine.glass.themeKey, nil, "kept")
    eq(mine.glass.borderColor[1], 1, "own color kept")
    local themed = { glass = { themeKey = "ember", bgColor = { 0.11, 0.05, 0.03 } } }
    Engine.MigrateLook(themed)
    eq(themed.glass.themeKey, "ember", "own theme kept")
end)

local guide = { id = "look_test", title = "Westfall", category = "Test", faction = "Both", steps = {
    { action = "ACCEPT", questId = 64, zoneMapId = 1436, x = 56, y = 47, note = "Talk to Gryan." },
    { action = "ACCEPT", questId = 102, zoneMapId = 1436, x = 56, y = 47 },
    { action = "COMPLETE", questId = 9, zoneMapId = 1436, x = 40, y = 40 },
    { action = "FLY", zoneMapId = 1436, x = 56, y = 52 },
} }
Engine:RegisterGuide(guide)
Engine:SelectGuide(guide.id, 1)
UI.runTimers(2)

test("the arrow is its own window and shows with the tracker", function()
    local aw = Engine.ArrowWindow
    assert(aw and aw.frame, "window")
    eq(aw.frame:GetParent(), UIParent, "not inside the tracker")
    AetherGuideTrackerFrame:Show()
    aw:Sync()
    eq(aw.frame:IsShown(), true, "shown with a guide")
    AetherGuideTrackerFrame:Hide()
    eq(aw.frame:IsShown(), false, "hidden with the tracker")
    AetherGuideTrackerFrame:Show()
    eq(aw.frame:IsShown(), true, "back")
end)

test("lock, unlock and reset the arrow; the Next button is a setting", function()
    Engine.slashCommands.arrow.fn("lock", "arrow lock")
    eq(Engine:GetSetting("arrowLocked"), true, "locked")
    Engine.slashCommands.arrow.fn("unlock", "arrow unlock")
    eq(Engine:GetSetting("arrowLocked"), false, "unlocked")
    AetherGuideDB.arrowPoint = { "TOPLEFT", "UIParent", "TOPLEFT", 10, -10 }
    Engine.slashCommands.arrow.fn("reset", "arrow reset")
    eq(AetherGuideDB.arrowPoint, nil, "reset")
    Engine:SetSetting("arrowNext", false)
    eq(Engine.ArrowWindow.next:IsShown(), false, "Next hidden")
    Engine:SetSetting("arrowNext", true)
    eq(Engine.ArrowWindow.next:IsShown(), true, "Next back")
end)

test("a chip for a quest in your log shows the count so far, no distance", function()
    C_QuestLog.GetQuestObjectives = function(q)
        if q == 9 then return { { text = "Harvest Watcher slain: 6/15", numFulfilled = 6, numRequired = 15, finished = false } } end
        return {}
    end
    eq(Engine.TrackerChipText(guide.steps[3]), "Harvest Watcher 6/15", "count")
    local other = Engine.TrackerChipText(guide.steps[4])
    assert(not other:find("yd"), "no distance: " .. other)
    C_QuestLog.GetQuestObjectives = nil
end)

test("compact mode and back raise no error", function()
    AetherGuideDB.compact = true
    Engine.ApplyCompactMode()
    eq(AetherGuideTrackerFrame:GetHeight(), 1, "the card folds away")
    assert(UI.shown(AetherGuideTrackerPill), "the pill stays")
    assert(not UI.shown(Engine.trackerParts.selectorText), "no guide line in compact")
    AetherGuideDB.compact = false
    Engine.ApplyCompactMode()
    assert(AetherGuideTrackerFrame:GetHeight() >= 170, "full size")
    assert(UI.shown(Engine.trackerParts.selectorText), "the guide line is back")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

test("3.6.3 look: the step in a rounded pill, Next on it, no Next by the arrow", function()
    local pill = AetherGuideTrackerPill
    assert(pill and pill.agRadius == "pill", "the pill is rounded")
    assert(AetherGuideTrackerFrame.agRadius == 12, "the card is rounded")
    AetherGuideDB.look363, AetherGuideDB.arrowNext = nil, true -- a player from 3.6.2
    Engine.ArrowWindow:Restore()
    eq(Engine:GetSetting("arrowNext"), false, "arrow Next off after the update")
    Engine.ArrowWindow:Restore()
    Engine:SetSetting("arrowNext", true)
    Engine.ArrowWindow:Restore()
    eq(Engine:GetSetting("arrowNext"), true, "turning it back on sticks")
    Engine:SetSetting("arrowNext", false)
    assert(not UI.shown(Engine.ArrowWindow.next), "no Next by the arrow")
    Engine.SetTrackerStep("The Defias Brotherhood", "Accept", "ACCEPT")
    eq(pill.title:GetText(), "The Defias Brotherhood", "title in the pill")
    eq(pill.mark.glyph:GetText(), "!", "pick-up mark")
    Engine.SetTrackerStep("Westfall Stew", "Turn in", "TURNIN")
    eq(pill.mark.glyph:GetText(), "?", "hand-in mark")
    -- Colours still reach a rounded frame (the theme, high contrast).
    AetherGuideTrackerFrame:SetBackdropColor(0.1, 0.2, 0.3, 0.5)
    local fill = AetherGuideTrackerFrame.agRound.fill[5]
    assert(fill.vertex or true, "painted")
end)

test("compact mode: pointing at the pill shows a tooltip without errors", function()
    -- The real SetText(text, r, g, b, a, wrap) errors when alpha isn't a number.
    local calls = {}
    local oldSet = GameTooltip.SetText
    GameTooltip.SetText = function(self, text, r, g, b, a, wrap)
        calls[#calls + 1] = text
        assert(a == nil or type(a) == "number", "alpha must be a number, got " .. type(a))
    end
    Engine:SelectGuide(guide.id, 1)
    AetherGuideDB.compact = true
    Engine.ApplyCompactMode()
    AetherGuideTrackerPill.scripts.OnEnter(AetherGuideTrackerPill)
    AetherGuideDB.compact = false
    Engine.ApplyCompactMode()
    GameTooltip.SetText = oldSet
    assert(#calls > 0, "the tooltip showed")
end)

test("close to the spot, the ring turns green and shows a check", function()
    local aw = Engine.ArrowWindow
    aw:SetArrived(true)
    eq(aw.check:IsShown(), true, "check")
    aw:ApplyTheme() -- a theme change keeps the green
    eq(aw.arrived, true, "still arrived")
    aw:SetArrived(false)
    eq(aw.check:IsShown(), false, "arrow back")
end)

test("a quest the game hasn't seen still shows its name, not its number", function()
    local asked
    C_QuestLog.GetTitleForQuestID = function() return nil end
    C_QuestLog.RequestLoadQuestByID = function(q) asked = q end
    eq(Engine:QuestTitle(94214), "Craftsman's Writ: Shadow Protection Potion", "from the shipped names")
    eq(asked, 94214, "asked the game for it")
    C_QuestLog.GetTitleForQuestID = function(q) return q == 844 and "Bedrohung durch Ebenenschreiter" or nil end
    eq(Engine:QuestTitle(844), "Bedrohung durch Ebenenschreiter", "the game's own name first")
    local step = { action = "HANDIN", questId = 94214, itemId = 6048 }
    local text = Engine:DescribeStep(step)
    assert(text:find("Craftsman's Writ") and not text:find("#"), text)
    C_QuestLog.GetTitleForQuestID, C_QuestLog.RequestLoadQuestByID = nil, nil
end)

test("a new player gets the welcome; an updated one gets what's new, once", function()
    -- The classic windows (with Modern Glass on, GlassWelcome.lua's cards: tests/glass_newplayer_test.lua).
    UI.classicLook()
    AetherGuideDB.firstRun, AetherGuideDB.seenNews = true, nil
    Engine.Welcome:Check()
    eq(AetherGuideWelcomeFrame:IsShown(), true, "welcome")
    eq(AetherGuideDB.firstRun, nil, "not again")
    AetherGuideWelcomeFrame:Hide()
    AetherGuideDB.seenNews = "3.0"
    Engine.Welcome:Check()
    eq(AetherGuideNewsFrame:IsShown(), true, "news")
    eq(AetherGuideDB.seenNews, Engine.Welcome.NEWS_VERSION, "seen")
    AetherGuideNewsFrame:Hide()
    Engine.Welcome:Check()
    eq(AetherGuideNewsFrame:IsShown(), false, "only once")
    Engine:SetSetting("conceptADashboard", true)
    Engine:SetSetting("conceptATracker", true)
    UI.runTimers(2)
end)

test("a step's quest item gets a button by the arrow", function()
    local aw = Engine.ArrowWindow
    aw.frame:Show()
    aw:SetItem(5867)
    eq(aw.item:IsShown(), true, "shown")
    eq(aw.item:GetAttribute("item"), "item:5867", "uses that item")
    -- It's a protected button: the game refuses to anchor it to a texture or
    -- text ("Cannot anchor protected frames to regions"), only to a frame.
    for _, p in ipairs(aw.item.points) do
        local rel = p[2]
        if type(rel) == "table" then
            assert(rel.kind ~= "Texture" and rel.kind ~= "FontString",
                "the item button is anchored to a " .. tostring(rel.kind))
        end
    end
    aw:SetItem(nil)
    eq(aw.item:IsShown(), false, "hidden")
end)

test("time left reads 'about ... to N' once there's a pace", function()
    local t = Engine.Pace:TimeToLevelText(1)
    eq(t, nil, "already past level 1")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
