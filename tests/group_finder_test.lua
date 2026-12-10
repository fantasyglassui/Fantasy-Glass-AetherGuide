-- Group finder messages for dungeons and the LFG button (GroupFinder.lua, 4.5).
-- Run from the repo root: lua5.1 tests/group_finder_test.lua
local members = 1
function GetNumGroupMembers() return members end
local opened, posted
function ChatFrame_OpenChat(t) opened = t end
function SendChatMessage() posted = true end
function GetChannelName(n) return n == "LookingForGroup" and 4 or 0 end

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "AdaptiveCatalog.lua", "GroupFinder.lua", "GroupBar.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local GF, GB = Engine.GroupFinder, Engine.GroupBar
print("AetherGuide group finder for dungeons")

test("dungeons come from the guide catalog's walkthroughs", function()
    local d = GF:FindDungeon("deadmines")
    assert(d, "found")
    eq(d.name, "The Deadmines", "name")
    eq(d.min, 16, "min level"); eq(d.max, 21, "max level")
    eq(GF:FindDungeon("no such place"), nil, "unknown")
    eq(GF:FindDungeon(""), nil, "empty")
end)

test("the dungeon message", function()
    eq(GF.DungeonMessage({ name = "The Deadmines", min = 16, max = 21 }, 3, 18), "LF2M The Deadmines (16-21), level 18", "three in the group")
    eq(GF.DungeonMessage({ name = "Somewhere" }, 0, nil), "LF4M Somewhere", "alone, no levels")
end)

test("/ag lfg <dungeon> fills the chat box and never sends", function()
    opened, posted = nil, nil
    Engine.slashCommands.lfg.fn("deadmines")
    eq(opened, "/4 LF4M The Deadmines (16-21), level 10", "chat box")
    eq(posted, nil, "not sent")
end)

test("in a walkthrough, plain /ag lfg uses its dungeon", function()
    opened = nil
    local g = H.newGuide({ H.at("TRAVEL", { note = "Go in" }) })
    g.kind, g.dungeon, g.minLevel, g.maxLevel = "walkthrough", "Wailing Caverns", 17, 24
    Engine:SelectGuide(g.id, 1)
    Engine.slashCommands.lfg.fn("")
    eq(opened, "/4 LF4M Wailing Caverns (17-24), level 10", "walkthrough's dungeon")
end)

test("the LFG button shows on group steps while the group is short", function()
    local g = H.newGuide({ H.at("COMPLETE", { questId = 5, group = 3 }), H.at("ACCEPT", { questId = 6 }) })
    Engine:SelectGuide(g.id, 1)
    local function ids()
        local out = {}
        for _, d in ipairs(GB:Visible()) do out[#out + 1] = d.id end
        return table.concat(out, ",")
    end
    eq(ids(), "lfg", "shown")
    members = 3
    eq(ids(), "", "group is big enough")
    members = 1
    Engine:SelectGuide(g.id, 2)
    eq(ids(), "", "solo step")
end)

H.done()
