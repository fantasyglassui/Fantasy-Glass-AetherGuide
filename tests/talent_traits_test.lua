-- WoW: Forever's talent window on the newer talent system (C_Traits nodes in
-- PlayerSpellsFrame): the build order reads it, and the marks find each
-- node's button. Run from the repo root: lua5.1 tests/talent_traits_test.lua
local H = dofile("tests/harness.lua")({ "Talents.lua", "TalentOrder.lua", "TalentMarks.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local UI = dofile("tests/uistub.lua")
UI.install()
local TT = dofile("tests/talent_fixture.lua")
local TM, TO = Engine.TalentMarks, Engine.TalentOrder
print("Talents on the newer talent system")

H.player.class = "MAGE"
AetherGuideCharDB = AetherGuideCharDB or {}
TT.installClient()
-- The old API gives nothing on this client.
GetNumTalentTabs = function() return 0 end
-- Nodes from the fixture's trees: node id = tab * 100 + index.
local ranks = {}
C_ClassTalents = { GetActiveConfigID = function() return 7 end }
C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 1 } } end,
    GetTreeNodes = function()
        local out = {}
        for tab, t in ipairs(TT.tabs) do for i = 1, #t.talents do out[#out + 1] = tab * 100 + i end end
        return out
    end,
    GetNodeInfo = function(_, id)
        local tab, i = math.floor(id / 100), id % 100
        local x = TT.tabs[tab].talents[i]
        return { ID = id, posX = x.column, posY = x.tier, currentRank = TT.ranks[TT.tabs[tab].name .. ": " .. x.name] or 0,
            maxRanks = x.maxRank, entryIDs = { id }, isVisible = true }
    end,
    GetEntryInfo = function(_, id) return { definitionID = id } end,
    GetDefinitionInfo = function(id)
        local tab, i = math.floor(id / 100), id % 100
        return { overrideName = TT.tabs[tab].talents[i].name }
    end,
}
Engine:RegisterGuide(TT.classGuide())

test("the talents are read from the nodes", function()
    assert(#TO.TraitTalents() > 10, "nodes read")
    local u = TO:Upcoming(1)[1]
    assert(u, "a next pick")
    eq(u.name, "Improved Frostbolt")
    assert(u.nodeID, "with its node")
end)

test("the next talent's node button gets the ring", function()
    PlayerSpellsFrame = UI.newRegion("Frame")
    PlayerSpellsFrame:Show()
    local buttons = {}
    PlayerSpellsFrame.TalentsFrame = {
        GetTalentButtonByNodeID = function(_, id)
            buttons[id] = buttons[id] or UI.newRegion("Button")
            buttons[id].GetFrameLevel = function() return 3 end
            buttons[id].IsVisible = function() return true end
            return buttons[id]
        end,
    }
    TM:Refresh()
    local u = TO:Upcoming(1)[1]
    eq(TM:MarkOf(buttons[u.nodeID]), "ring")
    eq(TM.header.shown, true, "next: line")
end)

test("placed points move the ring", function()
    TT.ranks["Frost: Improved Frostbolt"] = 5
    TM:Refresh()
    local u = TO:Upcoming(1)[1]
    eq(u.name, "Elemental Precision")
    TT.reset()
end)
test("no marks while the spellbook tab is open", function()
    local tab = UI.newRegion("Frame"); tab:Show(); tab.parent = PlayerSpellsFrame
    local btns = {}
    PlayerSpellsFrame.TalentsFrame = {
        IsVisible = function() return tab.shown end,
        GetTalentButtonByNodeID = function(_, id)
            if not btns[id] then
                local b = UI.newRegion("Button"); b.GetFrameLevel = function() return 3 end
                b.GetParent = function() return tab end
                b.IsVisible = function() return tab.shown end
                btns[id] = b
            end
            return btns[id]
        end,
    }
    tab.shown = false -- the spellbook is showing
    TM:Refresh()
    local u = TO:Upcoming(1)[1]
    eq(TM:MarkOf(btns[u.nodeID]), nil, "nothing marked")
    eq(TM.header and TM.header.shown or false, false, "no header")
    tab.shown = true
    TM:Refresh()
    eq(TM:MarkOf(btns[u.nodeID]), "ring", "back on the talents tab")
end)

H.done()
