-- Errands, group finder and rares (Errands.lua, GroupFinder.lua, Rares.lua).
-- Run from the repo root: lua5.1 tests/wave2_test.lua
local H = dofile("tests/harness.lua")({ "Errands.lua", "GroupFinder.lua", "Rares.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("Errands, group finder and rares tests")

local realPrint = print
local function capture(fn) local out = {}; print = function(s) out[#out + 1] = s end; fn(); print = realPrint; return out end
C_Timer = { After = function(_, fn) fn() end }

-- Errands --------------------------------------------------------------------
local bag = {}
Engine.Bags = {
    EachItem = function(_, fn) for i, it in ipairs(bag) do fn(0, i, it) end end,
    Status = function(_, id) return id == 2589 and { kind = "keep" } or nil end,
}
local classes = { [2592] = 7, [2589] = 7, [2770] = 7, [6948] = 15, [5000] = 12 }
local names = { [2592] = "Wool Cloth", [2589] = "Linen Cloth", [2770] = "Copper Ore", [5000] = "Heirloom Thing" }
C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, classes[id] end
C_Item.GetItemInfo = function(id) return names[id] end

test("trade goods nobody needs are listed for the bank; kept ones aren't", function()
    bag = { { itemID = 2592, stackCount = 20 }, { itemID = 2592, stackCount = 6 }, { itemID = 2589, stackCount = 10 },
            { itemID = 2770, stackCount = 3 }, { itemID = 6948, stackCount = 1 } }
    Engine:SelectGuide(H.newGuide({ H.at("ACCEPT", { questId = 1 }) }).id)
    local list = Engine.Errands:List()
    eq(#list.bank, 2, "wool and copper")
    eq(list.bank[2].name, "Wool Cloth", "sorted"); eq(list.bank[2].count, 26, "stacks added")
end)

test("route-marked items go to the mail list", function()
    bag = { { itemID = 5000, stackCount = 1 } }
    Engine:SelectGuide(H.newGuide({ H.at("ACCEPT", { questId = 1, mail = { 5000 } }) }).id)
    local list = Engine.Errands:List()
    eq(#list.mail, 1, "mail"); eq(list.mail[1].name, "Heirloom Thing", "name")
end)

test("arriving in a capital says it once; other zones and empty bags are quiet", function()
    bag = { { itemID = 2770, stackCount = 3 } }
    Engine:SelectGuide(H.newGuide({ H.at("ACCEPT", { questId = 1 }) }).id)
    local lines = capture(function() Engine.Errands:Arrived(1453) end)
    eq(#lines, 2, "header and bank line")
    eq(lines[1]:find("Stormwind", 1, true) ~= nil, true, lines[1])
    eq(#capture(function() Engine.Errands:Arrived(1453) end), 0, "once per visit")
    eq(#capture(function() Engine.Errands:Arrived(1429) end), 0, "not a city")
    bag = {}
    eq(#capture(function() Engine.Errands:Arrived(1455) end), 0, "nothing to do")
end)

-- Group finder ---------------------------------------------------------------
local GF = Engine.GroupFinder
test("group steps get a size; solo steps don't", function()
    eq(GF:Size({ group = 3 }), 3, "group = 3")
    eq(GF:Size({ groupSize = 8 }), 5, "capped at 5")
    eq(GF:Size({ elite = true }), 3, "elite")
    eq(GF:Size({ action = "ACCEPT" }), nil, "solo")
end)

test("the message names the quest, zone, who's needed and your level", function()
    UnitLevel = function() return 11 end
    GetNumGroupMembers = function() return 2 end
    eq(GF:Message({ group = 3, questTitle = "Hogger", zone = "Elwynn Forest" }), "LFM Hogger (Elwynn Forest), need 1, level 11", "msg")
end)

test("/ag lfg puts it in the chat box with the channel, never sends it", function()
    local opened, sent
    ChatFrame_OpenChat = function(t) opened = t end
    SendChatMessage = function() sent = true end
    GetChannelName = function(n) return n == "LookingForGroup" and 4 or 0 end
    local realActive = Engine.GetActiveStep
    Engine.GetActiveStep = function() return { action = "COMPLETE", questId = 7, group = 3, questTitle = "Hogger", zone = "Elwynn Forest" } end
    Engine.slashCommands.lfg.fn("")
    eq(opened, "/4 LFM Hogger (Elwynn Forest), need 1, level 11", "chat box")
    eq(sent, nil, "not sent")
    Engine.GetActiveStep = realActive
end)

-- Rares ----------------------------------------------------------------------
test("rares near you at your level, nearest first; elites and off-level ones left out", function()
    Engine.ReferenceWorld = Engine.ReferenceWorld or {}
    local R = Engine.ReferenceWorld
    R.Data = function() return {
        [1] = { name = "Near Rare", rare = true, minLevel = 10, maxLevel = 11, spawns = "1429,50,50" },
        [2] = { name = "Far Rare", rare = true, minLevel = 10, maxLevel = 10, spawns = "1429,99,99" },
        [3] = { name = "Elite Rare", rare = true, elite = true, minLevel = 11, maxLevel = 11, spawns = "1429,51,50" },
        [4] = { name = "Too High", rare = true, minLevel = 20, maxLevel = 20, spawns = "1429,50,51" },
        [5] = { name = "Close Rare", rare = true, minLevel = 9, maxLevel = 9, spawns = "1429,52,50;1430,1,1" },
        [6] = { name = "Not Rare", rare = false, minLevel = 10, maxLevel = 10, spawns = "1429,50,50" },
    } end
    R.PlayerPoint = function() return 1429, 0.5, 0.5 end
    -- 10 yards per map percent, player at 50,50.
    Engine.GetStepWorldPos = function(_, s) return 0, s.x * 10, s.y * 10 end
    Engine.GetPlayerWorldPos = function() return 0, 500, 500 end
    Engine.GetActiveStep = function() return nil end
    UnitLevel = function() return 11 end
    local list = Engine.Rares:Current()
    eq(#list, 2, "two")
    eq(list[1].name, "Near Rare", "nearest first"); eq(list[2].name, "Close Rare", "then")
end)

test("/ag rares 1 points the arrow at it", function()
    local wp
    Engine.SetWaypoint = function(_, s) wp = s end
    capture(function() Engine.slashCommands.rares.fn("1") end)
    eq(wp.note, "Near Rare", "waypoint"); eq(wp.x, 50, "x")
end)

H.done()
