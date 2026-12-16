-- Tags (4.5 #18): Solo, Group, Hardcore-safe and Short from the guides'
-- own data, and the dashboard's lists showing only the guides with the tags
-- you pick.
-- Run from the repo root: lua5.1 tests/guide_tags_test.lua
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
print("AetherGuide: guide tags")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice

local GT, D, SD = Engine.GuideTags, Engine.Dashboard, Engine.StepDanger
local function Steps(n, extra)
    local t = {}
    for i = 1, n do
        t[i] = { action = "ACCEPT", questId = 850000 + i, zoneMapId = 1436, x = 50, y = 50, note = "Step " .. i .. "." }
        for k, v in pairs(extra and extra(i) or {}) do t[i][k] = v end
    end
    return t
end
local solo = { id = "tag_solo", title = "Quiet farm", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 18, maxLevel = 26, steps = Steps(8) }
local grp = { id = "tag_group", title = "Friends run", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 18, maxLevel = 26, steps = Steps(8, function(i) if i <= 2 then return { groupSize = 3 } end end) }
local elite = { id = "tag_elite", title = "Elite hill", category = "Complete Campaign (12-60)", faction = "Alliance",
    minLevel = 18, maxLevel = 26, steps = Steps(60, function(i) if i == 5 then return { questId = 849999 } end end) }
local hc = { id = "tag_hc", title = "Careful way", category = "Hardcore-safe route (12-60)", faction = "Alliance",
    minLevel = 18, maxLevel = 26, steps = Steps(60, function(i) if i == 3 then return { dungeon = "The Deadmines" } end end) }
for _, g in ipairs({ solo, grp, elite, hc }) do Engine:RegisterGuide(g) end
local risk = SD.Risk
SD.Risk = function(self, s) if s.questId == 849999 then return { elite = true, maxLevel = 25 } end return nil end

test("loads without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(GT, "Engine.GuideTags")
end)

test("what a guide's kind says", function()
    local function T(cat, kind) return GT.FromCategory({ category = cat, kind = kind }) end
    eq(T("Hardcore-safe route (12-60)").hardcore, true, "hardcore route")
    eq(T("Hardcore-safe route (12-60)").group, nil, "not a group one")
    local duo = T("Hardcore duo route (12-60)")
    eq(duo.hardcore and duo.group, true, "hardcore duo: both")
    eq(T("Group route (12-60)").group, true, "group route")
    eq(T("Dungeon quests").group, true, "dungeon quests")
    eq(T("Battlegrounds").group, true, "battlegrounds")
    eq(T("Class guides", "class").hardcore, nil, "a class guide named Hardcore isn't a route")
    eq(T("Complete Campaign (12-60)").group, nil, "the campaign: its steps decide")
end)

test("what a loaded guide's steps say", function()
    local t = GT.TagsOf({ id = solo.id, guide = solo, category = solo.category })
    eq(t.solo, true, "no group, dungeon or elite quests: solo")
    eq(t.short, true, "8 steps: short")
    eq(t.group, nil, "not group")
    t = GT.TagsOf({ id = grp.id, guide = grp, category = grp.category })
    eq(t.group, true, "2 of 8 quests are group quests: group")
    eq(t.solo, nil, "not solo")
    t = GT.TagsOf({ id = elite.id, guide = elite, category = elite.category })
    eq(t.solo, nil, "an elite quest: not solo")
    eq(t.group, nil, "one in 60 isn't a group guide")
    eq(t.short, nil, "60 steps: not short")
    t = GT.TagsOf({ id = hc.id, guide = hc, category = hc.category })
    eq(t.hardcore, true, "hardcore")
    eq(t.solo, nil, "a dungeon step: not solo")
    eq(GT.Line({ id = solo.id, guide = solo, category = solo.category }), "Solo, Short", "in words")
end)

test("short from the route's estimate, for a guide not loaded", function()
    AetherGuide:RegisterRouteData({ paceEstimates = { tag_unloaded = { [1436] = { 45, 20, 20 } }, tag_slow = { [1436] = { 200, 20, 20 } } } })
    eq(GT.TagsOf({ id = "tag_unloaded", category = "Gathering routes", owned = true }).short, true, "45 minutes")
    eq(GT.TagsOf({ id = "tag_slow", category = "Gathering routes", owned = true }).short, nil, "200 minutes")
    eq(GT.TagsOf({ id = "tag_none", category = "Gathering routes" }).solo, nil, "nothing known, no solo")
end)

test("picked tags are saved per character; a guide needs all of them", function()
    AetherGuideCharDB.dashTags = nil
    eq(GT.AnyPicked(), false, "none")
    eq(GT.Passes({ id = "x" }), true, "none picked: everything passes")
    GT:Toggle("solo")
    eq(AetherGuideCharDB.dashTags.solo, true, "saved")
    eq(GT.Passes({ id = solo.id, guide = solo, category = solo.category }), true, "solo passes")
    eq(GT.Passes({ id = grp.id, guide = grp, category = grp.category }), false, "group doesn't")
    GT:Toggle("short")
    eq(GT.Passes({ id = solo.id, guide = solo, category = solo.category }), true, "solo and short")
    GT:Toggle("solo"); GT:Toggle("short")
    eq(AetherGuideCharDB.dashTags, nil, "none again")
end)

test("the dashboard: the tags row filters a kind and a search; the preview says them", function()
    Engine:SelectGuide(solo.id, 1)
    D:Show()
    D:SetView("leveling")
    local v = D.Parts().list
    assert(v.tags and #v.tags == 4, "four tags")
    eq(v.tagsLabel:IsShown(), true, "shown")
    eq(v.tags[1].label:GetText(), "Solo", "Solo first")
    local function Ids()
        local out = {}
        for _, e in ipairs(D:Shown()) do out[e.id] = true end
        return out
    end
    eq(Ids()[grp.id], true, "everything first")
    v.tags[2].scripts.OnClick(v.tags[2])      -- Group
    eq(v.tags[2].on, true, "lit")
    local ids = Ids()
    eq(ids[grp.id], true, "the group one")
    eq(ids[solo.id], nil, "not the solo one")
    v.tags[2].scripts.OnClick(v.tags[2])
    v.tags[1].scripts.OnClick(v.tags[1])      -- Solo
    ids = Ids()
    eq(ids[solo.id], true, "solo")
    eq(ids[grp.id], nil, "not group")
    eq(ids[elite.id], nil, "not the elite one")
    -- A search too.
    D:SetQuery("friends")
    eq(#D:Shown(), 0, "the group one is filtered out")
    eq(v.empty:GetText(), "No guide here has all the tags you picked. A guide that isn't loaded yet only has the tags its kind gives.", "says why")
    D:SetQuery("")
    v.tags[1].scripts.OnClick(v.tags[1])
    eq(AetherGuideCharDB.dashTags, nil, "off again")
    -- The preview.
    D.previewCache = {}
    local p = D.Preview({ id = solo.id, guide = solo, title = solo.title, category = solo.category, owned = true, minLevel = 18, maxLevel = 26 })
    local found
    for _, l in ipairs(p.lines) do if l.text == "Tags: Solo, Short" then found = true end end
    eq(found, true, "the preview")
    -- Not on a pack's guides.
    D:ShowPack("AetherGuide_DungeonsAndClasses")
    eq(v.tagsLabel:IsShown(), false, "no tags on a pack's list")
    D:Hide()
end)

test("no errors along the way", function()
    SD.Risk = risk
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
