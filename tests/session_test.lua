-- Session extras: loot tracker, milestones, daily tip.
-- Run from the repo root: lua5.1 tests/session_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Session.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local S = Engine.Session
print("AetherGuide session extras")

test("loot lines are read with the game's own patterns", function()
    local single, multiple = "You receive loot: %s.", "You receive loot: %sx%d."
    local link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r"
    local l, n = S.ParseLoot("You receive loot: " .. link .. "x3.", single, multiple)
    eq(l, link, "link"); eq(n, 3, "three")
    l, n = S.ParseLoot("You receive loot: " .. link .. ".", single, multiple)
    eq(l, link, "single"); eq(n, 1, "one")
    eq(S.ParseLoot("Bob receives loot: x.", single, multiple), nil, "someone else's")
end)

test("money lines add up", function()
    eq(S.ParseMoney("You loot 1 Gold, 2 Silver, 3 Copper"), 10203, "all three")
    eq(S.ParseMoney("You loot 45 Copper"), 45, "copper")
end)

test("the tracker counts items, value and money", function()
    GetItemInfo = function() return "Linen Cloth", nil, 1, 5, 0, "Trade Goods", "Cloth", 20, "", nil, 13 end
    S.loot = { items = {}, value = 0, money = 0 }
    S:AddLoot("|Hitem:2589|h[Linen Cloth]|h", 3)
    S:AddMoney(250)
    eq(S.loot.items["Linen Cloth"].count, 3, "count"); eq(S.loot.value, 39, "vendor value"); eq(S.loot.money, 250, "money")
    assert(pcall(Engine.slashCommands.loot.fn, ""), "/ag loot runs")
end)

test("a milestone is reached once", function()
    eq(S:Reach("dungeon"), true, "first time")
    eq(S:Reach("dungeon"), false, "not again")
    S:CheckLevel(25)
    local got = AetherGuideCharDB.milestones
    assert(got.level10 and got.level20 and not got.level30, "levels up to 20")
end)

test("one tip a day, the same all day", function()
    eq(S.TipFor(5), S.TipFor(5), "same day")
    assert(S.TipFor(5) ~= S.TipFor(6), "next day differs")
    AetherGuideDB.lastTipDay = 1
    local printed = 0
    local p = print; print = function() printed = printed + 1 end
    S:MaybeTip(); S:MaybeTip()
    print = p
    eq(printed, 1, "once")
end)

test("no tip on the very first login: the welcome has enough to read", function()
    AetherGuideDB.lastTipDay = nil
    local printed = 0
    local p = print; print = function() printed = printed + 1 end
    S:MaybeTip()
    print = p
    eq(printed, 0, "quiet")
    assert(AetherGuideDB.lastTipDay, "the day is noted, so tomorrow brings one")
end)

test("level milestones stay quiet when the level-up card says the level", function()
    AetherGuideCharDB.milestones = {}
    local said = {}
    local p = print; print = function(s) said[#said + 1] = s end
    Engine:SetSetting("levelUpCard", true)
    S:CheckLevel(10)
    Engine:SetSetting("levelUpCard", false)
    S:CheckLevel(20)
    print = p
    assert(AetherGuideCharDB.milestones.level10 and AetherGuideCharDB.milestones.level20, "both noted")
    eq(#said, 1, "only the one without the card")
    assert(tostring(said[1]):find("Level 20", 1, true), tostring(said[1]))
end)

H.done()
