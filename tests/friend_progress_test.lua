-- Friend progress (FriendProgress.lua).
-- Run from the repo root: lua5.1 tests/friend_progress_test.lua
local friends = {
    { name = "Bo", level = 12, className = "Rogue", area = "Westfall", connected = true },
    { name = "Anna", level = 24, className = "Mage", area = "Duskwood", connected = true },
    { name = "Cy", level = 40, className = "Priest", area = "", connected = false },
}
C_FriendList = {
    GetNumFriends = function() return #friends end,
    GetFriendInfoByIndex = function(i) return friends[i] end,
}

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "FriendProgress.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local FP = Engine.FriendProgress
print("AetherGuide friend progress")

test("friends from the game, online and highest level first", function()
    local list = FP:List()
    eq(#list, 3, "three")
    eq(list[1].name, "Anna", "online, highest")
    eq(list[2].name, "Bo", "online")
    eq(list[3].name, "Cy", "offline last")
end)

test("lines and the card's blurb", function()
    local list = FP:List()
    eq(FP.Line(list[1]):find("Anna  24 Mage", 1, true), 1, "line")
    assert(FP.Line(list[1]):find("Duskwood", 1, true), "zone")
    assert(FP.Line(list[3]):find("(offline)", 1, true), "offline")
    eq(FP.Blurb(list), "2 online: Anna 24 (Duskwood), Bo 12 (Westfall)", "blurb")
    eq(FP.Blurb({}), "Your friends list is empty.", "empty")
    eq(FP.Blurb({ list[3] }), "No friends online.", "nobody online")
end)

test("a Friends card in the dashboard's settings view", function()
    local D = { SettingsCards = function() return { { title = "Look" } } end }
    Engine.Dashboard = D
    assert(loadfile("FriendProgress.lua"))("AetherGuide", {})
    local cards = D.SettingsCards()
    eq(#cards, 2, "added")
    eq(cards[2].title, "Friends", "title")
    eq(cards[2].blurb, "2 online: Anna 24 (Duskwood), Bo 12 (Westfall)", "blurb")
    Engine:SetSetting("friendsCard", false)
    eq(#D.SettingsCards(), 1, "off")
    Engine:SetSetting("friendsCard", true)
    D.SettingsCards = function() return { { title = "Look" }, { title = "Spec", spec = true } } end
    assert(loadfile("FriendProgress.lua"))("AetherGuide", {})
    cards = D.SettingsCards()
    eq(cards[2].title, "Friends", "before the spec card")
    eq(cards[3].spec, true, "spec stays last")
end)

test("/ag friends runs", function()
    local p = print; print = function() end
    local ok, err = pcall(Engine.slashCommands.friends.fn, "")
    print = p
    assert(ok, err)
end)

H.done()
