-- Favorite and recently used guides.
-- Run from the repo root: lua5.1 tests/guide_lists_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "GuideLists.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local GL = Engine.GuideLists
print("AetherGuide favorite and recent guides")

test("recent list keeps the newest first, no repeats, five at most", function()
    local list = {}
    for _, id in ipairs({ "a", "b", "c", "a", "d", "e", "f" }) do GL.Push(list, id, 5) end
    eq(table.concat(list, ","), "f,e,d,a,c", "order")
end)

local a = H.newGuide({ H.at("ACCEPT", { questId = 1 }) })
local b = H.newGuide({ H.at("ACCEPT", { questId = 2 }) })
local c = H.newGuide({ H.at("ACCEPT", { questId = 3 }) })

test("picking guides fills the recent list", function()
    Engine:SelectGuide(a.id, 1)
    Engine:SelectGuide(b.id, 1)
    local _, recent = GL:Top()
    eq(recent[1].id, b.id, "newest first"); eq(recent[2].id, a.id, "then the one before")
end)

test("a favorite is listed once, in favorites", function()
    eq(GL:ToggleFavorite(a.id), true, "starred")
    local fav, recent = GL:Top()
    eq(#fav, 1, "one favorite"); eq(fav[1].id, a.id, "a")
    for _, g in ipairs(recent) do assert(g.id ~= a.id, "not in recent too") end
    eq(GL:ToggleFavorite(a.id), false, "unstarred")
end)

test("guides that are gone are left out", function()
    AetherGuideDB.favoriteGuides["no_such_guide"] = true
    local fav = GL:Top()
    for _, g in ipairs(fav) do assert(g.id ~= "no_such_guide", "dropped") end
end)

H.done()
