-- 8.1 phase 07: materials across your characters (8062) and spare
-- materials (8068).
-- Run from the repo root: lua5.1 tests/material_planner_test.lua
local H = dofile("tests/prof81_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local MP, PD, WS = E.MaterialPlanner, E.ProfData, E.Workshop
print("AetherGuide 8.1 materials across characters")

local function chars()
    return {
        ["Me-Realm"] = { name = "Me", realm = "Realm", faction = "Alliance", bags = { [1] = 2, [2589] = 10 }, needs = { [1] = 10, [2589] = 4 } },
        ["Bo-Realm"] = { name = "Bo", realm = "Realm", faction = "Alliance", bags = { [1] = 4 }, bank = { [1] = 2 }, needs = { [1] = 1 } },
        ["Cy-Realm"] = { name = "Cy", realm = "Realm", faction = "Alliance", bags = { [1] = 4, [2] = 9 }, needs = { [2] = 12 } },
        ["Di-Other"] = { name = "Di", realm = "Other", faction = "Alliance", bags = { [1] = 50 } },
        ["Ho-Realm"] = { name = "Ho", realm = "Realm", faction = "Horde", bags = { [1] = 50, [2] = 50 } },
    }
end

test("needs merge reservations and orders, and keep the biggest when capped", function()
    local n = MP.NeedsFrom({ [1] = { need = 5 }, [2] = { need = 1 }, [3] = { need = 0 } }, { [1] = 2, [4] = 9 }, 2)
    eq(n[1], 7, "reserved and ordered add up")
    eq(n[4], 9, "an order's material")
    eq(n[2], nil, "the smallest goes over the cap")
    eq(n[3], nil, "nothing needed isn't kept")
end)

test("mail comes from spare beyond each holder's own needs, biggest first, same realm and side only", function()
    local plan = MP.Coordinate(chars(), "Me-Realm")
    eq(#plan.chars, 2, "you and Cy are short")
    local mine = plan.chars[1]
    eq(mine.key, "Me-Realm", "you first")
    eq(mine.short[1].short, 8, "eight short of item 1")
    local got = {}
    for _, m in ipairs(plan.mails) do got[m.fromName .. ">" .. m.toName .. ":" .. m.id] = m.n end
    eq(got["Bo>Me:1"], 5, "Bo keeps one for himself and has five spare")
    eq(got["Cy>Me:1"], 3, "Cy sends the rest")
    eq(got["Di>Me:1"], nil, "another realm isn't asked")
    eq(got["Ho>Me:1"], nil, "the other side isn't asked")
    eq(plan.chars[2].short[1].mailed, 0, "nobody has spare of item 2")
    local lines = MP.CoordinateLines(plan, "Me-Realm", function(id) return "item" .. id end)
    eq(H.has(lines, "Bo to you: 5 item1"), true, "mail line")
    eq(H.has(lines, "Cy: short of item2 3"), true, "another character's shortage")
end)

test("your live bags count instead of the saved ones, and no needs means no plan", function()
    local plan = MP.Coordinate(chars(), "Me-Realm", function(key, id) if key == "Me-Realm" and id == 1 then return 10 end end)
    eq(plan.chars[1].key, "Cy-Realm", "you hold enough now")
    local none = MP.Coordinate({ ["Me-Realm"] = { name = "Me", bags = { [1] = 1 } } }, "Me-Realm")
    eq(#none.chars + #none.mails, 0, "nothing to do")
end)

test("uses of a material: skill-ups first, then your crafts, other professions and selling", function()
    local uses = MP.UsesIndex(PD.data.recipes, { Cooking = { [900] = { name = "Stew", r = { [2589] = 1 } } } })
    eq(#uses[2589], 2, "a pack recipe and one from your window")
    local team = { { key = "Me-Realm", name = "Me", profs = { Tailoring = 10 } }, { key = "Bo-Realm", name = "Bo", profs = { Cooking = 50 } } }
    local ways = MP.UsesOf(2589, uses, team, { auction = 120, merchant = 10 }, "Me-Realm")
    eq(ways[1].kind, "skill", "skill-up first")
    eq(ways[1].text:find("Bolt A", 1, true) ~= nil, true, "names the recipe")
    eq(ways[2].kind, "craft", "Bo's cooking recipe")
    eq(ways[2].text:find("mail it to Bo", 1, true) ~= nil, true, "mail it to the alt")
    eq(ways[#ways].kind, "sell", "selling last")
    local other = MP.UsesOf(2840, uses, team, {}, "Me-Realm")
    eq(other[1].kind, "trade", "nobody does blacksmithing: trade it")
    eq(other[1].text:find("Blacksmithing", 1, true) ~= nil, true, "names the profession")
    local grey = MP.UsesOf(2589, uses, { { key = "Me-Realm", name = "Me", profs = { Tailoring = 45 } } }, nil, "Me-Realm")
    eq(grey[1].kind, "craft", "grey at 45: no skill from it")
end)

test("spare materials: what's held beyond needs, yours first, materials only", function()
    local isMat = function(id) return id == 1 or id == 2589 or id == 2 end
    local list = MP.Surplus(chars(), "Me-Realm", isMat, false)
    eq(list[1].key, "Me-Realm", "yours first")
    eq(list[1].id, 2589, "ten held, four needed")
    eq(list[1].n, 6, "six spare")
    local mine = MP.Surplus(chars(), "Me-Realm", isMat, true)
    eq(#mine, 1, "only yours, and item 1 is short not spare")
    eq(#MP.Surplus(chars(), "Me-Realm", function() return false end, false), 0, "nothing that isn't a material")
end)

test("this character's note: its projects' needs, kept with its bags", function()
    AetherGuideDB.profChars = {}
    E.CraftProjects.ReservedNow = function() return { [2589] = { n = 1, need = 6, why = {} } } end
    local needs = MP:Publish()
    eq(needs[2589], 6, "noted")
    eq(AetherGuideDB.profChars["Me-Realm"].needs[2589], 6, "saved account-wide")
    E.CraftProjects.ReservedNow = function() return {} end
    eq(MP:Publish(), nil, "nothing needed: no note")
    eq(AetherGuideDB.profChars["Me-Realm"].needs, nil, "cleared")
end)

test("the pages and words run", function()
    AetherGuideDB.profChars = chars()
    E.CraftProjects.ReservedNow = function() return { [1] = { n = 2, need = 10, why = {} } } end
    local rows = WS:Rows("altmats", {}, function() end)
    eq(H.has(H.texts(rows), "Bo to you"), true, "mail suggested")
    local lines = H.capture(function() WS:Command("surplus all") end)
    eq(#lines > 0, true, "surplus in chat")
    lines = H.capture(function() WS:Command("alts") end)
    eq(H.has(lines, "Materials across your characters"), true, "alts in chat")
    AetherGuideDB.profChars = {}
    E.CraftProjects.ReservedNow = function() return {} end
    rows = WS:Rows("altmats", {}, function() end)
    eq(H.has(H.texts(rows), "None of your characters has a crafting project"), true, "nothing planned yet")
end)

H.done()
