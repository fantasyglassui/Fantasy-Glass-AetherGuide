-- 9.0 9055: accessibility settings and reduced-complexity modes, with the
-- whole add-on loaded: contrast (WCAG ratios), text and window scaling,
-- reduced motion (the Calm profile turns it on, back turns it off) and the
-- danger lines, which a Hardcore character keeps in every reading mode
-- (minimal mode, no extra lines, the first two, the Calm profile).
-- Run from the repo root: lua5.1 tests/access_modes_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
AetherGuideDB = nil
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: accessibility modes")

local A, APF, TL, M = E.Access, E.AccessProfiles, E.TrackerLayout, E.Motion
AetherGuideDB.glass = AetherGuideDB.glass or { scale = 1 }
E.SyncExternalGlassTheme = function(_, opts) AetherGuideDB.glass.scale = opts.scale end

test("contrast: WCAG ratios; high contrast text, arrow and every palette colour reach 7:1", function()
    eq(math.floor(A.ContrastRatio({ 1, 1, 1 }, { 0, 0, 0 }) + 0.5), 21)
    eq(A.ContrastRatio({ 0.5, 0.5, 0.5 }, { 0.5, 0.5, 0.5 }), 1)
    local hc = A.HIGH_CONTRAST
    assert(A.ContrastRatio(hc.text, hc.bg) >= A.HIGH_RATIO, "text")
    assert(A.ContrastRatio(hc.arrow, hc.bg) >= A.HIGH_RATIO, "arrow")
    local n = 0
    local function Each(t, path, depth)
        for k, v in pairs(t) do
            if type(v) == "table" and depth < 3 then
                if type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number" then
                    n = n + 1
                    local c = A.ContrastRGB(v)
                    local r = A.ContrastRatio(c, hc.bg)
                    assert(r >= A.HIGH_RATIO, ("%s.%s: %.1f"):format(path, tostring(k), r))
                elseif k ~= "contrast" then
                    Each(v, path .. "." .. tostring(k), depth + 1)
                end
            end
        end
    end
    Each(E.Palette, "Palette", 0)
    assert(n > 5, "colours checked: " .. n)
end)

test("scaling: text 90% to 150%, windows 75% to 135%", function()
    eq(A.ScaleFor(3), A.MAX_SCALE); eq(A.ScaleFor(0.1), A.MIN_SCALE); eq(A.ScaleFor(1, true), A.TEXT_SCALE)
    eq(A.ScaledSize(12, 1.5), 18)
    eq(APF.ValueOK("uiScale", 1.35), true); eq(APF.ValueOK("uiScale", 1.4), false); eq(APF.ValueOK("uiScale", 0.7), false)
end)

test("reduced motion: the Calm profile turns it on and animations hold still; back turns it off", function()
    E:SetSetting("reduceMotion", false)
    eq(M:Reduced(), false)
    E.slashCommands.see.fn("profile calm")
    eq(M:Reduced(), true, "Calm reduces motion")
    local stopped, played = false, false
    local group = { Stop = function() stopped = true end, Play = function() played = true end }
    eq(M:Play(group), false); eq(stopped, true); eq(played, false)
    eq(M:HoldArrow(0, math.rad(5)), true, "the arrow holds for a small turn")
    E.slashCommands.see.fn("profile back")
    eq(M:Reduced(), false, "back as it was")
    eq(APF.Current().reduceMotion, false, "a saved profile keeps the switch")
end)

-- Two note lines: an ordinary one first, the danger one third.
local function Lines()
    local lines = { "Pace: on time.", "Tip: loot the chest.", "Danger: elites here.", critical = { [3] = true } }
    return lines
end
local hardcore = false
E.SafeWay = E.SafeWay or {}
local isHardcore0 = E.SafeWay.IsHardcore
E.SafeWay.IsHardcore = function() return hardcore end

test("a Hardcore character keeps the danger lines in every reading mode, focus mode or not", function()
    hardcore = true
    for _, mode in ipairs({ "none", "two" }) do
        E:SetSetting("trackerNoteLines", mode)
        local out = TL:NoteLines(Lines())
        local has = false
        for _, l in ipairs(out) do if l:find("Danger") then has = true end end
        assert(has, "mode " .. mode)
    end
    E:SetSetting("trackerNoteLines", "all")
    E:SetSetting("minimalMode", true)
    local out = TL:NoteLines(Lines())
    eq(#out, 1, "minimal: only the danger line"); assert(out[1]:find("Danger"))
    E:SetSetting("minimalMode", false)
    -- The Calm profile.
    E.slashCommands.see.fn("profile calm")
    out = TL:NoteLines(Lines())
    eq(#out, 1, "Calm: only the danger line"); assert(out[1]:find("Danger"))
    E.slashCommands.see.fn("profile back")
end)

test("not Hardcore: the reading mode decides, as before", function()
    hardcore = false
    E:SetSetting("trackerNoteLines", "none")
    eq(#TL:NoteLines(Lines()), 0)
    E:SetSetting("trackerNoteLines", "two")
    eq(#TL:NoteLines(Lines()), 2)
    E:SetSetting("trackerNoteLines", "all")
    eq(#TL:NoteLines(Lines()), 3)
end)

test("minimal mode's own filter keeps the danger lines for Hardcore", function()
    hardcore = true
    E:SetSetting("minimalMode", true)
    E:RegisterNoteLine("zzTestDanger", function() return "Danger: test." end, 99)
    E.CRITICAL_NOTE_LINES.zzTestDanger = true
    local lines = E:GetNoteLines({ action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 }, { id = "t", steps = {} }, 1)
    local has = false
    for _, l in ipairs(lines) do if l == "Danger: test." then has = true end end
    assert(has, "kept")
    E:SetSetting("minimalMode", false)
    E.CRITICAL_NOTE_LINES.zzTestDanger = nil
    hardcore = false
end)

E.SafeWay.IsHardcore = isHardcore0
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
