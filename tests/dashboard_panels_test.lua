-- 5.0 #106 (DashboardPanels.lua): which panels the dashboard's home shows
-- and in what order; and the settings' rows (DashboardSettings.lua).
-- Run from the repo root: lua5.1 tests/dashboard_panels_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("DashboardPanels.lua"))("AetherGuide", {})
assert(loadfile("DashboardSettings.lua"))("AetherGuide", {})
local DP, S = Engine.DashboardPanels, Engine.DashboardSettings
print("AetherGuide dashboard panels")

local known = { { id = "now", label = "Now" }, { id = "build", label = "Build" }, { id = "picks", label = "Picks" },
    { id = "shelf", label = "Shelf" } }
local function Ids(list)
    local out = {}
    for _, p in ipairs(list) do out[#out + 1] = p.id .. (p.shown and "" or "-") .. (p.missing and "?" or "") end
    return table.concat(out, ",")
end

test("nothing saved: every panel, shown, in the usual order", function()
    eq(Ids(DP.Layout(nil, known)), "now,build,picks,shelf", "default")
end)

test("your order and hidden panels are kept; new ones come in at their place", function()
    local saved = { { id = "picks", shown = true }, { id = "now", shown = false }, { id = "shelf" } }
    eq(Ids(DP.Layout(saved, known)), "picks,now-,build,shelf", "build goes after now")
    local gone = { { id = "hour", shown = false }, { id = "now" } }
    eq(Ids(DP.Layout(gone, known)), "hour-?,now,build,picks,shelf", "a panel that isn't there now keeps its place")
    eq(Ids(DP.Layout({ { id = "now" }, { id = "now" }, "junk", { id = 5 } }, known)), "now,build,picks,shelf", "damaged saves")
end)

test("moving and hiding are saved per character", function()
    AetherGuideCharDB = {}
    DP.Known = function() return known end
    eq(DP:Move("build", -1), true, "up")
    eq(Ids(DP:Get()), "build,now,picks,shelf", "moved")
    eq(DP:Move("build", -1), false, "already first")
    eq(DP:Move("shelf", 1), false, "already last")
    DP:SetShown("picks", false)
    eq(DP:IsShown("picks"), false, "hidden")
    eq(AetherGuideCharDB.dashPanels[3].shown, false, "saved")
    local rows = DP:Rows()
    eq(rows[1].kind, "action", "Put back comes first")
    eq(rows[2].first, true, "the first can't go up")
    eq(rows[5].last, true, "the last can't go down")
    rows[1].run()
    eq(Ids(DP:Get()), "now,build,picks,shelf", "back as it was")
end)

test("a slider value lands on its steps, within its ends", function()
    eq(S.Snap(0.53, S.OPACITY), 0.55, "nearest step")
    eq(S.Snap(5, S.OPACITY), 0.95, "top")
    eq(S.Snap(nil, S.SCALE), 0.75, "nothing: the bottom")
end)

test("older labels lose their colon", function()
    eq(S.Bare("Smart travel:"), "Smart travel", "colon")
    eq(S.Bare("Lock"), "Lock", "none")
end)

test("every section's rows: registered settings and actions, in their section", function()
    Engine:RegisterSetting({ key = "t_dp_toggle", section = "travel", label = "A switch", default = true })
    Engine:RegisterSetting({ key = "t_dp_choice", section = "nonsense", label = "A choice", default = "a",
        choices = { { value = "a", label = "A" }, { value = "b", label = "B" } } })
    Engine:RegisterSettingAction({ id = "t_dp_act", section = "travel", label = "Do it", button = "Go", run = function() end,
        shown = function() return false end })
    local kinds = {}
    for _, r in ipairs(S.Rows("travel")) do kinds[r.key or r.id] = r.kind end
    eq(kinds.t_dp_toggle, "toggle", "a switch")
    eq(kinds.smartTravel, "toggle", "a built-in row")
    eq(kinds["action:t_dp_act"], nil, "an action that hides itself")
    local other = {}
    for _, r in ipairs(S.Rows("other")) do other[r.key or r.id] = r end
    eq(other.t_dp_choice.kind, "choice", "unknown section goes to Other")
    eq(other["action:inspector"].kind, "action", "the inspector")
    local look = S.Rows("look")
    eq(look[1].kind, "slider", "opacity first")
    eq(#look[3].items, #S.PRESETS, "a button per tint")
end)

H.done()
