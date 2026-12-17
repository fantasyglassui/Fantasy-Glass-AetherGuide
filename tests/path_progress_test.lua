-- Each route path keeps its own place (Branches.lua): switching a guide's
-- path saves where you were on the old one, comes back there when you switch
-- back, and on a path you haven't played starts where the paths part, without
-- undoing anything you've done.
-- Run from the repo root: lua5.1 tests/path_progress_test.lua

-- A save from before paths kept their own place: a path picked, a place in
-- the guide, and no pathProgress at all. It's in place before the add-on
-- loads, the way WoW hands over saved variables.
AetherGuideDB = { smartOrder = false }
AetherGuideCharDB = {
    activeGuideId = "pp_old", stepIndex = 9,
    guideProgress = { pp_old = 9 },
    skippedSteps = {},
    routeChoices = { pp_old = { road = "b" } },
}

local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua",
    "StartAnywhere.lua", "LevelCheck.lua", "Repeatable.lua", "CampaignLoader.lua" })
local test, eq, Engine, at, fire = H.test, H.eq, H.Engine, H.at, H.fire
local B = Engine.Branches
local done, onQuest = H.completedQuests, H.onQuest
print("AetherGuide per-path progress tests")

-- 1-2 shared, 3-6 path a, 7-10 path b, 11-12 shared again.
local function pathGuide(id, extra)
    local g = {
        id = id, title = id, category = "Complete Campaign (12-60)", faction = "Alliance",
        choices = { { group = "road", text = "Which road", options = {
            { id = "a", text = "Road A" }, { id = "b", text = "Road B" } } } },
        steps = {
            at("ACCEPT", { questId = 9001 }),
            at("TURNIN", { questId = 9001 }),
            at("ACCEPT", { questId = 9101, choice = "a" }),
            at("TURNIN", { questId = 9101, choice = "a" }),
            at("ACCEPT", { questId = 9102, choice = "a" }),
            at("TURNIN", { questId = 9102, choice = "a" }),
            at("ACCEPT", { questId = 9201, choice = "b" }),
            at("TURNIN", { questId = 9201, choice = "b" }),
            at("ACCEPT", { questId = 9202, choice = "b" }),
            at("TURNIN", { questId = 9202, choice = "b" }),
            at("ACCEPT", { questId = 9301 }),
            at("TURNIN", { questId = 9301 }),
        },
    }
    for k, v in pairs(extra or {}) do g[k] = v end
    assert(Engine:RegisterGuide(g))
    return g
end

local function clearQuests()
    for k in pairs(done) do done[k] = nil end
    for k in pairs(onQuest) do onQuest[k] = nil end
    Engine.completedQuests = {}
end
local function finish(...)
    for _, q in ipairs({ ... }) do done[q] = true end
    Engine:EvaluateProgress()
end
local function fresh(g)
    clearQuests()
    local cdb = AetherGuideCharDB
    if cdb.routeChoices then cdb.routeChoices[g.id] = nil end
    if type(cdb.pathProgress) == "table" then cdb.pathProgress[g.id] = nil end
    cdb.guideProgress[g.id] = nil
    if cdb.skippedSteps then cdb.skippedSteps[g.id] = nil end
    Engine.holdFocus = false
    Engine:SelectGuide(g.id)
end
local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deepcopy(v) end
    return out
end

local G = pathGuide("pp_main")

test("migration: an old save (no per-path places) keeps its place and picks", function()
    local g = pathGuide("pp_old")
    clearQuests()
    eq(B:GetChoice(g, "road"), "b", "saved pick kept")
    Engine:SelectGuide(g.id)
    eq(H.activeIdx(), 9, "saved place kept")
    finish(9001, 9201)
    -- Switch to the other road and back: the old place is still there.
    B:SetChoice(g, "road", "a")
    eq(H.activeIdx(), 3, "road a starts where the roads part")
    B:SetChoice(g, "road", "b")
    eq(H.activeIdx(), 9, "back on road b, where you were")
    eq(type(AetherGuideCharDB.pathProgress), "table", "per-path places saved for the character")
    eq(AetherGuideDB.pathProgress, nil, "not in the account's data")
end)

