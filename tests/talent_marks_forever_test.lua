-- WoW: Forever's own talent window (all trees at once, no names): the marks
-- find its buttons by their icons (TalentMarks.lua TM:Scan) and mark them.
-- Run from the repo root: lua5.1 tests/talent_marks_forever_test.lua
local H = dofile("tests/harness.lua")({ "Talents.lua", "TalentOrder.lua", "TalentMarks.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local UI = dofile("tests/uistub.lua")
UI.install()
local TT = dofile("tests/talent_fixture.lua")
local TM = Engine.TalentMarks
print("Talent marks on the Forever talent window")

H.player.class = "MAGE"
AetherGuideCharDB = AetherGuideCharDB or {}
TT.installClient()
local info = GetTalentInfo
-- Each talent its own icon (a file id, like the game gives).
function GetTalentInfo(tab, i)
    local name, _, tier, column, rank, maxRank = info(tab, i)
    if not name then return nil end
    return name, tab * 1000 + i, tier, column, rank, maxRank
end

-- A plain frame good enough for the scan.
local all = {}
local function Frame(parent, w, h, x, y, icon)
    local f = { parent = parent, w = w, h = h, x = x, y = y, shown = true }
    function f:GetParent() return self.parent end
    function f:GetSize() return self.w, self.h end
    function f:IsVisible() local p = self; while p do if not p.shown then return false end; p = p.parent end; return true end
    function f:IsShown() return self.shown end
    function f:GetLeft() return self.x end
    function f:GetTop() return self.y end
    function f:GetName() return nil end
    function f:GetFrameLevel() return 5 end
    function f:HookScript() end
    if icon then f.icon = { GetTexture = function() return icon end } end
    all[#all + 1] = f
    return f
end
local window = Frame(UIParent, 900, 600, 0, 600)
local spots = {}
for tab = 1, GetNumTalentTabs() do
    for i = 1, GetNumTalents(tab) do
        local _, icon, tier, column = GetTalentInfo(tab, i)
        spots[#spots + 1] = Frame(window, 36, 36, tab * 300 + column * 50, 600 - tier * 60, icon)
    end
end
Frame(UIParent, 36, 36, 10, 10, 1001) -- an action button showing a talent's icon
function EnumerateFrames(f)
    if not f then return all[1] end
    for i, x in ipairs(all) do if x == f then return all[i + 1] end end
end
InCombatLockdown = function() return false end

test("finds the window and every talent button on it", function()
    local found = TM:Scan()
    assert(found, "found")
    eq(found.window, window, "the window holding most of them")
    eq(found.count, #spots, "every button")
    assert(TM:ReportLine():find(("%d of %d"):format(#spots, #spots), 1, true), TM:ReportLine())
end)

test("the talent window counts as open for the Talents button", function()
    eq(Engine.TalentOrder.Shown(), window)
end)

test("buttons outside the window aren't used", function()
    for _, tree in pairs(TM.found.buttons) do
        for _, b in pairs(tree) do eq(b.parent, window) end
    end
end)

Engine:RegisterGuide(TT.classGuide())
test("the next talent of the build is ringed on the Forever window", function()
    TM:Refresh()
    local ringed = 0
    for _, f in ipairs(spots) do if TM:MarkOf(f) == "ring" then ringed = ringed + 1 end end
    eq(ringed, 1, "one ring")
    eq(TM.header.shown, true, "next: line shown")
end)

test("in combat it doesn't look", function()
    InCombatLockdown = function() return true end
    eq(TM:Scan(), nil)
    InCombatLockdown = function() return false end
end)
H.done()
