-- Modern Glass: moving the tracker (Feature 7) and the accessibility pass
-- (Feature 10): the tracker's Settings menu (unlock to move, lock, snap,
-- reset, size, all settings), the drop point and the snap to edges and
-- centre lines, the lock kept in AetherGuideDB.locked, nothing moved in a
-- fight; every text colour against its surface (WCAG ratios), the text
-- size reaching all Glass text, high contrast on the Glass surfaces, and
-- the dashboard without the mouse.
-- Run from the repo root: lua5.1 tests/glass_access_test.lua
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
local function near(a, b, what) if math.abs(a - b) > 0.01 then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: Modern Glass, moving the tracker and accessibility")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
UI.runTimers(3)
local C, G, A, S = E.ConceptA, E.GlassFrame, E.Access, E.Snap
local tracker = C.glassTrackerButtons and C.glassTrackerButtons[1] and C.glassTrackerButtons[1].button.parent
local host = E.trackerParts.frame
local fighting = false
local baseCombat = InCombatLockdown
InCombatLockdown = function() return fighting end
local said = {}
local baseOut = AetherGuide.Out
AetherGuide.Out = function(text, ...) said[#said + 1] = tostring(text); if baseOut then return baseOut(text, ...) end end

test("loads without an error; the Glass tracker is built", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(tracker and C.GlassTrackerMenu and C.SetTrackerLocked and C.TrackerDropPoint, "the tracker and its menu")
end)

---------------------------------------------------------------------------
-- Feature 7
---------------------------------------------------------------------------
test("snap maths: edges and centre lines within 12, else where it was", function()
    eq(S.LINE_DISTANCE, 12, "distance")
    local l, t, at = S.PlaceLines(9, 11, 300, 200, 1920, 1080)
    eq(l, 0, "left edge"); eq(t, 0, "top edge"); eq(at.x, "left"); eq(at.y, "top")
    l, t, at = S.PlaceLines(1610, 875, 300, 200, 1920, 1080)
    eq(l, 1620, "right edge"); eq(t, 880, "bottom edge"); eq(at.x, "right"); eq(at.y, "bottom")
    -- its middle on the screen's middle (960 - 150 = 810)
    l, t, at = S.PlaceLines(818, 300, 300, 200, 1920, 1080)
    eq(l, 810, "centred"); eq(at.x, "centre"); eq(t, 300, "no line near"); eq(at.y, nil)
    -- its left edge on the centre line
    l = S.PlaceLines(965, 300, 300, 200, 1920, 1080)
    eq(l, 960, "edge on the centre line")
    -- 13 away: nothing
    l, t = S.PlaceLines(13, 400, 300, 200, 1920, 1080)
    eq(l, 13, "13 is too far"); eq(t, 400)
    -- the classic tracker's rule is unchanged
    l, t = S.Place(10, 8, 300, 200, 1920, 1080)
    eq(l, 0); eq(t, 0)
end)

test("the drop point: snapped, in the classic frame's scale, as AetherGuideDB.point", function()
    local p, l, t = C.TrackerDropPoint(8, 300, 340, 200, 1920, 1080, 1, true)
    eq(l, 0, "snapped left"); eq(t, 300)
    eq(p[1], "TOPLEFT"); eq(p[2], "UIParent"); eq(p[3], "TOPLEFT"); eq(p[4], 0); eq(p[5], -300)
    p = C.TrackerDropPoint(8, 300, 340, 200, 1920, 1080, 0.5, false)
    eq(p[4], 16, "unsnapped, in the host's scale"); eq(p[5], -600)
end)

test("the Settings button opens a small menu: lock, snap, reset, size, all settings", function()
    eq(tracker.settings.run ~= nil, true, "Settings does something")
    tracker.settings.run()
    assert(C.glassMenu and C.glassMenu:IsShown(), "the menu shows")
    local rows = table.concat(C.glassTrackerMenuRows, "\n")
    for _, words in ipairs({ "Tracker position: can be moved", "Unlock to move", "Snap to screen edges: On", "Reset position",
        "Tracker size", "All tracker settings" }) do
        assert(rows:find(words, 1, true), "menu: " .. words .. "\n" .. rows)
    end
    tracker.settings.run()
    eq(C.glassMenu:IsShown(), false, "the button closes it again")
end)

test("unlock to move: outline and hint; lock: kept in AetherGuideDB.locked, drag refused", function()
    assert(AetherGuideDB.locked ~= true, "movable by default, as before")
    eq(C:TrackerLocked(), false)
    eq(C:SetTrackerLocked(false), true, "unlocked")
    eq(C:TrackerMoveMode(), true)
    eq(tracker.moveHint:IsShown(), true, "the hint")
    eq(tracker.moveHint.label:GetText(), "Drag to move · Lock")
    eq(tracker.outline[1]:IsShown(), true, "the outline")
    C:GlassTrackerMenu(true)
    assert(table.concat(C.glassTrackerMenuRows, "\n"):find("Lock", 1, true), "the menu offers Lock")
    C:GlassTrackerMenu(false)
    tracker.moveHint.run() -- the hint's Lock
    eq(AetherGuideDB.locked, true, "locked")
    eq(C:TrackerMoveMode(), false)
    eq(tracker.moveHint:IsShown(), false, "no hint")
    eq(tracker.outline[1]:IsShown(), false, "no outline")
    C:GlassTrackerMenu(true)
    assert(table.concat(C.glassTrackerMenuRows, "\n"):find("Tracker position: locked", 1, true), "the lock says so")
    C:GlassTrackerMenu(false)
    local started = false
    tracker.StartMoving = function() started = true end
    C:GlassTrackerDragStart()
    eq(started, false, "a locked tracker doesn't move")
    C:SetTrackerLocked(false)
    assert(AetherGuideDB.locked ~= true, "unlocked again")
    C:GlassTrackerDragStart()
    eq(started, true, "now it moves")
    tracker.glassMoving = nil
    C:SetTrackerLocked(true); AetherGuideDB.locked = nil
end)

test("letting go: snapped, saved as AetherGuideDB.point, the classic frame and the arrow follow", function()
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    UIParent.w, UIParent.h = 1920, 1080
    tracker.GetLeft = function() return 7 end
    tracker.GetTop = function() return 1080 - 250 end
    tracker.GetScale = function() return 1 end
    tracker.w, tracker.h = 340, 220
    E:SetSetting("snapTracker", true)
    tracker.glassMoving = true
    C:GlassTrackerDragStop()
    local p = AetherGuideDB.point
    eq(p[1], "TOPLEFT"); eq(p[3], "TOPLEFT"); eq(p[4], 0, "snapped to the left edge"); eq(p[5], -250)
    local hp = host.points[#host.points]
    eq(hp[1], "TOPLEFT"); eq(hp[4], 0, "the classic frame keeps the place"); eq(hp[5], -250)
    local tp = tracker.points[#tracker.points]
    eq(tp[2], host, "the tracker sits on the classic frame")
    if C:ArrowAboveTracker() then eq(E.ArrowWindow.dock, tracker, "the arrow is docked on the tracker and moves with it") end
    -- snap off: where you let go
    E:SetSetting("snapTracker", false)
    tracker.glassMoving = true
    C:GlassTrackerDragStop()
    eq(AetherGuideDB.point[4], 7, "not snapped")
    E:SetSetting("snapTracker", true)
    UIParent.w, UIParent.h = W, H
end)

test("snap toggle and size steps in the menu", function()
    C:GlassTrackerMenu(true)
    local rows = C.glassTrackerMenuRows
    assert(table.concat(rows, "\n"):find("Snap to screen edges: On", 1, true), "on by default")
    E:SetSetting("snapTracker", false)
    C:GlassTrackerMenuDraw()
    assert(table.concat(C.glassTrackerMenuRows, "\n"):find("Snap to screen edges: Off", 1, true), "off")
    E:SetSetting("snapTracker", true)
    E:SetSetting("conceptATrackerScale", 0)
    eq(C:StepTrackerSize(-1), 0, "the smallest step stays")
    eq(C:StepTrackerSize(1), C.TRACKER_SCALES[2].value, "one step larger")
    eq(E:GetSetting("conceptATrackerScale"), C.TRACKER_SCALES[2].value, "the Tracker scale setting")
    E:SetSetting("conceptATrackerScale", 0)
    C:GlassTrackerMenu(false)
end)

test("reset position: back to the start, saved", function()
    AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 500, -500 }
    eq(C:ResetTrackerPosition(), true)
    local p = AetherGuideDB.point
    eq(p[4], 40); eq(p[5], -180)
end)

test("in a fight: no unlocking, no reset, no drag; a drag in hand ends; locking still works", function()
    fighting = true
    said = {}
    AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 500, -500 }
    eq(C:SetTrackerLocked(false), false, "unlock refused")
    eq(C:TrackerMoveMode(), false)
    eq(C:ResetTrackerPosition(), false, "reset refused")
    eq(AetherGuideDB.point[4], 500, "the place is kept")
    assert(said[1] and said[1]:find("Not in a fight", 1, true), "says why")
    local started = false
    tracker.StartMoving = function() started = true end
    C:GlassTrackerDragStart()
    eq(started, false, "no drag")
    eq(C:SetTrackerLocked(true), true, "locking is fine")
    AetherGuideDB.locked = nil
    fighting = false
    tracker.glassMoving = true
    UI.fire("PLAYER_REGEN_DISABLED")
    eq(tracker.glassMoving, nil, "the drag ended when the fight began")
end)

---------------------------------------------------------------------------
-- Feature 10 (a): contrast
---------------------------------------------------------------------------
local function Pct(v) return ("%3d%%"):format(math.floor(v * 100 + .5)) end
test("every Glass text colour on its surface reaches 4.5 (3 when large)", function()
    print("       tone     surface  opacity  on       size  ratio  need")
    for _, pair in ipairs(G.PAIRS) do
        local tone, state, opacity, size, on = pair[1], pair[2], pair[3], pair[4], pair[5]
        local bg = G.SurfaceColor(state, opacity, false, G.Behind(on))
        local ratio = G.Ratio(G.ToneColor(tone, nil, size, false), bg)
        local need = G.NeedRatio(size)
        print(("       %-8s %-8d %s     %-8s %3d   %5.2f  %3.1f"):format(tone, state, Pct(opacity), on, size, ratio, need))
        assert(ratio >= need, ("%s on %d: %.2f"):format(tone, state, ratio))
    end
end)

test("the tracker at every opacity choice: its tones lifted to read on the worst world", function()
    print("       opacity  tone     design  drawn")
    local fixed = 0
    for _, choice in ipairs(C.TRACKER_ALPHAS) do
        local a = choice.value > 0 and choice.value or .96
        for _, use in ipairs({ { "white", 18 }, { "white", 12 }, { "muted", 12 }, { "accent", 12 }, { "label", 11 } }) do
            local bg = G.SurfaceColor(G.STATE.tracker, a)
            local design = G.Ratio(G.TONES[use[1]], bg)
            local drawn = G.Ratio(G.ToneColor(use[1], { G.STATE.tracker, a }, use[2], false), bg)
            if design < G.NeedRatio(use[2]) then
                fixed = fixed + 1
                print(("       %s     %-8s %5.2f   %5.2f"):format(Pct(a), use[1], design, drawn))
            end
            assert(drawn >= G.NeedRatio(use[2]) - 0.01, ("%s at %.2f: %.2f"):format(use[1], a, drawn))
        end
    end
    assert(fixed > 0, "the low opacities needed the lift (the test would fail without it)")
end)

test("a primary action that can't be used looks like a quiet button (grey on blue was 2.1)", function()
    local before = G.Ratio(G.TONES.quiet, G.SurfaceColor(G.STATE.primary, 1, false, G.Behind("card")))
    assert(before < 4.5, "grey on the blue fails")
    local b = G.Button(UIParent)
    G.Style(b, "Resume", nil, "primary")
    eq(b.glassStyle, G.STATE.button, "drawn as a quiet button")
    assert(G.Ratio(G.TONES.quiet, G.SurfaceColor(G.STATE.button, .92, false, G.Behind("card"))) >= 4.5, "grey on it reads")
    G.Style(b, "Resume", function() end, "primary")
    eq(b.glassStyle, G.STATE.primary, "usable: the blue again")
end)

---------------------------------------------------------------------------
-- Feature 10 (d): high contrast
---------------------------------------------------------------------------
test("high contrast: solid dark surfaces, a white edge, no art, every text 7 to 1", function()
    E:SetSetting("accessHighContrast", true)
    UI.runTimers(2)
    eq(G.Contrast(), true)
    eq(C:ArtOn(), false, "no art")
    for _, pair in ipairs(G.PAIRS) do
        local bg = G.SurfaceColor(pair[2], 1, true, G.Behind(pair[5], true))
        local r = G.Ratio(G.ToneColor(pair[1], nil, pair[4], true), bg)
        assert(r >= A.HIGH_RATIO, ("%s on %d: %.2f"):format(pair[1], pair[2], r))
    end
    local f = G.Surface(UIParent, .8, nil, G.STATE.card)
    eq(f.glass[1].alpha or 1, 1, "solid")
    assert(f.glassEdge and f.glassEdge[1]:IsShown(), "the white edge")
    local b = G.Button(UIParent)
    G.Style(b, "Next", function() end, "primary")
    assert(b.glassEdge and b.glassEdge[1]:IsShown(), "buttons get the edge too")
    local next = C.glassTrackerButtons[4].button
    assert(next.glassEdge and next.glassEdge[1]:IsShown(), "the tracker's buttons made before the change too")
    eq(tracker.glassContrast, true, "the tracker's surface")
    E:SetSetting("accessHighContrast", false)
    UI.runTimers(2)
    G.Style(b, "Next", function() end, "primary")
    eq(b.glassEdge[1]:IsShown(), false, "off again")
end)

---------------------------------------------------------------------------
-- Feature 10 (b): the text size reaches all Glass text
---------------------------------------------------------------------------
test("the text size scales Glass text (dashboard and tracker), and Restyle follows a change", function()
    local fs = G.Text(UIParent, 14, "muted")
    eq(fs.glassSize, 14)
    E:SetSetting("accessTextScale", 1.5)
    eq(fs.glassSize, 21, "the setting restyles the texts already made")
    eq(G.Grow(36), 54, "heights that hold text grow")
    local ts = G.Text(UIParent, 12, "white")
    G.SetFont(ts, 12, "bold", true)
    eq(ts.glassSize, 18, "the tracker's text too")
    C:ReflowTracker(); UI.runTimers(2)
    assert(tracker:GetWidth() > C.GLASS_TRACKER_W, "the tracker grows")
    assert(C.glassTrackerTop > C.GLASS_TRACKER_TOP and C.glassTrackerFoot > C.GLASS_TRACKER_FOOT, "header and footer grow")
    E:SetSetting("accessTextScale", 1)
    eq(fs.glassSize, 14, "back")
    C:ReflowTracker(); UI.runTimers(2)
    eq(tracker:GetWidth(), C.GLASS_TRACKER_W, "the tracker's own width again")
end)

---------------------------------------------------------------------------
-- Feature 10 (c): the keyboard
---------------------------------------------------------------------------
test("keys: Tab through the header then the cards, Enter presses, arrows switch pages, Escape closes", function()
    C:Show(); C:SetTab("home"); UI.runTimers(1); C:Render()
    local list = C:FocusList()
    assert(#list >= 6, "controls: " .. #list)
    -- v11: the header reads Journey, Guides, Atlas, Tools (Journey is the
    -- "home" page), then the search box, then Appearance.
    eq(list[1].page, "home", "Journey (home) first"); eq(list[1].label, E.L["Journey"])
    eq(list[2].page, "guides"); eq(list[3].page, "atlas"); eq(list[4].page, "tools")
    eq(list[5].edit, true, "then the search box")
    eq(list[6].label, E.L["Appearance"], "then Appearance")
    local cardsAt = 0
    for i, item in ipairs(list) do if item.region.glassCard then cardsAt = cardsAt > 0 and cardsAt or i end end
    assert(cardsAt > 6, "the cards' buttons after the header")
    -- reading order: card by card, each from the top
    local lastCard, lastY = nil, -1
    for i = cardsAt, #list do
        local r = list[i].region
        if r.glassCard ~= lastCard then lastCard, lastY = r.glassCard, -1 end
        assert((r.glassY or 0) >= lastY - 0.5, "top to bottom in a card")
        lastY = r.glassY or 0
    end
    eq(C:Key("TAB"), true, "Tab used")
    eq(C.focusRegion, list[1].region, "Today has the focus")
    assert(C.frame.focusRing and C.frame.focusRing:IsShown(), "the ring shows")
    eq(C:Key("RIGHT"), true, "an arrow on the header")
    eq(C.tab, "guides", "Guides now")
    eq(C.focusRegion, list[2].region, "the focus moved with it")
    eq(C:Key("LEFT"), true)
    eq(C.tab, "home", "Today again")
    eq(C:Key("LEFT"), true, "wraps round the four tabs")
    eq(C.tab, "tools", "Tools, the last tab")
    eq(C:Key("RIGHT"), true)
    eq(C.tab, "home", "Journey again")
    -- Enter presses the control in focus
    local pressed = false
    local target = C:FocusList()[cardsAt]
    local run = target.region.run
    target.region.run = function() pressed = true end
    C:ShowFocus(target)
    eq(C:Key("ENTER"), true)
    eq(pressed, true, "pressed")
    target.region.run = run
    -- arrows elsewhere are the game's (walking)
    eq(C:Key("LEFT"), false, "not on the header: the game's")
    eq(C:Key("W"), false, "other keys: the game's")
    -- typing in chat: every key goes on
    local chat = UI.newRegion("EditBox")
    GetCurrentKeyBoardFocus = function() return chat end
    eq(C:Key("TAB"), false, "typing elsewhere")
    GetCurrentKeyBoardFocus = nil
    -- in a fight: every key goes on
    fighting = true
    eq(C:Key("TAB"), false, "in a fight")
    eq(C:Key("ESCAPE"), false, "the game's Escape in a fight")
    fighting = false
    eq(C:Key("ESCAPE"), true)
    eq(C:IsShown(), false, "Escape closed it")
    eq(C.frame.focusRing:IsShown(), false, "no ring left behind")
end)

---------------------------------------------------------------------------
-- Feature 10 (b): nothing cut at 150% (the preview harness)
---------------------------------------------------------------------------
test("at 150%: Today, Guides, Tools and the tracker draw with nothing cut or overlapping", function()
    local dir = os.tmpname()
    os.remove(dir)
    local pipe = io.popen("AG_TEXT_SCALE=1.5 lua5.1 tools/ui_preview/preview.lua '" .. dir .. "' 1280x720 2>&1")
    local out = pipe:read("*a")
    pipe:close()
    assert(out:find("\nok\n", 1, true) or out:match("ok%s*$"), out)
    assert(not out:find("errors while drawing", 1, true), out)
    local problems = {}
    for _, page in ipairs({ "today", "guides", "tools", "tracker" }) do
        local f = assert(io.open(dir .. "/" .. page .. "-1280x720.json"), page)
        local doc = f:read("*a")
        f:close()
        local texts, boxes = {}, {}
        for item in doc:gmatch('{"alpha"[^{}]-"kind":"FontString".-}') do
            local lines = item:match('"lines":%[(.-)%]') or ""
            local n = 0
            local words = {}
            for line in lines:gmatch('"(.-)"') do n = n + 1; words[#words + 1] = line end
            local x, y, w, h = item:match('"rect":%[([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)%]')
            x, y, w, h = tonumber(x), tonumber(y), tonumber(w), tonumber(h)
            local lh = tonumber(item:match('"lineHeight":([%d%.]+)'))
            local size = tonumber(item:match('"size":([%d%.]+)'))
            local text = table.concat(words, " ")
            if item:find('"cut":true', 1, true) then problems[#problems + 1] = page .. ": cut: " .. text end
            if h > 1 and n * lh > h + 3 then problems[#problems + 1] = page .. ": taller than its box: " .. text end
            local bx, by, bw, bh = item:match('"box":%[([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)%]')
            if bh and size > tonumber(bh) + 1 then problems[#problems + 1] = page .. ": larger than its button: " .. text end
            if bx then boxes[#boxes + 1] = { tonumber(bx), tonumber(by), tonumber(bw), tonumber(bh), text } end
            local jv = item:match('"justifyV":"(%u+)"') or "MIDDLE"
            local th = n * lh
            local top = jv == "TOP" and y or jv == "BOTTOM" and (y + h - th) or (y + (h - th) / 2)
            texts[#texts + 1] = { x, top, w, th, text }
        end
        local function Overlap(a, b)
            return math.min(a[1] + a[3], b[1] + b[3]) - math.max(a[1], b[1]) > 4 and math.min(a[2] + a[4], b[2] + b[4]) - math.max(a[2], b[2]) > 4
        end
        for i = 1, #texts do for j = i + 1, #texts do
            if Overlap(texts[i], texts[j]) then problems[#problems + 1] = page .. ": words on words: " .. texts[i][5] .. " / " .. texts[j][5] end
        end end
        for i = 1, #boxes do for j = i + 1, #boxes do
            local a, b = boxes[i], boxes[j]
            local same = math.abs(a[1] - b[1]) < .5 and math.abs(a[2] - b[2]) < .5
            if not same and Overlap(a, b) then problems[#problems + 1] = page .. ": buttons overlap: " .. a[5] .. " / " .. b[5] end
        end end
        -- the cards never overlap each other
        local cards = {}
        for h, w, x, y in doc:gmatch('{"h":([%d%.]+),"w":([%d%.]+),"x":([%d%.]+),"y":([%d%.]+)}') do
            cards[#cards + 1] = { tonumber(x), tonumber(y), tonumber(w), tonumber(h) }
        end
        for i = 1, #cards do for j = i + 1, #cards do
            if Overlap(cards[i], cards[j]) then problems[#problems + 1] = page .. ": cards overlap" end
        end end
        if page ~= "tracker" then assert(#cards >= 3, page .. ": the cards recorded") end
    end
    os.execute("rm -rf '" .. dir .. "'")
    assert(#problems == 0, table.concat(problems, "\n"))
end)

---------------------------------------------------------------------------
-- 10-504: the arrow's size and its legibility on light and dark ground
---------------------------------------------------------------------------
test("10-504: Small, Normal or Large for the docked arrow and its own window", function()
    local AW = E.ArrowWindow
    local def = E:GetSettingDef("arrowSize")
    eq(def.default, "normal", "Normal by default")
    eq(#def.choices, 3, "three sizes")
    local drawn = 1
    local setScale0 = AW.frame.SetScale
    AW.frame.SetScale = function(self, v) drawn = v; if setScale0 then return setScale0(self, v) end end
    AW.frame.GetScale = function() return drawn end
    for _, dock in ipairs({ tracker, false }) do
        AW:Dock(dock or nil)
        E:SetSetting("arrowSize", "small")
        local small = AW.frame:GetScale()
        E:SetSetting("arrowSize", "large")
        local large = AW.frame:GetScale()
        E:SetSetting("arrowSize", "normal")
        local normal = AW.frame:GetScale()
        near(normal, AW:Scale(), dock and "docked: normal" or "own window: normal")
        assert(small < normal and normal < large, ("sizes in order (%s): %.2f %.2f %.2f"):format(dock and "docked" or "window", small, normal, large))
    end
    -- On top of /ag arrow scale.
    AW:SetScale(1.5)
    E:SetSetting("arrowSize", "large")
    near(AW.frame:GetScale(), 1.5 * AW.SIZES.large, "both")
    AW:SetScale(1)
    E:SetSetting("arrowSize", "normal")
    if C:ArrowAboveTracker() then AW:Dock(tracker) end
end)

test("10-504: the arrow and the distance read on snow, sand and at night (a dark backing under them)", function()
    local AW = E.ArrowWindow
    E:SetSetting("conceptATracker", true)
    AW:ApplyTheme()
    if AW.conceptSkin then
        eq(AW.backing.shown, true, "the backing disc behind the Modern Glass arrow")
        eq(AW.distBack.shown, true, "the backing behind the distance")
    end
    local b = AW.BACKING
    local function over(ground) -- the backing drawn over the ground
        return { b[1] * b[4] + ground[1] * (1 - b[4]), b[2] * b[4] + ground[2] * (1 - b[4]), b[3] * b[4] + ground[3] * (1 - b[4]) }
    end
    local grounds = { snow = { .95, .96, .98 }, sand = { .87, .78, .58 }, grass = { .35, .5, .2 }, night = { .04, .05, .09 } }
    local arrow, distance = { 1, 1, 1 }, { .94, .97, 1 }
    print("       ground   arrow  distance  (without the backing)")
    for name, g in pairs(grounds) do
        local a, d = G.Ratio(arrow, over(g)), G.Ratio(distance, over(g))
        print(("       %-8s %5.2f  %5.2f     (%5.2f)"):format(name, a, d, G.Ratio(arrow, g)))
        assert(a >= 3, name .. ": the arrow " .. a)
        assert(d >= 4.5, name .. ": the distance " .. d)
    end
    assert(G.Ratio(arrow, grounds.snow) < 3, "on snow the white arrow alone fails (the test would fail without the backing)")
end)

InCombatLockdown = baseCombat
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
