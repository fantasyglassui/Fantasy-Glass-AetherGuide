-- 10-106: the Guides list (Leveling tab) opens on the page that holds the
-- chapter you're on, and keeps the page you turn to while you browse.
-- Run from the repo root: lua5.1 tests/guide_list_page_test.lua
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
print("AetherGuide: the Guides list's page")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C = E.ConceptA

test("ChapterPage: the page of the first id found, else 1", function()
    local m = {}
    for i = 1, 10 do m[i] = { entry = { id = "g" .. i } } end
    eq(C.ChapterPage(m, 3, "g7", "g2"), 3, "g7 on page 3")
    eq(C.ChapterPage(m, 3, "nope", "g4"), 2, "the second id when the first isn't listed")
    eq(C.ChapterPage(m, 3, nil, nil), 1)
    eq(C.ChapterPage(m, 3, "g3"), 1, "the last row of page 1")
end)

test("the Leveling tab opens on the current chapter's page and keeps a turned page", function()
    C:Hide()
    C:Show()
    C:OpenGuideBrowser("all", "leveling")
    C.levelingGroup = "campaign"
    local real = C:CurrentGuideResults()
    assert(#real >= 1, "a leveling guide")
    -- A campaign of ten chapters, copies of the one the test add-on has.
    local matches = {}
    for i = 1, 10 do
        local e = {}
        for k, v in pairs(real[1].entry) do e[k] = v end
        e.id = "chapter_" .. i
        e.title = "Chapter " .. i
        matches[i] = { entry = e }
    end
    local results = C.CurrentGuideResults
    C.CurrentGuideResults = function() return matches end
    local size = C.GLASS_GUIDE_PAGE_SIZE
    local chapter = matches[size * 2 + 1].entry
    local active = C.Active
    C.Active = function() return nil, 1, { id = chapter.id, title = chapter.title, steps = {} } end
    C.guidePageOpen = true
    C:Render()
    C:Cards()
    eq(C.guidePage, 3, "the page that holds " .. chapter.id)
    C:GuidePage(-1)
    C:Cards()
    eq(C.guidePage, 2, "a page you turn to")
    C:Render(); C:Cards()
    eq(C.guidePage, 2, "kept while you browse")
    C:SetTab("home"); C:SetTab("guides"); C:Cards()
    eq(C.guidePage, 2, "kept across tabs")
    C:Hide(); C:Show(); C:SetTab("guides"); C:Cards()
    eq(C.guidePage, 3, "opened again: the chapter's page")
    C.Active = active
    C.CurrentGuideResults = results
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
