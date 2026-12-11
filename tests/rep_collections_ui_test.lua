-- 7.0 phase 05 in the whole add-on: the activity center pages, the recipe
-- atlas, the commands and the dashboard home rows load and run.
-- Run from the repo root: lua5.1 tests/rep_collections_ui_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
print("AetherGuide reputation and collections, whole add-on")

test("the files load with the add-on", function()
    for _, e in ipairs(UI.errors) do assert(not e:find("RepCenter") and not e:find("Collections") and not e:find("GearJournal") and not e:find("RecipeAtlas"), e) end
    assert(E.RepCenter and E.Collections and E.GearJournal and E.RecipeAtlas, "all four")
    eq(E.slashWordsRegisteredTwice.collect, nil, "/ag collect is ours alone")
end)

-- A little Professions pack.
E:RegisterProfessionData({ pack = "test_prof",
    recipes = { [1001] = { profession = "Tailoring", name = "Bolt of Linen Cloth", from = 1 },
                [1002] = { profession = "Tailoring", name = "Red Linen Shirt", from = 40 } },
    recipeItems = { [2001] = { profession = "Tailoring", spell = 1002, skill = 40 },
                    [2002] = { profession = "Tailoring", spell = 1003, skill = 75 },
                    [2003] = { profession = "Alchemy", spell = 1004, skill = 100 } },
    itemNames = { [2001] = "Pattern: Red Linen Shirt", [2002] = "Pattern: Brown Linen Pants", [2003] = "Recipe: Elixir" },
    recipeVendors = { [300] = { 2001 } },
    npcs = { [300] = { name = "Drake Lindgren", zone = "Elwynn Forest", side = "Alliance", x = 83, y = 66 } },
    sources = { [2002] = { drops = { "Defias Bandit" }, dropZone = "Westfall" } },
    worldDrops = { [2003] = { profession = "Alchemy", spell = 1004, skill = 100, monsters = 5, minLevel = 20, maxLevel = 30 } },
})

