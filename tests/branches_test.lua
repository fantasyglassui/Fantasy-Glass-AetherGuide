-- Routes that branch (#82) and choose your path (#44): profession, choice and rep fields.
-- Run from the repo root: lua5.1 tests/branches_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at, fire = H.test, H.eq, H.Engine, H.at, H.fire
local B = Engine.Branches
print("AetherGuide branches tests")

-- Professions the modern way (GetProfessions / GetProfessionInfo).
local profs = {}
function GetProfessions() return profs[1] and 1 or nil, profs[2] and 2 or nil, nil, profs[4] and 4 or nil, nil end
function GetProfessionInfo(i)
    local p = profs[i]
    if not p then return nil end
    return p.name, 0, p.rank, 300, 0, 0, p.line
end
local function setProfs(list)
    for k in pairs(profs) do profs[k] = nil end
    for k, v in pairs(list) do profs[k] = v end
    B:ReadProfessions()
end

test("profession: shown only to characters who have it", function()
    setProfs({})
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Mining" })), false, "no professions")
    setProfs({ [1] = { name = "Mining", rank = 40, line = 186 } })
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Mining" })), true, "miner")
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Herbalism" })), false, "not a herbalist")
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = { "Herbalism", "Mining" } })), true, "list: any one")
end)

test("profession: minSkill, and other client languages by skill line", function()
    setProfs({ [1] = { name = "Bergbau", rank = 60, line = 186 }, [4] = { name = "Angeln", rank = 150, line = 356 } })
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Mining", minSkill = 50 })), true, "60 >= 50")
    -- Not enough skill yet: the step still shows, and waits.
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Mining", minSkill = 75 })), true, "60 < 75 still shown")
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Fishing", minSkill = 150 })), true, "fishing")
end)