test("migration: a damaged per-path table doesn't break switching", function()
    local g = pathGuide("pp_junk")
    clearQuests()
    AetherGuideCharDB.pathProgress = { pp_junk = "junk", pp_old = AetherGuideCharDB.pathProgress.pp_old }
    Engine:SelectGuide(g.id)
    finish(9001, 9101)
    eq(H.activeIdx(), 5, "on road a")
    eq(B:SetChoice(g, "road", "b"), true, "switched")
    eq(H.activeIdx(), 7, "road b")
    eq(B:SetChoice(g, "road", "a"), true, "switched back")
    eq(H.activeIdx(), 5, "road a place kept")
    AetherGuideCharDB.pathProgress = "junk"
    eq(B:SetChoice(g, "road", "b"), true, "a broken table is started over")
    eq(H.activeIdx(), 7, "road b")
end)

test("switching paths and back returns to your place on each", function()
    fresh(G)
    finish(9001, 9101)
    eq(H.activeIdx(), 5, "road a, step 5")
    B:SetChoice(G, "road", "b")
    eq(H.activeIdx(), 7, "road b starts at its first step")
    finish(9201)
    eq(H.activeIdx(), 9, "road b, step 9")
    B:SetChoice(G, "road", "a")
    eq(H.activeIdx(), 5, "back on road a where you left it")
    B:SetChoice(G, "road", "b")
    eq(H.activeIdx(), 9, "back on road b where you left it")
end)

test("a path you haven't played: divergence ahead of you, you stay put", function()
    fresh(G)
    eq(H.activeIdx(), 1, "start")
    B:SetChoice(G, "road", "b")
    eq(H.activeIdx(), 1, "the roads part later: nothing moves")
    finish(9001)
    eq(H.activeIdx(), 7, "then road b")
end)

test("a path you haven't played: divergence behind you goes back to it", function()
    -- A guide whose road b steps come before the shared ones you're on.
    local g = pathGuide("pp_behind", { steps = {
        at("ACCEPT", { questId = 9401 }),
        at("ACCEPT", { questId = 9402, choice = "b" }),
        at("ACCEPT", { questId = 9403 }),
        at("ACCEPT", { questId = 9404 }),
    } })
    fresh(g)
    finish(9401, 9403)
    eq(H.activeIdx(), 4, "road a skips step 2")
    B:SetChoice(g, "road", "b")
    eq(H.activeIdx(), 2, "back to road b's step you haven't done")
    eq(done[9403], true, "nothing undone")
    finish(9402)
    eq(H.activeIdx(), 4, "then straight on past what's done")
end)

test("a path you haven't played: divergence behind you, all of it done, you stay", function()
    local g = Engine:GetGuide("pp_behind")
    fresh(g)
    finish(9401, 9402, 9403)
    eq(H.activeIdx(), 4, "on road a")
    B:SetChoice(g, "road", "b")
    eq(H.activeIdx(), 4, "road b's step is done already: stay")
end)

test("done steps stay done: skipped and finished steps count on the other path", function()
    local g = Engine:GetGuide("pp_behind")
    fresh(g)
    -- On road b first: skip its own step, so it counts as done.
    B:SetChoice(g, "road", "b")
    finish(9401)
    eq(H.activeIdx(), 2, "road b's step")
    Engine:SkipStep()
    eq(H.activeIdx(), 3, "skipped")
    B:SetChoice(g, "road", "a")
    finish(9403)
    eq(H.activeIdx(), 4, "road a")
    -- Saved road b place (3) is behind; step 2 is skipped, so it's done.
    B:SetChoice(g, "road", "b")
    eq(H.activeIdx(), 4, "skipped step stays skipped, place kept")
    eq(Engine:IsStepSkipped(g.id, 2), true, "still skipped")
end)

