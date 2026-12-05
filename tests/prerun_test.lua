-- Pre-run quest checklist.
-- Run from the repo root: lua5.1 tests/prerun_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PreRun.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local PR = Engine.PreRun
print("AetherGuide pre-run checklist")

test("dungeon names match loosely", function()
    eq(PR.Matches("The Deadmines", "deadmines"), true, "no 'the', any case")
    eq(PR.Matches("Wailing Caverns", "wailing"), true, "start of the name")
    eq(PR.Matches("Wailing Caverns", "deadmines"), false, "other dungeon")
    eq(PR.Matches(nil, "x"), false, "no dungeon")
end)

test("only quests you can still pick up are listed", function()
    H.newGuide({
        H.at("ACCEPT", { questId = 801, dungeon = "The Deadmines", note = "Accept Red Silk from Bob.", minLevel = 14 }),
        H.at("ACCEPT", { questId = 802, dungeon = "The Deadmines", note = "Accept Oh Brother from Ana." }),
        H.at("ACCEPT", { questId = 803, dungeon = "The Deadmines", note = "Done already." }),
        H.at("ACCEPT", { questId = 804, dungeon = "The Deadmines", class = "MAGE", note = "Mage only." }),
        H.at("ACCEPT", { questId = 805, dungeon = "Wailing Caverns", note = "Other dungeon." }),
    })
    H.onQuest[802] = true
    H.completedQuests[803] = true
    local list = PR:Missing("deadmines")
    eq(#list, 1, "only Red Silk"); eq(list[1].questId, 801, "801")
    H.onQuest[802], H.completedQuests[803] = nil, nil
end)

test("/ag prerun runs", function()
    assert(pcall(Engine.slashCommands.prerun.fn, "deadmines"), "named")
    assert(pcall(Engine.slashCommands.prerun.fn, ""), "no name")
end)

H.done()
