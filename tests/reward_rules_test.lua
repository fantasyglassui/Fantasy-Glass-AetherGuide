-- Reward rules tests. Run from the repo root: lua5.1 tests/reward_rules_test.lua
local H = dofile("tests/harness.lua")({ "RewardRules.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Rules = Engine.RewardRules
print("Reward rules tests")

-- Reward choices: { id, classID, subclassID, equipLoc, stats, price }
local choices = {}
local function byLink(link) for _, c in ipairs(choices) do if c.link == link then return c end end end
function GetQuestItemLink(kind, i) return kind == "choice" and choices[i] and choices[i].link or nil end
C_Item_GetItemInfoInstant = function(link)
    local c = byLink(link)
    if not c then return nil end
    return c.id, "", "", c.equipLoc or "INVTYPE_WEAPON", 0, c.classID, c.subclassID
end
function GetItemStats(link) local c = byLink(link); return c and c.stats end
function GetItemInfo(link)
    local c = byLink(link)
    if not c then return nil end
    return link, link, 2, 20, 1, "", "", 1, c.equipLoc, 0, c.price or 0
end
local function offer(list)
    choices = {}
    for i, c in ipairs(list) do c.link = "item:" .. c.id; choices[i] = c end
end

local STR, STA, AGI = "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_AGILITY_SHORT"
H.player.class = "WARRIOR"
H.player.level = 20

local function setRules(list)
    local l = Rules:List()
    for i = #l, 1, -1 do l[i] = nil end
    for _, r in ipairs(list) do l[#l + 1] = r end
end

local AXE   = { id = 1, classID = 2, subclassID = 0, stats = { [STR] = 5 }, price = 100 }
local SWORD = { id = 2, classID = 2, subclassID = 7, stats = { [STR] = 3 }, price = 50 }
local MAIL  = { id = 3, classID = 4, subclassID = 3, equipLoc = "INVTYPE_CHEST", stats = { [STA] = 6 }, price = 300 }
local WAND  = { id = 4, classID = 2, subclassID = 19, stats = { [STR] = 9 }, price = 900 }

test("no rules: the usual pick", function()
    setRules({})
    offer({ AXE, SWORD, MAIL })
    -- Class weights: axe 5, sword 3, mail 3.6 + 0.3
    eq(Engine:PickBestReward(3), 1, "axe")
end)

test("weapon rule: take the sword when one is offered", function()
    setRules({ { kind = "weapon", value = "sword" } })
    offer({ AXE, SWORD, MAIL })
    eq(Engine:PickBestReward(3), 2, "sword")
    offer({ AXE, MAIL })
    eq(Engine:PickBestReward(2), 1, "no sword offered: usual pick")
end)

test("weapon rule never picks what you can't use", function()
    setRules({ { kind = "weapon", value = "wand" } })
    offer({ AXE, WAND })
    eq(Engine:PickBestReward(2), 1, "warriors can't use wands")
end)

test("stat rule: stamina counts for more", function()
    setRules({ { kind = "stat", value = "stamina" } })
    offer({ AXE, SWORD, MAIL })
    -- mail: 3.6 + 0.3 + 6 = 9.9 beats the axe's 5
    eq(Engine:PickBestReward(3), 3, "mail")
end)

test("money rule: whatever sells for most, usable or not", function()
    setRules({ { kind = "money" }, { kind = "weapon", value = "sword" } })
    offer({ AXE, SWORD, MAIL, WAND })
    eq(Engine:PickBestReward(4), 4, "the wand sells for most")
end)

test("upgrade rule: the biggest gain over what you wear", function()
    setRules({ { kind = "upgrade" } })
    offer({ AXE, SWORD, MAIL })
    local real = Engine.Gear.Compare
    Engine.Gear.Compare = function(_, link)
        if link == "item:3" then return { newScore = 4, oldScore = 1 } end
        if link == "item:1" then return { newScore = 5, oldScore = 4 } end
    end
    eq(Engine:PickBestReward(3), 3, "mail is the bigger upgrade")
    Engine.Gear.Compare = function() return nil end
    eq(Engine:PickBestReward(3), 1, "no upgrades: usual scoring")
    Engine.Gear.Compare = real
end)

test("not loaded yet: don't guess", function()
    setRules({ { kind = "money" } })
    offer({ AXE, SWORD })
    choices[2].link = nil
    eq(Engine:PickBestReward(2), nil, "nil")
end)

test("setting off: rules ignored", function()
    setRules({ { kind = "weapon", value = "sword" } })
    offer({ AXE, SWORD })
    Engine:SetSetting("useRewardRules", false)
    eq(Engine:PickBestReward(2), 1, "usual pick")
    Engine:SetSetting("useRewardRules", true)
end)

test("parsing what players type", function()
    eq(Rules:Parse("swords").value, "sword", "plural")
    eq(Rules:Parse("weapon staves").value, "staff", "staves")
    eq(Rules:Parse("stat stamina").value, "stamina", "stat")
    eq(Rules:Parse("agi").value, "agility", "short stat")
    eq(Rules:Parse("attack power").value, "attack power", "two words")
    eq(Rules:Parse("money").kind, "money", "money")
    eq(Rules:Parse("upgrades").kind, "upgrade", "upgrade")
    eq(Rules:Parse("banana"), nil, "unknown")
end)

test("/ag prefer adds, lists, removes and clears", function()
    setRules({})
    local cmd = Engine.slashCommands.prefer.fn
    cmd("sword", "prefer sword")
    cmd("stat stamina", "prefer stat stamina")
    cmd("sword", "prefer sword")              -- no duplicates
    eq(#Rules:List(), 2, "two rules")
    cmd("no sword", "prefer no sword")
    eq(#Rules:List(), 1, "one left")
    eq(Rules:List()[1].value, "stamina", "stamina left")
    cmd("help", "prefer help")
    cmd("banana", "prefer banana")
    eq(#Rules:List(), 1, "unknown not added")
    cmd("clear", "prefer clear")
    eq(#Rules:List(), 0, "cleared")
end)

H.done()