test("closest task first: switching and back keeps each path's place", function()
    AetherGuideDB.smartOrder = true
    fresh(G)
    finish(9001, 9101)
    eq(H.activeIdx(), 5, "road a")
    B:SetChoice(G, "road", "b")
    eq(H.activeIdx(), 7, "road b")
    finish(9201)
    eq(H.activeIdx(), 9, "road b, step 9")
    B:SetChoice(G, "road", "a")
    eq(H.activeIdx(), 5, "road a")
    B:SetChoice(G, "road", "b")
    eq(H.activeIdx(), 9, "road b")
    AetherGuideDB.smartOrder = false
end)

test("a step you picked by hand keeps focus if it's still on the route", function()
    fresh(G)
    finish(9001, 9101)
    Engine:JumpToStep(1)
    eq(H.activeIdx(), 1, "picked by hand")
    B:SetChoice(G, "road", "b")
    eq(H.activeIdx(), 1, "still there")
    eq(Engine.holdFocus, true, "still held")
    -- A hand-picked step on the road you leave moves.
    Engine:JumpToStep(8)
    eq(H.activeIdx(), 8, "road b step picked")
    B:SetChoice(G, "road", "a")
    eq(H.activeIdx(), 5, "moved to your place on road a")
    Engine.holdFocus = false
end)

test("re-picking the path you're on changes nothing", function()
    fresh(G)
    finish(9001, 9101)
    local before = deepcopy(AetherGuideCharDB.pathProgress)
    B:SetChoice(G, "road", "a")
    eq(H.activeIdx(), 5, "same step")
    eq((AetherGuideCharDB.pathProgress or {}).pp_main, (before or {}).pp_main, "nothing saved")
end)

test("relog: each path's place is still there after logging in again", function()
    fresh(G)
    finish(9001, 9101)
    B:SetChoice(G, "road", "b")
    finish(9201)
    eq(H.activeIdx(), 9, "road b")
    -- Log out and in: the saved table is all that's left.
    AetherGuideCharDB = deepcopy(AetherGuideCharDB)
    Engine.holdFocus = false
    fire("PLAYER_LOGIN")
    eq(H.activeIdx(), 9, "back on road b's place")
    eq(B:GetChoice(G, "road"), "b", "pick kept")
    B:SetChoice(G, "road", "a")
    eq(H.activeIdx(), 5, "road a's place kept over the relog")
end)

test("start anywhere: its path guess saves nothing until you go there", function()
    fresh(G)
    finish(9001, 9101)
    eq(H.activeIdx(), 5, "road a")
    local SA = Engine.StartAnywhere
    -- Road b's quests are the ones done: the guess is road b.
    clearQuests()
    done[9001], done[9201] = true, true
    local r = SA:Evaluate(G)
    eq(r and r.choices and r.choices.road, "b", "guessed road b")
    eq(B:GetChoice(G, "road"), "a", "not saved by guessing")
    eq(((AetherGuideCharDB.pathProgress or {}).pp_main), nil, "no place saved by guessing")
    SA:Apply({ guide = G, idx = 9, choices = { road = "b" } })
    eq(B:GetChoice(G, "road"), "b", "Go there saves the path")
    eq(H.activeIdx(), 9, "and goes there")
    B:SetChoice(G, "road", "a")
    eq(H.activeIdx(), 5, "road a's place was kept")
end)

test("starting a repeatable guide over forgets its per-path places", function()
    local g = pathGuide("pp_repeat", { repeatable = true })
    fresh(g)
    finish(9001, 9101)
    B:SetChoice(g, "road", "b")
    assert(AetherGuideCharDB.pathProgress.pp_repeat, "saved")
    Engine:StartGuideOver(g.id)
    eq(AetherGuideCharDB.pathProgress.pp_repeat, nil, "forgotten")
end)

