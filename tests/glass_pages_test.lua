-- 10-103: the dashboard's tool pages, as Modern Glass reaches them. Every
-- test starts from the Glass window (Tools, Guides, Quests, Gold,
-- Professions), presses the buttons Glass drew (found by their words on
-- screen, as a player would) and types into the window's one text box, then
-- checks what the page's own module did. Covers the guide browser, the route
-- editor, Studio (rules, test players, publication check, compare), Guide
-- Factory, the recipe tree and crafting projects, the trading desk, step
-- notes, the text window (import, export) and the window check. These took
-- the place of the detailed Concept A window tests removed with DEV14.
-- Run from the repo root: lua5.1 tests/glass_pages_test.lua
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
print("AetherGuide: the Modern Glass tool pages")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()

local C, L = E.ConceptA, E.L
local guide = { id = "gp_test", title = "Glass pages test", faction = "Alliance", category = "Complete Campaign (12-60)", minLevel = 1, maxLevel = 60, steps = {
    { action = "ACCEPT", questId = 9101, zoneMapId = 1429, x = 20, y = 30, note = "Start" },
    { action = "COMPLETE", questId = 9101, zoneMapId = 1429, x = 60, y = 70, note = "Do it" },
    { action = "TURNIN", questId = 9101, zoneMapId = 1436, x = 40, y = 40, note = "Finish" },
    { action = "ACCEPT", questId = 9102, zoneMapId = 1429, x = 50, y = 50, note = "Back again" },
} }
E:RegisterGuide(guide)
E:SelectGuide("gp_test", 1)

