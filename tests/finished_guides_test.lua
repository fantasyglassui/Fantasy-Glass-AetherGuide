-- Recently finished (4.5 #16): finished guides are kept per character and
-- shown on the dashboard's For you; a click plays one again from step 1.
-- Run from the repo root: lua5.1 tests/finished_guides_test.lua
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
print("AetherGuide: recently finished")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice

local FG, D = Engine.FinishedGuides, Engine.Dashboard
local function G(id, title, nextId)
    return { id = id, title = title, category = "Complete Campaign (12-60)", faction = "Alliance", minLevel = 18, maxLevel = 25,
        nextGuideId = nextId, steps = {
            { action = "ACCEPT", questId = 880001, zoneMapId = 1436, x = 50, y = 50, note = "One." },
            { action = "ACCEPT", questId = 880002, zoneMapId = 1436, x = 51, y = 50, note = "Two." },
        } }
end
local a, b, c = G("fin_a", "Westfall bits", "fin_b"), G("fin_b", "Duskwood bits"), G("fin_c", "Redridge bits")
for _, g in ipairs({ a, b, c }) do Engine:RegisterGuide(g) end

test("loads without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(FG, "Engine.FinishedGuides")
end)

test("finishing a guide notes it, also when it hands on to the next", function()
    AetherGuideCharDB.finishedGuides = nil
    Engine:SelectGuide(a.id, 1)
    Engine:FinishGuide(a)
    eq(AetherGuideCharDB.activeGuideId, b.id, "on to the next")
    eq(FG.List()[1].id, a.id, "noted")
    eq(FG.List()[1].title, "Westfall bits", "with its title")
    Engine:FinishGuide(b)
    eq(FG.List()[1].id, b.id, "newest first")
    eq(FG.List()[2].id, a.id, "then the older one")
    Engine:FinishGuide(a)
    eq(FG.List()[1].id, a.id, "again: to the front")
    eq(#FG.List(), 2, "once each")
    for i = 1, 15 do FG:Note({ id = "x" .. i, title = "X" }) end
    eq(#FG.List(), FG.KEEP, "the newest 10 kept")
end)

test("how long ago", function()
    local now = 1764633600
    eq(FG.Ago(now - 60, now), "today", "today")
    eq(FG.Ago(now - 86400 - 5, now), "yesterday", "yesterday")
    eq(FG.Ago(now - 3 * 86400, now), "3 days ago", "days")
    eq(FG.Ago(nil, now), nil, "unknown")
end)

test("For you: a row of them; a click plays one again from the first step", function()
    AetherGuideCharDB.finishedGuides = nil
    Engine:SelectGuide(c.id, 1)
    Engine:FinishGuide(c)
    -- DEV14: a finished chapter is never played again by a hand-on, so b
    -- starts unplayed here for a to hand on to it.
    AetherGuideCharDB.guideProgress[b.id] = nil
    Engine:SelectGuide(a.id, 1)
    Engine:FinishGuide(a)              -- now on b
    AetherGuideCharDB.guideProgress[c.id] = #c.steps + 1
    D:Show()
    local row
    for _, r in ipairs(D.homeRows) do if r.id == "finished" then row = r end end
    assert(row, "the row")
    eq(row.head:GetText(), "Recently finished", "heading")
    eq(row.chips[1].item.entry.id, a.id, "newest first")
    eq(row.chips[2].item.entry.id, c.id, "then the older one")
    eq(row.chips[1].text:GetText(), "Westfall bits", "its title")
    for _, chip in ipairs(row.chips) do assert(chip.item.entry.id ~= b.id, "not the one you're on") end
    GameTooltip.text, GameTooltip.added = nil, {}
    GameTooltip.AddLine = function(self, t) self.added[#self.added + 1] = t end
    row.chips[2].scripts.OnEnter(row.chips[2])
    eq(GameTooltip.text, "Redridge bits", "tooltip")
    eq(GameTooltip.added[1], "Finished today", "when")
    eq(GameTooltip.added[#GameTooltip.added], "Click to play it again from the first step.", "what a click does")
    row.chips[2].scripts.OnClick(row.chips[2], "LeftButton")
    eq(AetherGuideCharDB.activeGuideId, c.id, "started")
    eq(AetherGuideCharDB.stepIndex, 1, "from the first step")
    eq(D:IsShown(), false, "closed")
end)

test("nothing finished: no row", function()
    AetherGuideCharDB.finishedGuides = {}
    D:Show()
    for _, r in ipairs(D.homeRows) do assert(r.id ~= "finished", "no row") end
    eq(#FG.Items(D:Entries()), 0, "no items")
    D:Hide()
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
