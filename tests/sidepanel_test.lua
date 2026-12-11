-- 5.0 #103 (SidePanel.lua): the side panel fits what you're doing.
-- Run from the repo root: lua5.1 tests/sidepanel_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("SidePanel.lua"))("AetherGuide", {})
local SP = Engine.SidePanel
print("AetherGuide side panel")

test("the context follows what you're doing", function()
    eq(SP.Context({}), "questing", "nothing special")
    eq(SP.Context({ stepAction = "COMPLETE", stepMap = 1429, playerMap = 1429, distance = 200 }), "questing", "step nearby")
    eq(SP.Context({ instanceType = "party", tradeSkillOpen = true, onTaxi = true }), "dungeon", "a dungeon comes first")
    eq(SP.Context({ instanceType = "pvp" }), "questing", "a battleground is not a dungeon")
    eq(SP.Context({ tradeSkillOpen = true, onTaxi = true }), "crafting", "profession window open")
    eq(SP.Context({ onTaxi = true, stepAction = "CRAFT" }), "traveling", "on a flight")
    eq(SP.Context({ stepAction = "SKILL_TARGET", stepMap = 1, playerMap = 2 }), "crafting", "skill target step")
    eq(SP.Context({ stepAction = "CRAFT" }), "crafting", "craft step")
    eq(SP.Context({ stepAction = "COMPLETE", stepMap = 1429, playerMap = 1411 }), "traveling", "step in another zone")
    eq(SP.Context({ stepAction = "COMPLETE", stepMap = 1429, playerMap = 1429, distance = SP.FAR + 1 }), "traveling", "step far off")
end)

test("each context has its own tools", function()
    local function Words(rows)
        local out = {}
        for _, r in ipairs(rows) do if r.word then out[#out + 1] = r.word end end
        return table.concat(out, ",")
    end
    eq(Words(SP.Rows("questing", {})), "now", "no other spot")
    eq(Words(SP.Rows("questing", { hasAlt = true, logUsed = 19, logMax = 20 })), "now,alt,tidy", "other spot and a full log")
    eq(Words(SP.Rows("questing", { logUsed = 5, logMax = 20 })), "now", "room in the log")
    eq(SP.Rows("questing", { logUsed = 5, logMax = 20 })[2].text, "Quest log: 5 of 20", "log line")
    eq(Words(SP.Rows("dungeon", { role = "Tank", isTank = true })), "dungeonplan,bosses,bosscard,tanktips,checklist,dungeonatlas", "tank")
    eq(Words(SP.Rows("questing", { afterRun = true, briefing = true })), "now,afterrun,briefing", "after a run, before the next")
    eq(Words(SP.Rows("crafting", {})), "nextcraft,shoplist", "crafting")
    eq(Words(SP.Rows("crafting", { projectLine = "Project Bags: 50%" })), "nextcraft,shoplist,project", "crafting with a project")
    local travel = SP.Rows("traveling", { pathText = "Path checked" })
    eq(Words(travel), "flights,bind", "traveling")
    eq(travel[#travel].text, "Path checked", "path line")
    eq(SP.Context({ shopOpen = true, stepMap = 1, playerMap = 2 }), "trading", "a vendor or the auction house is open")
    eq(SP.Context({ shopOpen = true, tradeSkillOpen = true }), "crafting", "the profession window comes first")
    eq(Words(SP.Rows("trading", { spending = true, sellLine = "3 to a vendor" })), "sellplan,wealth,expenses", "trading")
    eq(Words(SP.Rows("trading", {})), "sellplan,wealth", "no spending record")
end)

test("off by default; Refresh does nothing while off", function()
    eq(Engine:GetSetting("sidePanel"), false, "default off")
    eq(SP:Refresh(), nil, "off")
end)

H.done()
