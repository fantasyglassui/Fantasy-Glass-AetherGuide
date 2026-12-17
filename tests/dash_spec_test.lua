-- Your build (4.5): the dashboard's For you card (your spec and its next
-- talent, or your class's specs to pick in one click, or a note that the
-- pack adds the builds), the spec picker (SpecPicker.lua) behind Change,
-- /ag spec, the Settings view's Your spec row and the class guide's first
-- step, and asking before switching away from a build you've followed.
-- Run from the repo root: lua5.1 tests/dash_spec_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
local TT = dofile("tests/talent_fixture.lua")

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: your build on the dashboard and the spec picker")

local level = 22
function UnitLevel() return level end
function UnitClass() return "Mage", "MAGE" end
function UnitRace() return "Human", "Human" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Ilsa" end end
TT.installClient()

-- No class guide yet: the pack isn't installed (loading it does nothing).
Engine.AdaptiveCatalog = {}
function Engine:LoadAdaptivePack() return false end

AetherGuideDB = nil
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice

local D, SP, TO = Engine.Dashboard, Engine.SpecPicker, Engine.TalentOrder
local function P() return D.Parts() end
local function Click(b) assert(b, "button"); b.scripts.OnClick(b) end
local function Card() return P().home.build end
local said = {}
local realPrint = print
local function capture(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; fn(); print = realPrint; return said end

test("loads without an error, and the picker is in the TOC", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(SP, "Engine.SpecPicker")
    local listed = false
    for _, f in ipairs(UI.tocFiles()) do if f == "SpecPicker.lua" then listed = true end end
    assert(listed, "SpecPicker.lua in the TOC")
    assert(Engine.slashCommands.spec, "/ag spec")
end)

test("without the pack the card says the pack adds the builds, and nothing else", function()
    level = 22
    D:Show()
    local card = Card()
    eq(card:IsShown(), true, "shown")
    eq(D.buildCard.state, "pack", "state")
    assert(card.note:GetText():find("Dungeons and classes pack", 1, true), card.note:GetText())
    eq(card.note:IsShown(), true, "note")
    eq(card.links.change:IsShown(), false, "no Change")
    eq(card.specs[1]:IsShown(), false, "no spec buttons")
    -- Dashboard 2.0: what you're doing comes first, the card under it.
    eq(P().current.box.points[1][5], -14, "box at the top")
    assert(card.points[1][5] < -14, "card under the box")
    D:Hide()
end)

test("below level 8 with no spec there's no card", function()
    level = 5
    D:Show()
    eq(Card():IsShown(), false, "hidden")
    eq(P().current.box.points[1][5], -14, "box at the top")
    D:Hide()
    level = 22
end)

-- The pack: three builds with a line and a role each.
local guide = TT.classGuide()
guide.talentBuilds[1].desc, guide.talentBuilds[1].role = "Slows and freezes keep enemies away.", "damage"
guide.talentBuilds[2].desc, guide.talentBuilds[2].role = "The most damage.", "damage"
guide.talentBuilds[3] = { id = "arcane", name = "Arcane", default = false, desc = "More mana.", role = "tank/damage",
    picks = { "Arcane: Arcane Focus", "Arcane: Arcane Focus" } }
Engine:RegisterGuide(guide)

test("no spec yet: the specs as big buttons, with their line and role", function()
    AetherGuideCharDB.talentSpec = nil
    D:Show()
    local card = Card()
    eq(D.buildCard.state, "pick", "state")
    eq(card.head:IsShown(), true, "heading")
    eq(card.head:GetText(), "Pick your spec", "heading text")
    for i, name in ipairs({ "Frost", "Fire", "Arcane" }) do
        eq(card.specs[i]:IsShown(), true, name .. " shown")
        eq(card.specs[i].name:GetText(), name, "name " .. i)
    end
    eq(card.specs[1].desc:GetText(), "Slows and freezes keep enemies away.", "line")
    eq(card.specs[1].role:GetText(), "Damage", "role")
    eq(card.specs[3].role:GetText(), "Tank or Damage", "two roles")
    eq(card.links.change:IsShown(), false, "no links yet")
    eq(card:GetHeight() > 90, true, "big buttons")
    D:Hide()
end)

test("one click picks it: saved per character, the card turns into one line", function()
    D:Show()
    local card = Card()
    Click(card.specs[2])
    eq(AetherGuideCharDB.talentSpec, "fire", "saved where TalentOrder keeps it")
    eq(TO:Spec().id, "fire", "talent order follows")
    eq(D.buildCard.state, "chosen", "chosen")
    eq(card.name:GetText(), "Fire", "spec name")
    eq(card.next:GetText(), "next talent: Improved Fireball (rank 1)", "next talent")
    eq(card:GetHeight(), 34, "one line")
    for _, id in ipairs({ "change", "talents" }) do eq(card.links[id]:IsShown(), true, id) end
    eq(card.specs[1]:IsShown(), false, "buttons gone")
    D:Hide()
end)

test("Rotation and Macros show when the pack has cards for the class", function()
    D:Show()
    eq(Card().links.rotation:IsShown(), false, "no cards: no Rotation")
    eq(Card().links.macros:IsShown(), false, "no cards: no Macros")
    Engine:RegisterPackData("classCards", { MAGE = { spells = {}, rotations = {
        { spec = "fire", specName = "Fire", lo = 20, hi = 29, lines = { "Fireball, then Fire Blast." }, spells = {} } },
        macros = { { name = "Poly", body = "/cast Polymorph", what = "Sheep your target.", spells = {} } } } })
    D:Refresh()
    eq(Card().links.rotation:IsShown(), true, "Rotation")
    eq(Card().links.macros:IsShown(), true, "Macros")
    local tip = D.RotationTip()
    eq(type(tip), "table", "the card in the tooltip")
    eq(tip[2].text, "- Fireball, then Fire Blast.", "its line")
    Click(Card().links.macros)
    eq(AetherGuideMacros:IsShown(), true, "macros window")
    AetherGuideMacros:Hide()
    D:Hide()
end)

test("Change opens the picker: the specs with their line and role, yours marked", function()
    D:Show()
    Click(Card().links.change)
    eq(SP:IsShown(), true, "picker open")
    local f = AetherGuideSpecPicker
    eq(f.title:GetText(), "Pick your spec", "title")
    local rows = f.rows
    eq(rows[1].name:GetText(), "Frost", "first")
    eq(rows[1].desc:GetText(), "Slows and freezes keep enemies away.", "line")
    eq(rows[1].role:GetText(), "Damage", "role")
    eq(rows[2].tag:GetText(), "Yours", "fire is yours")
    eq(rows[1].tag:GetText(), "", "frost isn't")
    eq(f.ask:IsShown(), false, "nothing to ask")
end)

test("switching specs with no points spent is one click, and the next talent follows", function()
    TT.reset()
    Click(AetherGuideSpecPicker.rows[1])
    eq(AetherGuideCharDB.talentSpec, "frost", "frost now")
    eq(SP:IsShown(), false, "picker closes")
    eq(Card().name:GetText(), "Frost", "card follows")
    eq(Card().next:GetText(), "next talent: Improved Frostbolt (rank 1)", "next talent follows")
    D:Hide()
end)

test("points spent the old build's way: it asks first, and Cancel keeps it", function()
    TT.ranks["Frost: Improved Frostbolt"] = 3
    eq(TO:Followed(TO:Spec()), 3, "three points followed")
    SP:Open()
    eq(SP:Choose("fire"), "confirm", "asks")
    eq(AetherGuideCharDB.talentSpec, "frost", "not switched yet")
    local f = AetherGuideSpecPicker
    eq(f.ask:IsShown(), true, "the question")
    assert(f.ask:GetText():find("3 points the Frost way", 1, true), f.ask:GetText())
    assert(f.ask:GetText():find("marks the next talent for Fire", 1, true), "says what changes")
    assert(f.ask:GetText():find("can't change them", 1, true), "talents stay")
    Click(f.no)
    eq(f.ask:IsShown(), false, "question gone")
    eq(AetherGuideCharDB.talentSpec, "frost", "kept")
    eq(SP:IsShown(), true, "still open")
end)

test("saying yes switches, and the dashboard's next talent follows", function()
    D:Show()
    Click(AetherGuideSpecPicker.rows[2])
    Click(AetherGuideSpecPicker.yes)
    eq(AetherGuideCharDB.talentSpec, "fire", "fire")
    eq(SP:IsShown(), false, "closed")
    eq(Card().next:GetText(), "next talent: Improved Fireball (rank 1)", "from the new build")
    eq(TT.ranks["Frost: Improved Frostbolt"], 3, "talents untouched")
    D:Hide()
    TT.reset()
end)

test("/ag spec opens the picker; /ag spec <name> still picks by name", function()
    capture(function() Engine.slashCommands.spec.fn("") end)
    eq(SP:IsShown(), true, "picker")
    AetherGuideSpecPicker:Hide()
    capture(function() Engine.slashCommands.spec.fn("arcane") end)
    eq(AetherGuideCharDB.talentSpec, "arcane", "by name")
    assert(said[1]:find("your spec is now Arcane", 1, true), said[1])
end)

test("the Settings view's Your spec row opens the same picker", function()
    D:Show()
    D:SetView("settings")
    local row
    local v = P().settings
    for _ = 1, 10 do -- it's the last row: scroll down to it
        for _, r in ipairs(v.rows) do if r:IsShown() and r.def and r.def.spec then row = r end end
        if row then break end
        v.scripts.OnMouseWheel(v, -1)
    end
    assert(row, "spec row")
    Click(row)
    eq(SP:IsShown(), true, "picker")
    eq(D:IsShown(), true, "dashboard stays open under it")
    AetherGuideSpecPicker:Hide()
    D:Hide()
end)

test("the class guide's first step has a Pick your spec button", function()
    eq(SP.IsSpecStep(guide, guide.steps[1], 1), true, "first step")
    eq(SP.IsSpecStep({ kind = "leveling" }, guide.steps[1], 1), false, "not a class guide")
    Engine:SelectGuide(guide.id, 1)
    SP:UpdateStepButton()
    local b = SP.stepButton
    assert(b, "button")
    eq(b:IsShown(), true, "shown")
    eq(b.label:GetText(), "Spec: Arcane (change)", "names yours")
    Click(b)
    eq(SP:IsShown(), true, "opens the picker")
    AetherGuideSpecPicker:Hide()
    AetherGuideCharDB.talentSpec = nil
    SP:UpdateStepButton()
    eq(b.label:GetText(), "Pick your spec", "none yet")
end)

test("no Lua errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
