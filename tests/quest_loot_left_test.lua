-- Quest items left behind (QuestLootLeft.lua).
-- Run from the repo root: lua5.1 tests/quest_loot_left_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestLootLeft.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local QL = Engine.QuestLootLeft
print("Quest items left behind")

local loot = {}
GetNumLootItems = function() return #loot end
GetLootSlotInfo = function(i) local l = loot[i]; return 1, l.name, 1, nil, 1, l.locked, l.quest end
GetLootSlotLink = function(i) return "[" .. loot[i].name .. "]" end
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end

test("a quest item still in the window when it closes is named", function()
    loot = { { name = "Gnoll Paw", quest = true }, { name = "Linen Cloth" }, { name = "Red Burlap Bandana", quest = true } }
    fire("LOOT_OPENED")
    fire("LOOT_SLOT_CLEARED", 3)
    fire("LOOT_CLOSED")
    eq(#printed, 1, "said")
    assert(printed[1]:find("quest loot left on that corpse: %[Gnoll Paw%]%."), printed[1])
end)

test("all taken, locked to others, or setting off: quiet", function()
    printed = {}
    loot = { { name = "Gnoll Paw", quest = true } }
    fire("LOOT_OPENED"); fire("LOOT_SLOT_CLEARED", 1); fire("LOOT_CLOSED")
    loot = { { name = "Gnoll Paw", quest = true, locked = true } }
    fire("LOOT_OPENED"); fire("LOOT_CLOSED")
    eq(#printed, 0, "nothing")
    loot = { { name = "Gnoll Paw", quest = true } }
    Engine:SetSetting("questLootLeft", false)
    QL:Opened()
    local left, text = QL:Closed()
    eq(#left, 1, "still seen"); eq(text, nil, "not said")
    Engine:SetSetting("questLootLeft", true)
end)

print = realPrint
H.done()