-- Campaign families loaded on demand (CampaignLoader.lua): a guide whose
-- family isn't loaded keeps its per-path places until it is.
local familyLoaded = false
C_AddOns = {
    IsAddOnLoaded = function(name) return name == "AetherGuide_Campaign_Paths" and familyLoaded end,
    LoadAddOn = function(name)
        if name ~= "AetherGuide_Campaign_Paths" then return false, "MISSING" end
        familyLoaded = true
        pathGuide("pp_lod")
        return true
    end,
}
Engine.CampaignCatalog = { families = { paths = { "pp_lod" } }, byId = { pp_lod = "paths" },
    addons = { paths = "AetherGuide_Campaign_Paths" }, order = { "paths" } }

test("on-demand loading: places for a guide that isn't loaded yet are kept", function()
    clearQuests()
    assert(Engine:SelectGuide("pp_lod"), "loads its family and selects it")
    local g = Engine:GetGuide("pp_lod")
    finish(9001, 9101)
    B:SetChoice(g, "road", "b")
    finish(9201)
    eq(H.activeIdx(), 9, "road b")
    -- Log in again with the family not loaded: the guide isn't there yet.
    Engine:SelectGuide("pp_main")
    Engine:UnregisterGuide("pp_lod")
    familyLoaded = false
    AetherGuideCharDB = deepcopy(AetherGuideCharDB)
    fire("PLAYER_LOGIN")
    eq(type(AetherGuideCharDB.pathProgress.pp_lod), "table", "still saved while not loaded")
    assert(Engine:SelectGuide("pp_lod"), "loaded again when picked")
    g = Engine:GetGuide("pp_lod")
    eq(H.activeIdx(), 9, "road b's place")
    B:SetChoice(g, "road", "a")
    eq(H.activeIdx(), 5, "road a's place after loading again")
end)

-- DEV14: a hand-on keeps the next guide's saved path places (only an
-- explicit restart clears them), so a chapter resumes where you were.
test("chaining into the next guide keeps its saved path places", function()
    local nextG = pathGuide("pp_next")
    local first = H.newGuide({ at("ACCEPT", { questId = 9501 }) })
    first.nextGuideId = nextG.id
    AetherGuideCharDB.pathProgress = AetherGuideCharDB.pathProgress or {}
    AetherGuideCharDB.pathProgress.pp_next = { ["road=b"] = { step = 9 } }
    clearQuests()
    Engine:SelectGuide(first.id)
    finish(9501)
    eq((Engine:GetActiveGuide() or {}).id, "pp_next", "chained on")
    assert(AetherGuideCharDB.pathProgress.pp_next, "saved places kept")
    eq(AetherGuideCharDB.pathProgress.pp_next["road=b"].step, 9, "road b's place")
end)

test("a quest on both paths, done on the other one, doesn't pass your place", function()
    AetherGuideDB.smartOrder = true
    local g = pathGuide("pp_sharedquest", { steps = {
        at("ACCEPT", { questId = 9601 }),
        at("TURNIN", { questId = 9601 }),
        at("ACCEPT", { questId = 9611, choice = "a" }),
        at("TURNIN", { questId = 9611, choice = "a" }),
        at("ACCEPT", { questId = 9612, choice = "a" }),
        at("TURNIN", { questId = 9612, choice = "a" }),
        at("ACCEPT", { questId = 9650, choice = "a" }),
        at("TURNIN", { questId = 9650, choice = "a" }),
        at("ACCEPT", { questId = 9650, choice = "b" }),
        at("TURNIN", { questId = 9650, choice = "b" }),
        at("ACCEPT", { questId = 9621, choice = "b" }),
        at("TURNIN", { questId = 9621, choice = "b" }),
        at("ACCEPT", { questId = 9602 }),
    } })
    fresh(g)
    finish(9601)
    eq(H.activeIdx(), 3, "road a")
    B:SetChoice(g, "road", "b")
    eq(H.activeIdx(), 9, "road b")
    finish(9650)
    eq(H.activeIdx(), 11, "road b, after the quest both roads share")
    B:SetChoice(g, "road", "a")
    eq(H.activeIdx(), 3, "road a's place, not past it")
    -- Still counts as done where road a has it.
    finish(9611, 9612)
    eq(H.activeIdx(), 13, "road a's copy of the shared quest is done")
    AetherGuideDB.smartOrder = false
end)

H.done()
