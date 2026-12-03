-- Bag helper tests. Run from the repo root: lua5.1 tests/bags_test.lua
local H = dofile("tests/harness.lua")({ "Bags.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Bags = Engine.Bags
print("Bag helper tests")

-- Items: id -> { name, classID, quality, price, spell }
local DB = {
    [100] = { name = "Kobold Candle", classID = 12, quality = 1, price = 0 },
    [101] = { name = "Old Letter", classID = 12, quality = 1, price = 5 },
    [102] = { name = "Linen Cloth", classID = 7, quality = 1, price = 13 },
    [103] = { name = "Broken Fang", classID = 15, quality = 0, price = 40 },
    [104] = { name = "Torn Bandana", classID = 4, quality = 0, price = 25 },
    [105] = { name = "Strange Orb", classID = 12, quality = 1, price = 0, spell = "Use orb" },
    [106] = { name = "Worn Deed", classID = 12, quality = 1, price = 0 },
    [107] = { name = "Captain's Key", classID = 12, quality = 1, price = 0 },
}
local function id(item)
    if type(item) == "number" then return item end
    return tonumber(tostring(item):match("item:(%d+)"))
end
function GetItemInfo(item)
    local d = DB[id(item)]
    if not d then return nil end
    return d.name, "item:" .. id(item), d.quality, 10, 1, "", "", 20, "", 0, d.price
end
C_Item_GetItemInfoInstant = function(item)
    local d = DB[id(item)]
    if not d then return nil end
    return id(item), "", "", "", 0, d.classID, 0
end
function GetItemSpell(item) local d = DB[id(item)]; return d and d.spell end

-- Bags: bag 0 has 6 slots; contents[slot] = { itemID, count, questID, isActive }
local contents = {}
local free = 10
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 6 or 0 end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and free or 0, 0 end,
    GetContainerItemInfo = function(bag, slot)
        local c = bag == 0 and contents[slot]
        if not c then return nil end
        local d = DB[c.itemID]
        return { itemID = c.itemID, stackCount = c.count or 1, quality = d.quality, hyperlink = "item:" .. c.itemID,
                 hasNoValue = d.price == 0 }
    end,
    GetContainerItemQuestInfo = function(bag, slot)
        local c = contents[slot]
        return { isQuestItem = c and DB[c.itemID].classID == 12, questID = c and c.questID, isActive = c and c.isActive or false }
    end,
    UseContainerItem = function(bag, slot) table.insert(Sold, slot); contents[slot] = nil end,
}
Sold = {}

local logQuests = {}
C_QuestLog.GetNumQuestLogEntries = function() return #logQuests end
C_QuestLog.GetInfo = function(i) return logQuests[i] end

local printed = {}
local realPrint = print
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(t, " ")
    realPrint(...)
end
local function said(pat) for _, l in ipairs(printed) do if l:find(pat) then return true end end return false end
local report = test

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 1 }),
    H.at("COMPLETE", { questId = 1, itemId = 100, count = 8 }),
    H.at("TRAVEL", {}),
    H.at("TURNIN", { questId = 1 }),
    H.at("ACCEPT", { questId = 9, item = 107 }),
})
Engine:SelectGuide(guide.id, 1)

report("route items: a later step's item is kept until its quest is handed in", function()
    contents = { { itemID = 100, count = 3 } }
    Bags:Invalidate()
    eq(Bags:Status(100).kind, "keep", "candle kept")
    H.completedQuests[1] = true
    Engine.completedQuests[1] = true
    Bags:Invalidate()
    eq(Bags:Status(100).kind, "sell", "candle is a leftover once handed in")
    H.completedQuests[1] = nil
    Engine.completedQuests[1] = nil
end)

report("quest-start item whose quest is done is safe to sell; route quest-start item is kept", function()
    contents = { { itemID = 101, questID = 50 }, { itemID = 107, questID = 9 } }
    Engine.completedQuests[50] = true
    Bags:Invalidate()
    eq(Bags:Status(101).kind, "sell", "old letter")
    eq(Bags:Status(107).kind, "keep", "captain's key")
    Engine.completedQuests[50] = nil
end)