test("minSkill: with the profession but not the skill, the step waits; without it, it's hidden", function()
    setProfs({ [1] = { name = "Mining", rank = 60, line = 186 } })
    local waiting = at("ACCEPT", { questId = 7001, profession = "Mining", minSkill = 75 })
    eq(Engine:IsStepApplicable(waiting), true, "shown")
    eq(Engine:QuestAvailability(waiting), "wait", "waits for the skill")
    eq(Engine:IsWaitingForSkill(waiting), true, "waiting")
    local line = table.concat(Engine:GetNoteLines(waiting, nil, 1), "\n")
    assert(line:find("Needs Mining 75", 1, true) and line:find("you have 60", 1, true), line)
    eq(Engine:QuestAvailability(at("ACCEPT", { questId = 7002, profession = "Mining", minSkill = 50 })), "ok", "enough skill")
    local herb = at("ACCEPT", { questId = 7003, profession = "Herbalism", minSkill = 1 })
    eq(Engine:IsStepApplicable(herb), false, "no herbalism: hidden")
    -- A list: the best of the ones you have counts.
    eq(Engine:QuestAvailability(at("ACCEPT", { questId = 7004, profession = { "Herbalism", "Mining" }, minSkill = 75 })),
        "wait", "list waits")
    -- Skill reached: carries on.
    setProfs({ [1] = { name = "Mining", rank = 80, line = 186 } })
    eq(Engine:QuestAvailability(waiting), "ok", "skill reached")
    eq(#Engine:GetNoteLines(waiting, nil, 1), 0, "no note line")
end)

test("minSkill: a gathering stop (TRAVEL) is left out until the skill is reached", function()
    setProfs({ [1] = { name = "Mining", rank = 60, line = 186 } })
    local stop = at("TRAVEL", { profession = "Mining", minSkill = 65 })
    eq(Engine:IsStepApplicable(stop), false, "can't gather there yet")
    setProfs({ [1] = { name = "Mining", rank = 70, line = 186 } })
    eq(Engine:IsStepApplicable(stop), true, "now you can")
end)

test("minSkill: smart order holds at a waiting pickup instead of skipping it", function()
    setProfs({ [1] = { name = "Mining", rank = 60, line = 186 } })
    local g = H.newGuide({
        at("ACCEPT", { questId = 7101, profession = "Mining", minSkill = 75 }),
        at("TURNIN", { questId = 7101 }),
        at("TRAVEL", { x = 90, y = 90 }),
    })
    Engine:SelectGuide(g.id)
    eq(H.activeIdx(), 1, "stays on the waiting pickup")
end)

test("profession: older clients that list skills instead", function()
    local gp, gpi = GetProfessions, GetProfessionInfo
    GetProfessions, GetProfessionInfo = nil, nil
    local lines = { { "Professions", 1 }, { "Skinning", nil, nil, 90 } }
    GetNumSkillLines = function() return #lines end
    GetSkillLineInfo = function(i) local l = lines[i]; return l[1], l[2], l[3], l[4] end
    B:ReadProfessions()
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Skinning", minSkill = 75 })), true, "skinner")
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Mining" })), false, "no mining")
    GetProfessions, GetProfessionInfo, GetNumSkillLines, GetSkillLineInfo = gp, gpi, nil, nil
    -- No profession API at all: profession steps stay hidden, nothing errors.
    GetProfessions, GetProfessionInfo = nil, nil
    B:ReadProfessions()
    eq(Engine:IsStepApplicable(at("ACCEPT", { profession = "Mining" })), false, "no API")
    GetProfessions, GetProfessionInfo = gp, gpi
end)

test("rep: needs that standing or better (modern and older API)", function()
    local standing = { [72] = 5 }
    C_Reputation = { GetFactionDataByID = function(id) return standing[id] and { factionID = id, reaction = standing[id] } or nil end }
    eq(Engine:IsStepApplicable(at("ACCEPT", { rep = { factionId = 72, standing = 5 } })), true, "friendly")
    eq(Engine:IsStepApplicable(at("ACCEPT", { rep = { factionId = 72, standing = 6 } })), false, "not honored")
    eq(Engine:IsStepApplicable(at("ACCEPT", { rep = { factionId = 999, standing = 4 } })), false, "unknown faction")
    C_Reputation = nil
    GetFactionInfoByID = function(id) if id == 72 then return "Stormwind", "", 7 end end
    eq(Engine:IsStepApplicable(at("ACCEPT", { rep = { factionId = 72, standing = 6 } })), true, "older API")
    GetFactionInfoByID = nil
end)

local function choiceGuide()
    local g = {
        id = "branch_choice", title = "Branching", faction = "Alliance",
        choices = { { group = "20-25", text = "Where to go at 20", options = {
            { id = "darkshore", text = "Darkshore" }, { id = "westfall", text = "Westfall" } } } },
        steps = {
            at("ACCEPT", { questId = 501 }),
            at("ACCEPT", { questId = 502, choice = "darkshore" }),
            at("ACCEPT", { questId = 503, choice = "westfall" }),
            at("ACCEPT", { questId = 504, choice = { "westfall", "darkshore" } }),
            at("ACCEPT", { questId = 505, choice = "typo" }),
        },
    }
    assert(Engine:RegisterGuide(g))
    return g
end

test("choice: first option is the default, picks are saved per character", function()
    local g = choiceGuide()
    eq(B:GetChoice(g, "20-25"), "darkshore", "default")
    eq(Engine:IsStepApplicable(g.steps[2]), true, "darkshore step shown")
    eq(Engine:IsStepApplicable(g.steps[3]), false, "westfall step hidden")
    eq(Engine:IsStepApplicable(g.steps[4]), true, "either")
    eq(Engine:IsStepApplicable(g.steps[5]), true, "unknown option id never hides a step")
    eq(B:SetChoice(g, "20-25", "westfall"), true, "set")
    eq(AetherGuideCharDB.routeChoices.branch_choice["20-25"], "westfall", "saved in the character's data")
    eq(AetherGuideDB.routeChoices, nil, "not in the account's data")
    eq(Engine:IsStepApplicable(g.steps[2]), false, "darkshore step hidden now")
    eq(Engine:IsStepApplicable(g.steps[3]), true, "westfall step shown")
    eq(B:SetChoice(g, 1, 1), true, "by number")
    eq(B:GetChoice(g, "20-25"), "darkshore", "back to darkshore")
    eq(B:SetChoice(g, "20-25", "nowhere"), false, "unknown option")
end)

test("choice: changing the path moves the tracker off a step that's gone", function()
    local g = Engine:GetGuide("branch_choice")
    AetherGuideDB.smartOrder = false
    Engine:SelectGuide(g.id, 2)
    eq(H.activeIdx(), 2, "on the darkshore step")
    B:SetChoice(g, "20-25", "westfall")
    eq(H.activeIdx(), 3, "moved to the westfall step")
    AetherGuideDB.smartOrder = true
end)

test("choice: picking the path you're already on changes nothing", function()
    local g = Engine:GetGuide("branch_choice")
    B:SetChoice(g, "20-25", "westfall")
    Engine:SelectGuide(g.id, 4)                       -- picked by hand: stays in focus
    local fired = 0
    Engine:RegisterCallback("ROUTE_CHOICE_CHANGED", function() fired = fired + 1 end)
    eq(B:SetChoice(g, "20-25", "westfall"), true, "still a valid pick")
    eq(H.activeIdx(), 4, "same step")
    eq(Engine.holdFocus, true, "still held")
    eq(fired, 0, "no change announced")
    Engine.holdFocus = false
end)

test("choice: a guide with choices is announced once, /ag path lists them", function()
    AetherGuideCharDB.routeChoices = {}
    local g = {
        id = "branch_announce", title = "Announce", faction = "Alliance",
        choices = { { group = "a", text = "Pick one", options = { { id = "x", text = "X" }, { id = "y", text = "Y" } } } },
        steps = { at("ACCEPT", { questId = 601 }), at("ACCEPT", { questId = 602, choice = "y" }) },
    }
    Engine:RegisterGuide(g)
    Engine:HideRouteNotice()
    Engine:SelectGuide(g.id)
    local n = Engine:GetRouteNotice()
    eq(n and n.id, "choices", "notice shown")
    assert(n.text:find("Pick one: X", 1, true), "says the current pick: " .. n.text)
    n.buttons[1].fn() -- Keep
    eq(AetherGuideCharDB.routeChoices.branch_announce.a, "x", "keeping saves the pick")
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = s end
    Engine.slashCommands.path.fn("a y", "path a y")
    Engine.slashCommands.path.fn("", "path")
    print = realPrint
    eq(B:GetChoice(g, "a"), "y", "/ag path a y")
    assert(table.concat(out, "\n"):find("1. Pick one: Y", 1, true), "lists picks")
end)

test("profession learned mid-route: the route re-checks", function()
    setProfs({})
    local g = H.newGuide({ at("ACCEPT", { questId = 701, profession = "Herbalism" }), at("ACCEPT", { questId = 702 }) })
    Engine:SelectGuide(g.id)
    eq(H.activeIdx(), 2, "herb step hidden")
    profs[1] = { name = "Herbalism", rank = 1, line = 182 }
    fire("SKILL_LINES_CHANGED")
    eq(B:HasProfession("Herbalism"), true, "re-read after the event")
end)

H.done()
