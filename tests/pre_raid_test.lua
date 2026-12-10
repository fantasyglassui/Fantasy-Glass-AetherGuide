-- Pre-raid gear planner: candidates from the Endgame pack, ranked by your role's stat weights.
-- Run from the repo root: lua5.1 tests/pre_raid_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "EndgameProgress.lua", "PreRaid.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local PR = Engine.PreRaid
print("AetherGuide pre-raid planner")

test("best per slot and the plan, easiest first", function()
    local by = PR.BySlot({
        { id = 1, slot = "Head", score = 10, e = 2 }, { id = 2, slot = "Head", score = 12, e = 4 },
        { id = 3, slot = "Head", score = 8, e = 1 }, { id = 4, slot = "Head", score = 5, e = 1 },
        { id = 5, slot = "Finger", score = 6, e = 2 }, { id = 6, slot = "Finger", score = 7, e = 3 },
        { id = 7, slot = "Neck", score = 0, e = 1 },
    })
    eq(#by.Head, 3, "three per slot"); eq(by.Head[1].id, 2, "best score first"); eq(by.Neck, nil, "no score, no slot")
    local plan = PR.Plan(by)
    eq(#plan, 3, "head plus two rings")
    eq(plan[1].id, 5, "dungeon ring first"); eq(plan[2].id, 6, "UBRS ring"); eq(plan[3].id, 2, "reputation head last")
end)

test("faction-only quest rewards", function()
    eq(PR.ForSide({ side = "Horde" }, "Alliance"), false, "other side")
    eq(PR.ForSide({ side = "Alliance" }, "Alliance"), true, "own side")
    eq(PR.ForSide({}, "Horde"), true, "both")
end)

test("scores from the game for your class and role", function()
    Engine:RegisterPackData("preraid", { [100] = { e = 1, src = "Test" }, [101] = { e = 2, src = "Boss, Dungeon" },
        [102] = { e = 1, src = "quest: Other side", side = "Horde" } })
    local info = {
        [100] = { equipLoc = "INVTYPE_HEAD", classID = 4, sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 20 } },
        [101] = { equipLoc = "INVTYPE_HEAD", classID = 4, sub = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 30 } },
        [102] = { equipLoc = "INVTYPE_HEAD", classID = 4, sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 99 } },
    }
    local function id(v) return tonumber(tostring(v):match("(%d+)")) end
    C_Item = {
        GetItemInfoInstant = function(v) local i = info[id(v)]; if i then return id(v), "", "", i.equipLoc, 0, i.classID, i.sub end end,
        GetItemInfo = function(v) if info[id(v)] then return "x", "item:" .. id(v) end end,
        GetItemStats = function(v) return info[id(v)] and info[id(v)].stats end,
    }
    local rows, waiting = PR:Rows("class")
    eq(waiting, 0, "all loaded")
    eq(#rows, 2, "the Horde reward left out")
    eq(PR.BySlot(rows).Head[1].id, 100, "strength beats intellect for a warrior")
    local items = PR:Items("melee")
    assert(items[1].text:find("melee damage", 1, true), items[1].text)
    local text = {}
    for _, it in ipairs(items) do text[#text + 1] = it.text end
    text = table.concat(text, "\n")
    assert(text:find("quest: Test", 1, true), text)
    C_Item = nil
end)

H.done()
