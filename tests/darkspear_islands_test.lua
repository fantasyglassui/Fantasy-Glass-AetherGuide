-- Darkspear Islands (Battlegrounds pack 1.2.0): the guide menu knows its
-- reputation guides before the pack loads, and the activity center's
-- Battlegrounds page shows its reputation next to the others, by name.
-- Run from the repo root: lua5.1 tests/darkspear_islands_test.lua
local H = dofile("tests/harness.lua")({ "AdaptiveCatalog.lua", "EndgameProgress.lua", "Adventure.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("Darkspear Islands tests")

local factions = {
    [729] = { "Frostwolf Clan", 5 }, [730] = { "Stormpike Guard", 5 },
    [2798] = { "Darkspear Raiders", 6 }, [2799] = { "Theramore Expeditionary Force", 4 },
}
C_Reputation = { GetFactionDataByID = function(id)
    local f = factions[id]
    return f and { name = f[1], reaction = f[2], currentReactionThreshold = 0, nextReactionThreshold = 3000, currentStanding = 1200 }
end }
Engine.LoadAdaptivePack = function() return true end

local function pvpRows()
    local rows = {}
    Engine.Adventure:Rows("pvp", rows, function() end, function() end)
    local text = {}
    for _, r in ipairs(rows) do text[#text + 1] = r.text end
    return table.concat(text, "\n")
end

test("the catalog has both Darkspear Islands reputation guides", function()
    for faction, name in pairs({ Horde = "Darkspear Raiders", Alliance = "Theramore Expeditionary Force" }) do
        local g = Engine.AdaptiveCatalog["bg_" .. faction:lower() .. "_darkspear_reputation"]
        assert(g, faction .. " guide in the catalog")
        eq(g.title, "Darkspear Islands reputation (" .. name .. ")", "title")
        eq(g.faction, faction, "faction")
        eq(g.pack, "battlegrounds", "pack")
        eq(g.addon, "AetherGuide_Battlegrounds", "add-on")
        eq(g.minLevel, 30, "from level 30")
        eq(g.maxLevel, 60, "to 60")
    end
end)

test("Horde page: Darkspear Raiders, named, with its standing", function()
    H.player.faction = "Horde"
    local text = pvpRows()
    assert(text:find("Darkspear Raiders: Honored (1200/3000)", 1, true), text)
    assert(text:find("Frostwolf Clan: Friendly", 1, true), text)
    assert(not text:find("Theramore", 1, true), "no Alliance reputation")
end)

test("Alliance page: Theramore Expeditionary Force", function()
    H.player.faction = "Alliance"
    local text = pvpRows()
    assert(text:find("Theramore Expeditionary Force: Neutral", 1, true), text)
    assert(not text:find("Darkspear Raiders", 1, true), "no Horde reputation")
end)

test("a reputation the game hasn't shown yet is left out", function()
    H.player.faction = "Horde"
    factions[2798] = nil
    assert(not pvpRows():find("Darkspear", 1, true))
end)

H.done()