test("recipe atlas: every profession's completion and the regions left", function()
    local RA = E.RecipeAtlas
    AetherGuideCharDB.knownRecipes = { Tailoring = { spells = { [1001] = true }, names = {}, n = 1 } }
    local a = RA.Atlas(E.ProfData.data, AetherGuideCharDB.knownRecipes, function() return 50 end, "Alliance")
    eq(#a.profs, 2, "Alchemy and Tailoring")
    local tail
    for _, p in ipairs(a.profs) do if p.prof == "Tailoring" then tail = p end end
    eq(tail.known, 1, "one known"); eq(tail.total, 3, "of three")
    eq(tail.now, 1, "the shirt at 40 you can learn now")
    local zones = {}
    for _, z in ipairs(a.regions) do zones[z.zone] = z end
    eq(zones["Elwynn Forest"].n, 1, "the vendor's zone"); eq(zones["Elwynn Forest"].kinds.vendor, 1, "a vendor")
    eq(zones["Westfall"].kinds.drop, 1, "the drop zone")
    eq(zones[RA.WORLD].profs.Alchemy, 1, "world drops on their own line")
    eq(a.regions[#a.regions].zone == RA.WORLD or a.regions[#a.regions].zone == RA.TRAINER, true, "zones before the catch-all lines")
    eq(RA.Bar(1, 3), "[###-------]", "bar")
    assert(RA.ProfLine(tail):find("1/3 (33%)", 1, true), RA.ProfLine(tail))
    local only = RA.Atlas(E.ProfData.data, AetherGuideCharDB.knownRecipes, nil, "Alliance", "Alchemy")
    eq(#only.profs, 1, "one profession")
end)

-- Guides for the pages.
assert(E:RegisterGuide({ id = "mounts_alliance_rare_drops", title = "Rare mount drops", category = "Mounts and pets",
    pack = "mounts_pets", faction = "Alliance", minLevel = 58, maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1423, x = 26, y = 10, dungeon = "Stratholme", optional = true,
          luck = { itemId = 13335, name = "Deathcharger's Reins", mobIds = { 10440 } } } } }))
assert(E:RegisterGuide({ id = "pets_alliance", title = "Companion pets", category = "Mounts and pets", pack = "mounts_pets",
    faction = "Alliance", minLevel = 1, maxLevel = 60, steps = {
        { action = "BUY", itemId = 8485, count = 1, zoneMapId = 1429, x = 44, y = 53, optional = true,
          note = "Buy Cat Carrier (Bombay) from Donni Anthania." } } }))
assert(E:RegisterGuide({ id = "bg_alliance_av_reputation", title = "Alterac Valley reputation", category = "Battlegrounds",
    pack = "battlegrounds", faction = "Alliance", minLevel = 51, maxLevel = 60, steps = {
        { action = "TURNIN", questId = 7162, zoneMapId = 1416, x = 39, y = 81, repGoal = { factionId = 730, standing = 8 } },
        { action = "TRAVEL", zoneMapId = 1459, x = 44, y = 18, radius = 30, optional = true,
          repGoal = { factionId = 730, standing = 8 }, sells = { 19030, 19032 } } } }))
E:GetPacks().mounts_pets = E:GetPacks().mounts_pets or { id = "mounts_pets" }

local function Rows(page)
    local rows = {}
    local key = page:match("^[^:]+")
    local fn = E.ActivityPages[key]
    assert(fn, "no page " .. key)
    fn(page, rows, function() end)
    return rows
end

test("the activity center pages", function()
    local rep = Rows("reputation")
    assert(#rep >= 2, "the command center lists factions")
    local av = E.RepCenter:Factions()[730]
    assert(av, "the Alterac Valley faction")
    local detail = Rows("repfaction:730")
    assert(#detail >= 3, "one faction")
    local rewards = Rows("reprewards")
    assert(#rewards >= 1, "rewards page")
    local found = false
    for _, r in ipairs(rewards) do if tostring(r.text):find("isn't in the data", 1, true) then found = true end end
    assert(found, "the supply officer's wares, with no standing claimed")
    assert(#Rows("reproute:730") >= 2, "route page")
    for _, p in ipairs({ "collect", "collectmounts", "collectpets", "collectgoals", "collectrare", "gearjournal" }) do
        assert(#Rows(p) >= 1, p)
    end
    -- Clicking a pet adds it to your goals.
    local pets = Rows("collectpets")
    for _, r in ipairs(pets) do if r.onClick and tostring(r.text):find("Cat Carrier", 1, true) then r.onClick() end end
    eq(#AetherGuideCharDB.collectGoals, 1, "a goal")
    assert(#Rows("collectgoals") >= 3, "the goal, its forecast and the trip button")
end)

test("the activity center's home leads to the new pages", function()
    local rows = E.Adaptive:Rows("home")
    local want = { ["Reputation: standings, goals, routes and rewards"] = true, ["Collections: mounts, pets and rare drops"] = true,
        ["Equipment journal: wanted and got"] = true }
    local n = 0
    for _, r in ipairs(rows) do if want[r.text] then n = n + 1 end end
    eq(n, 3, "three rows")
end)

test("the workshop's atlas pages", function()
    local WS = E.Workshop
    local rows = WS:Rows("recipeatlas", {}, function() end)
    assert(#rows >= 4, "professions and regions")
    rows = WS:Rows("recipezone:|Elwynn Forest", {}, function() end)
    assert(#rows >= 2, "the recipes left there")
end)

test("the commands", function()
    local realPrint = print
    local out = {}
    print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(function()
        for _, c in ipairs({ { "reps", "" }, { "reps", "planner" }, { "reps", "rewards stormpike" }, { "collect", "" },
            { "collect", "mounts" }, { "collect", "forecast" }, { "collect", "route all" }, { "collection", "" },
            { "collection", "atlas tailoring" }, { "wishlist", "journal" } }) do
            E.slashCommands[c[1]].fn(c[2])
        end
    end)
    print = realPrint
    assert(ok, err)
end)

test("dashboard home rows", function()
    local D = E.Dashboard
    for _, sec in ipairs(D.homeSections) do
        if sec.id == "reputation" or sec.id == "collections" then
            local ok, items = pcall(sec.items, {})
            assert(ok, items)
        end
    end
end)

test("settings: the journal is off and the reward line is on", function()
    eq(E:GetSetting("gearJournal"), false, "journal off")
end)

test("a wishlist item you loot leaves the wishlist and, with the setting on, goes in the journal", function()
    local DG = E.DungeonGear
    LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %s.", "You receive loot: %sx%d."
    DG.Wishes()[4321] = { at = 0 }
    E:SetSetting("gearJournal", true)
    UI.fire("CHAT_MSG_LOOT", "You receive loot: |cff0070dd|Hitem:4321::::::::|h[Some Helm]|h|r.")
    UI.runTimers(2)
    eq(DG.Wishes()[4321], nil, "off the wishlist")
    local log = AetherGuideCharDB.gearJournalLog
    eq(log and #log, 1, "noted")
    eq(log[1].how, "wishlist", "as a wishlist item")
    E:SetSetting("gearJournal", false)
    E.GearJournal:Slash("clear")
end)

test("the reward line setting is on by default", function()
    eq(E:GetSetting("repRewardLine"), true, "reward line on")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
