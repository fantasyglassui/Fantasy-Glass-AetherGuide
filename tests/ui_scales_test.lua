-- 9.0 9051: every dashboard view, panel, settings section and workspace
-- opens, resizes, switches and closes at representative UI scales, with the
-- whole add-on loaded and the stand-in game API. The window fits the screen
-- at each scale: a large game UI scale leaves fewer UI units of screen, and
-- the dashboard scales itself down to fit instead of running off the screen.
-- Run from the repo root: lua5.1 tests/ui_scales_test.lua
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
print("AetherGuide: dashboards and workspaces at UI scales")

function UnitLevel() return 24 end
function UnitClass() return "Mage", "MAGE" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Ilsa" end end
AetherGuideDB = nil
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice
local D, DP, W, WN = E.Dashboard, E.DashboardPanels, E.Workspaces, E.WorkspaceNav

-- A 1920x1080 screen: the game's UI is 768 units tall at UI scale 1.
local SCALES = { 0.64, 0.8, 1.0, 1.15 }
local function Screen(uiScale)
    local h = 768 / uiScale
    function GetScreenHeight() return h end
    function GetScreenWidth() return h * 16 / 9 end
    return h * 16 / 9, h
end

-- The stand-in frames have no scale of their own: give the dashboard one.
D:Show(); D:Hide()
local frame = D.Frame()
frame.SetScale = function(self, s) self.scaleValue = s end
frame.GetScale = function(self) return self.scaleValue or 1 end

test("the window's scale: whole when it fits, smaller when the screen is short, never tiny", function()
    eq(D.ScaleFor(768), 1)
    eq(D.ScaleFor(nil), 1)
    assert(D.ScaleFor(768 / 1.15) < 1, "1.15 needs a smaller window")
    assert(D.ScaleFor(768 / 1.15) * D.HEIGHT <= 768 / 1.15 - 40)
    eq(D.ScaleFor(100), D.MIN_SCALE)
end)

local function Views()
    local out = { "foryou", "characters", "settings", "getmore" }
    for _, k in ipairs(D.KINDS) do out[#out + 1] = k.id end
    return out
end

for _, s in ipairs(SCALES) do
    test(("UI scale %.2f: open, fit, switch every view and panel, resize, workspaces, close"):format(s), function()
        local before = #UI.errors
        local sw, sh = Screen(s)
        D:Show()
        assert(D:IsShown(), "open")
        local scale = frame:GetScale()
        assert(D.HEIGHT * scale <= sh - 39.5, ("fits the height: %d x %.2f on %d"):format(D.HEIGHT, scale, sh))
        assert(frame:GetWidth() * scale <= sw, "fits the width")
        -- Every view.
        for _, v in ipairs(Views()) do
            D:SetView(v)
            eq(D:View(), v, "view " .. v)
            D:Shown()
        end
        -- Every settings section.
        for _, sec in ipairs(E.SETTING_SECTIONS or {}) do D:OpenSettingsSection(sec.id) end
        D:OpenSettingsSection(D.PANELS_SECTION)
        -- Every home panel off and on again.
        D:SetView("foryou")
        for _, p in ipairs(DP:Present()) do
            DP:SetShown(p.id, false); D:RefreshMain()
            DP:SetShown(p.id, true); D:RefreshMain()
        end
        -- Resize: narrow (Right now folds away), its button, wide again.
        local size = frame.scripts and frame.scripts.OnSizeChanged
        D:ApplyLayout(D.MIN_WIDTH)
        eq(D.narrow, true, "narrow")
        D:ToggleRight(); D:ToggleRight()
        D:ApplyLayout(D.WIDTH)
        eq(D.narrow, false, "wide")
        if size then size(frame, D.MIN_WIDTH, D.HEIGHT); size(frame, D.WIDTH, D.HEIGHT) end
        -- Workspaces: save, switch, step through, back.
        assert(W:Save("Scale " .. s), "saved")
        W:Use("Scale " .. s, true)
        if WN then WN:Go(1); WN:Back() end
        D:RefreshMain()
        -- The game's UI scale changes while it's open.
        UI.fire("UI_SCALE_CHANGED")
        D:Hide()
        eq(D:IsShown(), false, "closed")
        if #UI.errors > before then error(table.concat(UI.errors, "\n", before + 1)) end
    end)
end

test("a UI scale change while it's open fits it again", function()
    Screen(1.0); D:Show(); eq(frame:GetScale(), 1)
    Screen(1.15); UI.fire("UI_SCALE_CHANGED")
    assert(frame:GetScale() < 1, "smaller now")
    Screen(1.0); UI.fire("DISPLAY_SIZE_CHANGED")
    eq(frame:GetScale(), 1, "whole again")
    D:Hide()
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
