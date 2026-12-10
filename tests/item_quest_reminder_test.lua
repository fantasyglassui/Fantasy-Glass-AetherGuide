-- Item quest reminder (ItemQuestReminder.lua).
-- Run from the repo root: lua5.1 tests/item_quest_reminder_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Bags.lua", "ItemQuestReminder.lua" })
-- Off by default (on by itself for Hardcore characters for the safety ones); these tests turn it on.
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.itemQuestReminder = true
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local IQ = Engine.ItemQuestReminder
print("Item quest reminder")

-- bag 0: contents[slot] = { itemID, questID, isActive }
local contents = {}
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
    GetContainerItemInfo = function(bag, slot)
        local c = bag == 0 and contents[slot]
        return c and { itemID = c.itemID, hyperlink = "[Item " .. c.itemID .. "]" } or nil
    end,
    GetContainerItemQuestInfo = function(bag, slot)
        local c = contents[slot]
        return { isQuestItem = c and c.questID ~= nil, questID = c and c.questID, isActive = c and c.isActive or false }
    end,
}
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end

test("a quest-starting item in your bags gets one reminder", function()
    contents = { { itemID = 1307, questID = 123 }, { itemID = 2589 } }
    fire("BAG_UPDATE_DELAYED")
    eq(#printed, 1, "one line")
    assert(printed[1]:find("%[Item 1307%] starts a quest. Right%-click it"), printed[1])
    fire("BAG_UPDATE_DELAYED")
    eq(#printed, 1, "not again")
end)

test("not for quests you have, have done, or already started items", function()
    printed = {}
    contents = { { itemID = 10, questID = 5 }, { itemID = 11, questID = 6 }, { itemID = 12, questID = 7, isActive = true } }
    H.onQuest[5] = true
    H.completedQuests[6] = true
    eq(#IQ:Scan(), 0, "nothing to say")
end)

test("setting off", function()
    contents = { { itemID = 20, questID = 30 } }
    Engine:SetSetting("itemQuestReminder", false)
    eq(#IQ:Scan(), 0, "off")
    Engine:SetSetting("itemQuestReminder", true)
    eq(#IQ:Scan(), 1, "on")
end)

print = realPrint
H.done()
