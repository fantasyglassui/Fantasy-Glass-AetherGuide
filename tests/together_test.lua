-- Follow the leader and "What now?".
-- Run from the repo root: lua5.1 tests/together_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "Together.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local TG = Engine.Together
print("AetherGuide together")

test("follow target: same guide, a different step", function()
    eq(TG.FollowTarget({ guideId = "g", idx = 12 }, "g", 8), 12, "go to 12")
    eq(TG.FollowTarget({ guideId = "g", idx = 8 }, "g", 8), nil, "already there")
    eq(TG.FollowTarget({ guideId = "other", idx = 12 }, "g", 8), nil, "other guide")
    eq(TG.FollowTarget(nil, "g", 8), nil, "no leader")
end)

test("the tracker follows the leader when it's on", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 1 }), H.at("ACCEPT", { questId = 2 }), H.at("ACCEPT", { questId = 3 }) })
    Engine:SelectGuide(g.id, 1)
    TG.LeaderName = function() return "Lead" end
    Engine.Party.members = { Lead = { guideId = g.id, idx = 3 } }
    eq(TG:Follow(), false, "off by default")
    Engine:SetSetting("followLeader", true)
    Engine:FireEvent("PARTY_STATUS", "Lead", Engine.Party.members.Lead)
    eq(H.activeIdx(), 3, "followed")
    Engine:SetSetting("followLeader", false)
end)

test("how far the time takes you, counting only your steps", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 10 }), H.at("ACCEPT", { questId = 11, class = "MAGE" }),
        H.at("ACCEPT", { questId = 12 }), H.at("ACCEPT", { questId = 13 }), H.at("ACCEPT", { questId = 14 }) })
    local idx, n = TG.Reach(g, 1, 60, 3) -- 3 steps in 3 minutes at 60 an hour
    eq(n, 3, "three steps"); eq(idx, 5, "steps 3, 4 and 5: the mage step doesn't count")
    idx, n = TG.Reach(g, 1, 60, 100)
    eq(n, 3, "only three left"); eq(idx, 5, "the last one")
end)

test("/ag now runs", function()
    assert(pcall(Engine.slashCommands.now.fn, "45"), "runs")
end)

H.done()
