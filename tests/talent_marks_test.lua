-- Marks on the game's talent window (TalentMarks.lua): a gold ring on the
-- next talent, numbers on the following ones, a "next:" line and a Spec
-- button that cycles the builds.
-- Run from the repo root: lua5.1 tests/talent_marks_test.lua
local H = dofile("tests/harness.lua")({ "Talents.lua", "TalentOrder.lua", "TalentMarks.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local UI = dofile("tests/uistub.lua")
UI.install()
local TT = dofile("tests/talent_fixture.lua")
local TM = Engine.TalentMarks
print("Talent window marks tests")

H.player.class = "MAGE"
AetherGuideCharDB = AetherGuideCharDB or {}
TT.installClient()

function hooksecurefunc(a, b)
    local old = _G[a]
    _G[a] = function(...) local r = { old(...) }; b(...); return unpack(r) end
end

-- Blizzard_TalentUI, loaded after the engine (it loads on demand).
local selected = 1
local function loadTalentUI()
    PlayerTalentFrame = UI.newRegion("Frame")
    PlayerTalentFrame.GetName = function() return "PlayerTalentFrame" end
    MAX_NUM_TALENTS = 20
    for i = 1, MAX_NUM_TALENTS do
        local b = CreateFrame("Button", "PlayerTalentFrameTalent" .. i, PlayerTalentFrame)
        b.id = i
        b.GetID = function(self) return self.id end
        b.GetFrameLevel = function() return 3 end
    end
    function PanelTemplates_GetSelectedTab() return selected end
    -- The window shows the selected tree's talents on buttons 1..n.
    function PlayerTalentFrame_Update()
        local n = GetNumTalents(selected)
        for i = 1, MAX_NUM_TALENTS do
            local b = _G["PlayerTalentFrameTalent" .. i]
            if i <= n then b:Show() else b:Hide() end
        end
    end
end

local function update() PlayerTalentFrame_Update() end
local function marksOn(i)
    local b = _G["PlayerTalentFrameTalent" .. i]
    return TM:MarkOf(b)
end

Engine:RegisterGuide(TT.classGuide())

test("talent UI loading after the engine still gets hooked", function()
    eq(TM.hooked, false, "nothing to hook yet")
    loadTalentUI()
    H.fire("ADDON_LOADED", "Blizzard_TalentUI")
    eq(TM.hooked, true, "hooked")
    update()
    eq(marksOn(2), "ring", "Improved Frostbolt ringed after the window's update")
end)

test("the next pick's button gets the ring, the following ones numbers", function()
    TT.ranks["Frost: Improved Frostbolt"] = 4
    update()
    eq(marksOn(2), "ring", "Improved Frostbolt: the next pick")
    eq(marksOn(3), "2", "Elemental Precision is second")
    eq(marksOn(1), nil, "Frost Warding not soon")
    assert(TM.header.next:GetText():find("Improved Frostbolt (rank 5/5)", 1, true), TM.header.next:GetText())
    TT.ranks["Frost: Improved Frostbolt"] = 5
    TT.ranks["Frost: Elemental Precision"] = 3
    update()
    eq(marksOn(2), nil, "done: no mark")
    eq(marksOn(4), "ring", "Ice Shards next")
    eq(TM.header.shown, true, "header shown")
    TT.reset()
end)

test("switching trees shows only that tree's marks", function()
    update()
    eq(marksOn(2), "ring", "frost tree")
    selected = 2
    update()
    for i = 1, 20 do eq(marksOn(i), nil, "no frost marks on the fire tree: " .. i) end
    assert(TM.header.next:GetText():find("Improved Frostbolt", 1, true), "the line still names the next talent")
    selected = 1
    update()
end)

test("Spec button cycles the build and the marks follow", function()
    local btn = TM.header.spec
    assert(btn.label:GetText():find("Frost", 1, true), btn.label:GetText())
    btn.scripts.OnClick(btn)
    eq(Engine.TalentOrder:Spec().id, "fire", "now fire")
    assert(btn.label:GetText():find("Fire", 1, true), btn.label:GetText())
    eq(marksOn(2), nil, "nothing on the frost tree's first picks")
    selected = 2
    TT.ranks["Fire: Improved Fireball"] = 4
    update()
    eq(marksOn(1), "ring", "Improved Fireball")
    eq(marksOn(3), "2", "Ignite after it (Gone skipped)")
    TT.reset()
    btn.scripts.OnClick(btn)
    eq(Engine.TalentOrder:Spec().id, "frost", "round to frost")
    selected = 1
    update()
    eq(marksOn(2), "ring", "frost again")
end)

test("setting off: no marks", function()
    Engine:SetSetting("talentMarks", false)
    update()
    for i = 1, 20 do eq(marksOn(i), nil, "no mark " .. i) end
    eq(TM.header.shown, false, "no header")
    Engine:SetSetting("talentMarks", true)
    update()
    eq(marksOn(2), "ring", "back")
end)

test("no class guide: the window looks as before", function()
    H.player.class = "WARLOCK"
    update()
    for i = 1, 20 do eq(marksOn(i), nil, "no mark " .. i) end
    eq(TM.header.shown, false, "no header")
    H.player.class = "MAGE"
    update()
    eq(marksOn(2), "ring", "back")
end)

test("window opened before the class guide's pack loaded: marks on the next update", function()
    H.player.class = "PRIEST"
    update()
    eq(marksOn(2), nil, "no guide yet")
    local g = TT.classGuide("pack_dc_class_priest_alliance")
    g.class = "PRIEST"
    Engine:RegisterGuide(g)
    update()
    eq(marksOn(2), "ring", "marked once the guide is there")
    H.player.class = "MAGE"
end)

H.done()