---------------------------------------------------------------------------
-- Driving the window as a player: what's on screen, pressing it, typing.
---------------------------------------------------------------------------
-- The shown buttons of the Glass window, in the order they were made.
local function Buttons(root, out)
    out = out or {}
    for _, c in ipairs(root and root.children or {}) do
        -- (A Glass button's .kind is its look, so it's known by its click and words.)
        if UI.shown(c) and c.scripts and c.scripts.OnClick and type(c.label) == "table" and type(c.label.text) == "string" then
            out[#out + 1] = c
        end
        Buttons(c, out)
    end
    return out
end
local function Labels()
    local out = {}
    for _, b in ipairs(Buttons(C.frame)) do out[#out + 1] = b.label.text end
    return table.concat(out, " | ")
end
-- The button with these words (exact, or containing them with partial).
local function Find(label, partial, nth)
    local n = 0
    for _, b in ipairs(Buttons(C.frame)) do
        local t = b.label.text
        if t == label or (partial and t:find(label, 1, true)) then
            n = n + 1
            if n == (nth or 1) then return b end
        end
    end
end
local function Press(label, partial, nth)
    local b = Find(label, partial, nth)
    if not b then error(("no button %q on screen (%s): %s"):format(label, tostring(C.embedded or C.tab), Labels()), 2) end
    assert(b.run ~= nil, label .. " can be pressed")
    b.scripts.OnClick(b, "LeftButton")
    UI.runTimers(1)
    return b
end
local function OnScreen(label, partial) return Find(label, partial) ~= nil end
-- Type into the window's box and press its button (the page's own words).
local function Submit(text, button)
    local box = C.frame.input
    assert(UI.shown(box), "the text box shows on " .. tostring(C.embedded))
    local result
    local submit, add = C.SubmitInput, C.AddMarketItem
    C.SubmitInput = function(...) result = submit(...); return result end
    C.AddMarketItem = function(...) result = add(...); return result end
    box:SetText(text)
    local ok, err = pcall(Press, button)
    C.SubmitInput, C.AddMarketItem = submit, add
    if not ok then error(err, 2) end
    return result
end
-- What the open page says: every card's title and line, and its row labels.
local function Said()
    local out = {}
    local cards = C.embedded and C:EmbeddedCards() or C:Cards()
    for _, c in ipairs(cards) do
        out[#out + 1] = tostring(c.title)
        for _, l in ipairs(c.lines or {}) do out[#out + 1] = type(l) == "table" and tostring(l.label) or tostring(l) end
    end
    return table.concat(out, "\n")
end
local function Says(text) return Said():find(text, 1, true) ~= nil end
-- Glass drew this page (its record of the last draw).
local function Drawn(page)
    local layout = C.glassLayout
    assert(layout, "Glass drew something")
    eq(layout.embedded, page, "Glass drew the page")
    return layout
end
local function Tools()
    C:Hide()
    assert(C:Show(), "the Glass window opens")
    Press(L["Tools"])
    eq(C.tab, "tools", "Tools")
end

test("loads and logs in without an error; Modern Glass is the dashboard", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    eq(C.Enabled(), true, "Modern Glass dashboard")
    Tools()
    assert(OnScreen(L["Guide Studio"]) and OnScreen(L["Professions"]) and OnScreen(L["Gold"]), Labels())
end)

---------------------------------------------------------------------------
-- The guide browser (the Guides view)
---------------------------------------------------------------------------
local function GuideIds()
    local out = {}
    for _, r in ipairs(C:CurrentGuideResults()) do out[r.entry.id] = true end
    return out
end

test("guide browser: tabs filter the list, a search narrows it, filters change kind and packs", function()
    for n = 1, 8 do
        E:RegisterGuide({ id = "gp_many" .. n, title = "Many leveling " .. n, faction = "Alliance", category = "Complete Campaign (12-60)",
            minLevel = n, maxLevel = n + 5, steps = { { action = "ACCEPT", questId = 9200 + n } } })
    end
    E:RegisterGuide({ id = "gp_horde", title = "Horde only", faction = "Horde", steps = { { action = "ACCEPT", questId = 1 } } })
    C.guideCatalog = nil
    C:Show()
    Press(L["Guides"])
    eq(C.tab, "guides", "the Guides view")
    eq(C.glassLayout.tab, "guides", "drawn")
    assert(not GuideIds().gp_horde, "another faction's guide isn't listed")
    -- The library's tabs: All guides, then Favorites.
    Press(L["All guides"])
    eq(C:GuideFilters().mode, "all", "All guides")
    eq(C:GuideFilters().kind, "all", "every kind")
    assert(GuideIds().gp_many3, "a guide of yours")
    Press(L["Favorites"])
    eq(C:GuideFilters().mode, "favorites", "Favorites")
    assert(not GuideIds().gp_many3, "not a favorite")
    -- The search box looks for guides here.
    Press(L["All guides"])
    C.frame.search:SetText("Many leveling 7")
    C.frame.search.scripts.OnEnterPressed(C.frame.search)
    eq(C:GuideFilters().query, "Many leveling 7", "the words")
    local ids = GuideIds()
    assert(ids.gp_many7 and not ids.gp_many3, "every word must match")
    C.frame.search:SetText("")
    -- Filters: the funnel by the list's title opens them.
    Press(L["All guides"])
    local funnel
    for _, b in ipairs(Buttons(C.frame)) do if b.tip == L["Filters"] then funnel = b end end
    assert(funnel, "the Filters button")
    funnel.scripts.OnClick(funnel)
    eq(C.embedded, "@guidefilters", "the filters page")
    Drawn("@guidefilters")
    local owned = C:GuideFilters().owned
    Press(L["Show"])
    eq(C:GuideFilters().owned, not owned, "packs you have, or also the others")
    assert(not C:GuideFilter("mode", "nonsense"), "only the known filters")
    C:CloseEmbedded()
end)

test("guide browser: three a page, the arrows turn it and stop at the ends", function()
    C:Show()
    Press(L["Guides"])
    Press(L["All guides"])
    local total = #C:CurrentGuideResults()
    local pages = math.ceil(total / C.GLASS_GUIDE_PAGE_SIZE)
    assert(pages >= 3, "pages: " .. pages)
    eq(C.guidePage, 1, "page one")
    local back = Find("<")
    assert(back and back.run == nil, "no going back from page one")
    Press(">")
    eq(C.guidePage, 2, "next page")
    for _ = 1, pages + 2 do if Find(">") and Find(">").run then Press(">") end end
    eq(C.guidePage, pages, "stops at the last")
    assert(Find(">").run == nil, "the arrow can't be pressed there")
    C:GuidePage(1)
    eq(C.guidePage, pages, "and paging past it stays there")
    Press("<")
    eq(C.guidePage, pages - 1, "and back")
end)

test("guide browser: a row only previews; the one primary button selects, keeping your place", function()
    E:RegisterGuide({ id = "gp_prog", title = "Progress kept", faction = "Alliance", category = "Complete Campaign (12-60)",
        minLevel = 1, maxLevel = 60, steps = {
        { action = "ACCEPT", questId = 9301 }, { action = "ACCEPT", questId = 9302 }, { action = "ACCEPT", questId = 9303 }, { action = "ACCEPT", questId = 9304 } } })
    C.guideCatalog = nil
    AetherGuideCharDB.guideProgress.gp_prog = 3
    E:SelectGuide("gp_test", 1)
    C:Show()
    Press(L["Guides"])
    Press(L["All guides"])
    C.frame.search:SetText("Progress kept")
    C.frame.search.scripts.OnEnterPressed(C.frame.search)
    Press("Progress kept", true)
    eq(C.guidePreview, "gp_prog", "previewed")
    eq(AetherGuideCharDB.activeGuideId, "gp_test", "nothing changed by a preview")
    local primary = 0
    for _, card in ipairs(C.glassLayout.cards) do
        for _, a in ipairs(card.actions) do if a.primary then primary = primary + 1 end end
    end
    eq(primary, 1, "one primary action")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:SelectPreviewGuide("gp_prog"), "not in a fight")
    InCombatLockdown = fighting
    eq(AetherGuideCharDB.activeGuideId, "gp_test", "still nothing changed")
    Press((L["Resume at step %d"]):format(3))
    eq(AetherGuideCharDB.activeGuideId, "gp_prog", "selected")
    eq(AetherGuideCharDB.stepIndex, 3, "where you left off")
    assert(not C:SelectPreviewGuide("gp_prog"), "only from its own preview")
    C.frame.search:SetText("")
    C:GuideSearch("")
    E:SelectGuide("gp_test", 1)
end)

test("guide browser: favorites are the guide menu's own, from the star", function()
    local D = E.Dashboard
    C:Show()
    Press(L["Guides"])
    Press(L["All guides"])
    C:GuidePreview("gp_test")
    C:CloseEmbedded()
    local before = D.IsStarred("gp_test") == true
    local detail = C:Cards()[3]
    assert(detail.favorite and detail.favorite.run, "a star on the preview")
    detail.favorite.run()
    eq(D.IsStarred("gp_test") == true, not before, "toggled in the guide menu's list")
    Press(L["Favorites"])
    eq(GuideIds().gp_test == true, not before, "in Favorites")
    D:ToggleStar("gp_test")
end)

---------------------------------------------------------------------------
-- The route editor page (Tools > Guide Studio > Route editor)
---------------------------------------------------------------------------
local function Field(label, value)
    Press(label, true)
    eq(C.embedded, "@editfield", "the value box for " .. label)
    return Submit(value, L["Apply"])
end

test("route editor: new route, fields checked, undo, delete after asking, save only on the button", function()
    local ed = E.RouteEditor
    ed.work, ed.dirty, ed.originalId = nil, false, nil
    local exported = 0
    local export = E.ExportGuideToString
    E.ExportGuideToString = function(...) exported = exported + 1; return export(...) end
    Tools()
    Press(L["Guide Studio"])
    eq(C.embedded, "@studio", "Studio")
    Press(L["Route editor"])
    eq(C.embedded, "@routeeditor", "the route editor")
    Drawn("@routeeditor")
    assert(OnScreen("Make your own copy of Glass pages test", true), "a pack's route is offered as your copy: " .. Labels())
    Press(L["New route"])
    assert(ed.work and #ed.work.steps == 0 and ed.dirty, "a new empty route")
    assert(not C:BeginEdit("gp_test"), "unsaved work isn't replaced")
    eq(C.editStatus, L["You have unsaved changes. Save them first."], "says why")
    Press(L["Add step"])
    eq(#ed.work.steps, 1, "one step")
    Press("1. ", true)
    eq(C.embedded, "@stepedit", "on the new step")
    -- Escape codes go; quest IDs, coordinates and names are checked.
    assert(Field(L["Note:"], "Collect samples"), "a note")
    eq(ed.work.steps[1].note, "Collect samples", "kept")
    for _, bad in ipairs({ "1e999", "-3", "4.5", "abc" }) do
        assert(not Field(L["Quest ID:"], bad), "quest ID refused: " .. bad)
        C:OpenEmbedded("@stepedit")
    end
    eq(ed.work.steps[1].questId, 0, "unchanged")
    assert(Field(L["Quest ID:"], "42"), "quest ID")
    eq(ed.work.steps[1].questId, 42, "set")
    assert(not Field(L["X (0 to 100):"], "101"), "x past 100 refused")
    C:OpenEmbedded("@stepedit")
    assert(Field(L["X (0 to 100):"], "45.5"), "x")
    eq(ed.work.steps[1].x, 45.5, "set")
    -- The name, on the route's own page.
    C:OpenEmbedded("@routeeditor")
    assert(not Field(L["Name:"], "   "), "an empty name refused")
    C:OpenEmbedded("@routeeditor")
    assert(Field(L["Name:"], "My glass route"), "name")
    eq(ed.work.title, "My glass route", "set")
    -- Undo takes back an add; delete asks first.
    Press(L["Add step"])
    eq(#ed.work.steps, 2, "two steps")
    assert(C:EditOperation("Undo"), "undo the add")
    eq(#ed.work.steps, 1, "back to one")
    Press(L["Add step"])
    Press("2. ", true)
    Press(L["Delete"])
    eq(C.embedded, "@editdelete", "asks first")
    eq(#ed.work.steps, 2, "still two")
    Press(L["Delete"])
    eq(#ed.work.steps, 1, "deleted after asking")
    -- Review: problems block the save; it's checked again at the button.
    ed.work.steps[1].zoneMapId = 0
    C:OpenEmbedded("@editreview")
    Drawn("@editreview")
    assert(not OnScreen(L["Save"]), "no Save while there are problems")
    assert(not C:SaveEdit(), "refused")
    local id = ed.work.id
    ed.work.steps[1].zoneMapId = 1429
    C:OpenEmbedded("@editreview")
    assert(OnScreen(L["Save"]), "Save once it checks out")
    eq(exported, 0, "nothing written before the button")
    assert(not (AetherGuideDB.importedGuides or {})[id], "not saved by the review")
    ed.work.steps[1].zoneMapId = 0
    Press(L["Save"])
    assert(not (AetherGuideDB.importedGuides or {})[id] and ed.dirty, "a problem found at the button stops it")
    ed.work.steps[1].zoneMapId = 1429
    C:OpenEmbedded("@editreview")
    Press(L["Save"])
    assert(exported >= 1, "through the editor's own writer")
    eq(type(AetherGuideDB.importedGuides[id]), "string", "saved as route text")
    assert(E:GetGuide(id) and not ed.dirty, "loaded, nothing left unsaved")
    E.ExportGuideToString = export
end)

test("route editor: your own route edits in place, a pack's becomes a copy, a protected one can't", function()
    local ed = E.RouteEditor
    local mine = ed.work.id
    E:SelectGuide(mine, 1)
    Tools()
    Press(L["Guide Studio"])
    Press(L["Route editor"])
    Press("Edit My glass route", true)
    eq(ed.originalId, mine, "the same route")
    ed.dirty = false
    E:SelectGuide("gp_test", 1)
    C:OpenEmbedded("@routeeditor")
    Press("Make your own copy of Glass pages test", true)
    assert(ed.work.id ~= "gp_test" and ed.copyOf == "gp_test", "becomes your copy")
    ed.dirty = false
    E:RegisterGuide({ id = "gp_paid", title = "Paid route", faction = "Alliance", protected = true, steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 1, y = 1 } } })
    E:SelectGuide("gp_paid", 1)
    C:OpenEmbedded("@routeeditor")
    assert(Says("protected"), "says it's protected")
    assert(not OnScreen("Paid route", true), "no way to edit it")
    assert(not C:BeginEdit("gp_paid"), "refused by the editor's own rule")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:EditOperation("Add"), "not in a fight")
    InCombatLockdown = fighting
    E:SelectGuide("gp_test", 1)
    ed.work, ed.dirty, ed.originalId, ed.copyOf = nil, false, nil, nil
    C:CloseEmbedded()
end)

---------------------------------------------------------------------------
-- Studio: rules, test players, the publication check, compare
---------------------------------------------------------------------------
test("Studio: a rule added in the studio's grammar, turned off and on by its row", function()
    local SC = E.StudioChecks
    Tools()
    Press(L["Guide Studio"])
    Press(L["Guide rules"])
    eq(C.embedded, "@rules", "the rules")
    Press(L["Add a rule"])
    eq(C.embedded, "@ruleadd", "the box")
    local before = #SC.Rules()
    assert(not Submit("nonsense 3", L["Add a rule"]), "a rule the studio doesn't know")
    assert(C.pageStatus and C.pageStatus:find("Rules:", 1, true), "its own help: " .. tostring(C.pageStatus))
    eq(#SC.Rules(), before, "nothing added")
    assert(Submit("vendor 8", L["Add a rule"]), "added")
    eq(#SC.Rules(), before + 1, "in the studio's rules")
    C:OpenEmbedded("@rules")
    local n = #SC.Rules()
    Press(SC.RuleText(SC.Rules()[n]))
    eq(SC.Rules()[n].off, true, "turned off")
    Press(SC.RuleText(SC.Rules()[n]))
    eq(SC.Rules()[n].off, nil, "and on")
    table.remove(SC.Rules(), n)
end)

test("Studio: test players added, looked at and deleted only after asking", function()
    local SP = E.StudioPro
    local list = SP.Scenarios()
    for n = #list, 1, -1 do list[n] = nil end
    Tools()
    Press(L["Guide Studio"])
    Press(L["Test players"])
    Press(L["Add a test player"])
    eq(C.embedded, "@scenarioadd", "the box")
    assert(not Submit("no colon here", L["Add"]), "the studio's grammar")
    assert(not Submit("Bad: level 99", L["Add"]), "its own limits")
    eq(#SP.Scenarios(), 0, "nothing added")
    assert(Submit("Troll mage: horde, troll, mage, level 12, done 123", L["Add"]), "added")
    eq(SP.Scenarios()[1].level, 12, "as the studio read it")
    C:OpenEmbedded("@scenarios")
    Press("Troll mage:", true)
    eq(C.embedded, "@scenario", "look at it")
    Press(L["Delete this test player"])
    eq(C.embedded, "@scenariodelete", "asks first")
    eq(#SP.Scenarios(), 1, "still there")
    Press(L["Delete"])
    eq(#SP.Scenarios(), 0, "deleted")
end)

test("Studio: the publication check is read only and says what stops sharing", function()
    local SP, GEN = E.StudioPro, E.GuideGen
    GEN.RegisterKind("gptest2", function() local g = E:CopyRouteData(guide); g.id = "gp_gen_check"; g.generated = { reviewed = false }; return g end, "/ag studio gen gptest2: test")
    C.generatedPreview = nil
    C.genKind = "gptest2"
    C:Show()
    C:OpenEmbedded("@generate")
    assert(Submit("", L["Make the draft"]), "a draft to check")
    local pubs = #SP.Published()
    local published = 0
    local publish = SP.Publish
    SP.Publish = function(...) published = published + 1; return publish(...) end
    Tools()
    Press(L["Guide Studio"])
    Press(L["Publication check"])
    eq(C.embedded, "@publishcheck", "the check")
    Drawn("@publishcheck")
    assert(Says("Stops sharing:"), "what stops sharing")
    assert(Says("not reviewed yet"), "an unreviewed draft can't be shared")
    eq(published, 0, "nothing published")
    eq(#SP.Published(), pubs, "nothing recorded")
    SP.Publish = publish
    C.generatedPreview = nil
end)

test("Studio: compare two guides through the studio's own comparison, read only, within its caps", function()
    local SP = E.StudioPro
    E:RegisterGuide({ id = "gp_cmp_b", title = "Compare B", faction = "Alliance", steps = {
        { action = "ACCEPT", questId = 9101, zoneMapId = 1429, x = 20, y = 30, note = "Start" },
        { action = "TURNIN", questId = 9101, zoneMapId = 1436, x = 40, y = 40, note = "Finish elsewhere" },
    } })
    local before = E:ExportGuideToString(E:GetGuide("gp_test"))
    local diffs = 0
    local diff = SP.DiffColumns
    SP.DiffColumns = function(...) diffs = diffs + 1; return diff(...) end
    Tools()
    Press(L["Guide Studio"])
    Press(L["Compare two guides"])
    eq(C.embedded, "@compare", "the box")
    assert(not Submit("gp_test", L["Compare"]), "two ids needed")
    assert(not Submit("gp_test gp_test", L["Compare"]), "two different ones")
    assert(not Submit("gp_test nonsense", L["Compare"]), "both loaded")
    eq(C.pageStatus, L["That route isn't loaded."], "says so")
    eq(diffs, 0, "nothing compared yet")
    assert(Submit("gp_test gp_cmp_b", L["Compare"]), "compared")
    eq(diffs, 1, "through the studio's comparison")
    eq(C.embedded, "@comparedone", "the result")
    Drawn("@comparedone")
    assert(Says("Finish elsewhere"), "the difference shows")
    eq(E:ExportGuideToString(E:GetGuide("gp_test")), before, "neither route changed")
    local big = { id = "gp_cmp_big", title = "Big", faction = "Alliance", steps = {} }
    for n = 1, 3999 do big.steps[n] = { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 } end
    E:RegisterGuide(big)
    C:OpenEmbedded("@compare")
    assert(not Submit("gp_test gp_cmp_big", L["Compare"]), "more than 4,000 steps together")
    SP.DiffColumns = function() local l, r = {}, {}; for n = 1, 900 do l[n] = "left " .. n; r[n] = "right " .. n end; return { l, r } end
    C:OpenEmbedded("@compare")
    assert(Submit("gp_test gp_cmp_b", L["Compare"]))
    eq(#C.compareResult[1], C.MAX_COMPARE_PAIRS, "400 pairs kept")
    local cut = false
    for _, r in ipairs(C.embedRows) do if tostring(r.text):find("Only the first 400 lines", 1, true) then cut = true end end
    assert(cut, "and it says so")
    SP.DiffColumns = diff
    C:Hide()
    eq(C.compareResult, nil, "not kept once the window closes")
end)

---------------------------------------------------------------------------
-- Guide Factory
---------------------------------------------------------------------------
test("Guide Factory: the generator's kinds, a preview in memory, saved only as an unreviewed draft, or thrown away", function()
    local GEN, SP = E.GuideGen, E.StudioPro
    local made = 0
    GEN.RegisterKind("gptest", function(arg)
        made = made + 1
        if arg == "none" then return nil, "Nothing for that." end
        local g = E:CopyRouteData(guide)
        g.id, g.title = "gp_gen_" .. made, "Generated " .. arg
        g.generated = { kind = "gptest", reviewed = false }
        return g
    end, "/ag studio gen gptest <word>: a test draft")
    local drafts = #GEN.Drafts()
    local published = 0
    local publish = SP.Publish
    SP.Publish = function(...) published = published + 1; return publish(...) end
    local active = AetherGuideCharDB.activeGuideId
    C.generatedPreview = nil
    Tools()
    Press(L["Guide Studio"])
    Press(L["Guide Factory"])
    eq(C.embedded, "@factory", "the factory")
    Drawn("@factory")
    Press("/ag studio gen gptest <word>", true)
    eq(C.embedded, "@generate", "asks for its arguments")
    assert(not Submit("bad|text", L["Make the draft"]), "escape codes refused")
    assert(not Submit("none", L["Make the draft"]), "nothing made")
    eq(C.pageStatus, "Nothing for that.", "says why, in the generator's words")
    assert(Submit("alpha", L["Make the draft"]), "made")
    eq(C.embedded, "@generated", "the preview")
    local g = C.generatedPreview
    assert(g and g.title == "Generated alpha", "in memory")
    assert(not E:GetGuide(g.id), "not loaded as a guide")
    eq(#GEN.Drafts(), drafts, "not kept yet")
    C:OpenEmbedded("@generate")
    assert(not Submit("beta", L["Make the draft"]), "one preview at a time")
    C:OpenEmbedded("@generated")
    Press(L["Throw it away"])
    assert(not C.generatedPreview and C.embedded == "@factory", "thrown away")
    eq(#GEN.Drafts(), drafts, "nothing kept")
    Press("/ag studio gen gptest <word>", true)
    assert(Submit("gamma", L["Make the draft"]))
    local kept = C.generatedPreview
    Press(L["Save as an unreviewed draft"])
    eq(#GEN.Drafts(), drafts + 1, "kept in the generator's drafts")
    local rec = GEN.Drafts()[1]
    assert(rec.title == "Generated gamma" and rec.reviewed == false, "unreviewed")
    assert(not E:GetGuide(kept.id), "still not loaded")
    eq(AetherGuideCharDB.activeGuideId, active, "not followed")
    eq(published, 0, "never published")
    SP.Publish = publish
end)

---------------------------------------------------------------------------
-- Professions: the recipe tree and crafting projects
---------------------------------------------------------------------------
test("recipe tree: item and count checked, parts fold, unknown prices said plainly", function()
    local WS = E.Workshop
    local tree = WS.Tree
    local function Fake(id, count)
        return { id = id, count = count, need = count, have = 0, mode = "make", times = count, made = 1, depth = 0, path = tostring(id),
            children = {
                { id = 2, need = 2 * count, have = 0, mode = "buy", short = 2 * count, depth = 1, path = id .. "/2" },
                { id = 3, need = count, have = 0, mode = "buy", short = count, buyEach = 150, depth = 1, path = id .. "/3" },
            } }
    end
    WS.Tree = function(id, count) if id == 9 then return nil end; return Fake(id, count) end
    Tools()
    Press(L["Professions"])
    eq(C.tab, "professions", "Professions")
    Press(L["Planner"])
    Press(L["Recipe tree"])
    eq(C.embedded, "@crafttree", "the recipe tree")
    for _, bad in ipairs({ "0 5", "abc", "2589 101", "2589 0", "2589 5 5", "-1 2" }) do
        assert(not Submit(bad, L["Show"]), "refused: " .. bad)
    end
    assert(not Submit("9 1", L["Show"]), "no recipe")
    eq(C.pageStatus, L["The add-on knows no recipe for that."], "says so")
    assert(Submit("1 2", L["Show"]), "a tree")
    Drawn("@crafttree")
    local rows = #C.embedRows
    Press("[-]", true)
    eq(#C.embedRows, rows - 2, "its parts folded away")
    Press("[+]", true)
    eq(#C.embedRows, rows, "and back")
    Press(L["What to make and buy"])
    eq(C.embedded, "@craftsummary", "the summary")
    assert(Says("no price seen"), "a missing price is said")
    assert(Says("Prices not seen: 1"), "and counted")
    WS.Tree = tree
    C:CloseEmbedded()
end)

test("crafting projects: new, add, current, take off after asking, within the module's limits", function()
    local CPJ = E.CraftProjects
    AetherGuideCharDB.craftProjects = nil
    Tools()
    Press(L["Professions"])
    Press(L["Crafting projects"])
    eq(C.embedded, "@projects", "the projects")
    Press(L["New project"])
    eq(C.embedded, "@projectnew", "a name")
    assert(not Submit("", L["Make it"]), "a name is needed")
    assert(Submit("Bags", L["Make it"]), "made")
    local store = CPJ.Store()
    eq(#store.list, 1, "in the projects")
    eq(C.embedded, "@project", "its page")
    Press(L["Add something to make"])
    for _, bad in ipairs({ "abc", "4245 0", "4245 1001", "0 2" }) do assert(not Submit(bad, L["Add"]), "refused: " .. bad) end
    assert(Submit("4245 2", L["Add"]), "added")
    eq(store.list[1].items[1].count, 2, "two")
    local first = store.list[1]
    CPJ.New(store, "Second", 0)
    eq(store.current, 2, "the new one is current")
    C.selectedProject = first
    C:OpenEmbedded("@project")
    Press(L["Make it the current project"])
    eq(store.current, 1, "current again")
    C:OpenEmbedded("@project")
    Press(" × 2", true)
    eq(C.embedded, "@projectdrop", "asks first")
    eq(#first.items, 1, "still there")
    Press(L["Take it off"])
    eq(#first.items, 0, "taken off")
    for n = 3, CPJ.MAX do CPJ.New(store, "P" .. n, 0) end
    C:OpenEmbedded("@projectnew")
    assert(not Submit("Too many", L["Make it"]), "the module's own limit")
    eq(#store.list, CPJ.MAX, "no more")
    AetherGuideCharDB.craftProjects = nil
    C:CloseEmbedded()
end)

---------------------------------------------------------------------------
-- The trading desk (Gold > Trading desk)
---------------------------------------------------------------------------
test("trading desk: item ids checked, added and taken off by hand, no made-up prices", function()
    for _, bad in ipairs({ "abc", "0", "-5", "1.5", "99999999999", "", "12 34" }) do eq(C.ItemId(bad), nil, "refused: " .. bad) end
    eq(C.ItemId(" 2589 "), 2589, "a whole number")
    local TD = E.TradingDesk
    AetherGuideDB.tradeDesk = nil
    Tools()
    Press(L["Gold"])
    Press(L["Trading desk"])
    eq(C.embedded, "@market", "the desk")
    Drawn("@market")
    assert(Says("Nothing on your watchlist"), "empty says so")
    for _, bad in ipairs({ "abc", "1.5", "-5", "0" }) do assert(not Submit(bad, L["Add to watchlist"]), "refused: " .. bad) end
    eq(next(TD.Store().watch or {}), nil, "nothing added")
    eq(C.frame.status.text, L["Type an item id: a whole number."], "says why")
    assert(Submit("2589", L["Add to watchlist"]), "added")
    assert(TD.Store().watch[2589], "on the watchlist")
    eq(C.frame.input.text, "", "box cleared")
    assert(Says("no recent price"), "no price seen, none shown")
    assert(not Submit("2589", L["Add to watchlist"]), "not twice")
    Press("no recent price", true)
    eq(C.embedded, "@marketitem", "its page")
    assert(not UI.shown(C.frame.input), "the box only on the desk")
    assert(TD.Store().watch[2589], "still there until you ask")
    Press(L["Take off watchlist"])
    assert(not TD.Store().watch[2589], "taken off")
    eq(C.embedded, "@market", "back on the desk")
    AetherGuideDB.tradeDesk = nil
    C:CloseEmbedded()
end)

---------------------------------------------------------------------------
-- Step notes (Quests > Report this step / How was this step?)
---------------------------------------------------------------------------
test("step report and feedback: saved here only if the step is the same; nothing sent", function()
    local sent = 0
    local send = C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage = function() sent = sent + 1; return true end
    AetherGuideDB.reports, AetherGuideDB.stepFeedback = nil, nil
    E:SelectGuide("gp_test", 1)
    Tools()
    Press(L["Quests"])
    eq(C.tab, "quests", "Quests")
    Press(L["Report this step"])
    eq(C.embedded, "@reportnote", "the reasons")
    Press(L["Wrong place"])
    eq(C.embedded, "@notewrite", "the note")
    assert(Submit("the marker is off", L["Save"]), "saved")
    eq(#AetherGuideDB.reports, 1, "one report")
    eq(AetherGuideDB.reports[1].reason, "place", "its reason")
    eq(AetherGuideDB.reports[1].note, "the marker is off", "its note")
    C:SetTab("quests")
    Press(L["How was this step?"])
    Press(L["Great"])
    E:SelectGuide("gp_test", 2) -- the step moved on meanwhile
    assert(not Submit("nice", L["Save"]), "stale: refused")
    eq(C.pageStatus, L["That step changed. Pick it again."], "says so")
    assert(not AetherGuideDB.stepFeedback or #AetherGuideDB.stepFeedback == 0, "nothing saved")
    C:SetTab("quests")
    Press(L["How was this step?"])
    Press(L["Great"])
    assert(Submit("", L["Save"]), "a note is optional")
    eq(#AetherGuideDB.stepFeedback, 1, "rated")
    eq(sent, 0, "nothing sent")
    C_ChatInfo.SendAddonMessage = send
    E:SelectGuide("gp_test", 1)
end)

---------------------------------------------------------------------------
-- The text window: import (check, then load), export, protected refused
---------------------------------------------------------------------------
test("import: /ag import checks the text first; only the second click loads and keeps it", function()
    local text = assert(E:ExportGuideToString({ id = "gp_imp_1", title = "Import one", faction = "Alliance",
        steps = { { action = "ACCEPT", questId = 9401, zoneMapId = 1429, x = 10, y = 10, note = "In" } } }))
    C:Show()
    SlashCmdList.AETHERGUIDE("import")
    local d = C.exchange
    assert(d and d.shown and C.exchangeMode == "import", "the text window, not the import dialog")
    d.box:SetText(text)
    C:ExchangeAction()
    assert(not E:GetGuide("gp_imp_1"), "checked only: nothing loaded")
    assert(not (AetherGuideDB.importedGuides or {}).gp_imp_1, "nothing kept")
    d.box:SetText(text .. "\n")
    C:ExchangeAction()
    assert(not E:GetGuide("gp_imp_1"), "changed text is checked again first")
    C:ExchangeAction()
    assert(E:GetGuide("gp_imp_1"), "loaded on the second click")
    eq(type(AetherGuideDB.importedGuides.gp_imp_1), "string", "and kept")
    C:CloseExchange()
end)

test("export: /ag export writes the active guide as AG2 or Lua; a protected route is refused", function()
    E:SelectGuide("gp_test", 1)
    SlashCmdList.AETHERGUIDE("export")
    local d = C.exchange
    assert(d.shown and C.exchangeMode == "export", "the text window")
    assert(d.box.text:find("gp_test", 1, true) or d.box.text:find("Glass pages test", 1, true), "the guide's text")
    local ag2 = d.box.text
    C:ExchangeSecondary()
    assert(d.box.text ~= ag2 and d.box.text:find("{", 1, true), "as a Lua table")
    C:CloseExchange()
    E:RegisterGuide({ id = "gp_locked", title = "Locked route", faction = "Alliance", protected = true,
        steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 1, y = 1 } } })
    E:SelectGuide("gp_locked", 1)
    SlashCmdList.AETHERGUIDE("export")
    assert(not (d.shown and (d.box.text or ""):find("Locked route", 1, true)), "a protected route isn't written out")
    C:CloseExchange()
    if _G.AetherGuideExportDialog then _G.AetherGuideExportDialog:Hide() end
    E:SelectGuide("gp_test", 1)
end)

---------------------------------------------------------------------------
-- The window check (Settings > Window check)
---------------------------------------------------------------------------
test("window check: AetherGuide's own windows, not opened, own look or Glass look; another add-on's left alone", function()
    local other = CreateFrame("Frame", "SomeOtherAddonGlassWindow", UIParent, "BackdropTemplate")
    E.ApplyLiveGlassTheme()
    Tools()
    Press(L["Settings"])
    eq(C.tab, "settings", "Settings")
    Press(L["Tracker layout"])
    Press(L["Window check"])
    eq(C.embedded, "@windowaudit", "the check")
    Drawn("@windowaudit")
    assert(Says("AetherGuideImportDialog: Concept A look"), "a dialog of ours in the look: " .. Said())
    assert(not Says("SomeOtherAddonGlassWindow"), "another add-on's window isn't listed")
    assert(not other.conceptAOrnament and not C.specialistWindows[other], "or touched")
    for _, name in ipairs({ "StaticPopup1", "WorldMapFrame", "GameTooltip" }) do
        if _G[name] then assert(not C.specialistWindows[_G[name]], name .. " untouched") end
    end
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
