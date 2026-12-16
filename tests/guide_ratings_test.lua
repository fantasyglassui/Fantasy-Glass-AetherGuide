-- Guide ratings (4.5 #17): asked when a guide ends, kept on this computer,
-- changed from the dashboard's Recently finished row, and listed in the text
-- /ag report show gives you.
-- Run from the repo root: lua5.1 tests/guide_ratings_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: guide ratings")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice

local GR, FG, D, SR = Engine.GuideRatings, Engine.FinishedGuides, Engine.Dashboard, Engine.StepReport
local function G(id, title, nextId)
    return { id = id, title = title, category = "Complete Campaign (12-60)", faction = "Alliance", minLevel = 18, maxLevel = 25,
        nextGuideId = nextId, steps = { { action = "ACCEPT", questId = 870001, zoneMapId = 1436, x = 50, y = 50, note = "One." } } }
end
local a, b, c = G("rate_a", "Westfall bits", "rate_b"), G("rate_b", "Duskwood bits"), G("rate_c", "Redridge bits")
for _, g in ipairs({ a, b, c }) do Engine:RegisterGuide(g) end

test("loads without an error; the setting is on", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(GR, "Engine.GuideRatings")
    eq(Engine:GetSetting("rateGuides"), true, "on by default")
end)

test("rate, change, take off", function()
    AetherGuideDB.guideRatings = nil
    GR:Set(a.id, "up")
    eq(GR.Get(a.id), "up", "liked")
    eq(AetherGuideDB.guideRatings[a.id].title, "Westfall bits", "title kept")
    eq(GR:Cycle(a.id), "down", "then not for me")
    eq(GR:Cycle(a.id), nil, "then none")
    eq(GR.Get(a.id), nil, "gone")
    eq(GR:Cycle(a.id), "up", "and liked again")
    GR:Set(a.id, "nonsense")
    eq(GR.Get(a.id), nil, "anything else takes it off")
end)

test("finishing a guide asks; Start over stays when the guide ended", function()
    AetherGuideDB.guideRatings = nil
    Engine:SelectGuide(c.id, 1)
    Engine:FinishGuide(c)
    eq(Engine:GetRouteNotice().id, "startover", "the start-over offer first")
    UI.runTimers(1)
    local n = Engine:GetRouteNotice()
    eq(n.id, "rate", "then the question")
    eq(n.text, "You've finished Redridge bits. How was it?", "text")
    eq(n.buttons[1].text, "Liked it", "liked")
    eq(n.buttons[2].text, "Not for me", "not for me")
    eq(n.buttons[3].text, "Start over", "start over kept")
    n.buttons[2].fn()
    eq(GR.Get(c.id), "down", "saved")
    -- Handed on to the next guide: asked too, without Start over.
    Engine:HideRouteNotice()
    Engine:SelectGuide(a.id, 1)
    Engine:FinishGuide(a)
    UI.runTimers(1)
    n = Engine:GetRouteNotice()
    eq(n.id, "rate", "asked")
    eq(n.buttons[3], nil, "no start over")
    n.buttons[1].fn()
    eq(GR.Get(a.id), "up", "liked")
    -- Rated already, or the setting off: not asked.
    Engine:HideRouteNotice()
    eq(GR:Ask(a), false, "rated already")
    Engine:SetSetting("rateGuides", false)
    eq(GR:Ask(b), false, "setting off")
    Engine:SetSetting("rateGuides", true)
    eq(GR:Ask(b), true, "setting on")
    eq(GR:Ask({ id = "rep", title = "Laps", repeatable = true }), false, "not repeatable guides")
end)

test("the dashboard: the rating's mark, its tooltip, right-click changes it", function()
    AetherGuideDB.guideRatings = { [c.id] = { r = "down", at = 1764633600, title = "Redridge bits" } }
    AetherGuideCharDB.finishedGuides = { { id = c.id, title = "Redridge bits", at = 1764633600 } }
    Engine:SelectGuide(b.id, 1)
    D:Show()
    local row
    for _, r in ipairs(D.homeRows) do if r.id == "finished" then row = r end end
    assert(row, "the row")
    local chip = row.chips[1]
    eq(chip.item.entry.id, c.id, "the guide")
    eq(chip.icon.texture or chip.item.icon, GR.ICONS.down, "not for me mark")
    GameTooltip.text, GameTooltip.added = nil, {}
    GameTooltip.AddLine = function(self, t) self.added[#self.added + 1] = t end
    chip.scripts.OnEnter(chip)
    local tip = table.concat(GameTooltip.added, "|")
    assert(tip:find("Not for you.", 1, true), tip)
    assert(tip:find("Right-click to change your rating.", 1, true), tip)
    chip.scripts.OnClick(chip, "RightButton")
    eq(GR.Get(c.id), nil, "right-click: none")
    eq(D:IsShown(), true, "stays open")
    for _, r in ipairs(D.homeRows) do if r.id == "finished" then row = r end end
    eq(row.chips[1].item.icon, GR.ICONS.none, "the mark follows")
    row.chips[1].scripts.OnClick(row.chips[1], "RightButton")
    eq(GR.Get(c.id), "up", "right-click: liked")
    D:Hide()
end)

test("in /ag report's text, newest first; nothing when none", function()
    AetherGuideDB.guideRatings = nil
    AetherGuideDB.reports = nil
    eq(SR:CopyText():find("guide ratings", 1, true), nil, "none: nothing added")
    AetherGuideDB.guideRatings = {
        [a.id] = { r = "up", at = 100, title = "Westfall bits" },
        [c.id] = { r = "down", at = 200, title = "Redridge | bits" },
    }
    local text = SR:CopyText()
    local block = text:sub((text:find("AetherGuide guide ratings (2)", 1, true)))
    local lines = {}
    for l in block:gmatch("[^\n]+") do lines[#lines + 1] = l end
    eq(lines[1], "AetherGuide guide ratings (2)", "heading")
    assert(lines[2]:find("^rate_c | Redridge   bits | not for me | "), lines[2])
    assert(lines[3]:find("^rate_a | Westfall bits | liked | "), lines[3])
    local shown
    Engine.OpenCopyText = function(_, t) shown = t end
    Engine.slashCommands.report.fn("show", "report")
    assert(shown and shown:find("AetherGuide guide ratings (2)", 1, true), "in /ag report show")
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
