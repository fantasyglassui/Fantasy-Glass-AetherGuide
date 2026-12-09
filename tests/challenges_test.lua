-- Self-found and other challenges (Challenges.lua).
-- Run from the repo root: lua5.1 tests/challenges_test.lua
local H = dofile("tests/harness.lua")({ "Pace.lua", "RunHistory.lua", "Challenges.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Ch = Engine.Challenges
print("Challenges tests")

AetherGuideCharDB = AetherGuideCharDB or {}
AetherGuideDB = AetherGuideDB or {}
local quiet = function(fn) local p = print; print = function() end; local ok, err = pcall(fn); print = p; assert(ok, err) end

test("self-found starts clean and breaks once", function()
    quiet(function() Ch:StartSelfFound() end)
    eq(Ch:SelfFound().broken, nil, "clean")
    quiet(function() eq(Ch:Break("bought on the auction house"), true, "broke") end)
    quiet(function() eq(Ch:Break("traded"), false, "only once") end)
    eq(Ch:SelfFound().broken, "bought on the auction house", "why")
    Ch:StopSelfFound()
    eq(Ch:SelfFound(), nil, "stopped")
end)

test("a finished trade breaks it", function()
    quiet(function() Ch:StartSelfFound() end)
    ERR_TRADE_COMPLETE = "Trade complete."
    quiet(function() fire("UI_INFO_MESSAGE", 0, "Trade complete.") end)
    eq(Ch:SelfFound().broken ~= nil, true, "broken")
    Ch:StopSelfFound()
end)

test("mail: only from a player, with something in it", function()
    local mails = {
        { nil, nil, "Bob", "hi", 100, 0, 1, nil, false, false, false, true, false },
        { nil, nil, "Auction House", "sold", 500, 0, 1, nil, false, false, false, false, false },
        { nil, nil, "Bob", "just words", 0, 0, 1, nil, false, false, false, true, false },
    }
    GetInboxHeaderInfo = function(i) return unpack(mails[i]) end
    eq(Ch.FromPlayer(1), true, "player money")
    eq(Ch.FromPlayer(2), false, "auction house mail")
    eq(Ch.FromPlayer(3), false, "nothing in it")
end)

test("buy steps get a note with self-found on", function()
    local function has(step)
        for _, line in ipairs(Engine:GetNoteLines(step)) do
            if line:find("Self-found", 1, true) then return true end
        end
        return false
    end
    eq(has({ action = "BUY", itemId = 1 }), false, "off: no note")
    quiet(function() Ch:StartSelfFound() end)
    eq(has({ action = "BUY", itemId = 1 }), true, "on: note")
    eq(has({ action = "ACCEPT", questId = 1 }), false, "not on other steps")
    Ch:StopSelfFound()
end)

test("deaths and deathless dungeons", function()
    local d = Ch:Data()
    d.deaths = 0
    fire("PLAYER_DEAD")
    eq(d.deaths, 1, "counted")
    Ch:OnRun({ name = "The Deadmines", seconds = 1800, deaths = 0 })
    Ch:OnRun({ name = "Wailing Caverns", seconds = 1800, deaths = 2 })
    Ch:OnRun({ name = "The Deadmines", seconds = 1500, deaths = 0 })
    eq(d.deathless["The Deadmines"], 1500, "best deathless time")
    eq(d.deathless["Wailing Caverns"], nil, "not deathless")
end)

test("level times: yours and the best on any character", function()
    local asked = 0
    RequestTimePlayed = function() asked = asked + 1 end
    eq(Ch:OnLevel(11), false, "not a milestone")
    eq(Ch:OnLevel(10), true, "milestone")
    eq(asked, 1, "asked the game")
    Ch:OnPlayed(7200)
    eq(Ch:Data().played[10], 7200, "noted")
    eq(Ch:Best()[10], 7200, "best")
    Ch:OnPlayed(100)
    eq(Ch:Data().played[10], 7200, "only when asked")
    local lines = Ch:Lines()
    eq(#lines, 3 + #Ch.MILESTONES, "checklist rows")
end)

H.done()