report("an item a quest in your log needs is kept, not called a leftover", function()
    contents = { { itemID = 106 } }
    logQuests = { { questID = 77, title = "Deeds", level = 10 } }
    H.objectives[77] = { { type = "item", text = "Worn Deed: 0/1", finished = false } }
    Bags:Invalidate()
    eq(Bags:Status(106).kind, "keep", "deed kept")
    logQuests = {}
    Bags:Invalidate()
    eq(Bags:Status(106).kind, "sell", "deed is a leftover without the quest")
end)

report("quest items with a use effect are never called leftovers", function()
    contents = { { itemID = 105 } }
    Bags:Invalidate()
    eq(Bags:Status(105), nil, "orb not marked")
end)

report("tooltip lines", function()
    contents = { { itemID = 100 }, { itemID = 101, questID = 50 } }
    Engine.completedQuests[50] = true
    Bags:Invalidate()
    assert(Bags:TooltipLine(100):find("keep"), "keep line")
    assert(Bags:TooltipLine(101):find("safe to sell"), "sell line")
    eq(Bags:TooltipLine(102), nil, "ordinary item: no line")
    Engine:SetSetting("bagHelper", false)
    eq(Bags:TooltipLine(100), nil, "off")
    Engine:SetSetting("bagHelper", true)
    Engine.completedQuests[50] = nil
end)

report("warns before a travel step when bags are nearly full, once per step", function()
    contents = {}
    Bags:Invalidate()
    free = 2
    printed = {}
    eq(Bags:IsLongTrip(guide.steps[3]), true, "travel is a trip")
    eq(Bags:IsLongTrip(guide.steps[1]), false, "accept is not")
    assert(Bags:TripWarning(guide.steps[3]):find("free slots: 2", 1, true), "warning text")
    local lines = Engine:GetNoteLines(guide.steps[3], guide, 3)
    assert(lines[1] and lines[1]:find("nearly full"), "note line")
    Engine:JumpToStep(3)
    Engine:JumpToStep(3)
    local n = 0
    for _, l in ipairs(printed) do if l:find("nearly full") then n = n + 1 end end
    eq(n, 1, "chat warning once")
    free = 10
    eq(Bags:TripWarning(guide.steps[3]), nil, "plenty of room")
end)

report("smart travel saying fly counts as a long trip", function()
    local real = Engine.GetTravelHint
    Engine.GetTravelHint = function() return { kind = "fly" } end
    eq(Bags:IsLongTrip(guide.steps[1]), true, "fly hint")
    Engine.GetTravelHint = real
end)

report("merchant: sells greys only when the setting is on, never in combat", function()
    contents = { { itemID = 103, count = 2 }, { itemID = 102 }, { itemID = 104 } }
    Sold = {}
    fire("MERCHANT_SHOW")
    eq(#Sold, 0, "setting off: nothing sold")
    Engine:SetSetting("sellGreys", true)
    InCombatLockdown = function() return true end
    fire("MERCHANT_SHOW")
    eq(#Sold, 0, "in combat: nothing sold")
    InCombatLockdown = function() return false end
    printed = {}
    fire("MERCHANT_SHOW")
    eq(#Sold, 2, "two greys sold")
    eq(contents[2] and contents[2].itemID, 102, "linen kept")
    assert(said("grey items sold: 2, for 1s 5c"), "chat line")
    Engine:SetSetting("sellGreys", false)
    fire("MERCHANT_CLOSED")
end)

report("merchant: repairs when on and affordable", function()
    contents = {}
    local repaired = 0
    function CanMerchantRepair() return true end
    function GetRepairAllCost() return 1234, true end
    function RepairAllItems() repaired = repaired + 1 end
    function GetMoney() return 100000 end
    fire("MERCHANT_SHOW")
    eq(repaired, 0, "off")
    Engine:SetSetting("autoRepair", true)
    printed = {}
    fire("MERCHANT_SHOW")
    eq(repaired, 1, "repaired")
    assert(said("12s 34c"), "cost in chat")
    function GetMoney() return 10 end
    fire("MERCHANT_SHOW")
    eq(repaired, 1, "can't afford")
    Engine:SetSetting("autoRepair", false)
end)

report("/ag bags warn sets the threshold", function()
    Engine.slashCommands.bags.fn("warn 5", "bags warn 5")
    eq(Bags:WarnAt(), 5, "threshold")
end)

print = realPrint
H.done()
