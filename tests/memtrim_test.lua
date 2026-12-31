-- 9.0 memory: parts nobody sees yet are made the first time they're used,
-- not at login. The Glass buttons' hover look and a plain button's glass,
-- the tracker's move outline, the Concept A corners under Modern Glass, the
-- classic tracker's next-step chips while the Glass tracker shows the next
-- steps, and the strings waiting for translation (a mark in the English
-- table, not a second table). Each still appears, and works, when needed.
-- Run from the repo root: lua5.1 tests/memtrim_test.lua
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
print("AetherGuide: made when first used")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C, G = E.ConceptA, E.GlassFrame
-- 11.0 (Core.lua ENGINE_READY): a new character is offered the journey
-- preview instead of having a starter guide picked for it, so pick the
-- starter guide here, as the player would, for the trackers to have steps.
local STARTER = "starter_alliance_elwynn_1_12"
local pickedAtLogin = AetherGuideCharDB.activeGuideId
E:SelectGuide(STARTER)
UI.runTimers(2)
for _ = 1, 20 do E:RunJobsOnce(0.016) end

-- The chips under the classic tracker: buttons with a dot and a text.
local function Chips()
    local out = {}
    local function Walk(r)
        for _, c in ipairs(r.children or {}) do
            if c.dot and c.txt then out[#out + 1] = c end
            Walk(c)
        end
    end
    Walk(E.trackerParts.frame)
    return out
end

test("logs in without an error, Glass tracker on screen", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    eq(pickedAtLogin, nil, "no guide picked for a new character at login")
    eq(AetherGuideCharDB.activeGuideId, STARTER, "the starter guide once picked")
    eq(C:GlassTrackerActive(), true, "Glass tracker")
end)

test("a Glass button's hover look is made the first time the pointer is over it", function()
    local back = C.glassTrackerButtons[1].button
    assert(back.hover.lazy and back.hover[1] == nil, "no hover pieces yet")
    assert(back.glass[1], "its look is drawn")
    back.scripts.OnEnter(back)
    assert(not back.hover.lazy and #back.hover == 9, "nine pieces once hovered")
    eq(back.hover[1].shown, true, "drawn")
    back.scripts.OnLeave(back)
end)

test("a button drawn as plain words gets no glass until it has a look", function()
    local b = G.Button(UIParent)
    G.Style(b, "Words", function() end, "plain")
    assert(b.glass.lazy and b.glass[1] == nil, "plain: nothing made")
    G.Style(b, "Words", function() end, "primary")
    eq(#b.glass, 9, "primary: the nine pieces")
    G.Style(b, "Words", function() end, "plain")
    eq(b.glass[1].shown, false, "and hidden again as plain")
end)

test("the tracker's move outline is made the first time you unlock it", function()
    local tracker = C.glassTrackerButtons[1].button.parent
    eq(tracker.outline, nil, "no outline yet")
    assert(C:SetTrackerLocked(false), "unlocked")
    eq(#tracker.outline, 4, "four lines")
    eq(tracker.outline[1]:IsShown(), true, "shown")
    assert(C:SetTrackerLocked(true), "locked")
    eq(tracker.outline[1]:IsShown(), false, "hidden")
end)

test("Concept A's carved corners are retired: no maker, no art (10-110)", function()
    eq(C.U.Corners, nil, "no corner maker")
    eq(C.U.HideCorners, nil, "nothing to hide")
    eq(io.open("Art/ConceptA10Corner.tga", "rb"), nil, "the corner art is gone")
end)

test("the classic chips wait while the Glass tracker lists the next steps, and come back with the classic tracker", function()
    eq(#Chips(), 0, "no chips made at login")
    UI.classicLook()
    eq(C:GlassTrackerActive(), false, "classic tracker")
    local chips = Chips()
    assert(#chips > 0, "chips made for the classic tracker")
    local shown = 0
    for _, c in ipairs(chips) do if c.shown and c.stepIdx then shown = shown + 1 end end
    assert(shown > 0, "and showing the next steps")
    E:SetSetting("conceptATracker", true)
    UI.runTimers(2)
    eq(C:GlassTrackerActive(), true, "Glass again")
end)

test("the arrow's progress marks are not made under the Modern Glass arrow, which hides them", function()
    local AW = E.ArrowWindow
    assert(AW and AW.frame and AW.conceptSkin, "the Glass arrow")
    E.ArrowRing:Refresh()
    local marks = 0
    for _, c in ipairs(AW.frame.children) do if c.kind == "Texture" and ((c.w == 3 and c.h == 3) or (c.w == 1 and c.h == 2)) then marks = marks + 1 end end
    eq(marks, 0, "no marks")
end)

test("strings waiting for translation: one table, same answers", function()
    local english = E.locales.enUS
    local pending, plain
    for key, v in pairs(english) do
        if v == E.LOCALE_PENDING then pending = pending or key else plain = plain or key end
        if pending and plain then break end
    end
    assert(pending and plain, "both kinds")
    eq(E.pendingTranslations[pending], true, "pending")
    eq(E.pendingTranslations[plain], nil, "translated")
    eq(E.pendingTranslations["no such string at all"], nil, "unknown")
    eq(rawget(E.pendingTranslations, pending), nil, "no second copy")
    E:RegisterLocale("enUS", { [pending] = true })
    eq(E.pendingTranslations[pending], true, "a later block doesn't clear the mark")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
